{
  description = "TruthLib 0.1 — Hermetic Nix + Lake Lean 4 Catalog Builder backed by Ix";

  nixConfig = {
    extra-substituters = [
      "https://argumentcomputer.cachix.org"
    ];
    extra-trusted-public-keys = [
      "argumentcomputer.cachix.org-1:ovhbTx1V56BYDerOWInQvXKXl68LlhNwEA+n7EWk1m4="
    ];
  };

  inputs = {
    # Tracks `origin/jcb/ixcc`; advance with `nix flake update ix` as `jcb/ixcc` moves.
    ix.url = "github:argumentcomputer/ix/jcb/ixcc";

    # Reuse `ix`'s exact `lean4-nix`, `nixpkgs`, and `flake-parts` pins for binary cache hits.
    lean4-nix.follows = "ix/lean4-nix";
    nixpkgs.follows = "ix/nixpkgs";
    flake-parts.follows = "ix/flake-parts";
  };

  outputs =
    inputs@{
      self,
      ix,
      lean4-nix,
      flake-parts,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "aarch64-linux"
        "x86_64-linux"
      ];

      perSystem =
        {
          system,
          pkgs,
          lib,
          ...
        }:
        let
          ixCLI = ix.packages.${system}.ix;
          ixckCLI = ix.packages.${system}.ixck;

          toolchainsLib = import ./nix/toolchains.nix {
            inherit pkgs lean4-nix;
          };
          lakeLib = import ./nix/lake.nix {
            inherit pkgs;
          };
          exportersLib = import ./nix/exporters.nix {
            inherit pkgs toolchainsLib;
            ixSrc = ix;
          };
          piecesLib = import ./nix/pieces.nix {
            inherit
              pkgs
              toolchainsLib
              exportersLib
              ;
            ix = ixCLI;
            ixToolchainTag = "v4.34.1";
          };
          rosterLib = import ./nix/roster.nix {
            inherit lib;
          };
          catalogLib = import ./nix/catalog.nix {
            inherit pkgs toolchainsLib;
            ix = ixCLI;
          };
          proveLib = import ./nix/prove.nix {
            inherit
              pkgs
              rosterLib
              catalogLib
              toolchainsLib
              ;
            ix = ixCLI;
          };

          # Map each cohort identifier to its Lake workspace directory.
          cohortDirs = {
            "v4.34.1" = ./.;
            "v4.32.0" = ./cohorts/v4.32.0;
            "v4.33.0-rc2" = ./cohorts/v4.33.0-rc2;
            "v4.33.1" = ./cohorts/v4.33.1;
            "v4.33.1-flt" = ./cohorts/v4.33.1-flt;
            "v4.34.0-rc2" = ./cohorts/v4.34.0-rc2;
            "v4.34.0-rc2-primegaps" = ./cohorts/v4.34.0-rc2-primegaps;
            "v4.35.0-rc4" = ./cohorts/v4.35.0-rc4;
            "v4.35.0" = ./cohorts/v4.35.0;
            "v4.36.0" = ./cohorts/v4.36.0;
            "v4.37.0" = ./cohorts/v4.37.0;
          };

          # Forward each member's explicit `targets` list (so Palomar/benchmark
          # `Challenge.lean` / `ComparatorChallenges` targets are skipped cleanly).
          cohortOverridesFor =
            cohortName:
            builtins.listToAttrs (
              builtins.map (m: {
                name = m.pkgName;
                value = lib.optionalAttrs (m.targets != [ ]) {
                  inherit (m) targets;
                };
              }) (builtins.filter (m: m.cohort == cohortName && m.pkgName != null) rosterLib.allMembers)
            );

          cohorts = builtins.mapAttrs (
            cohortName: dir:
            let
              lean = toolchainsLib.fromToolchainFile (dir + "/lean-toolchain");
            in
            lakeLib.buildCohort {
              cohortTag = cohortName;
              inherit lean;
              manifestFile = dir + "/lake-manifest.json";
              depOverrides = cohortOverridesFor cohortName;
            }
          ) cohortDirs;

          # Per-member `.ixe` piece derivations (`truthlib-piece-<Label>`).
          # Using `pkgs.writeText` for `driverFile` decouples each native piece's
          # derivation hash from unrelated edits elsewhere in `${self.outPath}`.
          piecesByLabel = builtins.listToAttrs (
            builtins.map (
              m:
              let
                c = cohorts.${m.cohort};
                closureDrvs = if m.pkgName == null then [ ] else c.closureOf m.pkgName;
                driverFile =
                  if (m.driverRelPath or null) == null then
                    null
                  else
                    pkgs.writeText "${m.label}.driver.lean" (builtins.readFile (./. + "/${m.driverRelPath}"));
              in
              {
                name = m.label;
                value = piecesLib.mkMemberPiece {
                  inherit (m)
                    label
                    toolchain
                    pin
                    rootModules
                    discoverBuiltModules
                    excludeModulePrefixes
                    ;
                  inherit (c) lean;
                  inherit closureDrvs driverFile;
                };
              }
            ) rosterLib.allMembers
          );

          catalogSmoke = catalogLib.mkCatalog {
            pname = "truthlib-catalog-smoke";
            catalogDirName = "truthlib-0.1-smoke.ixc";
            members = rosterLib.smokeMembers;
            inherit piecesByLabel;
          };

          catalogCore = catalogLib.mkCatalog {
            pname = "truthlib-catalog-core";
            catalogDirName = "truthlib-0.1-core.ixc";
            members = rosterLib.coreMembers;
            inherit piecesByLabel;
          };

          catalogFull = catalogLib.mkCatalog {
            pname = "truthlib-catalog-full";
            catalogDirName = "truthlib-0.1.ixc";
            members = rosterLib.fullMembers;
            inherit piecesByLabel;
          };

          # Expose individual `.ixe` pieces as `nix build .#piece-<Label>`.
          piecePackages = lib.mapAttrs' (
            label: drv: lib.nameValuePair "piece-${label}" drv
          ) piecesByLabel;

          # Expose individual Lake dependency derivations as `nix build .#dep-<cohort>-<pkg>`.
          depPackages = lib.foldl' (acc: cohortName:
            let
              c = cohorts.${cohortName};
              cSlug = lakeLib.sanitizeDrvName cohortName;
            in
            acc
            // lib.mapAttrs' (
              pkgName: drv:
              lib.nameValuePair "dep-${cSlug}-${lakeLib.sanitizeDrvName pkgName}" drv
            ) c.deps
          ) { } (builtins.attrNames cohorts);

          spineLean = toolchainsLib.fromToolchain "v4.34.1";
        in
        {
          packages =
            {
              default = catalogCore;
              catalog = catalogCore;
              catalog-smoke = catalogSmoke;
              catalog-core = catalogCore;
              catalog-full = catalogFull;
              inspect-roster = proveLib.inspectRoster;
              prove-catalog = proveLib.proveCatalog;
            }
            // piecePackages
            // depPackages;

          apps = {
            inspect-roster = {
              type = "app";
              program = "${proveLib.inspectRoster}/bin/truthlib-inspect";
              meta.description = "Inspect TruthLib 0.1 member tiers and topological ix catalog assemble flags";
            };
            prove-catalog = {
              type = "app";
              program = "${proveLib.proveCatalog}/bin/truthlib-prove";
              meta.description = "Shard, prove (with shard-proof cache), and aggregate a TruthLib .ixc catalog";
            };
          };

          devShells.default = pkgs.mkShell {
            packages = [
              ixCLI
              ixckCLI
              spineLean
              proveLib.inspectRoster
              proveLib.proveCatalog
              pkgs.jq
              pkgs.zstd
              pkgs.b3sum
              pkgs.git
              pkgs.rsync
            ];
          };

          formatter = pkgs.nixfmt-tree;
        };
    };
}
