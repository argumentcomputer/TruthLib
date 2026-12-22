# TruthLib

> In one sense, the Truth Mines were just another indexscape. Hundreds of thousands of specialized selections of the library's contents were accessible in similar ways -- and Yatima had climbed the Evolutionary Tree, hopscotched the Periodic Table, walked the avenue-like Timelines for the histories of fleshers, gleisners, and citizens. Half a megatau before, ve'd swum through the Eukaryotic Cell; every protein, every nucleotide, every carbohydrate drifting through the cytoplasm had broadcast gestalt tags with references to everything the library had to say about the molecule in question.
>
> In the Truth Mines though, the tags weren't just references; they included complete statements of the particular definitions, axioms, or theorems the objects represented. The Mines were self-contained: every mathematical result that fleshers and their descendants had ever proven was on display in its entirety. The library's exegesis was helpful - but the truths themselves were all there.
>
> — Greg Egan, *Diaspora*

Build and `.ixc` catalog orchestration repository for **TruthLib 0.1**, backed by [`argumentcomputer/ix`](https://github.com/argumentcomputer/ix) (`jcb/ixcc`).

`ix` deliberately separates artifact algebra (`ix catalog assemble`, `ix catalog verify`, `ix aggregate --ixc`) from Lake/toolchain build orchestration. **TruthLib** builds each upstream Lean 4 library, exports self-contained role-bound Ixon environments (`.ixe`) across multiple Lean 4 toolchains (`v4.32.0`–`v4.37.0`), checks each one with `ix check kernel` (`IxCK`), and assembles verified `Ix.Catalog` v3 (`.ixc`) directories ready for sharded GPU proving and `Shape 15` / `Shape 16` catalog aggregation.

There are two ways to build them:

| Path | Lean toolchains | Mathlib | Where artifacts go | Use it for |
| :--- | :--- | :--- | :--- | :--- |
| **elan + Lake** ([`docs/pipeline.md`](docs/pipeline.md)) | `elan`, from each project's `lean-toolchain` | public cache (`lake exe cache get`) | oleans and `.ixe` files in S3 | The heavy member builds. This is the path the published environments come from. |
| **Nix flake** (below) | `nix/toolchains.nix` | built from source, one derivation per dependency | the Nix store | Hermetic rebuilds, the roster tools, and the proving driver. |

Both use the same `ix` binary, which is always built with Nix, the same patched `lean4export` revisions, and the same member definitions: the member list in `pipeline/Pipeline/Members.lean` mirrors the `nix/roster.nix` entries of the members built with elan. One elan member, `AlpogeAnonAbc`, has no roster entry yet.

---

## Repository Structure

```text
TruthLib/
├── docs/
│   └── pipeline.md            # Building members with elan, publishing oleans and `.ixe` files to S3
├── pipeline/                  # elan + Lake pipeline (no Nix toolchains): the `truthlib` tool
│   ├── lakefile.toml          # Standalone Lake package, no dependencies, outside the root workspace
│   ├── Main.lean              # Command line: members, status, run, launch, wait, restore, catalog, ...
│   └── Pipeline/              # Members.lean (members, lean4export revision per toolchain), the
│                              # build / ixon / publish stages, restore, catalog, exporters, systemd units
├── flake.nix                  # Flake outputs: catalog-{smoke,core,full}, piece-*, dep-*, apps
├── lean-toolchain             # Primary spine toolchain: leanprover/lean4:v4.34.1 (matches ix)
├── lakefile.toml              # Primary v4.34.1 spine Lake workspace
├── lake-manifest.json         # Transitively closed v4.34.1 manifest (1 Nix drv per dependency)
├── Members/                   # Thin root import drivers for v4.34.1 native `ix compile` environments
├── cohorts/                   # Standard Lake workspaces grouped by (toolchain, mathlib_rev)
│   ├── v4.32.0/               # OpenAITenProofs, AlpogeJacobian
│   ├── v4.33.0-rc2/           # AnthropicZeta23 (Alpöge–Furman)
│   ├── v4.33.1/               # AnthropicETH, AnthropicVPneVNP, AlpogeExoticS4
│   ├── v4.33.1-flt/           # AnthropicFLT (60,475 modules)
│   ├── v4.34.0-rc2/           # OpenAINavierStokes, AlpogeEulerBlowup
│   ├── v4.34.0-rc2-primegaps/ # OpenAIPrimeGaps186 (3 explicit custom axioms)
│   ├── v4.35.0-rc4/           # DMCryptids ([], constructive, and classical axiom tiers)
│   ├── v4.35.0/               # LeanVirtio, AlpogeGrhCompact, SchoenfeldRH, DMQuantum, DMCodeVerification
│   ├── v4.36.0/               # CedarSpec, Lean4Lean, ArkLib, ImperialFLT, PNTPlus, AxiomCFSG
│   └── v4.37.0/               # ConLeche (zero-Mathlib external kernel consistency proof)
└── nix/
    ├── toolchains.nix         # Extends lean4-nix (v4.11..v4.34.1) with extra-toolchains.json (..v4.37.0)
    ├── extra-toolchains.json  # Official leanprover/lean4 release tarball SHA-256 digests
    ├── lake.nix               # Per-dependency Lake derivation builder (hermetic, no network cache)
    ├── exporters.nix          # Per-toolchain patched lean4export (3.1.0) + PinGen/Certs.ndjson
    ├── pieces.nix             # mkNativePiece (`ix compile`) & mkExportedPiece (`ix dev compile-export`)
    ├── roster.nix             # Declarative topological member registry (smoke / core / full)
    ├── catalog.nix            # `ix catalog assemble` + `ix catalog verify --deep` derivation
    └── prove.nix              # `truthlib-inspect` and `truthlib-prove` CLI drivers
```

---

## Catalog Tiers

| Output | `.ixc` Directory | Members | Purpose |
| :--- | :--- | ---: | :--- |
| `.#catalog-smoke` | `truthlib-0.1-smoke.ixc` | **3** | Fast zero-Mathlib multi-toolchain E2E check (`InitStd` `v4.34.1`, `LeanVirtio` `v4.35.0`, `ConLeche` `v4.37.0`). |
| `.#catalog-core` *(default)* | `truthlib-0.1-core.ixc` | **24** | Single-node tractable **TruthLib 0.1 Core** spanning DeepMind, OpenAI, Anthropic, Levent Alpöge, and zero-Mathlib verification. |
| `.#catalog-full` | `truthlib-0.1.ixc` | **38** | Full **TruthLib 0.1 Release** (`core` + 14 heavyweight/flagship libraries including `AnthropicFLT`, `OpenAINavierStokes`, `AlpogeEulerBlowup`, `AlpogeExoticS4`, `DMCodeVerification`, `AxiomCFSG`, `ImperialFLT`, `PNTPlus`, `Lean4Lean`). |

---

## Usage: elan + Lake (Build Box)

See [`docs/pipeline.md`](docs/pipeline.md) for setup, member configuration, the S3 layout and restore. In short:

```bash
cd pipeline
lake exe truthlib launch --wait AnthropicISP   # lake build, compile to .ixe, kernel check, upload
lake exe truthlib status                       # per-member stage state
lake exe truthlib restore AnthropicISP         # on another machine: fetch oleans and the .ixe
lake exe truthlib catalog /path/to/truthlib.ixc InitStd Mathlib AnthropicISP
```

The assembled `.ixc` directory is what step 4 below proves.

---

## Usage: Nix Flake (CPU & GPU Boxes)

The flake needs no elan: every Lean toolchain, including those newer than `lean4-nix` ships (`nix/extra-toolchains.json`), is a Nix derivation, and no build step reaches the network. The cost is that each cohort's Mathlib is compiled from source.

> **SHA-256 Git Repository Note:** This repository uses Git `objectFormat = sha256`. Until Nix's bundled `libgit2` supports SHA-256 Git repositories natively, pass `path:.` as the flake reference on local checkouts (and keep build/proving outputs outside the worktree or clean before `path:.` invocations).

### 1. Inspect the Roster & Topological Assembly Plan (No Build)

```bash
nix run path:.#inspect-roster -- smoke
nix run path:.#inspect-roster -- core
nix run path:.#inspect-roster -- full
nix run path:.#inspect-roster -- full --json
```

### 2. Track the Latest `origin/jcb/ixcc` Branch of `ix`

`flake.nix` pins `inputs.ix.url = "github:argumentcomputer/ix/jcb/ixcc"`. Advance `flake.lock` whenever `origin/jcb/ixcc` moves:

```bash
nix flake update --flake path:. ix
```

For local unpushed `ix` commits, pass `--override-input ix git+file:///path/to/ix?rev=<sha>`.

### 3. Build Dependencies, Individual `.ixe` Environments, or `.ixc` Catalogs (CPU Box)

```bash
# 1. Fast 3-toolchain smoke test (zero Mathlib)
nix build path:.#catalog-smoke -L

# 2. Warm a shared cohort Mathlib derivation or build a single member's .ixe
nix build path:.#dep-v4-34-1-mathlib -L
nix build path:.#piece-AnthropicISP -L
nix build path:.#piece-AlpogeGrhCompact -L

# 3. Assemble & deep-verify the 24-library Core or 38-library Full 0.1 catalog
nix build path:.#catalog-core -L
nix build path:.#catalog-full -L
```

### 4. Sharded Proving & Two-Tier `Shape 15` / `Shape 16` Catalog Aggregation (GPU Box)

`truthlib-prove` stages `.ixes` shard manifests, deduplicates `ix prove binding` per unique toolchain binding digest, shares leaf shard proofs across same-cohort members via `~/.ix/cache/formal-shard-proofs` (`--skip-proven`), and folds all member `CheckEnv` roots into a single wrapped `Catalog` STARK:

```bash
# Validate shard coverage and print the Shape 15 + Shape 16 catalog aggregation plan
nix run path:.#prove-catalog -- ./result/truthlib-0.1-core.ixc --plan-only

# Execute and prove across all visible GPU lanes (write outputs outside worktree for clean `path:.` evals)
nix run path:.#prove-catalog -- ./result/truthlib-0.1-core.ixc --lanes 8 -o /tmp/truthlib-proofs-core
```
