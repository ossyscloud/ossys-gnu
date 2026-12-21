// ossys-gnu's everyday tools (diffutils, patch, procps, psmisc, rsync, wget, Lynx, xplanet, nano, screen, perl), each run once on the whole
// stack in Node. Moved from the base's packages/personalities/test/tools.test.ts with the split.
// Skipped if they are not built (pnpm ports).
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { beforeAll, describe, expect, it } from "vitest";
import { bootStack, FsOpenFlags, imageRoot, nodeNet, out, programs, type Stack } from "@ossys/test-kit";

const ready = ["usr/bin/less", "usr/bin/diff", "usr/bin/file", "usr/bin/top", "usr/bin/killall", "bin/xz", "bin/bzip2", "usr/bin/zip", "usr/bin/rsync", "usr/bin/wget"]
  .every((p) => existsSync(new URL(p, out)));

const BIN = ["bzip2", "bunzip2", "bzcat", "xz", "unxz", "xzcat"];
const USR_BIN = ["less", "lessecho", "diff", "cmp", "diff3", "sdiff", "patch", "clear", "tput", "tset", "which", "file", "tree", "column",
  "pgrep", "pkill", "pidof", "top", "watch", "killall", "pstree", "zip", "unzip", "zipinfo", "rsync", "wget"];
// The terminal mail readers and Lynx, each tested only if built.
const MAIL_WEB = ["usr/bin/alpine", "usr/bin/pico", "usr/bin/neomutt", "usr/bin/lynx", "etc/lynx.cfg"];
const built = (p: string) => existsSync(new URL(p, out));
function under(dir: string): string[] {
  if (!existsSync(new URL(dir, out))) return [];
  return (readdirSync(new URL(dir, out), { recursive: true, withFileTypes: true }) as import("node:fs").Dirent[])
    .filter((e) => e.isFile()).map((e) => `${e.parentPath}/${e.name}`.slice(new URL(dir, out).pathname.length - dir.length));
}
// xplanet, with its data (the Earth's maps, its configuration and font).
const xplanet = built("usr/bin/xplanet");
const xplanetData = () => xplanet ? ["usr/bin/xplanet", ...under("usr/share/xplanet/")] : [];

// nano and screen, driven in the base's tmux, with the terminal descriptions it installs; nano's syntax definitions.
const terminal = built("usr/bin/tmux") && built("usr/bin/nano") && built("usr/bin/screen");
const terminalFiles = () => terminal ? ["usr/bin/tmux", "usr/bin/nano", "usr/bin/screen", "etc/nanorc", ...under("usr/share/terminfo/"), ...under("usr/share/nano/")] : [];

// perl, with the modules of its library the test uses (each file is fetched only when read in the image too).
const PERL_LIB = ["Carp", "Digest/base", "Exporter", "Tie/Hash", "XSLoader", "bytes", "constant", "integer", "overloading", "strict", "vars",
  "warnings", "warnings/register", ...["Cwd", "Data/Dumper", "Digest/SHA", "Fcntl", "List/Util", "POSIX"].map((m) => `linux-64int/${m}`)]
  .map((m) => `usr/lib/perl5/5.44.0/${m}.pm`);
function files(): Record<string, URL> {
  const f: Record<string, URL> = {};
  for (const name of ["bash", "sh", "grep", "sed", "awk", "tar", "gzip"]) f[`bin/${name}`] = new URL(`bin/${name}`, out);
  for (const name of readFileSync(new URL("coreutils.names", out), "utf8").split("\n").filter(Boolean)) f[`bin/${name}`] = new URL("bin/coreutils", out);
  for (const name of [...BIN, "ps"]) f[`bin/${name}`] = new URL(`bin/${name}`, out);
  for (const name of USR_BIN) f[`usr/bin/${name}`] = new URL(`usr/bin/${name}`, out);
  f["usr/share/misc/magic.mgc"] = new URL("usr/share/misc/magic.mgc", out);
  for (const p of [...MAIL_WEB, ...xplanetData(), "usr/bin/perl", ...PERL_LIB]) if (existsSync(new URL(p, out))) f[p] = new URL(p, out);
  return f;
}

let s: Stack;
let browserOnly: Stack;

beforeAll(async () => {
  if (!ready) return;
  s = await bootStack(files(), {}, { mounts: "/=memfs /dev=devfs /proc=procfs" });
  // A system whose network is the browser alone (no relay helper), with the Fetch service, as git.test.ts has.
  const net: Record<string, URL> = { "usr/bin/wget": new URL("usr/bin/wget", out), "bin/bash": new URL("bin/bash", out),
    "bin/fetchd": new URL("system/fetchd.wasm", programs), "sys/services/fetch.json": new URL("sys/services/fetch.json", imageRoot) };
  for (const name of ["resolv.conf", "hosts", "services"]) net[`etc/${name}`] = new URL(`etc/${name}`, imageRoot);
  browserOnly = await bootStack(net, { net: nodeNet(), options: [["network.mode", "Browser only"]] });
  const services = await browserOnly.kernel.load("services");
  if (!services.ok) throw new Error(services.error);
}, 120_000);

/** Runs a script with bash from the Supervisor and returns what it printed. */
async function bash(script: string, on: Stack = s, timeout = 60_000): Promise<string> {
  const f = await on.root.openAtAsync("tmp/script.sh", FsOpenFlags.write | FsOpenFlags.create | FsOpenFlags.truncate, 0o644);
  if (!f.ok) throw new Error(f.error);
  await f.value.writeAsync(new TextEncoder().encode(`cd /tmp\n${script}\n`));
  await f.value.dropAsync();
  return on.run("/bin/bash /tmp/script.sh", timeout);
}

describe.skipIf(!ready)("the everyday tools", () => {
  it("diff, cmp, diff3 and sdiff compare, and patch applies a diff", async () => {
    expect(await bash([
      "printf 'one\\ntwo\\nthree\\n' > a; printf 'one\\nTWO\\nthree\\n' > b; printf 'zero\\none\\ntwo\\nthree\\n' > c",
      "diff -u a b > p; echo diff=$?; grep '^[-+][a-zA-Z]' p; cp a a2; patch -s a2 < p; cmp a2 b && echo patched; cmp a c; echo cmp=$?",
      "diff3 -m c a b; sdiff -s a b; echo sdiff=$?; diff -r /tmp /tmp && echo same",
      // (cmp says nothing when its output is /dev/null: the terminal has a device number of its own, so it is not taken for it.)
      "cmp a c > /dev/null; echo quiet=$?; cmp /dev/null /dev/null && echo null",
    ].join("\n"))).toBe("diff=1\n-two\n+TWO\npatched\na c differ: char 1, line 1\ncmp=1\nzero\none\nTWO\nthree\ntwo\t\t\t\t\t\t\t      |\tTWO\nsdiff=1\nsame\nquiet=1\nnull\n");
  }, 60_000);

  it("pgrep, pidof, pkill, killall, pstree, top and watch read /proc", async () => {
    const shown = await bash([
      "sleep 30 & a=$!; sleep 31 & b=$!; sleep 0.2",
      "[ \"$(pgrep -d, -x sleep)\" = \"$a,$b\" ] && echo pgrep; [ \"$(pidof sleep | tr ' ' '\\n' | sort -n | tr '\\n' ,)\" = \"$a,$b,\" ] && echo pidof",
      "pkill -f 'sleep 31'; wait $b; echo pkill=$?; pstree -p $$ | grep -c sleep; killall sleep; wait $a; echo killall=$?; pgrep sleep || echo none",
      "top -b -n 1 | grep -c '^ *PID'; timeout 2 watch -t -n 0.5 echo watched > w; grep -c watched w",
      // ps: the forms people type, the terminal named by its device (bash is on the console).
      "ps | grep -c ' ps$'; ps aux | head -1 | tr -s ' '; ps -ef | grep -c '^ *[0-9]* *[0-9]* .* console .*ps -ef$'; ps -o pid,tty,cmd -p $$ | tail -1 | tr -s ' '",
    ].join("\n"));
    expect(shown.replace(/\n ?\d+ console \/bin\/bash \/tmp\/script\.sh\n$/, "\n(bash)\n"))
      .toBe("pgrep\npidof\npkill=143\n1\nkillall=143\nnone\n1\n1\n1\nUSER PID %CPU %MEM VSZ RSS TTY STAT START TIME COMMAND\n1\n(bash)\n");
  }, 60_000);

  it("rsync copies a tree, and then only what changed", async () => {
    expect(await bash([
      "mkdir -p rs/d; echo one > rs/a; seq 1 500 > rs/d/n; ln -s a rs/l",
      "rsync -a rs/ copy/ && diff -r rs copy && readlink copy/l; echo two >> rs/a; rm rs/d/n",
      "rsync -a --delete --out-format=%n rs/ copy/ | grep -v /$ | sort; ls copy/d | wc -l",
    ].join("\n"))).toBe("a\na\ndeleting d/n\n0\n");
  }, 60_000);

  it("wget -b goes on in the background as a fresh copy of itself, in a session of its own, writing to wget-log", async () => {
    const shown = await bash([
      "wget -b --tries=1 --wait=2 http://127.0.0.1:1/x http://127.0.0.1:1/y > said; echo status=$?; cat said; pid=$(sed -n 's/.*pid \\([0-9]*\\)\\./\\1/p' said)",
      // (Still running: it waits two seconds between the two.)
      "[ \"$(cut -d' ' -f6 /proc/$pid/stat)\" = $pid ] && [ $pid != $$ ] && echo own-session",
      "for i in $(seq 50); do grep -q 'failed' wget-log && break; sleep 0.1; done; grep -c '127.0.0.1:1' wget-log",
    ].join("\n"));
    expect(shown).toMatch(/^status=0\nContinuing in background, pid \d+\.\nOutput will be written to .wget-log.\.\nown-session\n[1-9]\n$/);
  }, 60_000);

  it("wget without the network helper fails at once over https, saying what is needed", async () => {
    const t = Date.now();
    const shown = await bash("wget --tries=1 https://192.0.2.1/x 2>&1; echo status=$?", browserOnly);
    expect(shown).toMatch(/ossys-netd helper/);
    expect(shown).toMatch(/status=4\n$/);
    expect(Date.now() - t).toBeLessThan(30_000);
  }, 60_000);

  it.skipIf(!built("usr/bin/lynx"))("lynx dumps a local page as text", async () => {
    const shown = await bash("printf '<title>T</title><h1>Hello</h1><p>one <a href=\"b.html\">two</a></p>' > p.html; lynx -dump p.html; echo status=$?");
    expect(shown.replace(/^ +/gm, "")).toBe("Hello\n\none [1]two\n\nReferences\n\n1. file:///tmp/b.html\nstatus=0\n");
  }, 60_000);

  it.skipIf(!built("usr/bin/perl"))("perl runs a regular expression, its static extensions and modules, and starts programs", async () => {
    expect(await bash([
      "cat > p.pl <<'EOF'",
      "use strict; use warnings; use List::Util qw(sum max); use POSIX qw(floor); use Data::Dumper; use Digest::SHA qw(sha1_hex);",
      "$Data::Dumper::Sortkeys = $Data::Dumper::Indent = 1;",
      "my %n; $n{$+{w}}++ while 'tmux 3.8a, nano 9.4, tmux again' =~ /(?<w>[a-z]+)/g;",
      "print join(',', map { \"$_=$n{$_}\" } sort keys %n), ' ', sum(1..100), ' ', max(3, 9, 4), ' ', floor(-2.5), ' ', ~0, \"\\n\";",
      "(my $s = 'Hello, World') =~ s/(\\w+)/\\U$1/g; print \"$s \", sha1_hex('abc'), \"\\n\", Dumper({ a => [1, 'two'] });",
      "my $kid = fork // die; exit 5 if !$kid; waitpid($kid, 0); print 'child ', $? >> 8, ' ', `echo backticks`;",
      "eval { die { code => 42 } }; print \"caught $@->{code}\\n\"; system('exit 3;'); print 'system ', $? >> 8, \"\\n\";",
      "EOF",
      "perl p.pl; perl -le 'print for grep { !(/^#/) } split /\\n/, qq{#x\\ny\\nz}'",
    ].join("\n"))).toBe("a=1,again=1,nano=1,tmux=2 5050 9 -3 18446744073709551615\nHELLO, WORLD a9993e364706816aba3e25717850c26c9cd0d89d\n$VAR1 = {\n  'a' => [\n    1,\n    'two'\n  ]\n};\nchild 5 backticks\ncaught 42\nsystem 3\ny\nz\n");
  }, 60_000);

  it.skipIf(!terminal)("nano edits and saves a file in a pseudo-terminal; screen runs detached, takes a command, follows a window's flow control, and detaches", async () => {
    // A system of its own, with the image's /etc/passwd (screen names its socket directory after the user; ps, above,
    // shows numbers where there is none).
    const f = files();
    for (const p of terminalFiles()) f[p] = new URL(p, out);
    for (const name of ["passwd", "group"]) f[`etc/${name}`] = new URL(`etc/${name}`, imageRoot);
    const t = await bootStack(f, {}, { mounts: "/=memfs /dev=devfs /proc=procfs" });
    const shown = await bash([
      "export HOME=/tmp TERM=xterm-256color; printf 'def f(): pass\\n' > f.py",
      // w: waits up to 10 s for a condition, saying which if it never comes.
      "w() { for i in $(seq 100); do eval \"$1\" && return 0; sleep 0.1; done; echo \"never: $1\"; }",
      "tmux new-session -d -s n -x 60 -y 12 'nano f.py; echo nano=$? > done'",
      "w \"tmux capture-pane -p -t n | grep -q 'Read 1 line'\"; tmux capture-pane -p -t n | head -1 | tr -s ' '",
      // (Coloured by python.nanorc, which /etc/nanorc includes: the pane holds colour escapes.)
      "tmux capture-pane -e -p -t n | sed -n 2p | grep -q $'\\e\\\\[3' && echo coloured",
      "tmux send-keys -t n 'y = 2' Enter C-o; w \"tmux capture-pane -p -t n | grep -q 'Write to File'\"",
      "tmux send-keys -t n Enter; w \"tmux capture-pane -p -t n | grep -q 'Wrote 2 lines'\"; tmux send-keys -t n C-x",
      "w '[ -f done ]'; cat done f.py",
      // screen: detached, a command stuffed into its window, the window's text written out; then attached from a pane
      // of tmux (a terminal of its own) and detached with its keys.
      "screen -dmS s && w \"screen -ls | grep -q '[0-9]\\.s'\"; screen -ls | grep -c Detached",
      "screen -S s -X stuff 'echo $((6*7))\\n'; w \"screen -S s -X hardcopy /tmp/h && grep -q '^42' /tmp/h\" && echo 42",
      // (Packet mode: screen's automatic flow control follows the window's program turning IXON off and on.)
      "screen -S s -X stuff 'stty -ixon\\n'; w \"screen -S s -Q info | grep -q '(-)flow'\" && echo noflow",
      "screen -S s -X stuff 'stty ixon\\n'; w \"screen -S s -Q info | grep -q '(+)flow'\" && echo flow",
      "screen -S s -X quit; w \"screen -ls | grep -q 'No Sockets'\" && echo quit",
      "tmux new-session -d -s o -x 60 -y 10 'screen -S a; echo screen=$? > sdone; sleep 30'",
      "w \"screen -ls | grep -q Attached\"; tmux send-keys -t o 'echo $TERM' Enter",
      "w \"tmux capture-pane -p -t o | grep -q '^screen$'\"; tmux send-keys -t o C-a d",
      "w '[ -f sdone ]'; cat sdone; screen -ls | grep -c Detached; screen -S a -X quit; tmux kill-server",
    ].join("\n"), t);
    expect(shown).toBe(" GNU nano 9.4 f.py\ncoloured\nnano=0\ny = 2\ndef f(): pass\n1\n42\nnoflow\nflow\nquit\nscreen=0\n1\n");
  }, 120_000);

  it.skipIf(!xplanet)("xplanet renders the Earth lit as it is at a given time and now, whatever the time zone", async () => {
    // Maps (rectangular: longitude across, from -180 at the left) at noon and midnight UTC on the June solstice, the
    // Sun over 0 E then 180 E; and of now and of twelve hours on. All in JST, which must not move the Sun: xplanet's
    // time is the clock's (-date is UTC). A place is compared with itself in two maps, lit and unlit.
    const got = await bash([
      "export TZ=JST-9",
      "xp() { xplanet -num_times 1 -geometry 360x180 -projection rectangular \"$@\"; }",
      "xp -date 20260621.120000 -output noon.bmp && xp -date 20260621.000000 -output midnight.bmp && echo solstice",
      "xp -output now.bmp && xp -date \"$(date -u -d @$(( $(date +%s) + 43200 )) +%Y%m%d.%H%M%S)\" -output later.bmp && echo now",
      "xplanet -num_times 1 -geometry 200x120 -output earth.png -label && file earth.png | cut -d, -f1-2",
    ].join("\n"), s, 120_000);
    expect(got).toBe("solstice\nnow\nearth.png: PNG image data, 200 x 120\n");
    /** A map's brightness (0 to 765 a pixel) down a longitude, over latitudes 40 S to 40 N, averaged over a few pixels each. */
    const map = async (name: string) => {
      const f = await s.root.openAtAsync(`tmp/${name}`, FsOpenFlags.read, 0);
      if (!f.ok) throw new Error(f.error);
      const parts: Uint8Array[] = [];
      for (;;) {
        const r = await f.value.readAsync(65536);
        if (!r.ok) throw new Error(r.error);
        if (r.value.length === 0) break;
        parts.push(r.value);
      }
      await f.value.dropAsync();
      const bmp = Buffer.concat(parts);
      const [w, h, at] = [bmp.readInt32LE(18), bmp.readInt32LE(22), bmp.readUInt32LE(10)];
      expect([bmp.toString("latin1", 0, 2), w, h, bmp.readUInt16LE(28)]).toEqual(["BM", 360, 180, 24]);
      const pixel = (x: number, y: number) => { const o = at + (h - 1 - y) * w * 3 + x * 3; return bmp[o]! + bmp[o + 1]! + bmp[o + 2]!; };
      return {
        down: (lon: number) => {
          const x = Math.round((lon + 540) % 360);
          let sum = 0;
          for (let lat = -40; lat <= 40; lat += 20) for (let dx = -2; dx <= 2; dx++) for (let dy = -2; dy <= 2; dy++) sum += pixel((x + dx + 360) % 360, 90 - lat + dy);
          return sum / 125;
        },
        // (Not blank: the whole map's brightness is between black and white.)
        mean: () => { let sum = 0; for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) sum += pixel(x, y); return sum / (w * h); },
      };
    };
    const [noon, midnight, now, later] = await Promise.all([map("noon.bmp"), map("midnight.bmp"), map("now.bmp"), map("later.bmp")]);
    for (const m of [noon, now]) { expect(m.mean()).toBeGreaterThan(20); expect(m.mean()).toBeLessThan(600); }
    expect(noon.down(0)).toBeGreaterThan(2 * midnight.down(0));
    expect(midnight.down(180)).toBeGreaterThan(2 * noon.down(180));
    // Now: the Sun is over the longitude where it is noon (15 degrees an hour from 0 E at noon UTC), the night opposite.
    const d = new Date();
    const sun = ((12 - (d.getUTCHours() + d.getUTCMinutes() / 60)) * 15 + 540) % 360 - 180;
    expect(now.down(sun)).toBeGreaterThan(2 * later.down(sun));
    expect(later.down(sun + 180)).toBeGreaterThan(2 * now.down(sun + 180));
  }, 180_000);
});
