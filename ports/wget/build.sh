#!/usr/bin/env bash
# GNU wget 1.25.0: /usr/bin/wget, with the openssl port for https. GPL-3.0-or-later (with the OpenSSL
# linking exception): a separate program, shipped with its licence and a note of the source in
# /usr/share/doc/wget, which carries the two changes below (this recipe, and the changed files against the
# release's as a patch); nothing of it is in OSSys's own code. Certificates are OpenSSL's default place, /etc/ssl (cert.pem, a
# link to the bundle the curl port installs at /etc/ssl/certs/ca-certificates.crt). zlib for compressed
# replies; no NTLM (the openssl port has no DES), IDN, PSL, PCRE, libuuid, metalink or c-ares; no translations.
#
# Two patches. One to a message only, as curl's: without the network helper the Net module refuses a TLS
# hello on a stream with "not supported" (EOPNOTSUPP), which wget reports only as "Unable to establish
# SSL connection". It now says first what is needed.
#
# The other is -b (--background, or background = on in a wgetrc), which forked. As wget for Windows
# does, it now starts a fresh copy of itself instead: posix_spawn (the kernel's) of
# /proc/self/exe with the same arguments, in a session of its own (POSIX_SPAWN_SETSID), its standard
# input, output and error /dev/null. The environment variable OSSYS_WGET_BACKGROUND tells the copy that
# it is the one in the background, and the name of the log file the first made (wget-log, or
# wget-log.1 and so on; empty when there is none), so it does not background itself again and writes
# where the first said it would. The first prints "Continuing in background, pid N." and "Output will
# be written to 'wget-log'." and exits 0, as before.
#
# Built without Asyncify: nothing in wget forks now, and its timeouts (run_with_timeout) jump out of a SIGALRM handler, which cannot be done here: a timeout
# that fires ends wget, saying a longjmp was taken (read timeouts, by select, are not affected).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date wget "$(port openssl)/build.sh" "$(port zlib)/build.sh" && [ -x "$out/usr/bin/wget" ] && exit 0
[ -f "$ports/dev/lib/libssl.a" ] && [ -f "$ports/dev/lib/libz.a" ] || { echo "port: wget needs the zlib and openssl ports built first" >&2; exit 1; }

url=https://ftp.gnu.org/gnu/wget/wget-1.25.0.tar.gz sha=766e48423e79359ea31e41db9e5c289675947a7fcf2efdcedb726ac9d0da3784
src="$(fetch "$url" "$sha")"
cd "$src"
python3 -I - <<'PATCH'
p = "src/openssl.c"
s = open(p).read()
old = """    DEBUGP (("SSL handshake failed.\\n"));
  print_errors ();"""
new = """    DEBUGP (("SSL handshake failed.\\n"));
  if (errno == EOPNOTSUPP)
    logputs (LOG_NOTQUIET, "OSSys: this connection needs the ossys-netd helper;"
                           " see Configure > Network, or run netstatus.\\n");
  print_errors ();"""
assert s.count(old) == 1
s = s.replace(old, new)
if "#include <errno.h>" not in s:
    s = s.replace("#include <assert.h>", "#include <assert.h>\n#include <errno.h>", 1)
open(p, "w").write(s)

p = "src/main.c"
s = open(p).read()
old = "  cleaned_up = 0; /* do cleanup later */\n"
assert s.count(old) == 1
s = s.replace(old, old + "  ossys_wget_argv = xmemdup (argv, (argc + 1) * sizeof *argv); /* OSSys: for -b, before getopt reorders them */\n", 1)
s = s.replace("struct ptimer *timer;\n", "struct ptimer *timer;\nchar **ossys_wget_argv;\n", 1)
open(p, "w").write(s)

p = "src/utils.c"
s = open(p).read()
start = s.index("  pid = fork ();\n  if (pid < 0)")
end = s.index("  return logfile_changed;\n}\n#endif /* !WINDOWS && !MSDOS */")
spawn = '''  /* OSSys: a fresh copy of wget in the background, started by posix_spawn (the kernel's), not a forked child. */
  {
    extern char **ossys_wget_argv;
    extern char **environ;
    posix_spawn_file_actions_t fa;
    posix_spawnattr_t attr;
    char exe[4096];
    ssize_t len = readlink ("/proc/self/exe", exe, sizeof exe - 1);
    int null = open ("/dev/null", O_RDWR);
    int err;
    if (null < 0)
      {
        perror ("/dev/null");
        exit (WGET_EXIT_GENERIC_ERROR);
      }
    posix_spawn_file_actions_init (&fa);
    posix_spawn_file_actions_adddup2 (&fa, null, 0);
    posix_spawn_file_actions_adddup2 (&fa, null, 1);
    posix_spawn_file_actions_adddup2 (&fa, null, 2);
    if (null > 2)
      posix_spawn_file_actions_addclose (&fa, null);
    posix_spawnattr_init (&attr);
    posix_spawnattr_setflags (&attr, POSIX_SPAWN_SETSID);
    setenv ("OSSYS_WGET_BACKGROUND", logfile_changed ? opt.lfilename : "", 1);
    if (len > 0)
      {
        exe[len] = '\\0';
        err = posix_spawn (&pid, exe, &fa, &attr, ossys_wget_argv, environ);
      }
    else
      err = posix_spawnp (&pid, ossys_wget_argv[0], &fa, &attr, ossys_wget_argv, environ);
    if (err)
      {
        errno = err;
        perror ("posix_spawn");
        exit (WGET_EXIT_GENERIC_ERROR);
      }
    printf (_("Continuing in background, pid %d.\\n"), (int) pid);
    if (logfile_changed)
      printf (_("Output will be written to %s.\\n"), quote (opt.lfilename));
    exit (WGET_EXIT_SUCCESS);
  }
'''
s = s[:start] + spawn + s[end:]
old = "  /* Whether we arrange our own version of opt.lfilename here.  */\n  bool logfile_changed = false;\n"
assert s.count(old) == 1
s = s.replace(old, old + '''  /* OSSys: the copy started in the background (below): the first made the log file, if any. */
  const char *background = getenv ("OSSYS_WGET_BACKGROUND");
  if (background)
    {
      if (*background)
        {
          opt.lfilename = xstrdup (background);
          logfile_changed = true;
        }
      unsetenv ("OSSYS_WGET_BACKGROUND");
      return logfile_changed;
    }
''', 1)
s = s.replace("#include <utime.h>\n", "#include <utime.h>\n#include <spawn.h>\n", 1)
open(p, "w").write(s)
PATCH
grep -q 'posix_spawn (&pid, exe' src/utils.c && ! grep -q 'fork ()' src/utils.c

export OSSYS_CC_NOASYNCIFY=1
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr --sysconfdir=/etc --disable-nls --disable-rpath \
  --with-ssl=openssl --with-zlib --disable-iri --without-libpsl --without-libuuid --disable-pcre --disable-pcre2 \
  --without-metalink --without-cares --disable-xattr --disable-ntlm \
  OPENSSL_CFLAGS="-I$ports/dev/include" OPENSSL_LIBS="-L$ports/dev/lib -lssl -lcrypto" \
  ZLIB_CFLAGS="-I$ports/dev/include" ZLIB_LIBS="-L$ports/dev/lib -lz" \
  CFLAGS="-O2" CPPFLAGS="-U__linux__ -I$ports/dev/include" LDFLAGS="-L$ports/dev/lib"
grep -q '^#define HAVE_LIBSSL 1' src/config.h || { echo "port: wget: configure did not take OpenSSL" >&2; exit 1; }
quietly build.log make -j"$(nproc)"
install -D -m 755 src/wget "$out/usr/bin/wget"

# Its licence and a note of the source, in /usr/share/doc/wget (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in, and the licences of the libraries linked in are
# in libraries/. The changes travel with it twice: this recipe, copied beside it, and ossys/changes.diff, the edited
# files against the release's, made here.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/wget"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port wget)/build.sh" "$doc/ossys/build.sh"
orig="$(mktemp)"
for f in src/main.c src/openssl.c src/utils.c; do
  tar -xzOf "$ports/$(basename "$url")" "wget-1.25.0/$f" > "$orig"
  diff -u --label "a/$f" --label "b/$f" "$orig" "$f" || [ $? = 1 ]
done > "$doc/ossys/changes.diff"
rm -f "$orig"
[ "$(grep -c '^+++ ' "$doc/ossys/changes.diff")" = 3 ]
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
# (The versions linked are read from the libraries' headers; their sources are unpacked beside this one.)
zlib_version="$(sed -n 's/^#define ZLIB_VERSION *"\(.*\)".*/\1/p' "$ports/dev/include/zlib.h")"
openssl_version="$(sed -n 's/^# *define OPENSSL_VERSION_STR *"\(.*\)".*/\1/p' "$ports/dev/include/openssl/opensslv.h")"
install -m 644 "$ports/zlib-$zlib_version/LICENSE" "$doc/libraries/zlib.LICENSE"
install -m 644 "$ports/openssl-$openssl_version/LICENSE.txt" "$doc/libraries/openssl.LICENSE.txt"
cat > "$doc/SOURCE" <<EOT
GNU wget 1.25.0: /usr/bin/wget, as built for OSSys.

GNU wget is free software under the GNU General Public License, version 3 or (at your option) any later version
(COPYING, here), with an additional permission (under its section 7, stated at the head of each source file) to
link it with OpenSSL. OSSys's changes to it are under the same licence.

  The release:  $url
                SHA-256 $sha

OSSys changed three of the release's files; ossys/changes.diff holds the changes (patch -p1 in the release's
directory applies it), and ossys/build.sh (OSSys's components/ossys-gnu/ports/wget/build.sh, copied here) makes them, with
the reasons, and gives the configuration:
- src/openssl.c: when a TLS handshake fails because the connection cannot carry TLS without OSSys's network
  helper (EOPNOTSUPP), wget says so before its usual message.
- src/main.c and src/utils.c: -b (--background) starts a fresh copy of wget by posix_spawn, with the same
  arguments, in a session of its own, rather than fork; the environment variable OSSYS_WGET_BACKGROUND tells the
  copy that it is the one in the background and which log file the first chose.

wget's own library, from the release: lib/libgnu.a (gnulib; GPL-3.0-or-later and LGPL).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then a Binaryen pass that checks
for signals in its loops; no Asyncify, as nothing forks), and statically linked with, besides the release's own
library named above:
  OpenSSL $openssl_version, for https (Apache-2.0: libraries/openssl.LICENSE.txt), built by OSSys's
    toolchains/ports/openssl/build.sh from its release,
    https://github.com/openssl/openssl/releases/download/openssl-$openssl_version/openssl-$openssl_version.tar.gz;
  zlib $zlib_version (Zlib: libraries/zlib.LICENSE);
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built wget
echo "port: wget 1.25.0: $(( $(stat -c %s src/wget) / 1024 )) KiB"
