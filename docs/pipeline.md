# Building and caching members with elan

This is the non-hermetic build path: each member is built with `lake` under an
[elan](https://github.com/leanprover/elan) toolchain, compiled to a role-bound Ixon environment (`.ixe`)
with a single `ix` binary, and published to S3 together with its oleans. It produces the same
`.ixe` files as the flake's `piece-*` derivations, without needing a Nix toolchain for every Lean
release and with the public Mathlib cache available to `lake exe cache get`.

Nix is still used for one thing here: building `ix` itself.

The pipeline is one Lean program, `truthlib`, in [`pipeline/`](../pipeline). It is its own Lake package
with no dependencies, separate from the TruthLib workspace at the repository root, so running it
never resolves Mathlib:

| Path | Purpose |
| :--- | :--- |
| `pipeline/Pipeline/Members.lean` | The members (repository, pin, toolchain, Lake targets, root modules) and the `lean4export` revision and certificate variant for each toolchain. |
| `pipeline/Pipeline/Config.lean` | Environment settings and the per-member paths derived from them. |
| `pipeline/Pipeline/Proc.lean` | Running child processes with a clean environment; file helpers. |
| `pipeline/Pipeline/Json.lean` | JSON output (`meta.json`, `catalog-info.json`, `members --json`). |
| `pipeline/Pipeline/{Build,Ixon,Publish}.lean` | The three stages. |
| `pipeline/Pipeline/{Restore,Catalog,Exporters}.lean` | Restoring a published member, assembling a catalog, building exporters and the smoke test. |
| `pipeline/Pipeline/Run.lean` | Running stages in process or in a systemd unit; state reporting. |
| `pipeline/Main.lean` | Command-line parsing. |

The control flow, state handling, module discovery, JSON and file handling are Lean. The tool
runs these programs and nothing else: `git`, `lake`, `lean`, `lean4export`, `ix`, `aws`,
`tar` with `zstd`, `sha256sum`, `nproc`, `df`, `systemd-run` and `systemctl`. Commands whose output goes
to a file run under a one-line `/bin/sh -c 'exec "$@" >file'`, because Lean's process API can
only pipe or inherit a child's output; the child then writes the file itself, which matters for
`lean4export`'s multi-gigabyte stdout. Peak RSS figures in the logs come from `/usr/bin/time`.

Workspaces, outputs, logs and state go to a work directory outside this repository,
`$TRUTHLIB_BUILD_ROOT` (default `~/repos/truthlib-build`). Artifacts are published to
`$TRUTHLIB_BUCKET` under the key prefix `$TRUTHLIB_PREFIX` (default `truthlib`).

## Prerequisites

- Linux with systemd user units (`loginctl enable-linger "$USER"` so that units survive logout).
- `elan`, installed in `~/.elan`. Toolchains install on first use from each project's
  `lean-toolchain`; the tool itself builds with `leanprover/lean4:v4.34.1`.
- Nix with flakes, to build `ix`.
- `aws` (AWS CLI v2, overridable with `TRUTHLIB_AWS`), `zstd`, `git`, and AWS credentials that can read and write the bucket.
- `ulimit -n 65536` or higher (systemd units set `LimitNOFILE=1048576`) so parallel `leantar` decompression during `lake exe cache get` does not hit the default 1024 file-descriptor cap.
- For Mathlib-scale members: about 100 GB of RAM per `ix` compile and 10 to 30 GB of disk per
  member workspace. Members that build Mathlib from source need far more of both.

Every child process runs with `PATH` set to
`~/.elan/bin:~/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/usr/bin:/bin`
and without the variables Lake exports for its own toolchain (`ELAN_TOOLCHAIN`, `LEAN_PATH`,
`LEAN_SYSROOT`, `LAKE*`, and its `LD_LIBRARY_PATH` entries), so `lake exe truthlib` can drive
members on any toolchain.

## One-time setup

```bash
export TRUTHLIB_BUILD_ROOT=~/repos/truthlib-build
mkdir -p "$TRUTHLIB_BUILD_ROOT" && cd "$TRUTHLIB_BUILD_ROOT"

# 1. ix, at the revision every environment is compiled with.
IX_REV=c4a3bcaaefe048fac622e278b5164e2846661cd1
nix build --accept-flake-config \
  "github:argumentcomputer/ix/$IX_REV#ix" "github:argumentcomputer/ix/$IX_REV#ixck" -o ix-result

# 2. A source checkout of the same revision, for the certificate modules.
git clone --filter=blob:none https://github.com/argumentcomputer/ix ix
git -C ix checkout "$IX_REV"

# 3. The tool.
cd ~/repos/TruthLib/pipeline && lake build       # builds .lake/build/bin/truthlib

# 4. One exporter per toolchain: a patched lean4export and that toolchain's certs.ndjson.
lake exe truthlib exporters "$TRUTHLIB_BUILD_ROOT/ix"

# 5. Optional: export, compile and kernel-check a tiny Init+Std module on one toolchain.
lake exe truthlib smoke v4.35.0
```

`lake exe truthlib help` lists the commands. `IX_REV` (default in `pipeline/Pipeline/Config.lean`)
is recorded in each member's `meta.json`; keep it equal to the revision `ix-result` was built
from. To use a different binary, set `IX` and `IX_REV` in the environment.

`truthlib exporters <ix-src> [tag...]` builds the exporters under `exporters/<tag>/`. It applies
the same two source patches as `nix/exporters.nix` (keep internal constants in whole-library
exports; hash-cons expressions by structural equality), failing if the patched text is not
found, then compiles `IxCK/Kernel/PinGen/Certs.lean` on that toolchain and exports it, failing
if `lean4export` reports a panic. Toolchains from v4.35.0 on use
`Tests/Fixtures/toolchains/Certs-4.35.0.lean` instead.

`truthlib smoke <tag>` compiles a small Init+Std module on that toolchain under `smoke/<tag>/`,
exports it, compiles the export with `ix dev compile-export` and runs `ix check kernel` on the
result; it fails unless the check exits `0` or `9`.

## Member configuration

Members are Lean values in `pipeline/Pipeline/Members.lean` (`truthlib members` lists them,
`--json` for machine use):

| Field | Meaning |
| :--- | :--- |
| `label`, `pin`, `tag` | Catalog label, source revision, Lean tag (`v4.35.0`). |
| `repoUrl`, `subDir` | Git repository and the Lake project's directory inside it. |
| `targets` | Arguments to `lake build`. |
| `roots` | Root modules of the environment. |
| `discover`, `exclude` | With `discover`, every built module of the project is added as a root, minus those equal to or below an `exclude` prefix. |
| `cacheGet` | `auto` (default) runs `lake exe cache get` when the manifest lists Mathlib; `always` and `never` force it. |
| `mathlibRev` | Build against this Mathlib revision instead of the one the project pins: the `build` stage writes it into the project's Lake configuration and runs `lake update`. |
| `moduleArchives` | Key below the bucket of prebuilt modules of the project itself (see [Prebuilt module archives](#prebuilt-module-archives)). |
| `driverFile`, `noOleans` | A native driver to start from (relative to the repository root), and whether to skip the olean tarball (used by `InitStd`, which has no repository). |

The values mirror `nix/roster.nix`: `targets`, `rootModules`, `discoverBuiltModules` and
`excludeModulePrefixes`. `AlpogeAnonAbc` is the one member here without a roster entry. Adding
a member or toolchain means editing that file and rebuilding the tool.

## Running a member

```bash
cd ~/repos/TruthLib/pipeline
lake exe truthlib launch AnthropicISP                 # build, ixon, publish in unit tl-anthropicisp
lake exe truthlib wait tl-anthropicisp AnthropicISP   # blocks until the unit ends, prints the outcome
lake exe truthlib launch --wait --stages build,publish AlpogeJacobian AnthropicETH
lake exe truthlib status                              # stage markers of every member
lake exe truthlib run ConLeche                        # the same stages in the foreground
```

`launch` starts `truthlib run` (the built binary, by absolute path) as a transient systemd user
unit, by default `tl-<labels>`, with a memory cap (`--mem-max`, default `880G`), no swap and
`OOMPolicy=continue`, so a runaway build is killed inside its own cgroup instead of taking the
machine down. The unit's output is appended to `logs/<unit>.log`. With several labels, the
unit runs them one after another, continuing past a member that fails. If a build is
OOM-killed, rerun it with `--threads <n>`, which sets `LEAN_NUM_THREADS` in the unit.

The stages:

1. **`build`** checks the repository out at its pin, runs `lake exe cache get` when the
   project depends on Mathlib (a failed fetch is logged and the build continues from source),
   then `lake build <targets>`.
2. **`ixon`** compiles the Ixon environment and kernel-checks it. `LEAN_PATH` is the project's
   (`lake env printenv LEAN_PATH`) followed by `lean --print-libdir`.
   - On the toolchain `ix` is built with (v4.34.1), natively:
     `ix compile <driver.lean> --no-build --store <root>/.ix-store`, where the driver imports the root modules.
   - On every other toolchain: `lean4export --export-mdata --export-unsafe <roots>` with that
     toolchain's exporter (reusing an existing `.ndjson` when newer than `state/build.ok`), then
     `ix dev compile-export <ndjson> --certificates certs.ndjson --store <root>/.ix-store --workers <nproc>`.
   - Then `ix check kernel --anon --workers <nproc>`, with `--allow-custom-literal-support` from v4.35.0 on. Its exit
     code is recorded in `state/<Label>/ixck.rc` and does not fail the stage.
3. **`publish`** packs `.lake` into `<Label>-dot-lake.tar.zst`, writes `meta.json`, uploads,
   and checks the sizes of the remote tarball and `.ixe`.

Each stage leaves `state/<Label>/<stage>.ok` (with `<stage>.secs`) or `<stage>.fail` (holding
the exit code); a stage with an `.ok` marker is skipped, so delete the marker to rerun it. A
stage that runs to success clears the markers of the stages after it: a rebuilt member is
recompiled, and a recompiled environment is republished. A failed `build` stops that member; a failed `ixon` stage does not stop `publish`: the oleans
are uploaded either way. Logs are in `logs/<Label>/`: `run.log` and one log per stage; a
failure also prints the tail of the stage's log.

Source fixes needed to make a member build are made in `ws/<Label>/src`; the checkout is not
reset while `HEAD` is at the pin, and `publish` uploads the diff as `fixups.patch`.

### Prebuilt module archives

`AnthropicFLT` has 60,475 modules of its own and takes about 5.5 hours to compile at 96 jobs.
Its modules are instead restored from archives made by an earlier build: one `leantar` archive
per module under `staged/anthropic-flt/<rev>/lean-4.33.1/x86_64-unknown-linux-gnu/flt_e2e/`,
with a `modules.jsonl` of `[module, depHash, archive]` lines (2.8 GB in all). For a member
with `moduleArchives` the `build` stage

1. checks the project out at its pin and, with `mathlibRev`, moves it to the Mathlib revision
   the archives were built against (`lake update` also fetches that revision's public cache);
2. downloads the archives to `ws/<Label>/module-archives/` and unpacks them into
   `.lake/build` with the toolchain's `leantar`, which stamps each module's trace with its
   recorded dependency hash;
3. runs `lake build <targets> --no-build`, which succeeds only if Lake finds every target up
   to date. Nothing is compiled; a mismatch fails the stage.

This takes about two minutes once the archives are downloaded. The archives match only the
dependency revisions they were built against. For `AnthropicFLT` that is Mathlib `0df444a360ea`
on v4.33.1, where the project's own manifest pins `db584cd6d46c` on v4.33.0, so the published
oleans and `.ixe` contain the former. The archives come from source revision `aa2d8b34`; the
member's pin `6e837e75` differs from it only in `README.md`. The change to the Lake
configuration is published as `fixups.patch` like any other source fix.

### Setup files

Lake writes a `.setup.json` beside each module's C file. They are large in aggregate and are
only read by the `lean` process they were written for. While a member runs, a sweeper deletes
each one once its module's `.trace` is newer, and `publish` deletes the rest before packing.
The tarball therefore contains none, and Lake still reports every target up to date.

### Reference timings

On a 128-core machine, for a member that depends on all of Mathlib (about 800,000 constants):

| Step | Wall time | Peak RSS |
| :--- | :--- | :--- |
| `lake build` after `cache get` | 1 to 20 min for most members | |
| Native `ix compile` | 7 to 10 min | 70 to 100 GB |
| `lean4export` | 6 to 10 min | 15 GB |
| `ix dev compile-export` | 11 to 30 min | 55 GB |
| `ix check kernel` | 10 to 13 min | 40 to 60 GB |

## What is published

```text
$TRUTHLIB_BUCKET/$TRUTHLIB_PREFIX/<Label>/<pin>/lean-<version>/
  <Label>-dot-lake.tar.zst   the project's .lake directory: its oleans and those of its packages
  <Label>.ixe                the role-bound Ixon environment
  meta.json                  pin, toolchain, Mathlib revision, ix revision, role binding digest,
                             kernel check exit code, sizes and SHA-256 digests
  <Label>.roots.txt          root modules of the environment
  <Label>.driver.lean        native driver (v4.34.1 members)
  lake-manifest.json         resolved dependency revisions
  fixups.patch               local source changes, absent when there were none
  logs/*.zst                 build, export, compile and kernel check logs
```

Kernel check exit codes: `0` admitted; `9` admitted with a tier warning; `8` some subjects
were declined. Every member that imports the `Lean` library exits `8`, because Lean core
declares `unsafe inductive` types, the export includes them (`--export-unsafe`), and the
checker declines them along with the constants that depend on them.

## Restoring a member

```bash
lake exe truthlib restore ConLeche
```

This checks the source out at its pin, applies `fixups.patch` if there is one, verifies and
unpacks the tarball into the project, downloads the `.ixe`, and runs
`lake build <targets> --no-build`, which must report every target up to date. Lake validates
traces by hash, so the restore needs the same toolchain and platform as the build; the
checkout path may differ.

## Assembling a catalog

```bash
lake exe truthlib catalog /path/to/truthlib-smoke.ixc InitStd ConLeche
```

Labels are given in dependency order. The command runs `ix catalog assemble` over the members'
local environments (`out/<Label>/<Label>.ixe`, from a run or a restore) with each member's label,
toolchain and pin, then `ix catalog verify --deep`, and writes `catalog-info.json`. The
resulting `.ixc` directory is the input to `nix run path:.#prove-catalog`, which writes the
`.ixes` shard manifests (`ix shard split`) beside the `.ixe` files and runs the proving steps.

Environments from different toolchains carry different role tables, and `prove-catalog` discharges
one `ix prove binding` per distinct role binding digest (the `binding` field of `meta.json`).
