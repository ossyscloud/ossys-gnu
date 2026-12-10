#!/usr/bin/env bash
# GNU which 2.26: /usr/bin/which. GPL-3.0-or-later: a separate program, shipped unchanged with its
# licence and a note of the source in /usr/share/doc/which; nothing of it is in OSSys's own code. Unpatched. Nothing
# forks or jumps: built without Asyncify.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date which && [ -x "$out/usr/bin/which" ] && exit 0

url=https://ftp.gnu.org/gnu/which/which-2.26.tar.gz sha=758dc7d6fb44b9a2812a2884cacc6d19227dd3258d165357381a752cfa94f4b2
src="$(fetch "$url" "$sha")"
cd "$src"
export OSSYS_CC_NOASYNCIFY=1
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr CFLAGS="-O2"
quietly build.log make -j"$(nproc)"
install -D -m 755 which "$out/usr/bin/which"

# Its licence and a note of the source, in /usr/share/doc/which (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/which"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port which)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU which 2.26: /usr/bin/which, as built for OSSys.

GNU which is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/which/build.sh, copied here), which
gives the configuration.

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then a Binaryen pass that checks
for signals in its loops; no Asyncify, as it never forks), and statically linked with:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built which
echo "port: which 2.26: $(( $(stat -c %s which) / 1024 )) KiB"
