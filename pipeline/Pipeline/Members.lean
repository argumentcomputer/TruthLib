/-!
The members built on this path and the `lean4export` build for each Lean toolchain.

The member values mirror `nix/roster.nix` (`targets`, `rootModules`, `discoverBuiltModules`,
`excludeModulePrefixes`) for the members built with elan.
-/

namespace Pipeline

/-- Whether the build stage runs `lake exe cache get` before `lake build`. -/
inductive CacheGet where
  /-- Only when the project's `lake-manifest.json` lists a package named `mathlib`. -/
  | auto
  | always
  | never
  deriving BEq, Repr

def CacheGet.name : CacheGet → String
  | .auto => "auto"
  | .always => "yes"
  | .never => "no"

structure Member where
  /-- Catalog label. It also names the member's directories and its place in the bucket. -/
  label : String
  /-- Git repository. Without one there is no Lake project: the environment is compiled from
  `driverFile` against the toolchain's own library. -/
  repoUrl : Option String := none
  /-- Source revision. A member without a repository uses its toolchain tag. -/
  pin : String
  /-- Directory of the Lake project inside the repository. -/
  subDir : Option String := none
  /-- Lean release tag, e.g. `v4.35.0`. -/
  tag : String
  /-- Arguments to `lake build`. -/
  targets : List String := []
  /-- Root modules of the Ixon environment. -/
  roots : List String := []
  /-- Also add every module the build produced as a root, except those under `exclude`. -/
  discover : Bool := false
  /-- Module prefixes left out of discovery. A module is excluded when it equals a prefix or
  lies below it (`Prefix.…`). -/
  exclude : List String := []
  cacheGet : CacheGet := .auto
  /-- Mathlib revision to build against in place of the one the project pins. The build stage
  writes it into the project's Lake configuration and runs `lake update`, which also fetches
  that revision's public cache. -/
  mathlibRev : Option String := none
  /-- Key below the bucket of prebuilt modules of the project itself: one `leantar` archive
  per module and a `modules.jsonl` whose lines are `[module, depHash, archive]`. With it the
  build stage unpacks the archives and requires Lake to find every target up to date; it
  compiles nothing. The archives only match the dependency revisions they were built against. -/
  moduleArchives : Option String := none
  /-- Repository-relative Lean file whose lines start the native driver. -/
  driverFile : Option String := none
  /-- Publish no `.lake` tarball. -/
  noOleans : Bool := false
  deriving Repr

def members : List Member := [
  { label := "InitStd"
    pin := "v4.34.1"
    tag := "v4.34.1"
    driverFile := some "Members/InitStd.lean"
    noOleans := true },
  { label := "Mathlib"
    repoUrl := some "https://github.com/leanprover-community/mathlib4"
    pin := "d13f23b723b8a846827a245b89c10fc7d3f11612"
    tag := "v4.34.1"
    targets := ["Mathlib"]
    roots := ["Mathlib"]
    cacheGet := .always },
  { label := "ConLeche"
    repoUrl := some "https://github.com/leanprover/con-leche"
    pin := "61dd3abd7ed891256ca75f5033a3653f2f3d0179"
    tag := "v4.37.0"
    targets := ["ConLecheBase", "ConLecheModel", "ConLecheCaps", "ConLecheComplete"]
    roots := ["ConLeche", "ConLeche.MainTheorem", "ConLeche.Complete"]
    discover := true
    exclude := ["ConLeche.Challenge", "ConLecheTests"] },
  { label := "AnthropicISP"
    repoUrl := some "https://github.com/anthropics/formal-math"
    pin := "6bb031d7ecd6f25331359cd20e5d4333f389da9b"
    subDir := some "isp-hilbert-spaces"
    tag := "v4.34.1"
    targets := ["Statement", "Solution", "Minimal"]
    roots := ["Statement", "Solution"]
    discover := true
    exclude := ["Challenge"] },
  { label := "AnthropicETH"
    repoUrl := some "https://github.com/anthropics/formal-math"
    pin := "6bb031d7ecd6f25331359cd20e5d4333f389da9b"
    subDir := some "eth"
    tag := "v4.33.1"
    targets := ["MainResults", "Solution"]
    roots := ["MainResults", "Solution"]
    exclude := ["Challenge"] },
  { label := "AnthropicVPneVNP"
    repoUrl := some "https://github.com/anthropics/formal-math"
    pin := "6bb031d7ecd6f25331359cd20e5d4333f389da9b"
    subDir := some "vp-vnp"
    tag := "v4.33.1"
    targets := ["Statement", "Solution", "Paper"]
    roots := ["Statement", "Solution", "Paper"]
    discover := true
    exclude := ["Challenge"] },
  { label := "AlpogeJacobian"
    repoUrl := some "https://github.com/alerad/alpoge-lean"
    pin := "b8eec94711a9b73151929b78cbd7cb999a008590"
    tag := "v4.32.0"
    targets := ["Alpoge"]
    roots := ["Alpoge"]
    discover := true },
  { label := "AlpogeExoticS4"
    repoUrl := some "https://github.com/manolesc/ExoticFourSphere"
    pin := "5845c7a2c1838138f1b73a862cb7225736977f77"
    tag := "v4.33.1"
    targets := ["ExoticFourSphere"]
    roots := ["ExoticFourSphere"] },
  { label := "AlpogeGrhCompact"
    repoUrl := some "https://github.com/lsernau/grh-lean"
    pin := "72fead102f663d5c7a407964a13dc0cf9d977207"
    subDir := some "grh-compact"
    tag := "v4.35.0"
    targets := ["Lib", "New", "Main"]
    roots := ["Statements", "Main"]
    exclude := ["Challenge"] },
  { label := "AlpogeAnonAbc"
    repoUrl := some "https://github.com/AndrewVSutherland/alpoge-anon-claude"
    pin := "91ea0fd91b5fa65ae27c3b5a743ea0b3a856fb14"
    subDir := some "projects/11-abc-roth-subspace-class-groups"
    tag := "v4.34.1"
    targets := ["Main", "Statements"]
    roots := ["Main"]
    discover := true },
  { label := "OpenAINavierStokes"
    repoUrl := some "https://github.com/openai/NavierStokesAndEuler"
    pin := "f9e8bc5b38b6e212696e8a30e3e91517af887bbd"
    tag := "v4.34.0-rc2"
    targets := ["NavierStokes", "Euler"]
    roots := ["NavierStokes", "Euler"]
    discover := true
    exclude := ["ComparatorChallenges"] },
  { label := "AxiomCFSG"
    repoUrl := some "https://github.com/AxiomMath/CFSG"
    pin := "b74053fde8c09f763d5537cedc5270ef8a8676b0"
    tag := "v4.36.0"
    targets := ["CFSGWithCertificates"]
    roots := ["CFSGWithCertificates"]
    exclude := ["Comparator"] },
  -- The project pins a Mathlib revision on v4.33.0 while building on v4.33.1, so that
  -- revision's public cache does not apply. The archives were built against a v4.33.1 Mathlib
  -- from source revision `aa2d8b34`, whose Lean files are those of the pin.
  { label := "AnthropicFLT"
    repoUrl := some "https://github.com/anthropics/fermats-last-theorem"
    pin := "6e837e75355538c7f80bab5b956861e86c4eacc2"
    tag := "v4.33.1"
    targets := ["FinalCheck"]
    roots := ["FinalCheck"]
    cacheGet := .never
    mathlibRev := some "0df444a360eaa60ab8c11dca51a86af692955474"
    moduleArchives := some <| "staged/anthropic-flt/aa2d8b34692b16c70f699536de0d8e75b9a3e9ef/" ++
      "lean-4.33.1/x86_64-unknown-linux-gnu/flt_e2e" },
  { label := "AnthropicRiemannOriginal"
    repoUrl := some "https://github.com/homeowmorphism/riemann-hypothesis-original"
    pin := "dfb571ff830b527224f1af09b00c7cccfc3b7ab3"
    tag := "v4.33.1"
    targets := ["Main"]
    roots := ["Main"] },
  -- Release 0.5 v4.34.1 cohort (Mathlib d13f23b723b8a846827a245b89c10fc7d3f11612).
  { label := "Cli"
    repoUrl := some "https://github.com/leanprover/lean4-cli"
    pin := "e92c9f15fdfacc8536f31cfb3b7ad26c3c8cd204"
    tag := "v4.34.1"
    targets := ["Cli"]
    roots := ["Cli"] },
  { label := "Qq"
    repoUrl := some "https://github.com/leanprover-community/quote4"
    pin := "6a489d9af5d0c47e5b259e2e8bcdfc1811b5a259"
    tag := "v4.34.1"
    targets := ["Qq"]
    roots := ["Qq"] },
  { label := "Batteries"
    repoUrl := some "https://github.com/leanprover-community/batteries"
    pin := "f2effa3d803fda822b1f97b806c47cf2adfbcbc2"
    tag := "v4.34.1"
    targets := ["Batteries"]
    roots := ["Batteries"] },
  { label := "Aesop"
    repoUrl := some "https://github.com/leanprover-community/aesop"
    pin := "355695d523e41d0554926416cba2a2b3544fbbc9"
    tag := "v4.34.1"
    targets := ["Aesop"]
    roots := ["Aesop"] },
  { label := "Plausible"
    repoUrl := some "https://github.com/leanprover-community/plausible"
    pin := "118aa17ee84656b8bd727fef7c458ee8c833385c"
    tag := "v4.34.1"
    targets := ["Plausible"]
    roots := ["Plausible"] },
  { label := "ImportGraph"
    repoUrl := some "https://github.com/leanprover-community/import-graph"
    pin := "e928b72544873815af278d38681b31c0293588e3"
    tag := "v4.34.1"
    targets := ["ImportGraph"]
    roots := ["ImportGraph"] },
  { label := "ProofWidgets"
    repoUrl := some "https://github.com/leanprover-community/ProofWidgets4"
    pin := "106ff4fafc74ef4ac99d81dbf3ab399118f497a5"
    tag := "v4.34.1"
    targets := ["ProofWidgets"]
    roots := ["ProofWidgets.Demos.Macro", "ProofWidgets"] },
  { label := "LeanSearchClient"
    repoUrl := some "https://github.com/leanprover-community/LeanSearchClient"
    pin := "ddf04cf3949fa556442341e87d47f9f6e6074707"
    tag := "v4.34.1"
    targets := ["LeanSearchClient"]
    roots := ["LeanSearchClient"] },
  { label := "LeanSha256"
    repoUrl := some "https://github.com/etheorem/LeanSha256"
    pin := "7258ccaa57f7f9c5a3391a23e7511ee123f93904"
    tag := "v4.34.1"
    targets := ["LeanSha256"]
    roots := ["LeanSha256"] },
  { label := "Quantum4Lean"
    repoUrl := some "https://github.com/Alektronnik/Quantum4Lean"
    pin := "0a4ec3a76464fd36dea0150e571daa356350d0bf"
    tag := "v4.34.1"
    targets := ["Quantum4Lean"]
    roots := ["Quantum4Lean"] },
  { label := "Parser"
    repoUrl := some "https://github.com/fgdorais/lean4-parser"
    pin := "e2c2439d75fe54df49f72f809d22ceeacf261f21"
    tag := "v4.34.1"
    targets := ["Parser"]
    roots := ["Parser"] },
  { label := "MD4Lean"
    repoUrl := some "https://github.com/acmepjz/md4lean"
    pin := "31907cc18f48a95384f99cee5582c00fb39e0f67"
    tag := "v4.34.1"
    targets := ["MD4Lean"]
    roots := ["MD4Lean"] },
  { label := "LSpec"
    repoUrl := some "https://github.com/argumentcomputer/LSpec"
    pin := "d8eb3e0d9a8e33fc116e6700df0418a1d8114508"
    tag := "v4.34.1"
    targets := ["LSpec"]
    roots := ["LSpec"] },
  { label := "YulSemantics"
    repoUrl := some "https://github.com/powdr-labs/yul-semantics"
    pin := "d557aacbf4937ee1f7d08e32f8569108d7045eea"
    tag := "v4.34.1"
    targets := ["YulSemantics"]
    roots := ["YulSemantics"] },
  { label := "VerilLean"
    repoUrl := some "https://github.com/verilog-proof/VerilLean"
    pin := "18acff7b33019bcbcc64154d5b6fdf566867f4d7"
    tag := "v4.34.1"
    targets := ["VerilLean"]
    roots := ["VerilLean"] },
  { label := "SQLite"
    repoUrl := some "https://github.com/leanprover/leansqlite"
    pin := "f9cdb9eacb5c8b8ecc02ee9fd9e568d7d28c1416"
    tag := "v4.34.1"
    targets := ["SQLite"]
    roots := ["SQLite"] },
  { label := "Pacioli"
    repoUrl := some "https://github.com/ojhermann-org/pacioli"
    pin := "9fa4ff363174f78ba19d74ceb1d7fc5c6efbfb90"
    tag := "v4.34.1"
    targets := ["Pacioli"]
    roots := ["Pacioli"] },
  { label := "Apportionmentlib"
    repoUrl := some "https://github.com/mdbrnowski/Apportionmentlib"
    pin := "34e0fb30422829494ba7d634e5ed983db94e54a2"
    tag := "v4.34.1"
    targets := ["Apportionmentlib"]
    roots := ["Apportionmentlib"] },
  { label := "Toric"
    repoUrl := some "https://github.com/YaelDillies/Toric"
    pin := "fbb48d0e50a315535943b1a0a14b4ab46bbf36a6"
    tag := "v4.34.1"
    targets := ["Toric"]
    roots := ["Toric"] },
  { label := "GibbsMeasure"
    repoUrl := some "https://github.com/YaelDillies/gibbs-measure"
    pin := "b77bbc885721f3cf494b1859384138cf96b30c5f"
    tag := "v4.34.1"
    targets := ["GibbsMeasure"]
    roots := ["GibbsMeasure"] },
  { label := "Statlib"
    repoUrl := some "https://github.com/stat-lib/Statlib"
    pin := "834653e7ca6c22bf693b5e5272e91e7132a46363"
    tag := "v4.34.1"
    targets := ["Statlib"]
    roots := ["Statlib"] },
  { label := "LeanMachineLearning"
    repoUrl := some "https://github.com/LeanMachineLearning/LML"
    pin := "fece64026d6e26636d17e753cdc7485ff0f832b3"
    tag := "v4.34.1"
    targets := ["LeanMachineLearning"]
    roots := ["LeanMachineLearning"] },
  { label := "LeanCert"
    repoUrl := some "https://github.com/alerad/LeanCert"
    pin := "7f91b6eb3567437f6cfac03ed279706603ee22f4"
    tag := "v4.34.1"
    targets := ["LeanCert"]
    roots := ["LeanCert"] },
  { label := "FLT"
    repoUrl := some "https://github.com/ImperialCollegeLondon/FLT"
    pin := "43420557744f04b5b62d74ac5c7b63eccf2cb7cd"
    tag := "v4.34.1"
    targets := ["FLT"]
    roots := ["FLT"] },
  { label := "PrimeNumberTheoremAnd"
    repoUrl := some "https://github.com/AxiomMath/PrimeNumberTheoremAnd"
    pin := "385152bd282e0de0a22dc3ea255c222e4304b608"
    tag := "v4.34.1"
    targets := ["PrimeNumberTheoremAnd"]
    roots := ["PrimeNumberTheoremAnd"] }
]

def findMember (label : String) : IO Member :=
  match members.find? (·.label == label) with
  | some m => pure m
  | none => throw <| .userError s!"unknown member {label} (see `truthlib members`)"

/-- Which certificate module an exporter compiles from the `ix` source tree. -/
inductive CertVariant where
  /-- `IxCK/Kernel/PinGen/Certs.lean`, cut before the `String.back` certificates, which need
  library lemmas that toolchains before v4.30 lack. -/
  | pre430
  /-- `IxCK/Kernel/PinGen/Certs.lean` as is. -/
  | v430to434
  /-- `Tests/Fixtures/toolchains/Certs-4.35.0.lean`. -/
  | v435plus
  deriving BEq

structure Exporter where
  tag : String
  /-- `leanprover/lean4export` revision built for this toolchain (as in `nix/exporters.nix`). -/
  rev : String
  variant : CertVariant

def exporters : List Exporter := [
  ⟨"v4.32.0", "4e7915201d3f9f04470d9eae002fa695f7cdc589", .v430to434⟩,
  ⟨"v4.33.1", "15f6055e299ad5b89345e533cc2192f4cc00f659", .v430to434⟩,
  ⟨"v4.34.0-rc2", "cacf989bd75f608700820f6afc595f32e7a99a4d", .v430to434⟩,
  ⟨"v4.34.1", "076e8e57707e813375e8f9da8bf989799ace9680", .v430to434⟩,
  ⟨"v4.35.0", "5a9a355dc6c5fd82b69058d433e2ae2e8dfbf8fe", .v435plus⟩,
  ⟨"v4.36.0", "df81913eee5519d5a88ae5b0fd701b5298cc29ab", .v435plus⟩,
  ⟨"v4.37.0", "26cd00e9c7aee06dffe313226ada0edafb58a717", .v435plus⟩
]

/-- The toolchain `ix` itself is built with. Members on it are compiled natively. -/
def ixTag : String := "v4.34.1"

/-- `(major, minor)` of a tag such as `v4.35.0-rc4`. -/
def tagVersion (tag : String) : Nat × Nat :=
  match (tag.dropWhile (· == 'v')).copy.splitOn "." with
  | major :: minor :: _ => (major.toNat!, (minor.takeWhile Char.isDigit).copy.toNat!)
  | _ => (0, 0)

/-- `ix check kernel` needs `--allow-custom-literal-support` for toolchains from v4.35 on. -/
def kernelCheckFlags (tag : String) : Array String :=
  let (major, minor) := tagVersion tag
  if major > 4 || (major == 4 && minor ≥ 35) then #["--allow-custom-literal-support"] else #[]

end Pipeline
