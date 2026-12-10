#!/usr/bin/env bash
# Lynx 2.9.3 (GPL-2.0-only), the text-mode web browser, as /usr/bin/lynx. A separate program, shipped with
# its licence in /usr/share/doc/lynx and SOURCE there naming what it was built from. Unpatched.
#
#   - The screen: ncursesw (the ncurses port, the xterm descriptions compiled in), colour styles.
#   - https: OpenSSL 3.5.9 (toolchains/ports/openssl, unthreaded), certificates from /etc/ssl (cert.pem, the
#     bundle the curl recipe installs). https needs the relay helper (ossys-netd) for TLS; plain http on port 80
#     works without it. zlib for compressed replies; no bzip2, IDN, NLS.
#   - Settings: /etc/lynx.cfg (lynx.cfg as released, with the start page and help made local: the help pages
#     are /usr/share/lynx_help) and /etc/lynx.lss; the user's own ~/.lynxrc, which is in /home and so lost on reload.
#   - Lynx forks to run local commands (directory editing, CGI links, the shell escape): built with Asyncify,
#     as every program that forks is. Name lookups are not forked (no --enable-nsl-fork).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
here="$(port lynx)"
up_to_date lynx "$(port ncurses)/build.sh" "$ports/.openssl.built" && [ -x "$out/usr/bin/lynx" ] && exit 0
[ -f "$ports/dev/lib/libncursesw.a" ] && [ -f "$ports/dev/lib/libssl.a" ] && [ -f "$ports/dev/lib/libz.a" ] \
  || { echo "port: lynx needs the ncurses, openssl and zlib ports built first" >&2; exit 1; }

version=2.9.3
url=https://invisible-mirror.net/archives/lynx/tarballs/lynx$version.tar.gz
sha=6e99e46980974a6d89eceefbb26ca8c7aa7702b78ecb5bad383b859af225d052
dev="$ports/dev"
src="$(fetch "$url" "$sha")"
cd "$src"

# (Answers configure cannot find by running programs, which a cross build cannot do.)
quietly configure.log env cf_cv_func_mkstemp=yes cf_cv_type_unionwait=no cf_cv_SYSTEM_MAIL=/usr/sbin/sendmail \
  cf_cv_have_lstat=yes cf_cv_ncurses_header=ncursesw/curses.h \
  ./configure "${host_args[@]}" --prefix=/usr --sysconfdir=/etc --datadir=/usr/share \
  --with-screen=ncursesw --with-curses-dir="$dev" --enable-widec --enable-color-style --enable-default-colors \
  --with-ssl="$dev" --with-zlib --without-bzlib --disable-nls --disable-idna --enable-ipv6 \
  --enable-externs --enable-cgi-links --enable-local-docs --disable-full-paths \
  --with-cfg-file=/etc/lynx.cfg --with-lss-file=/etc/lynx.lss \
  BUILD_CC=gcc CFLAGS="-O2" CPPFLAGS="-I$dev/include -I$dev/include/ncursesw" LDFLAGS="-L$dev/lib" \
  LIBS="-lssl -lcrypto -lz"
grep -q 'USE_OPENSSL_INCL 1\|USE_SSL 1' lynx_cfg.h || { echo "port: lynx: configure did not take OpenSSL" >&2; exit 1; }
quietly build.log make -j"$(nproc)"
install -D -m 755 lynx "$out/usr/bin/lynx"

sed -e 's|^STARTFILE:.*|STARTFILE:file://localhost/usr/share/lynx_help/about_lynx.html|' \
    -e 's|^HELPFILE:.*|HELPFILE:file://localhost/usr/share/lynx_help/lynx_help_main.html|' \
    lynx.cfg > lynx.cfg.ossys
install -D -m 644 lynx.cfg.ossys "$out/etc/lynx.cfg"
install -D -m 644 samples/lynx.lss "$out/etc/lynx.lss"
rm -rf "$out/usr/share/lynx_help" && mkdir -p "$out/usr/share/lynx_help"
cp -r lynx_help/. "$out/usr/share/lynx_help/"
find "$out/usr/share/lynx_help" -type f -exec chmod 644 {} +
doc="$out/usr/share/doc/lynx"
rm -rf "$doc" && mkdir -p "$doc"
install -m 644 COPYING COPYHEADER "$doc/"
cat > "$doc/SOURCE" <<EOT
Lynx $version, as built for OSSys: /usr/bin/lynx, /etc/lynx.cfg, /etc/lynx.lss, /usr/share/lynx_help.

Lynx is free software under the GNU General Public License, version 2 (COPYING here). You may have the
complete source of this program, unchanged:

  $url
  SHA-256 $sha

built as OSSys's components/ossys-gnu/ports/lynx/build.sh says (lynx.cfg with STARTFILE and HELPFILE made local).
Linked in: ncurses 6.6 (MIT), OpenSSL 3.5.9 (Apache-2.0), zlib.
EOT
mark_built lynx
echo "port: lynx $version: $(( $(stat -c %s "$out/usr/bin/lynx") / 1024 )) KiB"
