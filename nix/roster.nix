# Declarative member registry for TruthLib 0.1.
#
# Members are listed in strict topological order (`catalogDeps` must precede
# dependents). `validateRoster` enforces unique labels, filename-safe stems,
# 40-hex pins (or empty string for `InitStd`), and strict topological `--deps`
# ordering at Nix evaluation time.
#
# Tiers:
# - `smoke` (3 members): fast zero-Mathlib multi-toolchain E2E check (`v4.34.1`, `v4.35.0`, `v4.37.0`)
# - `core`  (24 members): TruthLib 0.1 Core cohort (single-node tractable)
# - `full`  (38 members): TruthLib 0.1 Full Release cohort (`core` + 14 XL/flagship additions)
{
  lib,
}:
let
  allMembers = [
    # ==========================================================================
    # Cohort 1: Lean v4.34.1 Primary Spine (`mathlib @ d13f23b723b8`, native `ix compile`)
    # ==========================================================================
    {
      label = "InitStd";
      tier = "smoke";
      cohort = "v4.34.1";
      pkgName = null;
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/leanprover/lean4";
      pin = "v4.34.1";
      subDir = null;
      targets = [ ];
      driverRelPath = "Members/InitStd.lean";
      rootModules = [ ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Lean 4.34.1 core prelude (Init + Std); primary E8 03 role-binding anchor.";
    }
    {
      label = "Batteries";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "batteries";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/leanprover-community/batteries";
      pin = "f2effa3d803fda822b1f97b806c47cf2adfbcbc2";
      subDir = null;
      targets = [ "Batteries" ];
      driverRelPath = "Members/Batteries.lean";
      rootModules = [ "Batteries" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "BatteriesTest" ];
      catalogDeps = [ "InitStd" ];
      axiomProfile = "standard";
      description = "Lean community core data structures and tactics spine.";
    }
    {
      label = "Qq";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "Qq";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/leanprover-community/quote4";
      pin = "6a489d9af5d0c47e5b259e2e8bcdfc1811b5a259";
      subDir = null;
      targets = [ "Qq" ];
      driverRelPath = "Members/Qq.lean";
      rootModules = [ "Qq" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [ "InitStd" ];
      axiomProfile = "standard";
      description = "Type-safe expression quoting library.";
    }
    {
      label = "Aesop";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "aesop";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/leanprover-community/aesop";
      pin = "355695d523e41d0554926416cba2a2b3544fbbc9";
      subDir = null;
      targets = [ "Aesop" ];
      driverRelPath = "Members/Aesop.lean";
      rootModules = [ "Aesop" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "AesopTest" ];
      catalogDeps = [
        "InitStd"
        "Batteries"
      ];
      axiomProfile = "standard";
      description = "White-box best-first proof search tactic library.";
    }
    {
      label = "Plausible";
      tier = "full";
      cohort = "v4.34.1";
      pkgName = "plausible";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/leanprover-community/plausible";
      pin = "118aa17ee84656b8bd727fef7c458ee8c833385c";
      subDir = null;
      targets = [ "Plausible" ];
      driverRelPath = "Members/Plausible.lean";
      rootModules = [ "Plausible" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "Test" ];
      catalogDeps = [ "InitStd" ];
      axiomProfile = "standard";
      description = "Property-based randomized specification testing library.";
    }
    {
      label = "Mathlib";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "mathlib";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/leanprover-community/mathlib4";
      pin = "d13f23b723b8a846827a245b89c10fc7d3f11612";
      subDir = null;
      targets = [ "Mathlib" ];
      driverRelPath = "Members/Mathlib.lean";
      rootModules = [ "Mathlib" ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ ];
      catalogDeps = [
        "InitStd"
        "Batteries"
        "Qq"
        "Aesop"
      ];
      axiomProfile = "standard";
      description = "Lean 4 unified mathematical library (~673k anonymous Ixon constants).";
    }
    {
      label = "LeanSha256";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "LeanSha256";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/etheorem/LeanSha256";
      pin = "d8a7dc10c8a089330f9a13632b6f2a2283e4e43b";
      subDir = null;
      targets = [ "LeanSha256" ];
      driverRelPath = "Members/LeanSha256.lean";
      rootModules = [ "LeanSha256" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "LeanSha256Tests" ];
      catalogDeps = [ "InitStd" ];
      axiomProfile = "standard";
      description = "Zero-Mathlib pure-Lean NIST-CAVP-validated SHA-256 specification.";
    }
    {
      label = "Parser";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "Parser";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/fgdorais/lean4-parser";
      pin = "e2c2439d75fe54df49f72f809d22ceeacf261f21";
      subDir = null;
      targets = [ "Parser" ];
      driverRelPath = "Members/Parser.lean";
      rootModules = [ "Parser" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [
        "InitStd"
        "Batteries"
      ];
      axiomProfile = "standard";
      description = "Zero-Mathlib general monadic parser combinator library.";
    }
    {
      label = "VerilLean";
      tier = "full";
      cohort = "v4.34.1";
      pkgName = "VerilLean";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/verilog-proof/VerilLean";
      pin = "18acff7b33019bcbcc64154d5b6fdf566867f4d7";
      subDir = null;
      targets = [ "VerilLean" ];
      driverRelPath = "Members/VerilLean.lean";
      rootModules = [ "VerilLean" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [ "InitStd" ];
      axiomProfile = "standard";
      description = "Zero-Mathlib embedded hardware verification framework for Verilog modules.";
    }
    {
      label = "CertiFRI";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "certifri-proofs";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/argumentcomputer/CertiFRI";
      pin = "784c2b8995cd581e7088e8332d74845db6c76fbf";
      subDir = "Proofs";
      targets = [ "CertiFriProofs" ];
      driverRelPath = "Members/CertiFRI.lean";
      rootModules = [ "CertiFriProofs" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [
        "InitStd"
        "Mathlib"
      ];
      axiomProfile = "standard";
      description = "Ix's mechanized STARK, FRI, LogUp, and QROM soundness library.";
    }
    {
      label = "AnthropicISP";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "isp-hilbert-spaces";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/anthropics/formal-math";
      pin = "6bb031d7ecd6f25331359cd20e5d4333f389da9b";
      subDir = "isp-hilbert-spaces";
      targets = [
        "Statement"
        "Solution"
        "Minimal"
      ];
      driverRelPath = "Members/AnthropicISP.lean";
      rootModules = [
        "Statement"
        "Solution"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "Challenge" ];
      catalogDeps = [
        "InitStd"
        "Mathlib"
      ];
      axiomProfile = "standard";
      description = "Anthropic negative resolution of the Invariant Subspace Problem on separable complex Hilbert space.";
    }
    {
      label = "AnthropicLattices";
      tier = "full";
      cohort = "v4.34.1";
      pkgName = "lattices";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/anthropics/formal-math";
      pin = "6bb031d7ecd6f25331359cd20e5d4333f389da9b";
      subDir = "lattices";
      targets = [
        "CryptoDefs"
        "ConsistencyDefs"
        "PaperDefs"
        "PaperDetails"
      ];
      driverRelPath = "Members/AnthropicLattices.lean";
      rootModules = [
        "CryptoDefs"
        "ConsistencyDefs"
        "PaperDefs"
        "PaperDetails"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "Challenge" ];
      catalogDeps = [
        "InitStd"
        "Mathlib"
      ];
      axiomProfile = "standard";
      description = "Anthropic formalization of 4 lattice-cryptography papers (quasi-polynomial quantum algorithms for Module-LWE).";
    }
    {
      label = "SampCert";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "sampcert";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/leanprover/SampCert";
      pin = "a2c53bb5ff790e729e252958060699b7eff898b9";
      subDir = null;
      targets = [ "SampCert" ];
      driverRelPath = "Members/SampCert.lean";
      rootModules = [ "SampCert" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [
        "InitStd"
        "Mathlib"
      ];
      axiomProfile = "standard";
      description = "AWS verified differential privacy (discrete Gaussian and Laplace random samplers).";
    }
    {
      label = "TensorLean";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "PtxSem";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/TensorLean/TensorLean";
      pin = "6d255d5dcb2ecf30fdbe3d6a91edb3d5ff33c6a2";
      subDir = "lean";
      targets = [
        "PtxSem"
        "PtxSemSemantics"
        "Frontend"
        "Spec"
        "Reconstruct"
        "ProofCore"
      ];
      driverRelPath = "Members/TensorLean.lean";
      rootModules = [
        "PtxSemSemantics"
        "Frontend"
        "Spec"
        "ProofCore"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [
        "InitStd"
        "Mathlib"
      ];
      axiomProfile = "standard";
      description = "NVIDIA PTX GPU kernel verification (race-freedom, termination, floating-point bounds).";
    }
    {
      label = "FormalConjectures";
      tier = "core";
      cohort = "v4.34.1";
      pkgName = "formal_conjectures";
      toolchain = "leanprover/lean4:v4.34.1";
      repoUrl = "https://github.com/google-deepmind/formal-conjectures";
      pin = "e7cc25ef7907e85531f9d50f775cf9f341359c46";
      subDir = null;
      targets = [
        "FormalConjecturesForMathlib"
        "FormalConjecturesUtil"
        "FormalConjectures"
      ];
      driverRelPath = "Members/FormalConjectures.lean";
      rootModules = [
        "FormalConjecturesForMathlib"
        "FormalConjecturesUtil"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "FormalConjecturesTest" ];
      catalogDeps = [
        "InitStd"
        "Mathlib"
      ];
      axiomProfile = "allow_sorry";
      description = "Google DeepMind open mathematical conjecture benchmark (sorryAx-isolated) + proved FormalConjecturesForMathlib.";
    }

    # ==========================================================================
    # Cohort 2: Lean v4.32.0 (`mathlib @ 81a5d257c8e4`)
    # ==========================================================================
    {
      label = "OpenAITenProofs";
      tier = "core";
      cohort = "v4.32.0";
      pkgName = "ten-proofs";
      toolchain = "leanprover/lean4:v4.32.0";
      repoUrl = "https://github.com/openai/ten-proofs";
      pin = "94bc0feb6a9ff12c7d31d6de640a725c9d43d2b6";
      subDir = null;
      targets = [ "All" ];
      driverRelPath = null;
      rootModules = [ "All" ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ "ComparatorChallenges" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "OpenAI's 10 Comparator-verified formal math & TCS breakthroughs.";
    }
    {
      label = "AlpogeJacobian";
      tier = "core";
      cohort = "v4.32.0";
      pkgName = "alpoge";
      toolchain = "leanprover/lean4:v4.32.0";
      repoUrl = "https://github.com/alerad/alpoge-lean";
      pin = "b8eec94711a9b73151929b78cbd7cb999a008590";
      subDir = null;
      targets = [ "Alpoge" ];
      driverRelPath = null;
      rootModules = [ "Alpoge" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Levent Alpoge's degree-7 polynomial counterexample to the Jacobian Conjecture (n >= 3).";
    }

    # ==========================================================================
    # Cohort 3: Lean v4.33.0-rc2 (`mathlib @ 51e6992efd06`)
    # ==========================================================================
    {
      label = "AnthropicZeta23";
      tier = "core";
      cohort = "v4.33.0-rc2";
      pkgName = "Zeta23";
      toolchain = "leanprover/lean4:v4.33.0-rc2";
      repoUrl = "https://github.com/anthropics/formal-math";
      pin = "6bb031d7ecd6f25331359cd20e5d4333f389da9b";
      subDir = "zeta23";
      targets = [
        "Zeta23"
        "ChallengeDeps"
        "Solution"
      ];
      driverRelPath = null;
      rootModules = [
        "Zeta23"
        "Solution"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "Challenge" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Alpoge-Furman + Anthropic proof that >2/3 of zeta and primitive Dirichlet L-function zeros are simple on the critical line.";
    }

    # ==========================================================================
    # Cohort 4: Lean v4.33.1 (`mathlib @ 0df444a360ea` + `AnthropicFLT @ db584cd6`)
    # ==========================================================================
    {
      label = "AnthropicFLT";
      tier = "full";
      cohort = "v4.33.1-flt";
      pkgName = "flt_e2e";
      toolchain = "leanprover/lean4:v4.33.1";
      repoUrl = "https://github.com/anthropics/fermats-last-theorem";
      pin = "6e837e75355538c7f80bab5b956861e86c4eacc2";
      subDir = null;
      targets = [ "FinalCheck" ];
      driverRelPath = null;
      rootModules = [ "FinalCheck" ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Anthropic complete 60,475-module Lean 4 formalization of Fermat's Last Theorem.";
    }
    {
      label = "AnthropicETH";
      tier = "full";
      cohort = "v4.33.1";
      pkgName = "eth";
      toolchain = "leanprover/lean4:v4.33.1";
      repoUrl = "https://github.com/anthropics/formal-math";
      pin = "6bb031d7ecd6f25331359cd20e5d4333f389da9b";
      subDir = "eth";
      targets = [
        "MainResults"
        "Solution"
      ];
      driverRelPath = null;
      rootModules = [
        "MainResults"
        "Solution"
      ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ "Challenge" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Anthropic deterministic subexponential #k-SAT Turing machine refuting the Exponential Time Hypothesis.";
    }
    {
      label = "AnthropicVPneVNP";
      tier = "full";
      cohort = "v4.33.1";
      pkgName = "vp-vnp";
      toolchain = "leanprover/lean4:v4.33.1";
      repoUrl = "https://github.com/anthropics/formal-math";
      pin = "6bb031d7ecd6f25331359cd20e5d4333f389da9b";
      subDir = "vp-vnp";
      targets = [
        "Statement"
        "Solution"
        "Paper"
      ];
      driverRelPath = null;
      rootModules = [
        "Statement"
        "Solution"
        "Paper"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "Challenge" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Anthropic super-polynomial algebraic circuit lower bounds separating VP from VNP over all fields.";
    }
    {
      label = "AlpogeExoticS4";
      tier = "full";
      cohort = "v4.33.1";
      pkgName = "ExoticFourSphere";
      toolchain = "leanprover/lean4:v4.33.1";
      repoUrl = "https://github.com/manolesc/ExoticFourSphere";
      pin = "5845c7a2c1838138f1b73a862cb7225736977f77";
      subDir = null;
      targets = [ "ExoticFourSphere" ];
      driverRelPath = null;
      rootModules = [ "ExoticFourSphere" ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Levent Alpoge & Claude disproof of the Smooth 4D Poincare Conjecture via monopole gauge theory.";
    }

    # ==========================================================================
    # Cohort 5: Lean v4.34.0-rc2 (`PrimeGaps186 @ bbcd1968`, PDE cohort `@ 85e3a25e`)
    # ==========================================================================
    {
      label = "OpenAIPrimeGaps186";
      tier = "core";
      cohort = "v4.34.0-rc2-primegaps";
      pkgName = "primeGaps186";
      toolchain = "leanprover/lean4:v4.34.0-rc2";
      repoUrl = "https://github.com/openai/PrimeGaps186";
      pin = "61340d0b74163003b32756bb16e91d9209a5e330";
      subDir = null;
      targets = [ "PrimeGaps186" ];
      driverRelPath = null;
      rootModules = [ "PrimeGaps186" ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ "Challenge" ];
      catalogDeps = [ ];
      axiomProfile = "custom_axioms";
      description = "OpenAI conditional bounded prime gaps (<= 186) showcasing 3 explicit custom axioms (Deligne Kl_3, FKM Kl_2, numerical input).";
    }
    {
      label = "OpenAINavierStokes";
      tier = "full";
      cohort = "v4.34.0-rc2";
      pkgName = "NavierStokesAndEuler";
      toolchain = "leanprover/lean4:v4.34.0-rc2";
      repoUrl = "https://github.com/openai/NavierStokesAndEuler";
      pin = "f9e8bc5b38b6e212696e8a30e3e91517af887bbd";
      subDir = null;
      targets = [
        "NavierStokes"
        "Euler"
      ];
      driverRelPath = null;
      rootModules = [
        "NavierStokes"
        "Euler"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "ComparatorChallenges" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "OpenAI finite-time blowup for forced 3D Navier-Stokes and unforced 3D Euler.";
    }
    {
      label = "AlpogeEulerBlowup";
      tier = "full";
      cohort = "v4.34.0-rc2";
      pkgName = "TorusEuler";
      toolchain = "leanprover/lean4:v4.34.0-rc2";
      repoUrl = "https://github.com/mcoiculescu/EulerBlowupPublic";
      pin = "fd3a1588967810b9abe42a1dcf46ee662d6434e2";
      subDir = "formalization/lean";
      targets = [ "TorusEuler" ];
      driverRelPath = null;
      rootModules = [ "TorusEuler" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Alpoge-Buckmaster-Coiculescu unconditional unforced 3D incompressible Euler singularity on T^3.";
    }

    # ==========================================================================
    # Cohort 6: Lean v4.35.0-rc4 (`DMCryptids`, multi-axiom-tier showcase)
    # ==========================================================================
    {
      label = "DMCryptids";
      tier = "core";
      cohort = "v4.35.0-rc4";
      pkgName = "Cryptids";
      toolchain = "leanprover/lean4:v4.35.0-rc4";
      repoUrl = "https://github.com/google-deepmind/cryptids";
      pin = "b4d84c3c5a9561a5b5eaac611262014a367e8446";
      subDir = null;
      targets = [
        "Cryptids"
        "BusyBeaver"
      ];
      driverRelPath = null;
      rootModules = [
        "Cryptids"
        "BusyBeaver"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [
        "Challenge"
        "BusyBeaverChallenge"
      ];
      catalogDeps = [ ];
      axiomProfile = "pure_constructive_classical";
      description = "Google DeepMind Turing-machine halting equivalences (RH, Goldbach, ZF, PA consistency, BB(6)) across [], constructive, and classical axiom tiers.";
    }

    # ==========================================================================
    # Cohort 7: Lean v4.35.0 (`mathlib @ 56a005855ea1`, post-`structure Decidable`)
    # ==========================================================================
    {
      label = "LeanVirtio";
      tier = "smoke";
      cohort = "v4.35.0";
      pkgName = "lean_virtio";
      toolchain = "leanprover/lean4:v4.35.0";
      repoUrl = "https://github.com/google/lean-virtio";
      pin = "8fdd4f032a61c39f4c3c96bf8f6560c6160af4b8";
      subDir = null;
      targets = [ "LeanVirtio" ];
      driverRelPath = null;
      rootModules = [ "LeanVirtio" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Google zero-dependency OASIS VIRTIO 1.4 hardware/driver spec and RC11 weak-memory model.";
    }
    {
      label = "AlpogeGrhCompact";
      tier = "core";
      cohort = "v4.35.0";
      pkgName = "GRH";
      toolchain = "leanprover/lean4:v4.35.0";
      repoUrl = "https://github.com/lsernau/grh-lean";
      pin = "72fead102f663d5c7a407964a13dc0cf9d977207";
      subDir = "grh-compact";
      targets = [
        "Lib"
        "New"
        "Main"
      ];
      driverRelPath = null;
      rootModules = [
        "Statements"
        "Main"
      ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ "Challenge" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Condensed ~76k-LoC Anthropic edition (Sernau et al. after Alpoge) of the Riemann Hypothesis and Dirichlet GRH.";
    }
    {
      label = "SchoenfeldRH";
      tier = "core";
      cohort = "v4.35.0";
      pkgName = "SchoenfeldRH";
      toolchain = "leanprover/lean4:v4.35.0";
      repoUrl = "https://github.com/AndrewVSutherland/schoenfeld-rh-lean";
      pin = "0e52d7b1a83fb548f6395546828a923a2e3d9627";
      subDir = null;
      targets = [ "SchoenfeldRH" ];
      driverRelPath = null;
      rootModules = [ "SchoenfeldRH" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [
        "Challenge"
        "Harness"
      ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Andrew Sutherland formalization of Schoenfeld's explicit Chebyshev psi prime-counting equivalence for RH.";
    }
    {
      label = "DMQuantum";
      tier = "core";
      cohort = "v4.35.0";
      pkgName = "formal-quantum-computation";
      toolchain = "leanprover/lean4:v4.35.0";
      repoUrl = "https://github.com/google-deepmind/formal-quantum-computation";
      pin = "489edc7039aa4cdded53724b39ea90e33d2c88b4";
      subDir = null;
      targets = [ "QuantumComputation" ];
      driverRelPath = null;
      rootModules = [ "QuantumComputation" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "QuantumComputationSpecs" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Google DeepMind verified quantum circuits, Quantum Hoare Logic, and quantum algorithms.";
    }
    {
      label = "DMCodeVerification";
      tier = "full";
      cohort = "v4.35.0";
      pkgName = "crypto-verification";
      toolchain = "leanprover/lean4:v4.35.0";
      repoUrl = "https://github.com/google-deepmind/code-verification";
      pin = "72cffaefbd014bdc9dea1765251eb851cf02914a";
      subDir = null;
      targets = [
        "DyLeanLemmas"
        "Symbolic"
        "Computational"
        "LibsignalSpqrV1Spec"
      ];
      driverRelPath = null;
      rootModules = [
        "DyLeanLemmas"
        "Symbolic"
        "Computational"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "GeneratedLean" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Google DeepMind pure-Lean Dolev-Yao & computational cryptographic verification stack for Signal (libsignal/SPQR).";
    }

    # ==========================================================================
    # Cohort 8: Lean v4.36.0 (`mathlib @ fc4f59e577fe`, 98-role Shape 16 join)
    # ==========================================================================
    {
      label = "CedarSpec";
      tier = "core";
      cohort = "v4.36.0";
      pkgName = "Cedar";
      toolchain = "leanprover/lean4:v4.36.0";
      repoUrl = "https://github.com/cedar-policy/cedar-spec";
      pin = "b182068fb59ab06789b565e177156b7abceeafce";
      subDir = "cedar-lean";
      targets = [
        "Cedar"
        "SymCC"
      ];
      driverRelPath = null;
      rootModules = [
        "Cedar"
        "SymCC"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [
        "DiffTest"
        "UnitTest"
        "SymTest"
      ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Zero-Mathlib AWS Cedar authorization policy evaluator, validator, and symbolic compiler soundness proofs.";
    }
    {
      label = "Lean4Lean";
      tier = "full";
      cohort = "v4.36.0";
      pkgName = "lean4lean";
      toolchain = "leanprover/lean4:v4.36.0";
      repoUrl = "https://github.com/digama0/lean4lean";
      pin = "d0d21c1f65677ea6b6cbf302e3c5f4b5d55c1436";
      subDir = null;
      targets = [
        "Lean4Lean"
        "Lean4Lean.Theory"
        "Lean4Lean.Verify"
      ];
      driverRelPath = null;
      rootModules = [ "Lean4Lean" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [
        "Lean4Lean.Tests"
        "Lean4Lean.Experimental"
      ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Zero-Mathlib mechanized Lean 4 typechecker and metatheory in Lean 4.";
    }
    {
      label = "ArkLib";
      tier = "core";
      cohort = "v4.36.0";
      pkgName = "Arklib";
      toolchain = "leanprover/lean4:v4.36.0";
      repoUrl = "https://github.com/Verified-zkEVM/ArkLib";
      pin = "deda46959a269473aa40b40a587028b86041a274";
      subDir = null;
      targets = [ "ArkLib" ];
      driverRelPath = null;
      rootModules = [ "ArkLib" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "ArkLibTest" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Formally verified arguments of knowledge (SNARKs, IOPs, sum-check, Fiat-Shamir, FRI/WHIR) over VCVio + CompPoly + CSLib.";
    }
    {
      label = "ImperialFLT";
      tier = "full";
      cohort = "v4.36.0";
      pkgName = "FLT";
      toolchain = "leanprover/lean4:v4.36.0";
      repoUrl = "https://github.com/ImperialCollegeLondon/FLT";
      pin = "c507a322670425d83dfe50d92647a4a3a6e35812";
      subDir = null;
      targets = [ "FLT" ];
      driverRelPath = null;
      rootModules = [ "FLT" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ "FLTTest" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Imperial College London modular Fermat's Last Theorem & arithmetic geometry library.";
    }
    {
      label = "PNTPlus";
      tier = "full";
      cohort = "v4.36.0";
      pkgName = "PrimeNumberTheoremAnd";
      toolchain = "leanprover/lean4:v4.36.0";
      repoUrl = "https://github.com/AlexKontorovich/PrimeNumberTheoremAnd";
      pin = "471f10c8164d59ed782680c5cd5d884e632e43c9";
      subDir = null;
      targets = [ "PrimeNumberTheoremAnd" ];
      driverRelPath = null;
      rootModules = [ "PrimeNumberTheoremAnd" ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [ ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Kontorovich & Tao strong Prime Number Theorem and explicit complex-analytic bounds (with LeanCert + PrimeCert).";
    }
    {
      label = "AxiomCFSG";
      tier = "full";
      cohort = "v4.36.0";
      pkgName = "cfsg";
      toolchain = "leanprover/lean4:v4.36.0";
      repoUrl = "https://github.com/AxiomMath/CFSG";
      pin = "b74053fde8c09f763d5537cedc5270ef8a8676b0";
      subDir = null;
      targets = [ "CFSGWithCertificates" ];
      driverRelPath = null;
      rootModules = [ "CFSGWithCertificates" ];
      discoverBuiltModules = false;
      excludeModulePrefixes = [ "Comparator" ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Axiom Math complete sorry-free Classification of Finite Simple Groups over Mathlib + TauCeti.";
    }

    # ==========================================================================
    # Cohort 9: Lean v4.37.0 (Zero-Mathlib external kernel consistency flagship)
    # ==========================================================================
    {
      label = "ConLeche";
      tier = "smoke";
      cohort = "v4.37.0";
      pkgName = "con-leche";
      toolchain = "leanprover/lean4:v4.37.0";
      repoUrl = "https://github.com/leanprover/con-leche";
      pin = "61dd3abd7ed891256ca75f5033a3653f2f3d0179";
      subDir = null;
      targets = [
        "ConLecheBase"
        "ConLecheModel"
        "ConLecheCaps"
        "ConLecheComplete"
      ];
      driverRelPath = null;
      rootModules = [
        "ConLeche"
        "ConLeche.MainTheorem"
        "ConLeche.Complete"
      ];
      discoverBuiltModules = true;
      excludeModulePrefixes = [
        "ConLeche.Challenge"
        "ConLecheTests"
      ];
      catalogDeps = [ ];
      axiomProfile = "standard";
      description = "Official leanprover external Lean 4 kernel checker with mechanized consistency proof (no_proof_of_False).";
    }
  ];

  # Evaluation-time invariant checks matching `Ix.Catalog` v3 (`CatalogCmd.lean`):
  # unique filename-safe bare labels and strict topological `dep < idx` order.
  validateRoster =
    name: members:
    let
      labels = builtins.map (m: m.label) members;
      indexOf =
        lbl:
        let
          hits = lib.lists.
            findSingle (x: x.lbl == lbl) null null (
              lib.imap0 (i: l: {
                inherit i;
                lbl = l;
              }) labels
            );
        in
        if hits == null then
          throw "TruthLib (${name}): unknown catalog dependency '${lbl}'"
        else
          hits.i;

      checked = lib.imap0 (
        idx: m:
        let
          validStem = builtins.match "^[A-Za-z0-9_-]+$" m.label != null;
          depIndices = builtins.map (
            depLbl:
            let
              dIdx = indexOf depLbl;
            in
            if dIdx < idx then
              dIdx
            else
              throw "TruthLib (${name}): member '${m.label}' (index ${toString idx}) depends on '${depLbl}' (index ${toString dIdx}), violating strict topo order (dep < idx)"
          ) m.catalogDeps;
        in
        if !validStem then
          throw "TruthLib (${name}): invalid member label '${m.label}'"
        else
          m // { inherit idx depIndices; }
      ) members;
    in
    if builtins.length (lib.unique labels) != builtins.length labels then
      throw "TruthLib (${name}): duplicate member labels detected"
    else
      checked;

  filterTier =
    allowedTiers:
    let
      selected = builtins.filter (m: builtins.elem m.tier allowedTiers) allMembers;
      selectedLabels = builtins.map (m: m.label) selected;
    in
    builtins.map (
      m:
      m
      // {
        catalogDeps = builtins.filter (d: builtins.elem d selectedLabels) m.catalogDeps;
      }
    ) selected;

  smokeMembers = validateRoster "smoke" (filterTier [ "smoke" ]);
  coreMembers = validateRoster "core" (
    filterTier [
      "smoke"
      "core"
    ]
  );
  fullMembers = validateRoster "full" (
    filterTier [
      "smoke"
      "core"
      "full"
    ]
  );
in
{
  inherit
    allMembers
    validateRoster
    smokeMembers
    coreMembers
    fullMembers
    ;
}
