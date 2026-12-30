#!/usr/bin/env bash
# NeoMutt 2026-06-16 (GPL-2.0-or-later), the mail reader, as /usr/bin/neomutt. A separate program, shipped with
# its licence in /usr/share/doc/neomutt and SOURCE there naming what it was built from. One fix and one change (below).
#
#   - IMAP, POP, SMTP and Maildir/mbox/MH; TLS by OpenSSL 3.5.9 (toolchains/ports/openssl, unthreaded), the
#     certificates /etc/ssl's (cert.pem, the bundle the curl recipe installs). IMAP, POP and SMTP over TLS go
#     to ports other than 80 and 443, so they need the relay helper (ossys-netd).
#   - Authentication: NeoMutt's own (no Cyrus SASL): PLAIN, LOGIN, CRAM-MD5 (IMAP), and OAUTHBEARER and XOAUTH2,
#     the access token got by `imap_oauth_refresh_command` and `smtp_oauth_refresh_command`. contrib/oauth2's
#     mutt_oauth2.py is installed as /usr/bin/mutt_oauth2.py (run by /bin/python) with its README in
#     /usr/share/doc/neomutt/oauth2: its device-code flow suits a terminal (it prints a code to enter at
#     microsoft.com/devicelogin in the host browser; no local listener is needed).
#   - The screen: ncursesw (the ncurses port). iconv is the C library's.
#   - Left out: the header cache (no database library; each IMAP folder's headers are fetched afresh), PGP and
#     S/MIME (no gpg), autocrypt, notmuch, Lua, NLS, IDN, PCRE2 (POSIX regular expressions), the manual.
#   - NeoMutt forks to run the editor, pipes, filters, mailcap viewers and a tunnel: built with Asyncify, as
#     every program that forks is.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
here="$(port neomutt)"
up_to_date neomutt "$(port ncurses)/build.sh" "$ports/.openssl.built" && [ -x "$out/usr/bin/neomutt" ] && exit 0
[ -f "$ports/dev/lib/libncursesw.a" ] && [ -f "$ports/dev/lib/libssl.a" ] && [ -f "$ports/dev/lib/libz.a" ] \
  || { echo "port: neomutt needs the ncurses, openssl and zlib ports built first" >&2; exit 1; }

version=20260616
url=https://github.com/neomutt/neomutt/archive/refs/tags/$version.tar.gz
sha=2c34fdd2166d5765e6bfdc21d1248bc4e92ddc0a33537b9418c17cd90e2dda80
dev="$ports/dev"
# (The release is named by its date alone: kept as neomutt-<date>.tar.gz.)
file="$ports/neomutt-$version.tar.gz"
[ -f "$file" ] || curl -fsSL -o "$file" "$url"
echo "$sha  $file" | sha256sum -c - >/dev/null
src="$ports/neomutt-$version"
rm -rf "$src" && mkdir -p "$src" && tar -xf "$file" -C "$src" --strip-components=1
cd "$src"

# (autosetup wants a pkg-config: one that knows a version and no packages, so the libraries are found by
# their paths. It builds its Tcl, jimsh, with the build machine's compiler; CC is the target's.)
mkdir -p _ossys
printf '#!/bin/sh\ncase "$1" in --version) echo 0.29.2 ;; *) exit 1 ;; esac\n' > _ossys/pkg-config
chmod +x _ossys/pkg-config
quietly configure.log env CC_FOR_BUILD=gcc PKG_CONFIG="$src/_ossys/pkg-config" CFLAGS="-O2" LDFLAGS="-L$dev/lib" \
  ./configure "${host_args[@]}" --prefix=/usr --sysconfdir=/etc \
  --with-ncurses="$dev" --ssl --with-ssl="$dev" --disable-doc --disable-nls --disable-idn2 \
  --disable-pgp --disable-smime --with-mailpath=/var/mail --with-tmpdir=/tmp --sysroot="$dev"
grep -q '^#define USE_SSL_OPENSSL 1' config.h || { echo "port: neomutt: configure did not take OpenSSL" >&2; exit 1; }
# One fix: index/private.h declares index_adjust_sort_threads as returning int, index.c defines it as
# returning nothing. Harmless on other machines; WebAssembly traps on the call (wasm-ld warns of it).
grep -q '^int index_adjust_sort_threads' index/private.h
sed -i 's/^int index_adjust_sort_threads/void index_adjust_sort_threads/' index/private.h
# One change: its temporary files (messages being written, attachments shown, a mailbox as it is written back) go in
# /tmp/.ossys/neomutt, in the part of /tmp that confined programs do not have (OSSys's ADR 0178), unless $TMPDIR or the user's
# `set tmp_dir` says otherwise. Not --with-tmpdir: NeoMutt ends if it cannot make its directory, and run by a confined
# program it cannot make this one, so it keeps to /tmp there.
python3 - <<'EOT'
text = open("main.c").read()
after = '    config_str_set_initial(cs, "tmp_dir", env_tmp);\n'
assert text.count(after) == 1
open("main.c", "w").write(text.replace(after, after + """  else if (((mkdir("/tmp/.ossys", S_IRWXU) == 0) || (errno == EEXIST)) &&
           (mutt_file_mkdir("/tmp/.ossys/neomutt", S_IRWXU) == 0))
    config_str_set_initial(cs, "tmp_dir", "/tmp/.ossys/neomutt"); // OSSys
"""))
EOT
quietly build.log make -j"$(nproc)" neomutt
grep -q 'signature mismatch' build.log && { grep -A2 'signature mismatch' build.log >&2; echo "port: neomutt: a function is called with the wrong type" >&2; exit 1; }
install -D -m 755 neomutt "$out/usr/bin/neomutt"

# OAuth2 tokens: the contributed script, run by OSSys's Python.
sed '1s|^#!.*|#!/bin/python|' contrib/oauth2/mutt_oauth2.py > mutt_oauth2.py.ossys
install -D -m 755 mutt_oauth2.py.ossys "$out/usr/bin/mutt_oauth2.py"
doc="$out/usr/share/doc/neomutt"
rm -rf "$doc" && mkdir -p "$doc/oauth2"
install -m 644 LICENSE.md "$doc/LICENSE.md"
install -m 644 contrib/oauth2/README.md "$doc/oauth2/README.md"
cat > "$doc/SOURCE" <<EOT
NeoMutt $version, as built for OSSys: /usr/bin/neomutt and /usr/bin/mutt_oauth2.py (contrib/oauth2).

NeoMutt is free software under the GNU General Public License, version 2 or later (LICENSE.md here). You
may have the complete source of this program:

  $url
  SHA-256 $sha

built as OSSys's components/ossys-gnu/ports/neomutt/build.sh says, with two changes: index/private.h declares
index_adjust_sort_threads() as returning void, as index.c defines it; and main.c (30 December 2026) keeps temporary
files in /tmp/.ossys/neomutt where it can, unless \$TMPDIR or tmp_dir is set. mutt_oauth2.py's first line names /bin/python.
Linked in: ncurses 6.6 (MIT), OpenSSL 3.5.9 (Apache-2.0), zlib.
EOT
mark_built neomutt
echo "port: neomutt $version: $(( $(stat -c %s "$out/usr/bin/neomutt") / 1024 )) KiB"
