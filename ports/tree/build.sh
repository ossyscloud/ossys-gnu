#!/usr/bin/env bash
# tree 2.3.2: /usr/bin/tree. GPL-2.0-or-later: a separate program, shipped unchanged with its licence and a
# note of the source in /usr/share/doc/tree; nothing of it is in OSSys's own code. Unpatched. Its own Makefile,
# with our compiler. Nothing forks or jumps: built without Asyncify.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date tree && [ -x "$out/usr/bin/tree" ] && exit 0

url=https://github.com/Old-Man-Programmer/tree/archive/2.3.2/tree-2.3.2.tar.gz sha=22cf32e84e3eb508d97a9e991c2c3cc006b9dcf4afed201d96311c5c57d08fcf
src="$(fetch "$url" "$sha")"
cd "$src"
export OSSYS_CC_NOASYNCIFY=1
quietly build.log make -j"$(nproc)" CC="$CC" CFLAGS="-O2 -std=c11 -D_GNU_SOURCE -D_LARGEFILE64_SOURCE -D_FILE_OFFSET_BITS=64" LDFLAGS=""
install -D -m 755 tree "$out/usr/bin/tree"

# Its licence and a note of the source, in /usr/share/doc/tree (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/tree"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 LICENSE "$doc/LICENSE"
install -m 644 "$(port tree)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
tree 2.3.2, by Steve Baker, Thomas Moore and others: /usr/bin/tree, as built for OSSys.

tree is free software under the GNU General Public License, version 2 or (at your option) any later version
(LICENSE, here; the sources say which version).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was compiled with the release's own Makefile by ossys/build.sh (OSSys's components/ossys-gnu/ports/tree/build.sh, copied
here), which gives the compiler's options.

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then a Binaryen pass that checks
for signals in its loops; no Asyncify, as it never forks), and statically linked with:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built tree
echo "port: tree 2.3.2: $(( $(stat -c %s tree) / 1024 )) KiB"
