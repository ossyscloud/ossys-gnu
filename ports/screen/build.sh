#!/usr/bin/env bash
# GNU Screen 5.0.3: /usr/bin/screen. GPL-3.0-or-later: a separate program, shipped with its licence and a note of the
# source in /usr/share/doc/screen; nothing of it is in OSSys's own code.
#
# Screen forks: its first process becomes the session's server (and outlives it with -d -m or a detach), each
# window is a process forked onto a pseudo-terminal (openpty), and the attaching client talks to the server through
# an AF_UNIX socket. So it keeps Asyncify. The sockets are in /tmp/screens/S-<user> (the global socket directory, as
# screen's own default once was), never in /home, which may be a Dropbox or a folder of the computer.
#
# One change of ours, to screen.c (under screen's licence; ossys/changes.diff): screen makes /tmp/screens with
# mode 1777 when it is missing, and the umask takes the group's and others' write bits away, so every later run
# stopped at "Directory '/tmp/screens' must have mode 777."; the mode is now set again after the directory is
# made, as when a system's start makes it. Built without packet mode: OSSys's pseudo-terminals have no TIOCPKT
# (docs/ref/posix.md), and screen, which turns it on for every window when the C library defines it, gave up on
# the window ("could not find a PTY"); its code for systems without it is used (ossys-nopkt.h, written below and
# given to every file, takes the name away), so screen does not see a program in a window stop and start its
# output with ^S and ^Q, and takes those keys itself only by its own flow setting (C-a f). Left out: PAM (screen's lock (C-a x) asks for the password of the
# user's account, which OSSys has not: it fails), utmp, telnet. Terminal descriptions: the ncurses port's library,
# with screen and screen-256color from the tmux recipe's /usr/share/terminfo (TERM inside a window is screen).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date screen "$(port ncurses)/build.sh" && [ -x "$out/usr/bin/screen" ] && exit 0
[ -f "$ports/dev/lib/libncursesw.a" ] || { echo "port: screen needs the ncurses port built first" >&2; exit 1; }

url=https://ftp.gnu.org/gnu/screen/screen-5.0.3.tar.gz sha=941c98ffecdca4bff4bbd1cd6f08fbd18967353affc46521040a999dafbd39a2
src="$(fetch "$url" "$sha")"
cd "$src"
cp screen.c screen.c.orig
python3 -I - <<'PATCH'
def edit(path, old, new):
    s = open(path).read()
    assert s.count(old) == 1, (path, old)
    open(path, "w").write(s.replace(old, new))
edit("screen.c", """				if (mkdir(SocketDir, n) == -1)
					Panic(errno, "Cannot make directory '%s'", SocketDir);""",
"""				if (mkdir(SocketDir, n) == -1)
					Panic(errno, "Cannot make directory '%s'", SocketDir);
				/* OSSys: the mode asked, whatever the umask: it is checked at every later start. */
				(void)chmod(SocketDir, n);""")
PATCH
printf '/* OSSys: no packet mode on its pseudo-terminals: screen takes its code for systems without TIOCPKT. */\n#include <sys/ioctl.h>\n#undef TIOCPKT\n' > ossys-nopkt.h
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr --sysconfdir=/etc --disable-pam \
  --enable-socket-dir=/tmp/screens --with-system_screenrc=/etc/screenrc \
  CFLAGS="-O2" CPPFLAGS="-include $src/ossys-nopkt.h -I$ports/dev/include -I$ports/dev/include/ncursesw" LDFLAGS="-L$ports/dev/lib" LIBS="-lncursesw"
grep -q '^#define SOCKET_DIR "/tmp/screens"' config.h || { echo "port: screen: no socket directory configured" >&2; exit 1; }
quietly build.log make -j"$(nproc)" screen
install -D -m 755 screen "$out/usr/bin/screen"

# Its licence and a note of the source, in /usr/share/doc/screen (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it with the
# change as a diff against the release.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/screen"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port screen)/build.sh" "$doc/ossys/build.sh"
diff -u --label a/screen.c --label b/screen.c screen.c.orig screen.c > "$doc/ossys/changes.diff" || true
tar -xzOf "$ports/ncurses-6.6.tar.gz" ncurses-6.6/COPYING > "$doc/libraries/ncurses.COPYING"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU Screen 5.0.3: /usr/bin/screen, as built for OSSys.

GNU Screen is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed one file of the release, screen.c: the global socket directory is given its mode again after screen
makes it, as the umask had taken bits from it that screen checks at every later start (ossys/changes.diff).
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/screen/build.sh, copied here),
which gives the configuration: sockets in /tmp/screens; no PAM, utmp or telnet; every file compiled with a header
that takes TIOCPKT away, as OSSys's pseudo-terminals have no packet mode (screen's code for systems without it).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify, as it forks), and statically linked with:
  ncurses 6.6, the terminal library (MIT-style: libraries/ncurses.COPYING);
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built screen
echo "port: screen 5.0.3: $(( $(stat -c %s screen) / 1024 )) KiB"
