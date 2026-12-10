#!/usr/bin/env bash
# GNU grep 3.11, installed as /bin/grep. Builds unpatched, but must not think it is on Linux:
# its stack-overflow detection would then read /proc and call mincore, which ossys lacks.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date grep && exit 0

url=https://ftp.gnu.org/gnu/grep/grep-3.11.tar.gz sha=1f31014953e71c3cddcedb97692ad7620cb9d6d04fbdc19e0d8dd836f87622bb
src="$(fetch "$url" "$sha")"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" --disable-nls --disable-perl-regexp CFLAGS="-O2" CPPFLAGS="-U__linux__"
quietly build.log make -j"$(nproc)"
install -m 755 src/grep "$out/bin/grep"

# Its licence and a note of the source, in /usr/share/doc/grep (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/grep"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port grep)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU grep 3.11: /bin/grep, as built for OSSys.

GNU grep is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/grep/build.sh, copied here), which
gives the configuration.

grep's own library, from the release: lib/libgreputils.a (gnulib; GPL-3.0-or-later and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify where it can fork or jump), and statically
linked with, besides the release's own libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built grep
echo "port: grep 3.11"
