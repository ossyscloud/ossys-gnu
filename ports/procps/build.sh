#!/usr/bin/env bash
# procps-ng 4.0.7: ps in /bin, and pgrep, pkill, pidof, top and watch in /usr/bin, reading ProcFS's /proc.
# GPL-2.0-or-later and LGPL (libproc2 LGPL-2.1-or-later, linked in statically): separate programs, shipped with
# their licences and a note of the source in /usr/share/doc/procps, which carries the change below (this recipe,
# the changed file against the release's as a patch, and the freeze lists); nothing of them is in OSSys's own code.
# top and watch draw with the ncurses port's library (the xterm descriptions compiled in). ps names
# terminals by the device numbers ProcFS gives (tty_nr) and DevFS's entries for them (st_rdev); free,
# uptime and kill come from elsewhere already. (ps's stacktrace.c forks only in a DEBUG build.)
#
# One patch, to watch: it ran its command in a forked child (exec, or system()). It starts it with
# posix_spawn instead, which the kernel does, its output into the same pipe; the status
# comes back by waitpid as before, and a command that cannot be started reads as status 127 with the
# reason in its output, as before. Then nothing in these programs forks or jumps (top's pipe
# inspections are popen), and all are built without Asyncify.
#
# top and watch, which stay open, can be frozen at their waits for a suspended session: each is
# linked keeping its function names (procps-ng-4.0.7/src/top/top, src/watch), and packages/cli/src/freeze-build.ts
# makes the installed one with the wait-path list beside this file (top.freeze, watch.freeze; Asyncify on those
# functions only). A list is recorded again with packages/cli/src/freeze-list.ts, as its header says, with no rebuild.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
here="$(port procps)"
linked="$ports/procps-ng-4.0.7/src"
finish() {
  node "$repo/packages/cli/src/freeze-build.ts" "$linked/top/top" "$here/top.freeze" "$out/usr/bin/top"
  node "$repo/packages/cli/src/freeze-build.ts" "$linked/watch" "$here/watch.freeze" "$out/usr/bin/watch"
}
up_to_date procps "$(port ncurses)/build.sh" && [ -x "$out/usr/bin/top" ] && [ -f "$linked/top/top" ] && [ -f "$linked/watch" ] && { finish; exit 0; }
[ -f "$ports/dev/lib/libncursesw.a" ] || { echo "port: procps needs the ncurses port built first" >&2; exit 1; }

url=https://downloads.sourceforge.net/project/procps-ng/Production/procps-ng-4.0.7.tar.xz sha=9d2021f47a4501c667862c9942a92d1953694b21d11bcd1702e83eb594e3d67d
src="$(fetch "$url" "$sha")"
cd "$src"
python3 -I - <<'PATCH'
p = "src/watch.c"
s = open(p).read()
start = s.index("\tpid_t child = fork();")
end = s.index("\t/* otherwise, we're in parent */")
spawn = """	// OSSys: started by posix_spawn (the kernel's), not a forked child.
	pid_t child = -1;
	{
		posix_spawn_file_actions_t fa;
		posix_spawn_file_actions_init(&fa);
		posix_spawn_file_actions_addclose(&fa, pipefd[0]);
		posix_spawn_file_actions_adddup2(&fa, pipefd[1], STDOUT_FILENO);
		posix_spawn_file_actions_adddup2(&fa, pipefd[1], STDERR_FILENO);
		posix_spawn_file_actions_addclose(&fa, pipefd[1]);
		char *sh_argv[] = { "sh", "-c", (char *)command, NULL };
		int err = (flags & WATCH_EXEC)
			? posix_spawnp(&child, command_argv[0], &fa, NULL, command_argv, environ)
			: posix_spawn(&child, "/bin/sh", &fa, NULL, sh_argv, environ);
		posix_spawn_file_actions_destroy(&fa);
		if (err) {
			const char *const name = (flags & WATCH_EXEC) ? command_argv[0] : command;
			const char *const errmsg = strerror(err);
			(void)!write(pipefd[1], name, strlen(name));
			(void)!write(pipefd[1], ": ", 2);
			(void)!write(pipefd[1], errmsg, strlen(errmsg));
			child = -1;
		}
	}
"""
s = s[:start] + spawn + s[end:]
old = "\twhile (waitpid(child, &status, 0) == -1) {"
assert s.count(old) == 1
s = s.replace(old, "\tif (child == -1)\n\t\treturn 0x7f;\n" + old)
s = s.replace("#include <signal.h>\n", "#include <signal.h>\n#include <spawn.h>\nextern char **environ;\n", 1)
open(p, "w").write(s)
PATCH
grep -q 'posix_spawnp(&child' src/watch.c && ! grep -q 'fork()' src/watch.c

# configure insists on a pkg-config; this one knows no packages (the ncurses flags are given).
printf '#!/bin/sh\ncase "$1" in --version) echo 0.29.2; exit 0;; --atleast-pkgconfig-version) exit 0;; esac\nexit 1\n' > ossys-pkg-config
chmod +x ossys-pkg-config
export PKG_CONFIG="$src/ossys-pkg-config"
export OSSYS_CC_NOASYNCIFY=1
quietly configure.log env ac_cv_func_malloc_0_nonnull=yes ac_cv_func_realloc_0_nonnull=yes ./configure "${host_args[@]}" --prefix=/usr --disable-shared --enable-static --disable-nls \
  --enable-watch8bit --disable-kill --disable-w --disable-pidwait --disable-numa --without-systemd --without-elogind \
  NCURSES_CFLAGS="-I$ports/dev/include/ncursesw -I$ports/dev/include" NCURSES_LIBS="-L$ports/dev/lib -lncursesw" \
  NCURSESW_CFLAGS="-I$ports/dev/include/ncursesw -I$ports/dev/include" NCURSESW_LIBS="-L$ports/dev/lib -lncursesw" \
  CFLAGS="-O2"
quietly build.log make -j"$(nproc)" src/pgrep src/pidof src/top/top src/watch src/ps/pscommand
install -D -m 755 src/ps/pscommand "$out/bin/ps"
for p in pgrep pidof; do install -D -m 755 "src/$p" "$out/usr/bin/$p"; done
install -m 755 src/pgrep "$out/usr/bin/pkill"
finish

# Its licences and a note of the source, in /usr/share/doc/procps (the GPL and LGPL ask both of whoever distributes
# it): the note names the release, what OSSys changed and what is linked in. The change travels with it twice: this
# recipe, copied beside it with the freeze lists, and ossys/changes.diff, the edited file against the release's.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
ncurses_version="$(sed -n 's/^#define NCURSES_VERSION *"\(.*\)".*/\1/p' "$ports/dev/include/ncursesw/curses.h")"
doc="$out/usr/share/doc/procps"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING COPYING.LIB "$doc/"
install -m 644 "$here/build.sh" "$here/top.freeze" "$here/watch.freeze" "$doc/ossys/"
orig="$(mktemp)"
tar -xJOf "$ports/$(basename "$url")" procps-ng-4.0.7/src/watch.c > "$orig"
{ diff -u --label a/src/watch.c --label b/src/watch.c "$orig" src/watch.c || [ $? = 1 ]; } > "$doc/ossys/changes.diff"
rm -f "$orig"
[ "$(grep -c '^+++ ' "$doc/ossys/changes.diff")" = 1 ]
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
procps-ng 4.0.7: /bin/ps, /usr/bin/pgrep, /usr/bin/pkill (the same program as pgrep), /usr/bin/pidof,
/usr/bin/top and /usr/bin/watch, as built for OSSys.

procps-ng is free software. Each file says its licence: pgrep and pidof are under the GNU General Public License,
version 2 or (at your option) any later version (COPYING, here); ps and watch under the GNU Lesser General Public
License, version 2.1 or later, and top under the GNU Library General Public License, version 2 or later (COPYING.LIB,
here); its library, libproc2 (library/), under the GNU Lesser General Public License, version 2.1 or later. OSSys's
change to watch is under watch's licence.

  The release:  $url
                SHA-256 $sha

OSSys changed one of the release's files; ossys/changes.diff holds the change (patch -p1 in the release's directory
applies it), and ossys/build.sh (OSSys's components/ossys-gnu/ports/procps/build.sh, copied here) makes it, with the reasons,
and gives the configuration:
- src/watch.c: the command is started by posix_spawn, its output and errors into the same pipe, rather than in a
  forked child (fork, then exec or system()); its status comes back by waitpid as before, and a command that
  cannot be started reads as status 127 with the reason in its output.

procps-ng's own libraries, from the release, linked in statically: libproc2 (library/; LGPL-2.1-or-later) and the
helpers in local/.

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then a Binaryen pass that checks
for signals in its loops; no Asyncify throughout, as nothing forks), and statically linked with, besides the
release's own libraries named above:
  ncurses $ncurses_version, for top and watch (MIT-style: /usr/share/doc/ncurses/COPYING);
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
top and watch are linked keeping their functions' names, and the installed programs are then made by OSSys's
packages/cli/src/freeze-build.ts with the lists ossys/top.freeze and ossys/watch.freeze (Binaryen's Asyncify on
the listed functions only, so that each can be frozen at its waits for a suspended session).
EOT
mark_built procps
echo "port: procps-ng 4.0.7: ps $(( $(stat -c %s src/ps/pscommand) / 1024 )) KiB, pgrep $(( $(stat -c %s src/pgrep) / 1024 )) KiB, pidof $(( $(stat -c %s src/pidof) / 1024 )) KiB, top $(( $(stat -c %s src/top/top) / 1024 )) KiB, watch $(( $(stat -c %s src/watch) / 1024 )) KiB"
