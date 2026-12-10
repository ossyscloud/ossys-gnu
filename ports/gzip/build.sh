#!/usr/bin/env bash
# GNU gzip 1.14, installed as /bin/gzip with gunzip and zcat beside it. Unpatched. Upstream's
# gunzip and zcat are shell scripts that call "gzip -d" and "gzip -dc"; they are installed as
# those scripts (#!/bin/sh), as /bin/sh is dash.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date gzip && exit 0

url=https://ftp.gnu.org/gnu/gzip/gzip-1.14.tar.gz sha=613d6ea44f1248d7370c7ccdeee0dd0017a09e6c39de894b3c6f03f981191c6b
src="$(fetch "$url" "$sha")"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" --disable-nls CFLAGS="-O2" CPPFLAGS="-U__linux__"
quietly build.log make -j"$(nproc)"
install -m 755 gzip "$out/bin/gzip"
for n in gunzip zcat; do
  printf '#!/bin/sh\nexec gzip %s "$@"\n' "$([ $n = gunzip ] && echo -d || echo -dc)" > "$out/bin/$n"
  chmod 755 "$out/bin/$n"
done

# Its licence and a note of the source, in /usr/share/doc/gzip (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/gzip"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port gzip)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU gzip 1.14: /bin/gzip, with /bin/gunzip and /bin/zcat, as built for OSSys.

GNU gzip is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files. gunzip and zcat are not the release's scripts but two lines each written by
the recipe (exec gzip -d, exec gzip -dc).
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/gzip/build.sh, copied here), which
gives the configuration.

gzip's own library, from the release: lib/libgzip.a (gnulib; GPL-3.0-or-later and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify where it can fork or jump), and statically
linked with, besides the release's own libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built gzip
echo "port: gzip 1.14"
