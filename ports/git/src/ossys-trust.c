/*
 * OSSys: what a repository names for git to run is approved by its content.
 *
 * Any program may write a repository's .git/config and hooks, one that OSSys
 * confines too, and git, which the user runs unconfined, would run what they
 * name at a plain "git status". So each such setting and hook is used only if
 * the user has approved that very text in that repository. Approvals are
 * digests, a line each, in ~/.config/git/ossys-trusted, which a confined
 * program can read and not write (OSSys's ADR 0169, 0177).
 *
 * Each value is judged as it is handed to git, and each hook as it is started,
 * so there is no gap between what is checked and what is used. Which settings
 * are judged: config-keys.txt of the recipe, made into ossys-trust-keys.h.
 *
 * So are the commands kept in the state of a paused rebase, which are its "exec"
 * lines, and a merge strategy that is not git's own, kept there or in a
 * cherry-pick's. What the user gave this rebase with -x is approved as it is
 * given; what was typed in the editor is asked about once, since a file another
 * program can write does not say who wrote it.
 *
 * GPL-2.0-only, as git is.
 */
#define USE_THE_REPOSITORY_VARIABLE

#include "git-compat-util.h"
#include "abspath.h"
#include "builtin.h"
#include "config.h"
#include "environment.h"
#include "gettext.h"
#include "hash.h"
#include "hex.h"
#include "hook.h"
#include "lockfile.h"
#include "ossys-trust.h"
#include "parse.h"
#include "parse-options.h"
#include "path.h"
#include "repository.h"
#include "setup.h"
#include "strbuf.h"
#include "string-list.h"
#include "strmap.h"
#include "strvec.h"
#include "utf8.h"
#include "wrapper.h"

#include <termios.h>

#define SHOWN_VALUE 300		/* of a value in the question */
#define SHOWN_ITEMS 12		/* settings and hooks in the question */
#define SHOWN_LINES 60		/* of a hook, by "git ossys-trust" */
#define HOOK_ARG_MAX 100000	/* a longer script is run from its file */
#define DIR_FILES_MAX 200	/* files of a hooks directory that count */
#define DIR_BYTES_MAX (4 * 1024 * 1024)

static const struct { const char *section, *name; } judged[] = {
#include "ossys-trust-keys.h"
};

#define EXEC "rebase exec"
#define STRATEGY "merge strategy"

/* A setting, a hook or a command of a paused rebase, as found. */
struct item {
	char *what;		/* "core.pager", "hook pre-commit", EXEC, STRATEGY */
	char *digest;
	char *shown;		/* the value, or the hook's path; not yet escaped */
	char *text;		/* a hook's content */
};
struct items {
	struct item *v;
	size_t nr, alloc;
};

static enum ossys_trust_mode mode;
static int own_writes, looking;
static struct strset approved = STRSET_INIT, refused = STRSET_INIT;
static struct strset left_out = STRSET_INIT;
static struct strset with_exec = STRSET_INIT;	/* repositories, as in the file */
static int had_exec;		/* the rebase under way has or had such a line */

void ossys_trust_set_mode(enum ossys_trust_mode m)
{
	mode = m;
}

void ossys_trust_own_writes(void)
{
	own_writes = 1;
}

/* -- What is judged -- */

/* Whether git has this merge strategy itself: any other is a program, git-merge-<name>, or a path. */
static int own_strategy(const char *name, size_t len)
{
	static const char *const own[] = {
		"ort", "recursive", "resolve", "octopus", "ours", "subtree"
	};
	size_t i;

	for (i = 0; i < ARRAY_SIZE(own); i++)
		if (strlen(own[i]) == len && !memcmp(own[i], name, len))
			return 1;
	return 0;
}

/* Left out, these stop git, where it goes on without a setting or a hook. */
static int stops(const char *what)
{
	return !strcmp(what, EXEC) || !strcmp(what, STRATEGY);
}

static int is_judged(const char *key, const char *value)
{
	const char *dot = strchr(key, '.'), *name = strrchr(key, '.');
	size_t i;

	if (!dot)
		return 0;
	name++;
	for (i = 0; i < ARRAY_SIZE(judged); i++)
		if (!strncmp(judged[i].section, key, dot - key) &&
		    !judged[i].section[dot - key] &&
		    (*judged[i].name == '*' || !strcmp(judged[i].name, name)))
			break;
	if (i == ARRAY_SIZE(judged))
		return 0;

	/* Values that name nothing. */
	if (!strcmp(key, "core.worktree") || !strcmp(key, "core.hookspath"))
		return 1;
	if (!value || !*value)
		return 0;
	if (!strcmp(key, "core.fsmonitor") || starts_with(key, "pager."))
		return git_parse_maybe_bool(value) < 0;
	if (!strcmp(name, "sslverify"))
		return git_parse_maybe_bool(value) != 1;
	if (!strcmp(key, "pull.twohead")) {
		while (*(value += strspn(value, " "))) {
			size_t len = strcspn(value, " ");

			if (!own_strategy(value, len))
				return 1;
			value += len;
		}
		return 0;
	}
	if (starts_with(key, "protocol."))
		return !!strcmp(value, "never");
	if (starts_with(key, "submodule.") && !strcmp(name, "update"))
		return *value == '!';
	if (starts_with(key, "submodule.") && !strcmp(name, "gitdir"))
		return is_absolute_path(value) || !!strstr(value, "..");
	return 1;
}

/*
 * core.worktree that leads to a directory whose own .git leads back here, as in
 * every submodule: whoever could put that there could write there already.
 */
static int leads_back(const char *gitdir, const char *value)
{
	struct strbuf dir = STRBUF_INIT, real = STRBUF_INIT, own = STRBUF_INIT;
	const char *there = NULL;
	int err, ret = 0;

	if (!value || !*value)
		return 0;
	if (!is_absolute_path(value))
		strbuf_addf(&dir, "%s/", gitdir);
	strbuf_addf(&dir, "%s/.git", value);
	if (is_directory(dir.buf))
		there = dir.buf;
	else
		there = read_gitfile_gently(dir.buf, &err);
	if (there && strbuf_realpath(&real, there, 0) &&
	    strbuf_realpath(&own, gitdir, 0))
		ret = !strbuf_cmp(&real, &own);
	strbuf_release(&dir);
	strbuf_release(&real);
	strbuf_release(&own);
	return ret;
}

/*
 * Whether this git is itself confined: then so is all it starts, and it goes on
 * as git does anywhere. The kernel's log is in /proc for everyone but a confined
 * program; and a change to a name in /home that begins with a dot, here one that
 * is not there, is refused as read-only to a confined program alone. Neither is
 * something a confined program could arrange for another.
 */
static int confined(void)
{
	static int is = -1;

	if (is < 0)
		is = (access("/proc/kmsg", F_OK) && !access("/proc/version", F_OK)) ||
		     (chmod("/home/.ossys-not-there", 0600) && errno == EROFS);
	return is;
}

/* -- Digests -- */

static void hash_str(struct git_hash_ctx *ctx, const char *s)
{
	git_hash_update(ctx, s, strlen(s) + 1);
}

static char *finish(struct git_hash_ctx *ctx)
{
	unsigned char hash[GIT_MAX_RAWSZ];

	git_hash_final(hash, ctx);
	return xstrdup(hash_to_hex_algop(hash, &hash_algos[GIT_HASH_SHA256]));
}

static char *digest_of(const char *repo, const char *what, const char *with,
		       const char *text, size_t len)
{
	struct git_hash_ctx ctx;

	git_hash_init(&ctx, &hash_algos[GIT_HASH_SHA256]);
	hash_str(&ctx, "ossys-trust 1");
	hash_str(&ctx, repo);
	hash_str(&ctx, what);
	hash_str(&ctx, with);
	git_hash_update(&ctx, text, len);
	return finish(&ctx);
}

/*
 * The files of a hooks directory together (not the samples), since a hook often
 * runs or reads another beside it (husky's all read one, "h"). Read once.
 */
static const char *dir_digest(const char *dir)
{
	static struct strmap known = STRMAP_INIT;
	struct string_list names = STRING_LIST_INIT_DUP;
	struct strbuf path = STRBUF_INIT, text = STRBUF_INIT;
	struct git_hash_ctx ctx;
	struct dirent *e;
	size_t i, bytes = 0;
	char *hex = strmap_get(&known, dir);
	DIR *d;

	if (hex)
		return hex;
	d = opendir(dir);
	while (d && (e = readdir(d)))
		if (!ends_with(e->d_name, ".sample"))
			string_list_append(&names, e->d_name);
	if (d)
		closedir(d);
	string_list_sort(&names);
	git_hash_init(&ctx, &hash_algos[GIT_HASH_SHA256]);
	for (i = 0; i < names.nr; i++) {
		struct stat st;

		strbuf_reset(&path);
		strbuf_addf(&path, "%s/%s", dir, names.items[i].string);
		if (stat(path.buf, &st) || !S_ISREG(st.st_mode))
			continue;
		bytes += st.st_size;
		if (i >= DIR_FILES_MAX || bytes > DIR_BYTES_MAX) {
			/* Not a directory of hooks: the hook alone counts. */
			git_hash_discard(&ctx);
			git_hash_init(&ctx, &hash_algos[GIT_HASH_SHA256]);
			hash_str(&ctx, "many");
			break;
		}
		strbuf_reset(&text);
		strbuf_read_file(&text, path.buf, st.st_size);
		hash_str(&ctx, names.items[i].string);
		hash_str(&ctx, st.st_mode & 0100 ? "x" : "-");
		strbuf_addf(&path, "%"PRIuMAX, (uintmax_t)text.len);
		hash_str(&ctx, path.buf + strlen(dir));
		git_hash_update(&ctx, text.buf, text.len);
	}
	hex = finish(&ctx);
	strmap_put(&known, dir, hex);
	string_list_clear(&names, 0);
	strbuf_release(&path);
	strbuf_release(&text);
	return hex;
}

static char *hook_digest(const char *repo, const char *what, const char *path,
			 struct strbuf *text)
{
	char *dir = xstrdup(path), *slash = find_last_dir_sep(dir), *ret;

	if (slash)
		*slash = '\0';
	ret = digest_of(repo, what, dir_digest(slash ? dir : "."), text->buf, text->len);
	free(dir);
	return ret;
}

/* -- The file: "yes" or "no", digest, what, repository, tabs between -- */

/* (Not quote_c_style, whose quoting follows core.quotePath.) */
static void add_field(struct strbuf *out, const char *s)
{
	strbuf_addch(out, '\t');
	for (; *s; s++)
		if ((unsigned char)*s < ' ' || *s == 0x7f || *s == '\\')
			strbuf_addf(out, "\\x%02x", (unsigned char)*s);
		else
			strbuf_addch(out, *s);
}

static char *trust_file(void)
{
	return interpolate_path("~/.config/git/ossys-trusted", 0);
}

static void load(void)
{
	static int loaded;
	struct strbuf line = STRBUF_INIT;
	char *file;
	FILE *f;

	if (loaded++)
		return;
	file = trust_file();
	f = file ? fopen(file, "r") : NULL;
	while (f && !strbuf_getline_lf(&line, f)) {
		const char *rest;
		struct strset *set = skip_prefix(line.buf, "yes\t", &rest) ? &approved :
				     skip_prefix(line.buf, "no\t", &rest) ? &refused : NULL;
		char *tab = set ? strchr(line.buf + (rest - line.buf), '\t') : NULL;

		if (!tab)
			continue;
		*tab = '\0';
		strset_add(set, rest);
		if (skip_prefix(tab + 1, EXEC "\t", &rest))
			strset_add(&with_exec, rest);
	}
	if (f)
		fclose(f);
	strbuf_release(&line);
	free(file);
}

/*
 * Takes out this repository's lines (those for `what` alone, if given) and adds
 * one for each item. Returns -1, with errno set, if the file cannot be written.
 */
static int keep(const char *repo, const char *what, const char *verdict,
		const struct items *add)
{
	struct lock_file lock = LOCK_INIT;
	struct strbuf line = STRBUF_INIT, out = STRBUF_INIT, end = STRBUF_INIT;
	char *file = trust_file();
	FILE *f;
	size_t i;
	int ret = -1;

	if (!file) {
		errno = ENOENT;
		return -1;
	}
	if (safe_create_leading_directories_no_share(file) ||
	    hold_lock_file_for_update_timeout(&lock, file, 0, 2000) < 0)
		goto done;
	if (what)
		add_field(&end, what);
	add_field(&end, repo);
	f = fopen(file, "r");
	while (f && !strbuf_getline_lf(&line, f))
		if (!ends_with(line.buf, end.buf))
			strbuf_addf(&out, "%s\n", line.buf);
	if (f)
		fclose(f);
	for (i = 0; add && i < add->nr; i++) {
		strbuf_addf(&out, "%s\t%s", verdict, add->v[i].digest);
		add_field(&out, add->v[i].what);
		add_field(&out, repo);
		strbuf_addch(&out, '\n');
	}
	if (write_in_full(get_lock_file_fd(&lock), out.buf, out.len) < 0)
		rollback_lock_file(&lock);
	else
		ret = commit_lock_file(&lock);
done:
	strbuf_release(&line);
	strbuf_release(&out);
	strbuf_release(&end);
	free(file);
	return ret;
}

/* -- Finding all that a repository names -- */

static void add_item(struct items *list, const char *what, char *digest,
		     const char *shown, struct strbuf *text)
{
	struct item *it;
	size_t i;

	for (i = 0; i < list->nr; i++)
		if (!strcmp(list->v[i].digest, digest)) {
			free(digest);
			return;
		}
	ALLOC_GROW(list->v, list->nr + 1, list->alloc);
	it = &list->v[list->nr++];
	it->what = xstrdup(what);
	it->digest = digest;
	it->shown = xstrdup(shown);
	it->text = text ? xmemdupz(text->buf, text->len) : NULL;
}

struct look {
	struct items *list;
	const char *repo, *gitdir;
	char *hooks;
	int worktree_config;
};

static char *config_digest(const char *repo, const char *key, const char *value)
{
	return digest_of(repo, key, value ? "=" : "", value ? value : "",
			 value ? strlen(value) : 0);
}

static int look_at(const char *key, const char *value,
		   const struct config_context *ctx UNUSED, void *data)
{
	struct look *l = data;

	if (!strcmp(key, "extensions.worktreeconfig"))
		l->worktree_config = git_parse_maybe_bool(value) > 0;
	if (!strcmp(key, "core.hookspath")) {
		free(l->hooks);
		l->hooks = value ? interpolate_path(value, 0) : NULL;
	}
	if (is_judged(key, value) &&
	    (strcmp(key, "core.worktree") || !leads_back(l->gitdir, value)))
		add_item(l->list, key, config_digest(l->repo, key, value),
			 value ? value : "", NULL);
	return 0;
}

static void look_in(struct look *l, const char *commondir, const char *file)
{
	struct config_options opts = { 0 };
	struct git_config_source source = { 0 };

	if (access(file, R_OK))
		return;
	opts.respect_includes = 1;
	opts.commondir = commondir;
	opts.git_dir = l->gitdir;
	source.file = (char *)file;
	source.scope = CONFIG_SCOPE_LOCAL;
	config_with_options(look_at, l, &source,
			    the_repository->gitdir ? the_repository : NULL, &opts);
}

/* The directory a relative core.hooksPath starts from: the work tree's top. */
static void work_top(struct strbuf *out)
{
	struct strbuf dir = STRBUF_INIT, git = STRBUF_INIT;
	char *slash;

	if (strbuf_getcwd(&dir))
		return;
	strbuf_addbuf(out, &dir);
	for (;;) {
		strbuf_reset(&git);
		strbuf_addf(&git, "%s/.git", dir.buf);
		if (!access(git.buf, F_OK)) {
			strbuf_reset(out);
			strbuf_addbuf(out, &dir);
			break;
		}
		slash = strrchr(dir.buf, '/');
		if (!slash || slash == dir.buf)
			break;
		strbuf_setlen(&dir, slash - dir.buf);
	}
	strbuf_release(&dir);
	strbuf_release(&git);
}

static void add_hook(struct items *list, const char *repo, const char *name,
		     const char *path)
{
	struct strbuf text = STRBUF_INIT, what = STRBUF_INIT, full = STRBUF_INIT;

	if (strbuf_read_file(&text, path, 0) >= 0) {
		strbuf_addf(&what, "hook %s", name);
		strbuf_add_absolute_path(&full, path);
		add_item(list, what.buf, hook_digest(repo, what.buf, path, &text),
			 full.buf, &text);
	}
	strbuf_release(&text);
	strbuf_release(&what);
	strbuf_release(&full);
}

static void add_state(struct items *list, const char *repo, const char *what,
		      const char *text)
{
	if (strcmp(what, STRATEGY) || !own_strategy(text, strlen(text)))
		add_item(list, what, config_digest(repo, what, text), text, NULL);
}

static int look_at_opts(const char *key, const char *value,
			const struct config_context *ctx UNUSED, void *data)
{
	struct look *l = data;

	if (value && !strcmp(key, "options.strategy"))
		add_state(l->list, l->repo, STRATEGY, value);
	return 0;
}

/* The commands in the state of a paused rebase or cherry-pick, read as sequencer.c reads them. */
static void find_state(struct look *l)
{
	struct strbuf path = STRBUF_INIT, text = STRBUF_INIT;
	char *p, *next;

	strbuf_addf(&path, "%s/rebase-merge/git-rebase-todo", l->gitdir);
	strbuf_read_file(&text, path.buf, 0);
	for (p = text.buf; *p; p = next) {
		char *eol = strchrnul(p, '\n');

		next = *eol ? eol + 1 : eol;
		if (p != eol && eol[-1] == '\r')
			eol--;
		*eol = '\0';
		p += strspn(p, " \t");
		if (!skip_prefix(p, "exec", (const char **)&p) &&
		    !skip_prefix(p, "x", (const char **)&p))
			continue;
		if (*p == ' ' || *p == '\t')
			add_state(l->list, l->repo, EXEC, p + strspn(p, " \t"));
	}
	strbuf_reset(&path);
	strbuf_addf(&path, "%s/rebase-merge/strategy", l->gitdir);
	strbuf_reset(&text);
	if (strbuf_read_file(&text, path.buf, 0) > 0) {
		strbuf_trim_trailing_newline(&text);
		add_state(l->list, l->repo, STRATEGY, text.buf);
	}
	strbuf_reset(&path);
	strbuf_addf(&path, "%s/sequencer/opts", l->gitdir);
	if (!access(path.buf, R_OK))
		git_config_from_file(look_at_opts, path.buf, l);
	strbuf_release(&path);
	strbuf_release(&text);
}

static void find_all(struct items *list, const char *repo,
		     const char *commondir, const char *gitdir)
{
	struct look l = { .list = list, .repo = repo, .gitdir = gitdir };
	struct strbuf path = STRBUF_INIT;
	struct dirent *e;
	size_t len;
	DIR *d;

	looking++;
	strbuf_addf(&path, "%s/config", commondir);
	look_in(&l, commondir, path.buf);
	if (l.worktree_config) {
		strbuf_reset(&path);
		strbuf_addf(&path, "%s/config.worktree", gitdir);
		look_in(&l, commondir, path.buf);
	}
	looking--;
	find_state(&l);

	strbuf_reset(&path);
	if (!l.hooks) {
		strbuf_addf(&path, "%s/hooks", commondir);
	} else {
		if (!is_absolute_path(l.hooks)) {
			work_top(&path);
			strbuf_addch(&path, '/');
		}
		strbuf_addstr(&path, l.hooks);
	}
	len = path.len;
	d = opendir(path.buf);
	while (d && (e = readdir(d))) {
		if (!is_known_hook(e->d_name))
			continue;
		strbuf_setlen(&path, len);
		strbuf_addf(&path, "/%s", e->d_name);
		if (!access(path.buf, X_OK))
			add_hook(list, repo, e->d_name, path.buf);
	}
	if (d)
		closedir(d);
	strbuf_release(&path);
	free(l.hooks);
}

static void free_items(struct items *list)
{
	size_t i;

	for (i = 0; i < list->nr; i++) {
		free(list->v[i].what);
		free(list->v[i].digest);
		free(list->v[i].shown);
		free(list->v[i].text);
	}
	free(list->v);
	memset(list, 0, sizeof(*list));
}

/* -- Showing and asking -- */

/*
 * Text of a repository's for the terminal: what is not plainly visible (control
 * characters, what is not UTF-8, marks without a width, such as those that turn
 * the direction of writing) is shown as \x and its bytes.
 */
static void add_shown(struct strbuf *out, const char *s, size_t max)
{
	const char *p = s;
	size_t left = strlen(s);

	while (left) {
		const char *from = p;
		size_t was = left;
		int visible;

		if (max && (size_t)(p - s) >= max) {
			strbuf_addf(out, _(" ... (%"PRIuMAX" bytes more)"), (uintmax_t)left);
			return;
		}
		if ((unsigned char)*p < 0x80) {
			visible = *p >= ' ' && *p < 0x7f;
			p++;
			left--;
		} else {
			visible = utf8_width(&p, &left) > 0 && p;
			if (!visible) {
				p = from + 1;
				left = was - 1;
			}
		}
		if (visible)
			strbuf_add(out, from, p - from);
		else
			for (; from < p; from++)
				strbuf_addf(out, "\\x%02x", (unsigned char)*from);
	}
}

/* The repository as the user knows it: the folder that holds the .git. */
static void add_repo_shown(struct strbuf *out, const char *repo, size_t max)
{
	size_t len = strlen(repo);
	char *folder;

	strip_suffix(repo, "/.git", &len);
	folder = xmemdupz(repo, len ? len : 1);
	add_shown(out, folder, max);
	free(folder);
}

static void add_item_shown(struct strbuf *out, const struct item *it, size_t max)
{
	add_shown(out, it->what, max);
	strbuf_addstr(out, it->text ? ": " : " = ");
	add_shown(out, it->shown, max);
	strbuf_addch(out, '\n');
}

/* Reads a line from the terminal: 1 yes, 0 no, -1 no answer. */
static int answer(const char *question)
{
	char c, first = 0;
	ssize_t n;

	fputs(question, stderr);
	fflush(stderr);
	tcflush(0, TCIFLUSH);
	while ((n = xread(0, &c, 1)) == 1 && c != '\n')
		if (!first && !isspace(c))
			first = c;
	if (n != 1) {
		fputc('\n', stderr);
		return -1;
	}
	return first == 'y' || first == 'Y';
}

static int on_terminal(void)
{
	return isatty(0) && isatty(1) && isatty(2) && tcgetpgrp(0) == getpgrp();
}

/* Records the answer about `list`, in the file and for this process. */
static void decide(const char *repo, const struct items *all,
		   const struct items *list, int yes)
{
	struct items lines = { 0 };
	size_t i;

	for (i = 0; i < list->nr; i++)
		strset_add(yes ? &approved : &refused, list->v[i].digest);
	/* The repository's lines become what it has now, so that nothing it had before stays approved. */
	for (i = 0; yes && i < all->nr; i++)
		if (strset_contains(&approved, all->v[i].digest)) {
			ALLOC_GROW(lines.v, lines.nr + 1, lines.alloc);
			lines.v[lines.nr++] = all->v[i];
		}
	if (yes ? keep(repo, NULL, "yes", &lines) :
		  list->nr && keep(repo, "", "no", list))
		warning_errno(_("the answer could not be kept, and holds for this command only"));
	free(lines.v);
}

/* Whether the user was asked. `one` is what led here. */
static int ask(const char *repo, const char *commondir, const char *gitdir,
	       const struct item *one)
{
	struct items all = { 0 }, list = { 0 };
	struct strbuf out = STRBUF_INIT, text = STRBUF_INIT;
	size_t i;
	int yes, stop = 0;

	find_all(&all, repo, commondir, gitdir);
	if (one->text)
		strbuf_addstr(&text, one->text);
	add_item(&all, one->what, xstrdup(one->digest), one->shown,
		 one->text ? &text : NULL);

	strbuf_addstr(&out, _("This repository names programs for git to run, or other places for it to use:\n  "));
	add_repo_shown(&out, repo, 0);
	strbuf_addch(&out, '\n');
	for (i = 0; i < all.nr; i++) {
		if (strset_contains(&approved, all.v[i].digest))
			continue;
		ALLOC_GROW(list.v, list.nr + 1, list.alloc);
		list.v[list.nr++] = all.v[i];
		stop |= stops(all.v[i].what);
		if (list.nr <= SHOWN_ITEMS) {
			strbuf_addstr(&out, "    ");
			add_item_shown(&out, &all.v[i], SHOWN_VALUE);
		}
	}
	if (list.nr > SHOWN_ITEMS)
		strbuf_addf(&out, _("    and %"PRIuMAX" more: \"git ossys-trust\" shows them all\n"),
			    (uintmax_t)(list.nr - SHOWN_ITEMS));
	strbuf_addstr(&out, stop ?
		      _("They would run with all your rights. If you do not know them, say no: git stops at such a\n"
			"command of a rebase, goes on without the rest, and asks again only if they change. Use them? [y/N] ") :
		      _("They would run with all your rights. If you do not know them, say no: git goes on\n"
			"without them, and asks again only if they change. Use them? [y/N] "));
	yes = answer(out.buf);
	if (yes >= 0)
		decide(repo, &all, &list, yes);
	else
		for (i = 0; i < list.nr; i++)
			strset_add(&refused, list.v[i].digest);
	free(list.v);
	free_items(&all);
	strbuf_release(&out);
	strbuf_release(&text);
	return 1;
}

#define SAID_ENVIRONMENT "GIT_OSSYS_TRUST_SAID"

static void say(const char *repo, const char *what)
{
	struct strbuf out = STRBUF_INIT;

	if (getenv(SAID_ENVIRONMENT))
		return;
	setenv(SAID_ENVIRONMENT, "1", 1);
	strbuf_addstr(&out, "git: ");
	add_repo_shown(&out, repo, SHOWN_VALUE);
	strbuf_addstr(&out, _(" names programs or places you have not approved ("));
	add_shown(&out, what, 80);
	strbuf_addstr(&out, _("); going on without them. See: git ossys-trust\n"));
	fputs(out.buf, stderr);
	strbuf_release(&out);
}

static int quiet(void)
{
	const char *env = getenv("GIT_OSSYS_TRUST");

	return env && !strcmp(env, "quiet");
}

/* The judgement of one setting or hook. */
static int allowed(const char *repo, const char *commondir, const char *gitdir,
		   const struct item *it)
{
	load();
	if (strset_contains(&approved, it->digest))
		return 1;
	if (!strset_contains(&refused, it->digest) && !quiet()) {
		if (mode == OSSYS_TRUST_NORMAL && on_terminal() &&
		    git_env_bool("GIT_TERMINAL_PROMPT", 1)) {
			ask(repo, commondir, gitdir, it);
			if (strset_contains(&approved, it->digest))
				return 1;
		} else if (mode == OSSYS_TRUST_NORMAL && !stops(it->what)) {
			say(repo, it->what);
		}
	}
	strset_add(&left_out, it->what);
	return 0;
}

int ossys_trust_config(const char *commondir, const char *gitdir,
		       const char *key, const char *value)
{
	struct strbuf repo = STRBUF_INIT;
	struct item it = { 0 };
	int ret;

	if (looking || !is_judged(key, value) || confined())
		return 1;
	if (!strcmp(key, "core.worktree") && leads_back(gitdir, value))
		return 1;
	strbuf_realpath(&repo, commondir, 1);
	it.what = (char *)key;
	it.shown = (char *)(value ? value : "");
	it.digest = config_digest(repo.buf, key, value);
	ret = allowed(repo.buf, commondir, gitdir, &it);
	free(it.digest);
	strbuf_release(&repo);
	return ret;
}

/* -- A paused rebase -- */

static int judge_state(struct repository *r, const char *what, const char *text)
{
	struct strbuf repo = STRBUF_INIT;
	struct item it = { 0 };
	int ret;

	if (confined())
		return 1;
	/* (!Git uses nothing of the kind, approved or not.) */
	if (quiet())
		return 0;
	strbuf_realpath(&repo, repo_get_common_dir(r), 1);
	it.what = (char *)what;
	it.shown = (char *)text;
	it.digest = config_digest(repo.buf, what, text);
	ret = allowed(repo.buf, repo_get_common_dir(r), repo_get_git_dir(r), &it);
	free(it.digest);
	strbuf_release(&repo);
	return ret;
}

int ossys_trust_exec(struct repository *r, const char *command)
{
	had_exec = 1;
	return judge_state(r, EXEC, command);
}

int ossys_trust_strategy(struct repository *r, const char *strategy)
{
	return own_strategy(strategy, strlen(strategy)) ||
	       judge_state(r, STRATEGY, strategy);
}

void ossys_trust_own_rebase(struct repository *r, const struct string_list *commands,
			    const char *strategy)
{
	struct strbuf repo = STRBUF_INIT;
	struct items list = { 0 };
	size_t i;
	int other = strategy && !own_strategy(strategy, strlen(strategy));

	if ((!commands->nr && !other) || confined())
		return;
	strbuf_realpath(&repo, repo_get_common_dir(r), 1);
	load();
	for (i = 0; i < commands->nr; i++) {
		/* (As it will be read back from the list: without the white space at its ends.) */
		char *text = xstrdup(commands->items[i].string);
		size_t len = strlen(text);

		while (len && isspace(text[len - 1]))
			text[--len] = '\0';
		add_state(&list, repo.buf, EXEC, text + strspn(text, " \t"));
		free(text);
	}
	if (list.nr) {
		had_exec = 1;
		keep(repo.buf, EXEC, "yes", &list);
	}
	for (i = 0; i < list.nr; i++)
		strset_add(&approved, list.v[i].digest);
	free_items(&list);
	if (other) {
		add_state(&list, repo.buf, STRATEGY, strategy);
		keep(repo.buf, STRATEGY, "yes", &list);
		strset_add(&approved, list.v[0].digest);
		free_items(&list);
	}
	strbuf_release(&repo);
}

void ossys_trust_had_exec(void)
{
	had_exec = 1;
}

void ossys_trust_rebase_over(struct repository *r, int look)
{
	struct strbuf repo = STRBUF_INIT, field = STRBUF_INIT;

	if ((!had_exec && !look) || confined())
		return;
	strbuf_realpath(&repo, repo_get_common_dir(r), 1);
	load();
	add_field(&field, repo.buf);
	if (had_exec || strset_contains(&with_exec, field.buf + 1))
		keep(repo.buf, EXEC, NULL, NULL);
	strbuf_release(&repo);
	strbuf_release(&field);
}

int ossys_trust_left_out(const char *key)
{
	return strset_contains(&left_out, key);
}

void ossys_trust_say_left_out(struct repository *r, const char *key)
{
	struct strbuf repo = STRBUF_INIT;

	if (!r || !r->gitdir || !key || !ossys_trust_left_out(key) || quiet())
		return;
	strbuf_realpath(&repo, repo_get_common_dir(r), 1);
	say(repo.buf, key);
	strbuf_release(&repo);
}

/* Whether the hooks directory is one the user chose: named outside the repository's own configuration. */
static int hooks_are_users(struct repository *r)
{
	struct key_value_info kvi = KVI_INIT;
	const char *value;

	if (repo_config_get_value(r, "core.hookspath", &value) ||
	    git_configset_get_value(r->config, "core.hookspath", &value, &kvi))
		return 0;
	return kvi.scope == CONFIG_SCOPE_COMMAND ||
	       ((kvi.scope == CONFIG_SCOPE_SYSTEM || kvi.scope == CONFIG_SCOPE_GLOBAL) &&
		value && (is_absolute_path(value) || *value == '~'));
}

/* Judges the hook as its file is now, whose content is left in `text`. */
static int judge_hook(struct repository *r, const char *name, const char *path,
		      struct strbuf *text)
{
	struct strbuf repo = STRBUF_INIT, what = STRBUF_INIT, full = STRBUF_INIT;
	struct item it = { 0 };
	int ret;

	if (strbuf_read_file(text, path, 0) < 0)
		return 0;
	strbuf_realpath(&repo, repo_get_common_dir(r), 1);
	strbuf_addf(&what, "hook %s", name);
	strbuf_add_absolute_path(&full, path);
	it.what = what.buf;
	it.shown = full.buf;
	it.text = text->buf;
	it.digest = hook_digest(repo.buf, what.buf, path, text);
	ret = allowed(repo.buf, repo_get_common_dir(r), repo_get_git_dir(r), &it);
	free(it.digest);
	strbuf_release(&repo);
	strbuf_release(&what);
	strbuf_release(&full);
	return ret;
}

int ossys_trust_hook(struct repository *r, const char *name, const char *path)
{
	struct strbuf text = STRBUF_INIT;
	int ret = confined() || hooks_are_users(r) || judge_hook(r, name, path, &text);

	strbuf_release(&text);
	return ret;
}

static int is_shell(const char *program)
{
	const char *slash = strrchr(program, '/');

	program = slash ? slash + 1 : program;
	return !strcmp(program, "sh") || !strcmp(program, "bash") || !strcmp(program, "dash");
}

void ossys_trust_hook_args(struct repository *r, const char *name,
			   const char *path, struct strvec *args)
{
	struct strbuf text = STRBUF_INIT, first = STRBUF_INIT;
	char *program, *arg;

	if (confined() || hooks_are_users(r)) {
		strvec_push(args, path);
		return;
	}
	if (!judge_hook(r, name, path, &text))
		die(_("the hook '%s' changed as it was about to run"), name);
	/*
	 * A shell script: its shell is given the text, with $0 the file's name as
	 * ever. One that asks for BASH_SOURCE, which would then be empty, and any
	 * other program is run from its file.
	 */
	if (starts_with(text.buf, "#!") && strlen(text.buf) == text.len &&
	    text.len < HOOK_ARG_MAX && !strstr(text.buf, "BASH_SOURCE")) {
		strbuf_add(&first, text.buf + 2, strcspn(text.buf + 2, "\n"));
		strbuf_trim(&first);
		program = first.buf;
		arg = program + strcspn(program, " \t");
		if (*arg) {
			*arg++ = '\0';
			arg += strspn(arg, " \t");
		}
		if ((is_shell(program) ||
		     (ends_with(program, "/env") && is_shell(arg) && !strchr(arg, '/'))) &&
		    !access(program, X_OK)) {
			strvec_push(args, program);
			if (*arg)
				strvec_push(args, arg);
			strvec_pushl(args, "-c", text.buf, NULL);
		}
	}
	strvec_push(args, path);
	strbuf_release(&text);
	strbuf_release(&first);
}

void ossys_trust_wrote(struct repository *r, const char *file, const char *key,
		       const char *value, int added)
{
	struct strbuf path = STRBUF_INIT, repo = STRBUF_INIT, own = STRBUF_INIT;
	struct items list = { 0 };
	char *what = NULL;
	int ours = 0, i;

	if (!own_writes || !r || !r->gitdir || git_config_parse_key(key, &what, NULL))
		return;
	/* (Unset or set to a value that names nothing, what was approved goes.) */
	if ((!is_judged(what, value) && !is_judged(what, "x") && !is_judged(what, "!")) || confined())
		goto done;
	for (i = 0; file && i < 2 && !ours; i++) {
		strbuf_reset(&path);
		strbuf_addf(&path, "%s/%s", i ? repo_get_git_dir(r) : repo_get_common_dir(r),
			    i ? "config.worktree" : "config");
		ours = strbuf_realpath(&own, path.buf, 0) &&
		       strbuf_realpath(&repo, file, 0) && !strbuf_cmp(&own, &repo);
	}
	if (!ours && file)
		goto done;
	strbuf_realpath(&repo, repo_get_common_dir(r), 1);
	load();
	if (value && is_judged(what, value))
		add_item(&list, what, config_digest(repo.buf, what, value), value, NULL);
	if (list.nr && added && strset_contains(&approved, list.v[0].digest))
		goto done;
	if (list.nr || strset_get_size(&approved) || strset_get_size(&refused))
		if (!keep(repo.buf, added ? "" : what, "yes", &list) && list.nr)
			strset_add(&approved, list.v[0].digest);
done:
	free_items(&list);
	free(what);
	strbuf_release(&path);
	strbuf_release(&repo);
	strbuf_release(&own);
}

/* -- git ossys-trust -- */

static const char * const trust_usage[] = {
	N_("git ossys-trust [--yes | --forget]"),
	N_("git ossys-trust --list"),
	NULL
};

static void show_item(const struct item *it)
{
	struct strbuf out = STRBUF_INIT;
	const char *p = it->text;
	int lines = 0;

	strbuf_addf(&out, "  %s  ", strset_contains(&approved, it->digest) ? _("approved    ") :
		    strset_contains(&refused, it->digest) ? _("refused     ") : _("not approved"));
	add_item_shown(&out, it, 0);
	while (p && *p) {
		char *line = xstrndup(p, strcspn(p, "\n"));

		if (lines++ == SHOWN_LINES) {
			strbuf_addf(&out, _("      ... and %"PRIuMAX" bytes more\n"), (uintmax_t)strlen(p));
			free(line);
			break;
		}
		strbuf_addstr(&out, "      | ");
		add_shown(&out, line, 0);
		strbuf_addch(&out, '\n');
		p += strlen(line);
		p += *p == '\n';
		free(line);
	}
	fputs(out.buf, stdout);
	strbuf_release(&out);
}

static int show_file(void)
{
	char *file = trust_file();
	FILE *f = file ? fopen(file, "r") : NULL;
	struct strbuf line = STRBUF_INIT, out = STRBUF_INIT;

	while (f && !strbuf_getline_lf(&line, f)) {
		struct string_list part = STRING_LIST_INIT_NODUP;

		if (string_list_split_in_place(&part, line.buf, "\t", -1) == 4) {
			strbuf_addstr(&out, !strcmp(part.items[0].string, "yes") ?
				      _("approved  ") : _("refused   "));
			add_repo_shown(&out, part.items[3].string, 0);
			strbuf_addstr(&out, "  ");
			add_shown(&out, part.items[2].string, 0);
			strbuf_addch(&out, '\n');
		}
		string_list_clear(&part, 0);
	}
	if (f)
		fclose(f);
	fputs(out.buf, stdout);
	strbuf_release(&line);
	strbuf_release(&out);
	free(file);
	return 0;
}

int cmd_ossys_trust(int argc, const char **argv, const char *prefix,
		    struct repository *r)
{
	int yes = 0, forget = 0, list = 0, ret = 0;
	struct strbuf repo = STRBUF_INIT, out = STRBUF_INIT;
	struct items all = { 0 }, open = { 0 };
	size_t i;
	struct option options[] = {
		OPT_BOOL(0, "yes", &yes, N_("approve what this repository has now, without asking")),
		OPT_BOOL(0, "forget", &forget, N_("take back every answer for this repository")),
		OPT_BOOL(0, "list", &list, N_("list the answers kept, for every repository")),
		OPT_END()
	};

	argc = parse_options(argc, argv, prefix, options, trust_usage, 0);
	if (argc || yes + forget + list > 1)
		usage_with_options(trust_usage, options);
	if (list)
		return show_file();
	if (!r || !r->gitdir)
		die(_("not a git repository"));
	if (confined())
		die(_("this git is confined, and so is all it runs: there is nothing to approve here"));
	strbuf_realpath(&repo, repo_get_common_dir(r), 1);
	if (forget) {
		if (keep(repo.buf, NULL, NULL, NULL))
			die_errno(_("cannot change ~/.config/git/ossys-trusted"));
		return 0;
	}
	load();
	find_all(&all, repo.buf, repo_get_common_dir(r), repo_get_git_dir(r));
	add_repo_shown(&out, repo.buf, 0);
	printf(all.nr ? _("%s\n") : _("%s: no settings that name programs or other places, no hooks, and no commands of a paused rebase\n"), out.buf);
	for (i = 0; i < all.nr; i++) {
		show_item(&all.v[i]);
		if (!strset_contains(&approved, all.v[i].digest)) {
			ALLOC_GROW(open.v, open.nr + 1, open.alloc);
			open.v[open.nr++] = all.v[i];
		}
	}
	fflush(stdout);
	if (open.nr && !yes && on_terminal())
		yes = answer(_("Let git use those not approved? They run with all your rights. [y/N] ")) > 0;
	if (open.nr && yes) {
		decide(repo.buf, &all, &open, 1);
		printf(_("Approved, as shown here.\n"));
	} else if (open.nr)
		ret = 1;
	free(open.v);
	free_items(&all);
	strbuf_release(&repo);
	strbuf_release(&out);
	return ret;
}
