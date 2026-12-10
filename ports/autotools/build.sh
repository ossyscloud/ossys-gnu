#!/usr/bin/env bash
# GNU m4 1.4.20, Autoconf 2.72, Automake 1.18.1, Libtool 2.5.4 and the Autoconf Archive 2024.10.16, for the build
# machine, into .cache/ports/autotools: for ports whose only releases are snapshots of their repositories, with no
# configure script made (AbiWord 3.0.8 and wv 1.2.9: `autoreconf -fi` before configure). The build environment has
# none of them. Built with gcc; nothing in the image. Ports use them by putting "$ports/autotools/bin" first on
# PATH (`source components/ossys-gnu/ports/autotools/build.sh` builds them if need be and does that).
(
  source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
  at="$ports/autotools"
  want_at="$(sha256sum "$(port autotools)/build.sh" | cut -d' ' -f1)"
  [ "$(cat "$at/.built" 2>/dev/null)" = "$want_at" ] && exit 0
  rm -rf "$at" && mkdir -p "$at"
  export PATH="$at/bin:$PATH"
  host_build() {
    (cd "$1" && CC=gcc AR=ar RANLIB=ranlib PKG_CONFIG=false quietly configure.log ./configure --prefix="$at" \
      && quietly build.log nice make -j4 && quietly install.log make install)
  }
  host_build "$(fetch https://ftp.gnu.org/gnu/m4/m4-1.4.20.tar.xz e236ea3a1ccf5f6c270b1c4bb60726f371fa49459a8eaaebc90b216b328daf2b)"
  host_build "$(fetch https://ftp.gnu.org/gnu/autoconf/autoconf-2.72.tar.xz ba885c1319578d6c94d46e9b0dceb4014caafe2490e437a0dbca3f270a223f5a)"
  host_build "$(fetch https://ftp.gnu.org/gnu/automake/automake-1.18.1.tar.xz 168aa363278351b89af56684448f525a5bce5079d0b6842bd910fdd3f1646887)"
  host_build "$(fetch https://ftp.gnu.org/gnu/libtool/libtool-2.5.4.tar.xz f81f5860666b0bc7d84baddefa60d1cb9fa6fceb2398cc3baca6afaa60266675)"
  host_build "$(fetch https://ftp.gnu.org/gnu/autoconf-archive/autoconf-archive-2024.10.16.tar.xz 7bcd5d001916f3a50ed7436f4f700e3d2b1bade3ed803219c592d62502a57363)"
  # (pkg.m4, for PKG_CHECK_MODULES: the build machine's pkg-config has it, under the build machine's own aclocal.)
  for d in /usr/share/aclocal; do [ -f "$d/pkg.m4" ] && cp "$d/pkg.m4" "$at/share/aclocal/"; done
  echo "$want_at" > "$at/.built"
  echo "port: autotools (m4, autoconf, automake, libtool, autoconf-archive) -> $at"
) || exit 1
# (For a recipe that sourced lib.sh first, which says where .cache/ports is.)
if [ -n "${ports:-}" ]; then export PATH="$ports/autotools/bin:$PATH"; fi
