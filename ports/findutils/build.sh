#!/usr/bin/env bash
# GNU findutils 4.10.0, installed as /bin/find and /bin/xargs (no locate or updatedb: they need a
# database and a cron job nobody here has). Builds as sed does, with no patches.
#
# GNU publishes findutils only as .tar.xz, so this recipe fetches and checks the file itself and
# unpacks it with Python's tarfile instead of lib.sh's fetch; the 'data' filter refuses links and
# names that leave the directory.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date findutils && exit 0

url=https://ftp.gnu.org/gnu/findutils/findutils-4.10.0.tar.xz
file="$ports/$(basename "$url")"
[ -f "$file" ] || curl -fsSL -o "$file" "$url"
sha=1387e0b67ff247d2abde998f90dfbf70c1491391a59ddfecb8ae698789f0a4f5
echo "$sha  $file" | sha256sum -c - >/dev/null
src="$ports/findutils-4.10.0"
rm -rf "$src"
mkdir -p "$src"
python3 -I -c "
import tarfile, sys
t = tarfile.open(sys.argv[1])
ms = [m for m in t.getmembers() if '/' in m.name]
for m in ms: m.name = m.name.split('/', 1)[1]
t.extractall(sys.argv[2], members=ms, filter='data')" "$file" "$src"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" --disable-nls --disable-year2038 --without-selinux CFLAGS="-O2" CPPFLAGS="-U__linux__"
quietly build.log make -j"$(nproc)"
install -m 755 find/find "$out/bin/find"
install -m 755 xargs/xargs "$out/bin/xargs"

# Its licence and a note of the source, in /usr/share/doc/findutils (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/findutils"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port findutils)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU findutils 4.10.0: /bin/find and /bin/xargs, as built for OSSys.

GNU findutils is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/findutils/build.sh, copied here), which
gives the configuration.

findutils' own libraries, from the release: lib/libfind.a and gl/lib/libgnulib.a (gnulib; GPL-3.0-or-later
and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify where it can fork or jump), and statically
linked with, besides the release's own libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built findutils
echo "port: findutils 4.10.0"
