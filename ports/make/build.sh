#!/usr/bin/env bash
# GNU make 4.4.1, installed as /usr/bin/make. GPL-3.0-or-later: a separate program, shipped unchanged with its
# licence and a note of the source in /usr/share/doc/make; nothing of it is in OSSys's own code.
#
# make starts every recipe line by posix_spawn (configure finds it; make's own default when it is
# there), which OSSys's C library asks of the kernel: no copy of make is made. So the
# program is built without Asyncify (OSSYS_CC_NOASYNCIFY=1): musl's fork fallback is linked but never
# taken, as make's file actions are only dup2 and close. The jobserver is make 4.4's own, a named pipe
# (mkfifo) for -j: it is kept.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date make && [ -x "$out/usr/bin/make" ] && exit 0

url=https://ftp.gnu.org/gnu/make/make-4.4.1.tar.gz sha=dd16fb1d67bfab79a72f5e8390735c49e3e8e70b4945a15ab1f81ddb78658fb3
src="$(fetch "$url" "$sha")"
cd "$src"
export OSSYS_CC_NOASYNCIFY=1
quietly configure.log ./configure "${host_args[@]}" --disable-nls --without-guile --without-dmalloc CFLAGS="-O2"
grep -q '^#define USE_POSIX_SPAWN 1' src/config.h || { echo "port: make: configure did not choose posix_spawn" >&2; exit 1; }
quietly build.log make -j4
install -D -m 755 make "$out/usr/bin/make"

# Its licence and a note of the source, in /usr/share/doc/make (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/make"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port make)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU make 4.4.1: /usr/bin/make, as built for OSSys.

GNU make is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/make/build.sh, copied here), which
gives the configuration (no translations, no Guile; recipe lines started by posix_spawn).

make's own library, from the release: lib/libgnu.a (gnulib; GPL-3.0-or-later and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then a Binaryen pass that checks
for signals in its loops; no Asyncify, as it never forks), and statically linked with, besides the release's own
library named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built make
echo "port: make 4.4.1: $(( $(stat -c %s "$out/usr/bin/make") / 1024 )) KiB"
