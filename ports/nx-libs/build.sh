#!/usr/bin/env bash
# nxproxy and its library nxcomp (libXcomp), from nx-libs 3.5.99.27: the NX protocol's proxy, which
# X2Go's client side runs. The first real C++ port: nxcomp is about
# a hundred C++ files built with ossys-c++, without exceptions (it has no throw, try or catch).
#
#   STATUS: shipped as /usr/bin/nxproxy, for /bin/x2go (programs/system/x2go.c), with its licence in
#   /usr/share/doc/nxproxy: staged with the X tree in .cache/ports/x11/root (and kept in
#   .cache/ports/dev/bin for the tests). `pnpm ports` builds it after X, libjpeg and libpng. It starts, prints its version, parses a
#   session's options and, in server mode (-S, X2Go's client side), connects for the proxy link
#   and sends its NX greeting over a Unix socket (connect=unix:/path) or a descriptor handed in
#   (NX_COMMFD), failing cleanly when nothing answers (packages/personalities/test/ports.test.ts).
#   Client mode (-C) stops at its TCP listen for X clients (OSSys has no TCP listen).
#
# Licence: nxcomp and nxproxy are GPL-2.0-only (LICENSE.nxcomp and LICENSE in the release: "the GNU
# General Public License Version 2, and not any other version"); the parts derived from DXPC are
# under the 2-clause BSD licence (LICENSE.nxcomp). Built and shipped as a separate program only, as
# bash and git are, with both licence texts and a note of the source in /usr/share/doc/nxproxy, which
# carries this recipe and its patches: nothing of theirs goes into OSSys's own code.
#
# No autotools on the build machine, and the release has only configure.ac and Makefile.am (it is
# a tag of the repository, not a dist tarball): the sources are compiled one by one, the list read
# from nxcomp/src/Makefile.am, and config.h is written here with what configure would have found.
#
# Patches: the files in patches/ beside this script, applied in order (each says why).
#
# Needs the zlib, libjpeg and libpng ports (static, in .cache/ports/dev) and the C++ runtime (the
# libcxx port). No threads: nxcomp uses pthread mutexes, keys and pthread_sigmask, never a thread,
# and those are in the unthreaded C library.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
dev="$ports/dev" name=nx-libs version=3.5.99.27
here="$(port nx-libs)"
up_to_date nx-libs "$(port libjpeg)/build.sh" "$(port libpng)/build.sh" "$(port zlib)/build.sh" \
  "$(port libcxx)/build.sh" $(ls "$here"/patches/*.patch 2>/dev/null) && [ -f "$dev/bin/nxproxy" ] \
  && [ -f "$ports/x11/root/usr/bin/nxproxy" ] && exit 0
for lib in libz.a libjpeg.a libpng.a; do
  [ -f "$dev/lib/$lib" ] || { echo "port: nx-libs needs the zlib, libjpeg and libpng ports built first ($lib)" >&2; exit 1; }
done
CXX="$repo/toolchains/musl/ossys-c++"

# (A tag of the repository: GitHub's archive of it.)
url=https://github.com/ArcticaProject/nx-libs/archive/$version/nx-libs-$version.tar.gz sha=05d3d28a672475e5490c7b7ba39e1808794b6ae1443a7ec219974b50beddbeea
src="$(fetch "$url" "$sha")"
cd "$src"
for p in "$here"/patches/*.patch; do
  [ -f "$p" ] || continue
  patch -s -p1 < "$p" || { echo "port: nx-libs: $(basename "$p") does not apply" >&2; exit 1; }
done

# config.h, as nxcomp's configure.ac would have written it here.
cat > nxcomp/config.h <<'CONFIG'
/* Written by OSSys's nx-libs recipe in place of configure. */
#define HAVE_IN_ADDR_T 1
#define HAVE_STD_PUT_TIME 1
#define VERSION "3.5.99.27"
#define PACKAGE_VERSION "3.5.99.27"
CONFIG

build="$src/ossys-build"
mkdir -p "$build"
jobs_max=4
failed="$build/failed"; rm -f "$failed"
compile() { # compile <object> <compiler> <source> <flags...>
  local obj="$1" cc="$2" from="$3"; shift 3
  while [ "$(jobs -rp | wc -l)" -ge "$jobs_max" ]; do wait -n || true; done
  ( "$cc" -c "$@" "$from" -o "$obj" >"$obj.log" 2>&1 || echo "$obj" >> "$failed" ) &
}
flags=(-O2 -DHAVE_CONFIG_H -I"$src/nxcomp" -I"$src/nxcomp/include" -I"$src/nxcomp/src" -I"$dev/include"
       -Wno-deprecated-declarations -Wno-register -Wno-unused-command-line-argument)
sources="$(sed -n '/^libXcomp_la_SOURCES/,/(NULL)/p' nxcomp/src/Makefile.am | grep -oE '[A-Za-z0-9_]+\.(cpp|c)')"
n=0
for f in $sources; do
  n=$((n + 1))
  case "$f" in
    *.c) compile "$build/${f%.c}.o" "$CC" "nxcomp/src/$f" "${flags[@]}" ;;
    *) compile "$build/${f%.cpp}.o" "$CXX" "nxcomp/src/$f" -std=gnu++14 "${flags[@]}" ;;
  esac
done
wait
if [ -s "$failed" ]; then
  while read -r obj; do echo "port: nx-libs: failed: $(basename "$obj")" >&2; grep -m 8 "error" "$obj.log" >&2 || tail -8 "$obj.log" >&2; done < "$failed"
  exit 1
fi
rm -f "$build/libXcomp.a"
"$AR" rcs "$build/libXcomp.a" "$build"/*.o
echo "nxcomp: $n files"

quietly nxproxy.log "$CC" -c -O2 -I"$src/nxcomp/include" nxproxy/src/Main.c -o "$build/Main.o"
quietly link.log "$CXX" -O2 -Wl,--strip-all -o "$build/nxproxy" "$build/Main.o" "$build/libXcomp.a" \
  -L"$dev/lib" -ljpeg -lpng -lz
install -D -m 755 "$build/nxproxy" "$dev/bin/nxproxy"
install -D -m 644 "$build/libXcomp.a" "$dev/lib/libXcomp.a"
# The image's: the program, and its licence texts beside it.
xroot="$ports/x11/root"
install -D -m 755 "$build/nxproxy" "$xroot/usr/bin/nxproxy"
# Its licences and a note of the source, in /usr/share/doc/nxproxy (the GPL asks both of whoever distributes it):
# the note names the release, what OSSys changed and what is linked in, with this recipe and its patches copied
# beside it, and the licences of the libraries linked in in libraries/.
doc="$xroot/usr/share/doc/nxproxy"
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
llvm_version="$(sed -n 's/^version=//p' "$(port libcxx)/build.sh")"
version_of() { sed -n "s/^#define $2 *\"\(.*\)\".*/\1/p" "$dev/include/$1"; }
zlib_version="$(version_of zlib.h ZLIB_VERSION)"
png_version="$(version_of png.h PNG_LIBPNG_VER_STRING)"
jpeg_version="$(sed -n 's/^#define JPEG_LIB_VERSION_MAJOR *\([0-9]*\).*/\1/p' "$dev/include/jpeglib.h")"
rm -rf "$doc" && mkdir -p "$doc/ossys/patches" "$doc/libraries"
install -m 644 LICENSE LICENSE.nxcomp COPYING "$doc/"
install -m 644 "$here/build.sh" "$doc/ossys/build.sh"
install -m 644 "$here"/patches/*.patch "$doc/ossys/patches/"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
install -m 644 "$ports/zlib-$zlib_version/LICENSE" "$doc/libraries/zlib.LICENSE"
install -m 644 "$ports/libpng-$png_version/LICENSE" "$doc/libraries/libpng.LICENSE"
install -m 644 "$ports/jpegsrc.v$jpeg_version/README" "$doc/libraries/libjpeg.README"
cat > "$doc/SOURCE" <<EOT
nx-libs $version: nxproxy and its library nxcomp (libXcomp), the NX protocol's proxy: /usr/bin/nxproxy, as built
for OSSys. (The rest of nx-libs, nxagent and the NX X server, is not built.)

nxproxy and nxcomp are free software under the GNU General Public License, version 2 only (LICENSE and
LICENSE.nxcomp, here: "the GNU General Public License Version 2, and not any other version"; COPYING, here, is the
GPL's text). The parts of nxcomp derived from DXPC are under the 2-clause BSD licence (LICENSE.nxcomp). OSSys's
change to it is under the GPL, version 2 only.

  The release:  $url
                SHA-256 $sha
                (GitHub's archive of the repository's tag $version)

OSSys's change is a patch, ossys/patches/01-missing-includes.patch (patch -p1 in the release's directory applies
it; it says why): nxcomp/src/Log.h and Proxy.cpp include <pthread.h> and <new>, which they use without naming
(other C libraries bring them in by accident). ossys/build.sh (OSSys's components/ossys-gnu/ports/nx-libs/build.sh, copied
here) applies it and builds nxcomp and nxproxy without autotools, as the release has none of their output: it
compiles the sources listed in nxcomp/src/Makefile.am one by one, and writes nxcomp/config.h (its text is in the
recipe) with what configure would have found.

Compiled for WebAssembly by OSSys's ossys-cc and ossys-c++ (clang and wasm-ld of wasi-sdk 34.0, C++ without
exceptions, then a Binaryen pass that checks for signals in its loops), and statically linked with, each built by
its recipe in OSSys's toolchains/ports:
  libjpeg release $jpeg_version of the Independent JPEG Group (the IJG licence, in libraries/libjpeg.README, "LEGAL
    ISSUES"): this software is based in part on the work of the Independent JPEG Group;
  libpng $png_version (the libpng licence: libraries/libpng.LICENSE);
  zlib $zlib_version (Zlib: libraries/zlib.LICENSE);
  libc++ and libc++abi of LLVM $llvm_version (Apache-2.0 WITH LLVM-exception);
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built "$name"
echo "port: $name $version -> nxproxy $(( $(stat -c %s "$dev/bin/nxproxy") / 1024 )) KiB (/usr/bin/nxproxy in $xroot), libXcomp.a $(( $(stat -c %s "$dev/lib/libXcomp.a") / 1024 )) KiB"
