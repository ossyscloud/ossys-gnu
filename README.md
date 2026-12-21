# ossys-gnu

The GNU userland and the other GPL programs the base needs: a component of
OSSys. It holds bash, coreutils, grep, sed,
findutils, gzip, tar, diffutils, patch, make, which, tree, procps, psmisc,
rsync, wget, git, Lynx, NeoMutt, nano, GNU Screen, Perl, nx-libs (nxproxy), xplanet, and the build
machine's GNU Autotools (autotools, run by other recipes when they need it).
Required: the base needs bash, coreutils and git to run.

Licence: GPL (each recipe's program's own: GPL-3.0-or-later for most, GPL-2.0-only
for git and nx-libs, and the others as each gives it). NOTICE says which files are under which
licence; OSSys's own files here (the recipes, the scripts, the applications and the tests) are under GPL-3.0-or-later, as the component is.

Required: every build of OSSys has it. It builds on the base.

## How it is built

`pnpm ports`, in the base, runs the recipes `component.json` lists under
`ports`, in that order, after the base's own and those of the components this
one needs; a recipe not listed is run by another that needs it. Each recipe
sources the base's `toolchains/ports/lib.sh` (through `OSSYS_ROOT`) and names
another recipe, of this component or any other, as `port <name>`, found along
`OSSYS_PORTS_PATH`. What a recipe installs goes into the base's cache
(`.cache/ports`), as for the base's own.

The applications (`apps`, under `apps/` here, each at its place under /apps)
are packed into the image by the base's `pnpm image`, with what the recipes
stage for them.

## Tests

Its own tests are in `tests/`: Vitest files (`*.test.ts`, the whole stack in
Node) and Playwright specs (`*.spec.ts`, the desktop in a browser). They import
the base's helpers only from `@ossys/test-kit` (the base's packages/test-kit),
so they are run from a base checkout, against the image as built there:

    pnpm components check ossys-gnu            # its Vitest files, and its specs in Chromium
    pnpm components check ossys-gnu --record   # the same; once they pass, `tested-with` in component.json

The base's `pnpm check` runs them when this component's files have changed,
and `pnpm check:full` always, in both browsers. The recipes' own tests (`ports/<name>/test/run.ts`) are
run by hand with node, as each says. `component.json`'s `tests` lists them all.

Here: `tests/tools.test.ts` (diffutils, patch, procps, psmisc, rsync, wget, Lynx, xplanet). The base's own tests use bash, coreutils, git and the rest freely, as this component is required.

## Where it lives

Its repository is named in the base's `components.json`
(https://github.com/ossyscloud/ossys-gnu), which pins the commit the base is
built with. In a checkout of the base it sits at `components/ossys-gnu`, or
`pnpm components fetch` puts it in `.cache/components/ossys-gnu`.
