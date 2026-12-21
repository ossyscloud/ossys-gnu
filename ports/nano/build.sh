#!/usr/bin/env bash
# GNU nano 9.4: /usr/bin/nano (and rnano, a link: the restricted mode, chosen by the name). GPL-3.0-or-later: a separate
# program, shipped unchanged with its licence and a note of the source in /usr/share/doc/nano; nothing of it is in
# OSSys's own code. Its syntax definitions are in /usr/share/nano (42 files, fetched as one bundle: component.json),
# and /etc/nanorc, written here, includes them all, so files are coloured as on most systems.
#
# Terminal handling is the ncurses port's library (wide characters; the xterm descriptions compiled in, tmux's and
# screen's from /usr/share/terminfo). nano forks to run a command into the buffer (^T, ^X ^T: the command and the
# process feeding it the text) and for the formatter and linter a syntax names, so it keeps Asyncify. Left out:
# the spell checker (it runs spell or hunspell, and OSSys has no such program), libmagic's guess of a file's syntax
# (the file name and the first line choose it), translations.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date nano "$(port ncurses)/build.sh" && [ -x "$out/usr/bin/nano" ] && exit 0
[ -f "$ports/dev/lib/libncursesw.a" ] || { echo "port: nano needs the ncurses port built first" >&2; exit 1; }

url=https://www.nano-editor.org/dist/v9/nano-9.4.tar.xz sha=f3b688f50d7458cd6cfcea1200a8dad7405fe92da7036200eb7ecf42480c99be
src="$(fetch "$url" "$sha")"
cd "$src"
# (Compiled as for a system other than Linux: under __linux__ nano asks whether it is on a Linux console, by
# <sys/vt.h>, which needs kernel headers the sysroot has not; OSSys's terminals are never one.)
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr --sysconfdir=/etc --disable-nls --enable-utf8 \
  --disable-speller --disable-libmagic --disable-year2038 \
  NCURSESW_CFLAGS="-I$ports/dev/include -I$ports/dev/include/ncursesw" NCURSESW_LIBS="-L$ports/dev/lib -lncursesw" \
  CFLAGS="-O2" CPPFLAGS="-U__linux__ -I$ports/dev/include -I$ports/dev/include/ncursesw" LDFLAGS="-L$ports/dev/lib"
grep -q '^#define ENABLE_COLOR 1' config.h || { echo "port: nano: configure left out colour" >&2; exit 1; }
quietly build.log make -j"$(nproc)"
install -D -m 755 src/nano "$out/usr/bin/nano"
ln -sf nano "$out/usr/bin/rnano"
rm -rf "$out/usr/share/nano" && mkdir -p "$out/usr/share/nano"
install -m 644 syntax/*.nanorc "$out/usr/share/nano/"
mkdir -p "$out/etc"
cat > "$out/etc/nanorc" <<'EOT'
## nano's settings for every user (OSSys). A user's own are in ~/.nanorc or ~/.config/nano/nanorc;
## /usr/share/nano holds the syntax definitions, and nano's manual page nanorc(5) lists the settings.
include "/usr/share/nano/*.nanorc"
EOT

# Its licence and a note of the source, in /usr/share/doc/nano (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and this recipe is copied beside it.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/nano"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port nano)/build.sh" "$doc/ossys/build.sh"
tar -xzOf "$ports/ncurses-6.6.tar.gz" ncurses-6.6/COPYING > "$doc/libraries/ncurses.COPYING"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU nano 9.4: /usr/bin/nano and /usr/bin/rnano, with its syntax definitions in /usr/share/nano, as built for OSSys.

GNU nano is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here).

  The release:  $url
                SHA-256 $sha

OSSys changed none of the release's files.
It was configured and compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/nano/build.sh, copied here), which
gives the configuration: no spell checker, libmagic or translations. /etc/nanorc, which includes every syntax
definition, is OSSys's.

nano's own library, from the release: lib/libgnu.a (gnulib; GPL-3.0-or-later and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify, as it forks), and statically linked with, besides
the release's own library named above:
  ncurses 6.6, the terminal library (MIT-style: libraries/ncurses.COPYING);
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built nano
echo "port: nano 9.4: $(( $(stat -c %s src/nano) / 1024 )) KiB"
