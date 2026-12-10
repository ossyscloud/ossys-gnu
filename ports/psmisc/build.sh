#!/usr/bin/env bash
# killall and pstree from psmisc 23.7, in /usr/bin, reading ProcFS's /proc. GPL-2.0-or-later:
# separate programs, shipped with their licence and a note of the source in /usr/share/doc/psmisc, which carries
# the two changes below (this recipe, and the changed files against the release's as a patch); nothing of them is
# in OSSys's own code. (killall is psmisc's, not procps'.) pstree draws its lines by
# the ncurses port's termcap. fuser, peekfd and prtstat are left out. Nothing forks or jumps: built
# without Asyncify.
#
# Two patches. pstree starts from process 1, init, by default; OSSys has no init (process ids start at
# 2, and what a module starts has no parent), so it starts from 0, as on FreeBSD: the tree's root is
# then "?", with every process that has no parent under it. And killall signals a process through its /proc/<pid> directory as a pidfd (Linux 5.3 and
# later take one for the other). The POSIX personality's pidfd_send_signal knows only pidfd_open's
# descriptors and answers EBADF for a directory; killall then falls back to kill(), as it does on a
# kernel without the call.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date psmisc "$(port ncurses)/build.sh" && [ -x "$out/usr/bin/killall" ] && exit 0
[ -f "$ports/dev/lib/libncursesw.a" ] || { echo "port: psmisc needs the ncurses port built first" >&2; exit 1; }

url=https://downloads.sourceforge.net/project/psmisc/psmisc/psmisc-23.7.tar.xz sha=58c55d9c1402474065adae669511c191de374b0871eec781239ab400b907c327
src="$(fetch "$url" "$sha")"
cd "$src"
python3 -I - <<'PATCH'
p = "src/killall.c"
s = open(p).read()
old = "if (ret >= 0 || errno != ENOSYS)"
assert s.count(old) == 1
open(p, "w").write(s.replace(old, "if (ret >= 0 || (errno != ENOSYS && errno != EBADF))"))
p = "src/pstree.c"
s = open(p).read()
old = "#if defined(__FreeBSD_kernel__) || defined(__FreeBSD__)\n#define DEFAULT_ROOT_PID 0"
assert s.count(old) == 1
open(p, "w").write(s.replace(old, "#if defined(__FreeBSD_kernel__) || defined(__FreeBSD__) || defined(__wasm__)\n#define DEFAULT_ROOT_PID 0"))
PATCH
# (configure looks for tgetent in -ltinfo, -lncurses or -ltermcap: the wide-character library under
# the first name.)
mkdir -p ossys-lib && ln -sf "$ports/dev/lib/libncursesw.a" ossys-lib/libtinfo.a
export OSSYS_CC_NOASYNCIFY=1
quietly configure.log env ac_cv_func_malloc_0_nonnull=yes ac_cv_func_realloc_0_nonnull=yes ./configure "${host_args[@]}" \
  --prefix=/usr --disable-nls --disable-harden-flags --disable-selinux \
  CFLAGS="-O2" CPPFLAGS="-I$ports/dev/include/ncursesw -I$ports/dev/include" LDFLAGS="-L$src/ossys-lib"
quietly build.log make -j"$(nproc)" src/killall src/pstree
for p in killall pstree; do install -D -m 755 "src/$p" "$out/usr/bin/$p"; done

# Its licence and a note of the source, in /usr/share/doc/psmisc (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in. The changes travel with it twice: this recipe,
# copied beside it, and ossys/changes.diff, the edited files against the release's, made here.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
ncurses_version="$(sed -n 's/^#define NCURSES_VERSION *"\(.*\)".*/\1/p' "$ports/dev/include/ncursesw/curses.h")"
doc="$out/usr/share/doc/psmisc"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port psmisc)/build.sh" "$doc/ossys/build.sh"
orig="$(mktemp)"
for f in src/killall.c src/pstree.c; do
  tar -xJOf "$ports/$(basename "$url")" "psmisc-23.7/$f" > "$orig"
  diff -u --label "a/$f" --label "b/$f" "$orig" "$f" || [ $? = 1 ]
done > "$doc/ossys/changes.diff"
rm -f "$orig"
[ "$(grep -c '^+++ ' "$doc/ossys/changes.diff")" = 2 ]
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
psmisc 23.7: /usr/bin/killall and /usr/bin/pstree, as built for OSSys (psmisc's fuser, peekfd and prtstat are
not built).

psmisc is free software under the GNU General Public License, version 2 or (at your option) any later version
(COPYING, here; the sources say which version). OSSys's changes to it are under the same licence.

  The release:  $url
                SHA-256 $sha

OSSys changed two of the release's files; ossys/changes.diff holds both changes (patch -p1 in the release's
directory applies it), and ossys/build.sh (OSSys's components/ossys-gnu/ports/psmisc/build.sh, copied here) makes them, with
the reasons, and gives the configuration:
- src/killall.c: when signalling a process through its /proc directory as a pidfd fails with EBADF (OSSys takes
  only pidfd_open's descriptors), killall falls back to kill(), as it does when the call is missing.
- src/pstree.c: the tree starts from process 0, as on FreeBSD, not from 1 (OSSys has no init: its process ids
  start at 2), so every process without a parent is under the root.

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then a Binaryen pass that checks
for signals in its loops; no Asyncify, as nothing forks), and statically linked with:
  ncurses $ncurses_version, for pstree's line drawing (MIT-style: /usr/share/doc/ncurses/COPYING);
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built psmisc
echo "port: psmisc 23.7: killall $(( $(stat -c %s src/killall) / 1024 )) KiB, pstree $(( $(stat -c %s src/pstree) / 1024 )) KiB"
