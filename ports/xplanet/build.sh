#!/usr/bin/env bash
# xplanet 1.3.1 (Hari Nair; GPL-2.0-or-later: COPYING), which renders a planet, the Earth by default, as it is
# now, lit by the Sun, from wherever it is asked: /usr/bin/xplanet, with its data (the Earth's day and night
# maps, the Sun's, the configuration, markers, arcs, satellites' pictures and its font) in /usr/share/xplanet.
# A separate program, built from its own sources, unpatched, and shipped with its licence and a SOURCE note
# in /usr/share/doc/xplanet; nothing of it is linked into or copied into OSSys's own code.
#
# It writes pictures to files (-output earth.png, -num_times 1, -geometry, -projection, -body, -origin, marker
# and arc files, -config), which is what the desktop's backdrop is made from (`filer backdrop`), and draws in
# an X window (-window): rootless, a desktop window of its own through Xossys, the X service starting on the
# connection, as any X program. Not the root window (-root would draw into an X root no one sees) and not
# -fork (fork fails, nofork.c: it has no Asyncify); -prev_command and -post_command are system(), the kernel's
# posix_spawn.
#
# C++ with threads (the threaded C library and libc++), built with -ossys-sjlj: its one setjmp is libpng's
# (libimage/png.c), FreeType's are in its rasteriser and gzip; the flavours of ../sjlj-libs
# (.cache/ports/dev-threads-sjlj), linked before the ordinary threaded libraries in .cache/ports/dev-threads
# (zlib, libX11, libxcb, libXau, libXext). libjpeg is built here with threads, for this program alone (the
# libjpeg recipe's flavour is unthreaded), as AbiWord's recipe does. The C++ is of before C++11: it is compiled with
# narrowing allowed and with istream-null.h (its comparisons of streams with NULL), and with exceptions (Map.cpp
# catches a failed allocation). No GIF, TIFF, PNM (netpbm), Pango, XScreenSaver or SPICE: it reads and writes JPEG, PNG and BMP.
#
# The source is the release tarball Debian keeps as its upstream copy; its config.sub is replaced by Automake's.
#
# Its waits in a window (-window) can be frozen for a suspended session: it is linked keeping
# its function names (src/xplanet in the source directory), and packages/cli/src/freeze-build.ts makes the installed
# one with the wait-path list xplanet.freeze beside this file (ossys-cc gives no list to a program with threads,
# -ossys-sjlj or exceptions). The list is recorded again with packages/cli/src/freeze-list.ts, as its header says.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
"$(port sjlj-libs)/build.sh"
"$(port autotools)/build.sh"
# The base's threaded zlib and X client libraries, which the GTK stack's recipe also builds (each does nothing when
# it is up to date): run here, so that this recipe needs nothing but the base's.
for r in zlib xorgproto xtrans xcb-proto libxau libxcb libx11 libxext; do OSSYS_PORT_THREADS=1 "$(port "$r")/build.sh"; done
version=1.3.1
url=https://snapshot.debian.org/archive/debian/20220811T163507Z/pool/main/x/xplanet/xplanet_$version.orig.tar.gz
sha=9805b08d43191d8667a2bcc5bd7fc8e3f5d5e3af3b409b0160267060448fa1a6
dev="$ports/dev-threads" sj="$ports/dev-threads-sjlj"
linked="$ports/xplanet_$version.orig/src/xplanet"
finish() { node "$repo/packages/cli/src/freeze-build.ts" "$linked" "$(port xplanet)/xplanet.freeze" "$out/usr/bin/xplanet"; }
up_to_date xplanet "$repo/.cache/sysroot-threads/.built-from" "$(port xplanet)/nofork.c" "$(port xplanet)/istream-null.h" "$ports/.sjlj-libs.built" "$dev/lib/libX11.a" "$(port autotools)/build.sh" \
  && [ -x "$out/usr/bin/xplanet" ] && [ -f "$linked" ] && { finish; exit 0; }
for f in "$dev/lib/libX11.a" "$dev/lib/libxcb.a" "$dev/lib/libXau.a" "$dev/lib/libz.a" "$sj/lib/libfreetype.a" "$sj/lib/libpng16.a"; do
  [ -f "$f" ] || { echo "port: xplanet needs $f: run the threaded X recipes and sjlj-libs first" >&2; exit 1; }
done
export OSSYS_CC_THREADS=1 OSSYS_CC_SJLJ=1
build="$ports/xplanet-build"
rm -rf "$build" && mkdir -p "$build/lib" "$build/include" "$build/bin"

# ---- libjpeg with threads, for this program alone.
jsrc="$(fetch https://www.ijg.org/files/jpegsrc.v10.tar.gz 8b9eaa13242690ebd03e1728ab1edf97a81a78ed6e83624d493655f31ac95ab5)"
(cd "$jsrc" && quietly configure.log ./configure "${host_args[@]}" --enable-static --disable-shared CFLAGS="-O2 -pthread" \
  && quietly build.log nice make -j4 libjpeg.la)
install -m 644 "$jsrc/.libs/libjpeg.a" "$build/lib/libjpeg.a"
install -m 644 -t "$build/include" "$jsrc"/{jpeglib.h,jconfig.h,jmorecfg.h,jerror.h}
# (Release 10 makes `boolean` an enum without TRUE and FALSE; an int, of the same size, with them, as older releases
# had it and xplanet's C expects.)
printf '#ifndef HAVE_BOOLEAN\n#define HAVE_BOOLEAN\ntypedef int boolean;\n#endif\n#ifndef TRUE\n#define TRUE 1\n#endif\n#ifndef FALSE\n#define FALSE 0\n#endif\n' >> "$build/include/jconfig.h"

# ---- FreeType's flags, as freetype-config would give them for the -ossys-sjlj flavour.
cat > "$build/bin/freetype-config" <<EOT
#!/bin/sh
# Written by components/ossys-gnu/ports/xplanet/build.sh: FreeType's flags for xplanet's configure.
case "\$1" in
  --cflags) echo "-I$sj/include/freetype2" ;;
  --prefix) echo "$sj" ;;
  --libs) echo "-L$sj/lib -L$dev/lib -lfreetype -lpng16 -lz" ;;
esac
EOT
chmod 755 "$build/bin/freetype-config"

src="$(fetch "$url" "$sha")"
cd "$src"
# (Its config.sub, of 2013, is replaced by Automake's, which knows wasm32.)
cp "$ports/autotools/share/automake-1.18/config.sub" "$ports/autotools/share/automake-1.18/config.guess" .
"$CC" -pthread -O2 -Wall -Werror -c "$(port xplanet)/nofork.c" -o "$build/nofork.o"
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr \
  CC="$CC -pthread" CXX="$repo/toolchains/musl/ossys-c++ -pthread" CFLAGS="-O2" CXXFLAGS="-O2 -w -fexceptions -Wno-c++11-narrowing -include $(port xplanet)/istream-null.h" \
  CPPFLAGS="-I$build/include -I$sj/include -I$dev/include" LDFLAGS="-pthread -L$build/lib -L$sj/lib -L$dev/lib" \
  FREETYPE_CONFIG="$build/bin/freetype-config" \
  --with-x --x-includes="$dev/include" --x-libraries="$dev/lib" --without-xscreensaver --without-pango \
  --without-gif --without-tiff --without-cspice --with-freetype --with-jpeg --with-png
for have in HAVE_LIBX11 HAVE_LIBFREETYPE HAVE_LIBJPEG HAVE_LIBPNG; do
  grep -q "^#define $have" config.h || { echo "port: xplanet: configured without $have" >&2; exit 1; }
done
# (libX11 needs libxcb and libXau after it, which configure's X_LIBS does not name.)
quietly build.log nice make -j4 \
  LIBS="$build/nofork.o -L$dev/lib -lX11 -lxcb -lXau -lz -lm"

rm -rf stage && mkdir stage
quietly install.log make install DESTDIR="$src/stage"
mkdir -p "$out/usr/bin"
finish
data="$out/usr/share/xplanet"
rm -rf "$data" && mkdir -p "$data"
cp -r stage/usr/share/xplanet/. "$data/"
doc="$out/usr/share/doc/xplanet"
rm -rf "$doc" && mkdir -p "$doc/ossys"
install -m 644 -t "$doc" COPYING AUTHORS README NEWS ChangeLog xplanet.1
install -m 644 -t "$doc/ossys" "$(port xplanet)/build.sh" "$(port xplanet)/nofork.c" "$(port xplanet)/istream-null.h"
cat > "$doc/SOURCE" <<EOT
xplanet $version, as built for OSSys: /usr/bin/xplanet, with its data in /usr/share/xplanet.

xplanet is free software under the GNU General Public License, version 2 or (at your option) any later
version (COPYING, here). It is built unchanged from its release by ossys/build.sh (OSSys's
components/ossys-gnu/ports/xplanet/build.sh, copied here), with a fork that fails (ossys/nofork.c) linked in place of the
C library's and a header of comparisons C++11 dropped (ossys/istream-null.h) given to each C++ file. Its data is
the release's own, unchanged.

  xplanet's release:  $url
                      SHA-256 $sha
                      (Debian's copy of the release; upstream: https://xplanet.sourceforge.net)

Compiled by OSSys's ossys-cc and ossys-c++ (clang for WebAssembly) with -pthread -ossys-sjlj, and linked
with, unmodified: FreeType 2.15.0 (FTL), libpng 1.6.59 (libpng), zlib (zlib), the Independent JPEG Group's
libjpeg release 10 (IJG: "this software is based in part on the work of the Independent JPEG Group"),
libX11, libxcb and libXau (MIT), the C library (musl, MIT) and libc++ (Apache-2.0 with LLVM exceptions).
After linking, OSSys's packages/cli/src/freeze-build.ts rewrote the program with the wait-path list
xplanet.freeze beside the recipe (Binaryen's Asyncify on the functions listed, which changes how the program can
be paused, not what it does). The list and OSSys's other build scripts are in
/usr/share/doc/ossys-source/ossys-ports.tar.xz.
EOT
mark_built xplanet
echo "port: xplanet $version -> $out/usr/bin/xplanet ($(( $(stat -c %s "$out/usr/bin/xplanet") / 1024 )) KiB), data $(du -sk "$data" | cut -f1) KiB in $(find "$data" -type f | wc -l) files"
