#!/usr/bin/env bash
# Git 2.56.1 (GPL-2.0: the recipe downloads it, nothing of it is in this tree), as /bin/git, with
# git-upload-pack, git-receive-pack and git-upload-archive beside it (a server, or a local
# clone, runs them by those names).
#
# Patched (ADR 0177): a repository's own settings that name programs or lead git elsewhere, and its hooks, are used only
# once the user has approved them, by content: patches/01-ossys-trust.patch (the calls), src/ossys-trust.[ch] (the rest, and
# the command `git ossys-trust`; the commands of a paused rebase too) and config-keys.txt (which settings: every one git documents has its word there, and this
# recipe stops at one that has none).
#
# One binary: the built-in commands are inside `git`, so there are no dashed copies
# (SKIP_DASHED_BUILT_INS, NO_INSTALL_HARDLINKS: ossys filing systems have neither symlinks nor
# hard links; the image stores identical files once, so the helper names cost nothing). The
# exec path is /bin, where those names and any helper (git-remote-https) live. None of git's shell
# scripts (submodule, filter-branch, mergetool, request-pull, merge-one-file) is installed:
# they needed sed, which the sed port now supplies: installing them is possible but not done.
#
# Switches, and why:
#   NO_MMAP          there is no file-backed mmap: git reads packs and indexes into memory.
#   NO_PTHREADS      no threads: pack-objects, index-pack, grep, checkout all run on one.
#   NO_UNIX_SOCKETS  no listen/accept: no credential-cache daemon, no fsmonitor daemon.
#   NO_GETTEXT, NO_ICONV, NO_PERL, NO_PYTHON, NO_TCLTK, NO_GITWEB, NO_RUST, NO_OPENSSL
#                    nothing to link or run them with. NO_OPENSSL selects git's bundled SHA-1
#                    (sha1dc, which detects collision attacks) and SHA-256 block code.
#   NO_REGEX         musl has no REG_STARTEND: git's own regex is used.
#   No docs, templates, completions or mergetools: only the programs.
# With libcurl in .cache/ports/dev (the curl port) git is built with it and installs
# git-remote-https (and git-remote-http, the same file); without it, not. The recipe's inputs
# include libcurl.a, so once the curl port has been built, running this again rebuilds git.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
curl_lib="$ports/dev/lib/libcurl.a"
here="$(port git)"
up_to_date git "$(port zlib)/build.sh" "$here/config-keys.txt" "$here"/patches/*.patch "$here"/src/* $([ -f "$curl_lib" ] && echo "$curl_lib") && exit 0
[ -f "$ports/dev/lib/libz.a" ] || { echo "port: git needs the zlib port built first" >&2; exit 1; }

url=https://mirrors.edge.kernel.org/pub/software/scm/git/git-2.56.1.tar.gz sha=fd0c0495427dc9ac445fdced8e36bb5eb6f233a14da5db3c6dfd8dcfa7f85761
src="$(fetch "$url" "$sha")"
cd "$src"

for p in "$here"/patches/*.patch; do
  patch -s -p1 < "$p" || { echo "port: git: $(basename "$p") does not apply" >&2; exit 1; }
done
install -m 644 "$here"/src/* .
# Every documented setting has a word in config-keys.txt, and no other has.
sh tools/generate-configlist.sh . documented.h
diff <(sed -n 's/^\t"\(.*\)",$/\1/p' documented.h | LC_ALL=C sort -u) <(sed -nE 's/^(ask|ok) //p' "$here/config-keys.txt" | LC_ALL=C sort -u) >&2 \
  || { echo "port: git: config-keys.txt is not git's list of settings (< git's, > ours): see its head" >&2; exit 1; }
# The section and the last part of each judged setting, in lower case ("*" for a last part that is any name).
awk '$1 == "ask" || $1 == "also" { k = tolower($2); s = k; sub(/\..*/, "", s); sub(/.*\./, "", k); if (k ~ /^[<*]/) k = "*"
  print "{ \"" s "\", \"" k "\" }," }' "$here/config-keys.txt" | LC_ALL=C sort -u > ossys-trust-keys.h

vars=(NO_MMAP=1 NO_PTHREADS=1 NO_UNIX_SOCKETS=1 NO_GETTEXT=1 NO_ICONV=1 NO_PERL=1 NO_PYTHON=1
  NO_TCLTK=1 NO_GITWEB=1 NO_RUST=1 NO_OPENSSL=1 NO_REGEX=1 NO_EXPAT=1 NO_INSTALL_HARDLINKS=1
  SKIP_DASHED_BUILT_INS=1 prefix=/usr gitexecdir=/bin ZLIB_PATH="$ports/dev"
  CC="$CC" AR="$AR" RANLIB="$RANLIB")
targets=(git)
with=without
if [ -f "$curl_lib" ]; then
  with=with
  # libcurl's own link line (mbedTLS, zlib), from the curl port.
  vars+=(CURLDIR="$ports/dev" "CURL_LIBCURL=-L$ports/dev/lib $("$ports/dev/bin/curl-config" --static-libs)")
  targets+=(git-remote-http)
else
  vars+=(NO_CURL=1)
fi
# (Git's own directory first: libarchive's archive.h, in $ports/dev/include since 13 Dec 2026, would
# otherwise stand in for git's archive.h in builtin/.)
quietly build.log make -j"$(nproc)" "${vars[@]}" CFLAGS="-O2 -DCURL_STATICLIB -I. -I$ports/dev/include" LDFLAGS="-L$ports/dev/lib" "${targets[@]}"

for name in git git-upload-pack git-receive-pack git-upload-archive; do
  install -m 755 git "$out/bin/$name"
done
if [ "$with" = with ]; then
  for name in git-remote-http git-remote-https; do
    install -m 755 git-remote-http "$out/bin/$name"
  done
fi

# Its licences and a note of the source, in /usr/share/doc/git (the GPL asks both of whoever distributes it): the
# note names the release, what is linked in and under which licence, and this recipe is copied beside it; the
# licences of the libraries linked in are in libraries/.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/git"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING LGPL-2.1 "$doc/"
install -m 644 sha1dc/LICENSE.txt "$doc/sha1dc.LICENSE.txt"
install -m 644 reftable/LICENSE "$doc/reftable.LICENSE"
install -m 644 "$here/build.sh" "$here/config-keys.txt" "$doc/ossys/"
mkdir -p "$doc/ossys/patches" "$doc/ossys/src"
install -m 644 "$here"/patches/*.patch "$doc/ossys/patches/"
install -m 644 "$here"/src/* "$doc/ossys/src/"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
# (The versions linked are read from the libraries' headers; their sources are unpacked beside this one.)
version_of() { sed -n "s/^#define $2 *\"\(.*\)\".*/\1/p" "$ports/dev/include/$1"; }
zlib_version="$(version_of zlib.h ZLIB_VERSION)"
install -m 644 "$ports/zlib-$zlib_version/LICENSE" "$doc/libraries/zlib.LICENSE"
linked="  zlib $zlib_version (Zlib: libraries/zlib.LICENSE);"
if [ "$with" = with ]; then
  curl_version="$(version_of curl/curlver.h LIBCURL_VERSION)"
  mbedtls_version="$(version_of mbedtls/build_info.h MBEDTLS_VERSION_STRING)"
  install -m 644 "$ports/curl-$curl_version/COPYING" "$doc/libraries/curl.COPYING"
  install -m 644 "$ports/mbedtls-$mbedtls_version/LICENSE" "$doc/libraries/mbedtls.LICENSE"
  linked="  libcurl $curl_version, for git-remote-http and git-remote-https (the curl licence, MIT-like: libraries/curl.COPYING),
    with one change of OSSys's to an error message (OSSys's toolchains/ports/curl/build.sh);
  Mbed TLS $mbedtls_version, libcurl's TLS (Apache-2.0 OR GPL-2.0-or-later: used here under GPL-2.0-or-later, the
    option that lets it be linked into git; libraries/mbedtls.LICENSE);
$linked"
fi
cat > "$doc/SOURCE" <<EOT
Git 2.56.1: /bin/git, with git-upload-pack, git-receive-pack and git-upload-archive (the same program under
other names)$([ "$with" = with ] && echo ", and git-remote-http and git-remote-https"), as built for OSSys.

Git is free software under the GNU General Public License, version 2 only (COPYING, here, with Linus Torvalds's
note at its head). Parts of it are under other licences, as COPYING and the files themselves say: the regular
expressions (compat/regex) and xdiff under the GNU Lesser General Public License 2.1 or later (LGPL-2.1, here),
sha1dc under MIT (sha1dc.LICENSE.txt) and reftable under BSD-3-Clause (reftable.LICENSE).

  The release:  $url
                SHA-256 $sha

OSSys's change is that a repository's own settings that name programs, its hooks and the commands kept in a paused
rebase are used only once the user has approved them: ossys/patches/01-ossys-trust.patch (patch -p1 in the release's directory applies it), with the files of
ossys/src copied beside the release's, under git's own licence (GPL-2.0-only). ossys/config-keys.txt says which settings.
It was compiled by ossys/build.sh (OSSys's components/ossys-gnu/ports/git/build.sh, copied here), which gives the make variables (NO_MMAP, NO_PTHREADS, NO_OPENSSL and the rest) and says why.

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: a check for signals in its loops, and Asyncify, as it forks), and statically linked with:
$linked
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
No OpenSSL, PCRE, Expat, iconv or gettext.
EOT
mark_built git
echo "port: git 2.56.1 $with libcurl ($(( $(stat -c %s git) / 1024 )) KiB)"
