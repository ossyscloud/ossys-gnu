#!/usr/bin/env bash
# GNU tar 1.35, installed as /bin/tar. Unpatched. No ACLs, xattrs or SELinux; -z, -j and -J run the
# external gzip, bzip2 and xz by name (only gzip is installed).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date tar && exit 0

url=https://ftp.gnu.org/gnu/tar/tar-1.35.tar.gz sha=14d55e32063ea9526e057fbf35fcabd53378e769787eff7919c3755b02d2b57e
src="$(fetch "$url" "$sha")"
cd "$src"
quietly configure.log env FORCE_UNSAFE_CONFIGURE=1 ./configure "${host_args[@]}" --disable-nls --without-posix-acls --without-selinux --without-xattrs --disable-acl CFLAGS="-O2" CPPFLAGS="-U__linux__"
quietly build.log make -j"$(nproc)"
install -m 755 src/tar "$out/bin/tar"

# Its licence and a note of the source, in /usr/share/doc/tar (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/tar"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port tar)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU tar 1.35: /bin/tar, as built for OSSys.

GNU tar is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/tar/build.sh, copied here), which
gives the configuration.

tar's own libraries, from the release: lib/libtar.a and gnu/libgnu.a (paxutils and gnulib; GPL-3.0-or-later
and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify where it can fork or jump), and statically
linked with, besides the release's own libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built tar
echo "port: tar 1.35"
