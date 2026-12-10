/* fork for xplanet, built with -ossys-sjlj (OSSys's own; GPL-3.0-or-later).
 *
 * Such a program has no Asyncify, so it cannot fork, and ossys-cc refuses the link if the C library's fork
 * is in it. xplanet forks only for its -fork option (to go into the background); this fork, linked in place
 * of the C library's, fails as fork does in a program without Asyncify: -1, ENOSYS, and xplanet then says
 * "fork() failed!". Its -prev_command and -post_command are system(), which is posix_spawn, and work. */
#include <errno.h>
#include <unistd.h>

pid_t fork(void)
{
	errno = ENOSYS;
	return -1;
}
