#!/usr/bin/env bash
# bash 5.2.37, installed as /bin/bash.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date bash && exit 0

url=https://ftp.gnu.org/gnu/bash/bash-5.2.37.tar.gz sha=9599b22ecd1d5787ad7d3b7bf0c59f312b3396d1e281175dd1f8a4014da621ff
src="$(fetch "$url" "$sha")"
cd "$src"

# bash's main takes a third argument (the environment). WebAssembly checks a function's
# signature when it is called, and the C library calls main with two, so main becomes an
# ordinary function with a two-argument main in front of it.
sed -i 's/^main (argc, argv, env)$/bash_main3 (argc, argv, env)/' shell.c
grep -q '^bash_main3 (argc, argv, env)$' shell.c
cat >> shell.c <<'C'

int
main (int argc, char **argv)
{
  extern char **environ;
  return bash_main3 (argc, argv, environ);
}
C

# readline acts on a signal (Ctrl-C) at once only when it interrupts the wait for a key: then
# bash's hook, which readline calls after that EINTR, abandons the line and gives a new prompt.
# A signal handled after any other call (here every call is a round trip to the kernel, so
# readline is often inside one while it works through typed-ahead keys) left the hook waiting
# and readline waiting for a key, with no prompt until one came. Before each wait for a key,
# readline now calls the hook if a signal has left it set (bash sets it only then), as it
# would after the EINTR.
perl -0pi -e 's|(      RL_CHECK_SIGNALS \(\);\n\n)(      /\* We know at this point that _rl_caught_signal == 0 \*/)|$1      if (rl_signal_event_hook)\n\t(*rl_signal_event_hook) ();\n\n$2|' lib/readline/input.c
grep -q 'if (rl_signal_event_hook)' lib/readline/input.c
[ "$(grep -c 'if (rl_signal_event_hook)' lib/readline/input.c)" -ge 2 ]
# The same between the select that says a key is there and the read that takes it: a Ctrl-C
# handled as the select returned has thrown the key away (a terminal flushes unread input), so
# the read would wait for the next key with the signal already handled. readline goes round
# again instead, to the check above. (A signal that comes after that check is still pending at
# the read, which the kernel then interrupts at once.)
perl -0pi -e 's|(      if \(result >= 0\)\n\tresult = read \(fd, &c, sizeof \(unsigned char\)\);)|      if (result >= 0 \&\& _rl_caught_signal)\n\tcontinue;\n$1|' lib/readline/input.c
grep -q 'if (result >= 0 && _rl_caught_signal)' lib/readline/input.c

# bash calls its cleanup handlers through function pointers of the wrong type.
export OSSYS_CC_FPCAST=1

# bash is written in pre-C99 style. Current clang treats an undeclared function as an error,
# which also makes configure's feature tests come out wrong; ask for the older behaviour.
# Several files use alloca without declaring it, so <alloca.h> is included everywhere.
cflags="-O2 -std=gnu17 -include alloca.h -Wno-error=implicit-function-declaration -Wno-error=implicit-int -Wno-deprecated-non-prototype -Wno-incompatible-pointer-types-discards-qualifiers -Wno-parentheses"
# Interactive shells read /etc/bash.bashrc (in the image) before ~/.bashrc, as on Debian: /home is
# empty at every start, so the system's own settings need a file of the system's.
cflags="$cflags -DSYS_BASHRC='\"/etc/bash.bashrc\"'"
# readline uses bash's own small termcap library, which reads /etc/termcap (in the image).
quietly configure.log ./configure "${host_args[@]}" --without-bash-malloc --disable-nls CFLAGS="$cflags"
quietly build.log make -j"$(nproc)"
install -m 755 bash "$out/bin/bash"

# Its licence and a note of the source, in /usr/share/doc/bash (the GPL asks both of whoever distributes it): the
# note names the release, what OSSys changed and what is linked in. The changes travel with it twice: this recipe,
# copied beside it, and ossys/changes.diff, the edited files against the release's, made here.
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
doc="$out/usr/share/doc/bash"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING "$doc/COPYING"
install -m 644 "$(port bash)/build.sh" "$doc/ossys/build.sh"
orig="$(mktemp)"
for f in shell.c lib/readline/input.c; do
  tar -xzOf "$ports/$(basename "$url")" "bash-5.2.37/$f" > "$orig"
  diff -u --label "a/$f" --label "b/$f" "$orig" "$f" || [ $? = 1 ]
done > "$doc/ossys/changes.diff"
rm -f "$orig"
[ "$(grep -c '^+++ ' "$doc/ossys/changes.diff")" = 2 ]
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
cat > "$doc/SOURCE" <<EOT
GNU bash 5.2.37: /bin/bash, as built for OSSys.

GNU bash, and the GNU Readline library inside its release (lib/readline), are free software under the GNU General
Public License, version 3 or (at your option) any later version (COPYING, here). OSSys's changes to them are under
the same licence.

  The release:  $url
                SHA-256 $sha

OSSys changed two of the release's files; ossys/changes.diff holds both changes (patch -p1 in the release's
directory applies it), and ossys/build.sh (OSSys's components/ossys-gnu/ports/bash/build.sh, copied here) makes them, with
the reasons, and gives the configuration:
- shell.c: main becomes bash_main3, and a main of two arguments that calls it with environ is added at the end
  (WebAssembly checks the number of arguments a function is called with, and the C library calls main with two).
- lib/readline/input.c (GNU Readline): before each wait for a key, readline calls the signal hook if a signal has
  left one pending, and goes round again rather than read when a signal came between the select and the read,
  so that Ctrl-C always gives a new prompt at once.
It was compiled with -DSYS_BASHRC="/etc/bash.bashrc" (interactive shells read the system's bashrc first, as on
Debian), without bash's own malloc and without translations.

bash's own libraries, from the release (GPL-3.0-or-later): Readline and history (lib/readline), glob, sh, tilde
and termcap (lib/termcap).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0, then Binaryen passes over the
linked program: adapters for calls through function pointers of the wrong type, a check for signals in its loops,
and Asyncify, as it forks), and statically linked with, besides the release's own libraries named above:
  musl $musl, the C library, with OSSys's port to wasm32 (MIT: libraries/musl.COPYRIGHT);
  compiler-rt's builtins, from LLVM (Apache-2.0 WITH LLVM-exception).
EOT
mark_built bash
echo "port: bash 5.2.37"
