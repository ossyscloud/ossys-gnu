#!/usr/bin/env bash
# GNU patch 2.8.1: /usr/bin/patch. GPL-3.0-or-later: a separate program, shipped unchanged with its
# licence and a note of the source in /usr/share/doc/patch; nothing of it is in OSSys's own code. Unpatched.
# It starts ed (for ed-style diffs) and version-control commands by system(), which the kernel starts,
# and never forks or jumps itself: built without Asyncify. There is no ed in OSSys.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date patch && [ -x "$out/usr/bin/patch" ] && exit 0

url=https://ftp.gnu.org/gnu/patch/patch-2.8.1.tar.xz sha=3240c7959c5347c8ed347e3c4201c0337bf4240d5cf09d68889e58eeaba30e17
src="$(fetch "$url" "$sha")"
cd "$src"
export OSSYS_CC_NOASYNCIFY=1
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr --disable-xattr CFLAGS="-O2" CPPFLAGS="-U__linux__"
quietly build.log make -j"$(nproc)"
install -D -m 755 src/patch "$out/usr/bin/patch"

# Its licence and a note of the source, in /usr/share/doc/patch (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/patch"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port patch)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU patch 2.8.1: /usr/bin/patch, as built for OSSys.

GNU patch is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/patch/build.sh, copied here), which
gives the configuration (no extended attributes).

patch's own library, from the release: lib/libpatch.a (gnulib; GPL-3.0-or-later and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then a Binaryen pass that checks
for signals in its loops; no Asyncify, as it never forks), and statically linked with, besides the release's own
library named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built patch
echo "port: patch 2.8.1: $(( $(stat -c %s src/patch) / 1024 )) KiB"
