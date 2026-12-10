#!/usr/bin/env bash
# rsync 3.5.2: /usr/bin/rsync. GPL-3.0-or-later: a separate program, shipped unchanged with its licence and a
# note of the source in /usr/share/doc/rsync; nothing of it is in OSSys's own code. Unpatched.
#
# Local copies and copies over ssh (Dropbear's client, which needs the network helper as ssh
# does); there is no rsync service to listen (nothing outside connects in). Its own popt and zlib
# are built in; no OpenSSL, xxhash, zstd, lz4, IDN, ACLs, extended attributes or iconv (MD5 and MD4
# checksums, zlib compression). rsync forks: the sender, receiver and generator are processes (even
# for a local copy), and the remote shell is started by fork and exec. So it keeps Asyncify.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date rsync && [ -x "$out/usr/bin/rsync" ] && exit 0

url=https://download.samba.org/pub/rsync/src/rsync-3.5.2.tar.gz sha=a10d591825251e070f74c98df3daad195def4ed81b4a2de16169026aea33f6c8
src="$(fetch "$url" "$sha")"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr --disable-debug --disable-md2man \
  --disable-openssl --disable-xxhash --disable-zstd --disable-lz4 --disable-acl-support --disable-xattr-support --disable-idn \
  --disable-iconv --disable-iconv-open --disable-locale --disable-roll-simd --disable-md5-asm --disable-roll-asm \
  --with-included-popt --with-included-zlib CFLAGS="-O2"
quietly build.log make -j"$(nproc)" rsync
install -D -m 755 rsync "$out/usr/bin/rsync"

# Its licence and a note of the source, in /usr/share/doc/rsync (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/rsync"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 popt/COPYING "$doc/libraries/popt.COPYING"
zlib_version="$(sed -n 's/^#define ZLIB_VERSION *"\(.*\)".*/\1/p' zlib/zlib.h)"
sed -n '1,/\*\//p' zlib/zlib.h > "$doc/libraries/zlib.LICENSE"
install -m 644 "$(port rsync)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
rsync 3.5.2: /usr/bin/rsync, as built for OSSys.

rsync is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here, with the exception for OpenSSL and xxhash at its head; neither is linked here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/rsync/build.sh, copied here), which
gives the configuration: no OpenSSL, xxhash, zstd, lz4, IDN, ACLs, extended attributes or iconv, and the release's
own popt and zlib.

Libraries from the release, built in: popt (popt/; MIT-style: libraries/popt.COPYING) and zlib $zlib_version, with
rsync's changes (zlib/; the zlib licence, from the head of zlib/zlib.h: libraries/zlib.LICENSE).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify, as it forks), and statically linked with, besides
the release's own libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built rsync
echo "port: rsync 3.5.2: $(( $(stat -c %s rsync) / 1024 )) KiB"
