#ifndef OSSYS_TRUST_H
#define OSSYS_TRUST_H

/*
 * OSSys: a repository's own settings that name programs or lead git elsewhere,
 * and its hooks, are used only once the user has approved them, by content
 * (OSSys's ADR 0177). See ossys-trust.c.
 */

struct repository;
struct strbuf;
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
 * From here on what this process writes to its repository's configuration is
 * the user's own doing ("git config", "git init", "git clone -c"): the setting
 * written, and no other, is approved with it.
 */
void ossys_trust_own_writes(void);
void ossys_trust_wrote(struct repository *r, const char *file, const char *key,
		       const char *value, int added);

#endif
