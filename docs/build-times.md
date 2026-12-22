# Build times

Measured wall-clock times and sizes for the members built with the elan path
([`pipeline.md`](pipeline.md)), all compiled with `ix` at
`ed26ff03cb6fb4ce495986e0f0e8303f402cee6a` (`jcb/ixcc`).

## Machine

| | |
| :--- | :--- |
| Instance | AWS `r8i.32xlarge` |
| CPU | Intel Xeon 6975P-C, 64 cores / 128 threads, one socket |
| Memory | 991 GiB, no swap |
| Disk | 993 GB root volume |
| OS | Ubuntu 26.04.1 LTS, Linux 7.0.0-1018-aws |

No GPU is used by any step on this page.

## Measurement conditions

Lake and `ix` each use all 128 threads, so a stage that shares the machine with another one
is slower than it would be alone. Only part of these measurements were taken on an otherwise
idle machine; each row says which:

- **alone**: nothing else of significance was running.
- **shared**: another member's `lake build` or another `ix` compile ran at the same time. Read
  these as upper bounds, and not tight ones: three export-path compiles of about the same
  size (767,000 to 790,000 constants), all shared, took 11, 30 and 31 minutes.

Peak RSS and output sizes do not depend on this.

## Oleans

Every member except `ConLeche` depends on Mathlib and starts from the public Mathlib cache, so
the times below cover only the member's own modules. "Stage" is the whole `build` stage: clone
at the pin, `lake exe cache get`, and `lake build`.

| Member | Lean | Lake jobs | `lake build` | Stage | `.lake` tarball | Machine |
| :--- | :--- | ---: | ---: | ---: | ---: | :--- |
| ConLeche | v4.37.0 | 1,430 | 81 s | 84 s | 0.30 GB | alone |
| Mathlib | v4.34.1 | 8,923 | 8 s (cache only) | 60 s | 1.92 GB | alone |
| AnthropicISP | v4.34.1 | 8,939 | 53 s | 118 s | 2.51 GB | alone |
| AlpogeJacobian | v4.32.0 | 8,667 | 37 s | 103 s | 2.61 GB | alone |
| AnthropicETH | v4.33.1 | 9,517 | 2 min 41 s | 3 min 50 s | 2.56 GB | alone |
| AnthropicVPneVNP | v4.33.1 | 9,030 | 4 min 21 s | 5 min 24 s | 2.56 GB | shared |
| OpenAINavierStokes | v4.34.0-rc2 | 11,421 | 10 min 15 s | 11 min 36 s | 3.12 GB | shared |
| AlpogeGrhCompact | v4.35.0 | 9,843 | 11 min 46 s | 12 min 51 s | 2.85 GB | alone |
| AlpogeAnonAbc | v4.34.1 | 12,360 | 16 min 11 s | 17 min 30 s | 3.28 GB | alone |
| AlpogeExoticS4 | v4.33.1 | 15,127 | 17 min 42 s | 18 min 50 s | 3.90 GB | shared |

`InitStd` has no build: its modules are the toolchain's own. `AnthropicFLT` (69,181 Lake jobs)
is not compiled here either: its 60,475 modules are unpacked from prebuilt archives
([Prebuilt module archives](pipeline.md#prebuilt-module-archives)). Downloading them takes
33 s, unpacking 2 min 25 s, and Lake's check that everything is up to date 70 s.

## Ixon environments

"Export" is `lean4export`; "Compile" is `ix compile --no-build` for native members and
`ix dev compile-export` for the others; "Check" is `ix check kernel`. RSS is the peak of the
compile.

| Member | Lean | Path | Constants | Export | Compile | Compile RSS | Check | `.ixe` | Machine |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| InitStd | v4.34.1 | native | 117,689 | | 44 s | 8 GB | 44 s | 0.26 GB | alone |
| ConLeche | v4.37.0 | export | 289,321 | 89 s | 4 min 25 s | 18 GB | 2 min 58 s | 0.74 GB | alone |
| Mathlib | v4.34.1 | native | 783,115 | | 6 min 59 s | 72 GB | 9 min 35 s | 2.41 GB | alone |
| AnthropicISP | v4.34.1 | native | 783,715 | | 6 min 48 s | 72 GB | 9 min 31 s | 2.42 GB | alone |
| AlpogeAnonAbc | v4.34.1 | native | 866,191 | | 10 min 15 s | 97 GB | 13 min 16 s | 3.26 GB | alone |
| AlpogeJacobian | v4.32.0 | export | 767,086 | 8 min 13 s | 11 min 18 s | 51 GB | 11 min 37 s | 2.36 GB | shared |
| AnthropicETH | v4.33.1 | export | 789,800 | 9 min 26 s | 30 min 22 s | 54 GB | 20 min 24 s | 2.46 GB | shared |
| AnthropicVPneVNP | v4.33.1 | export | 784,690 | 10 min 1 s | 31 min 1 s | 54 GB | 22 min 1 s | 2.46 GB | shared |
| AlpogeExoticS4 | v4.33.1 | export | 889,288 | 17 min 4 s | 69 min 42 s | 84 GB | 35 min 9 s | 4.03 GB | shared |
| OpenAINavierStokes | v4.34.0-rc2 | export | 870,122 | 15 min 26 s | 52 min 37 s | 67 GB | 25 min 17 s | 3.07 GB | shared |

For comparison, Mathlib at v4.34.1 through the export path instead of the native one:
6 min 5 s to export (6.5 GB of NDJSON), 16 min 23 s to compile, 54 GB RSS, and an environment of
2.40 GB. That compile was itself shared, with a second compile and a member build.

`AlpogeJacobian`, `AnthropicETH` and `AlpogeAnonAbc` were built with only a single-threaded
job alongside, which is counted as alone.
