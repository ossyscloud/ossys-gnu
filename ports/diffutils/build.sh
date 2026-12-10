#!/usr/bin/env bash
# GNU diffutils 3.12: diff, cmp, diff3 and sdiff in /usr/bin. GPL-3.0-or-later: separate programs,
# shipped unchanged with their licence and a note of the source in /usr/share/doc/diffutils; nothing of
# them is in OSSys's own code.
#
# configure is told fork does not work, so that diff3 and sdiff start diff (and sdiff its editor,
# diff -l its pr) by popen and system, which the kernel starts, not by fork and exec:
# then nothing forks, and the programs are built without Asyncify. (dir.c's setjmp is taken only
# when strcoll fails, which musl's never does.)
#
# No patches: DevFS gives each device its Linux number (st_rdev), so cmp tells the terminal from
# /dev/null as it does elsewhere.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date diffutils && [ -x "$out/usr/bin/diff" ] && exit 0

url=https://ftp.gnu.org/gnu/diffutils/diffutils-3.12.tar.xz sha=7c8b7f9fc8609141fdea9cece85249d308624391ff61dedaf528fcb337727dfd
src="$(fetch "$url" "$sha")"
cd "$src"
export OSSYS_CC_NOASYNCIFY=1
quietly configure.log env ac_cv_func_fork_works=no ac_cv_func_vfork_works=no gl_cv_func_strcasecmp_works=yes ./configure "${host_args[@]}" \
  --prefix=/usr --disable-nls CFLAGS="-O2" CPPFLAGS="-U__linux__"
grep -q '^/\* #undef HAVE_WORKING_FORK \*/' lib/config.h || { echo "port: diffutils: configure still takes fork to work" >&2; exit 1; }
quietly build.log make -j"$(nproc)"
for p in diff cmp diff3 sdiff; do install -D -m 755 "src/$p" "$out/usr/bin/$p"; done

# Its licence and a note of the source, in /usr/share/doc/diffutils (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/diffutils"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port diffutils)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU diffutils 3.12: /usr/bin/diff, /usr/bin/cmp, /usr/bin/diff3 and /usr/bin/sdiff, as built for OSSys.

GNU diffutils is free software under the GNU General Public License, version 3 or (at your option) any later
version (COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/diffutils/build.sh, copied here), which
gives the configuration and says why: configure is told that fork does not work, so that diff3 and sdiff start
diff (and sdiff its editor, diff -l its pr) by popen and system, not by fork and exec.

diffutils' own libraries, from the release: lib/libdiffutils.a (gnulib; GPL-3.0-or-later and LGPL) and
src/libver.a.

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then a Binaryen pass that checks
for signals in its loops; no Asyncify, as it never forks), and statically linked with, besides the release's own
libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built diffutils
echo "port: diffutils 3.12: diff $(( $(stat -c %s src/diff) / 1024 )) KiB, cmp $(( $(stat -c %s src/cmp) / 1024 )) KiB, diff3 $(( $(stat -c %s src/diff3) / 1024 )) KiB, sdiff $(( $(stat -c %s src/sdiff) / 1024 )) KiB"
