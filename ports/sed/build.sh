#!/usr/bin/env bash
# GNU sed 4.9, installed as /bin/sed. Builds unpatched, with grep's reasoning: it must not think it
# is on Linux (gnulib's stack-overflow detection would read /proc and call mincore). No ACLs or
# SELinux (sed -i would copy them), no translations.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date sed && exit 0

url=https://ftp.gnu.org/gnu/sed/sed-4.9.tar.gz sha=d1478a18f033a73ac16822901f6533d30b6be561bcbce46ffd7abce93602282e
src="$(fetch "$url" "$sha")"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" --disable-nls --disable-acl --without-selinux --disable-i18n CFLAGS="-O2" CPPFLAGS="-U__linux__"
quietly build.log make -j"$(nproc)"
install -m 755 sed/sed "$out/bin/sed"

# Its licence and a note of the source, in /usr/share/doc/sed (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/sed"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port sed)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU sed 4.9: /bin/sed, as built for OSSys.

GNU sed is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/sed/build.sh, copied here), which
gives the configuration.

sed's own library, from the release: lib/libsed.a (gnulib; GPL-3.0-or-later and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify where it can fork or jump), and statically
linked with, besides the release's own libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built sed
echo "port: sed 4.9"
