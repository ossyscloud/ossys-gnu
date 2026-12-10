#!/usr/bin/env bash
# GNU coreutils 9.6: ls, cp, mv, rm, mkdir, cat and about a hundred more.
#
# Built as one program that behaves as whichever tool it is started as. The image lists it
# under every tool's name; the image stores a file's contents once however many names it
# has, and the kernel compiles a program once however many times it runs.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date coreutils && exit 0

url=https://ftp.gnu.org/gnu/coreutils/coreutils-9.6.tar.gz sha=2bec616375002c92c1ed5ead32a092b174fe44c14bc736d32e5961053b821d84
src="$(fetch "$url" "$sha")"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" \
  --enable-single-binary=symlinks --disable-nls --without-selinux --without-gmp --without-openssl \
  --disable-acl --disable-xattr --disable-libcap \
  CFLAGS="-O2" FORCE_UNSAFE_CONFIGURE=1
quietly build.log make -j"$(nproc)"
install -m 755 src/coreutils "$out/bin/coreutils"
# The names it answers to, one per line, for the image builder.
grep -o 'SINGLE_BINARY_PROGRAM *("[^"]*"' src/coreutils.h | sed 's/.*("\(.*\)"/\1/' | sort -u > "$out/coreutils.names"
[ -s "$out/coreutils.names" ]

# Its licence and a note of the source, in /usr/share/doc/coreutils (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/coreutils"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port coreutils)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU coreutils 9.6: one program, /bin/coreutils, under the name of each tool it holds (ls, cp,
cat and the rest), as built for OSSys.

GNU coreutils is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/coreutils/build.sh, copied here), which
gives the configuration.

coreutils' own libraries, from the release: lib/libcoreutils.a and src/libsinglebin_*.a (gnulib and the tools;
GPL-3.0-or-later and LGPL). No GMP, OpenSSL, libcap, ACL, xattr or SELinux library: the recipe leaves them out.

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify where it can fork or jump), and statically
linked with, besides the release's own libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built coreutils
echo "port: coreutils 9.6 ($(wc -l < "$out/coreutils.names") tools)"
