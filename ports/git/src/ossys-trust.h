#ifndef OSSYS_TRUST_H
#define OSSYS_TRUST_H

/*
 * OSSys: a repository's own settings that name programs or lead git elsewhere,
 * and its hooks, are used only once the user has approved them, by content
 * (OSSys's ADR 0177). See ossys-trust.c.
 */

struct repository;
struct strbuf;
struct string_list;
struct strvec;

enum ossys_trust_mode {
	OSSYS_TRUST_NORMAL = 0,	/* asks on a terminal, else says so in a line */
	OSSYS_TRUST_SILENT,	/* "git config", "git ossys-trust": neither */
};
void ossys_trust_set_mode(enum ossys_trust_mode mode);

/*
 * Whether git may use `key` = `value`, read from the configuration of the
 * repository whose directories these are. May ask.
 */
int ossys_trust_config(const char *commondir, const char *gitdir,
		       const char *key, const char *value);

/* Whether a setting of this name was left out in this process. */
int ossys_trust_left_out(const char *key);

/* Says so, if it was: for "git config <key>", which would else print nothing. */
void ossys_trust_say_left_out(struct repository *r, const char *key);

/* Whether git may run the hook `name`, the file `path`. May ask. */
int ossys_trust_hook(struct repository *r, const char *name, const char *path);

/*
 * Adds to `args` what runs that hook: for a shell script, the shell with the
 * very text that was approved, so that a file changed since is not run. Dies if
 * it is no longer what was approved.
 */
void ossys_trust_hook_args(struct repository *r, const char *name,
			   const char *path, struct strvec *args);

/*
 * Whether git may run this "exec" line of a rebase's list, or use this merge
 * strategy, kept in the state of a rebase or a cherry-pick. May ask. The caller
 * stops if not: a step left out unseen would change what the rebase means.
 */
int ossys_trust_exec(struct repository *r, const char *command);
int ossys_trust_strategy(struct repository *r, const char *strategy);

/* What the user gave a rebase on its command line, with -x and -s, is approved for it. */
void ossys_trust_own_rebase(struct repository *r, const struct string_list *commands,
			    const char *strategy);

/* The rebase has run such a line already, in this process or one before. */
void ossys_trust_had_exec(void);

/*
 * It has ended: what was approved of its lines goes, so that they cannot be put
 * into a later one. If it is not known to have had any, only with `look`.
 */
void ossys_trust_rebase_over(struct repository *r, int look);

/*
 * From here on what this process writes to its repository's configuration is
 * the user's own doing ("git config", "git init", "git clone -c"): the setting
 * written, and no other, is approved with it.
 */
void ossys_trust_own_writes(void);
void ossys_trust_wrote(struct repository *r, const char *file, const char *key,
		       const char *value, int added);

#endif
