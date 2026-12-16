# Per-dependency Nix + Lake builder for TruthLib cohorts.
#
# Built on `argumentcomputer/lean4-nix` toolchains, with four TruthLib-specific
# guarantees for large heterogeneous Lean 4 corpora:
# 1. Every Git entry in a cohort's `lake-manifest.json` compiles in its own
#    isolated Nix derivation (`truthlib-dep-<cohort>-<pkg>`), mounting only its
#    own declared dependency closure into `.lake/packages/`.
# 2. Subdirectory packages (`subDir != null`, e.g. `CertiFRI` `Proofs/`,
#    `anthropics/formal-math` subprojects, `cedar-spec` `cedar-lean/`,
#    `grh-lean` `grh-compact/`) preserve their full parent repository checkout
#    and `cd` into `subDir`, so relative `type = "path"` siblings (`..`,
#    `arm64-semantics/`, etc.) resolve hermetically.
# 3. Zero-dependency packages without a committed `lake-manifest.json` and
#    guillemet package names (`«doc-gen4»` <-> `doc-gen4`) resolve cleanly.
# 4. `LAKE_NO_CACHE=true` + `--no-cache` disables runtime GitHub/Reservoir cache
#    downloads inside Nix sandboxes, and built-in `depOverride`s neutralize
#    `ProofWidgets4`'s `npm` hook (its `widget/js/*.js` bundles are committed in
#    git) and `lean-cvc5`'s zip download (pre-fetched via `pkgs.fetchurl`).
{
  pkgs,
}:
let
  inherit (pkgs) lib stdenv;
  inherit (stdenv.hostPlatform) system;

  stripGuillemets = s: lib.removePrefix "«" (lib.removeSuffix "»" s);

  sanitizeDrvName =
    s:
    builtins.replaceStrings
      [ "«" "»" "/" "_" "." ]
      [ "" "" "-" "-" "-" ]
      s;

  # Hermetic static cvc5 archive required by `abdoo8080/lean-cvc5` (`TensorLean`).
  cvc5StaticArchive =
    let
      spec =
        {
          x86_64-linux = {
            target = "Linux-x86_64-static";
            hash = "sha256-xYIUt5fB8naSDgnYc5d+zW5+ySmwigwe/l2wvR5o/bI=";
          };
          aarch64-linux = {
            target = "Linux-arm64-static";
            hash = "sha256-SLqaEiwvKytmwWcLSgyVfz2SsAFKcz2BushA/XaQQaQ=";
          };
        }
        .${system} or (throw "TruthLib: cvc5 static archive unsupported on ${system}");
    in
    {
      inherit (spec) target;
      zip = pkgs.fetchurl {
        url = "https://github.com/abdoo8080/cvc5/releases/download/cvc5-1.3.2/cvc5-${spec.target}.zip";
        inherit (spec) hash;
      };
    };

  # Read `lake-manifest.json` if present; zero-dependency repos without a
  # committed manifest evaluate to an empty v1.1.0 package list.
  readManifestOrEmpty =
    manifestPath:
    if builtins.pathExists manifestPath then
      lib.importJSON manifestPath
    else
      {
        version = "1.1.0";
        packagesDir = ".lake/packages";
        packages = [ ];
      };

  gitPackagesOf =
    manifest: builtins.filter (p: (p.type or "git") == "git") (manifest.packages or [ ]);

  # Built-in hermeticity overrides applied automatically to known ecosystem deps.
  defaultDepOverrides = {
    proofwidgets = {
      # `widget/js/*.js` is already committed in `ProofWidgets4` git trees;
      # detaching `widgetJsAll` guarantees `lake build` never shells out to `npm`.
      preBuild = ''
        if [ -f lakefile.lean ]; then
          substituteInPlace lakefile.lean \
            --replace-quiet 'needs := #[widgetJsAll]' 'needs := #[]'
        fi
      '';
    };

    cvc5 = {
      extraBuildInputs = [
        pkgs.unzip
      ];
      preBuild = ''
        cp ${cvc5StaticArchive.zip} "cvc5-${cvc5StaticArchive.target}.zip"
        chmod +w lakefile.lean
        substituteInPlace lakefile.lean \
          --replace-quiet 'download url zipPath' 'pure ()' \
          --replace-quiet '"-stdlib=libc++",' ""
      '';
    };

    CompPoly = {
      preBuild = ''
        for f in lakefile.toml lakefile.lean; do
          if [ -f "$f" ]; then
            chmod +w "$f"
            substituteInPlace "$f" \
              --replace-quiet 'fixedToolchain = true' 'fixedToolchain = false' \
              --replace-quiet 'fixedToolchain := true' 'fixedToolchain := false' \
              --replace-quiet 'preferReleaseBuild = true' 'preferReleaseBuild = false' \
              --replace-quiet 'preferReleaseBuild := true' 'preferReleaseBuild := false'
          fi
        done
      '';
    };
  };

  # Build a single Lake package derivation against prebuilt Nix dependency
  # derivations (`deps`: attrset mapping manifest dep name -> derivation).
  mkLakePackageDrv =
    {
      cohortTag,
      lean,
      name,
      repoSrc,
      subDir ? null,
      deps ? { },
      targets ? [ ],
      extraLeanArgs ? [ ],
      extraBuildInputs ? [ ],
      preBuild ? "",
      postBuild ? "",
    }:
    let
      pkgRoot = if subDir != null then "${repoSrc}/${subDir}" else "${repoSrc}";
      upstreamManifest = readManifestOrEmpty "${pkgRoot}/lake-manifest.json";

      # Rewrite only external `git` dependencies to `.lake/packages/<name>`,
      # leaving any in-tree `type = "path"` subpackages (`..`, `arm64-semantics`)
      # untouched at their relative locations inside `repoSrc`.
      overrideManifest = upstreamManifest // {
        packages = builtins.map (
          entry:
          if (entry.type or "git") == "git" then
            {
              inherit (entry) name;
              inherited = entry.inherited or false;
              type = "path";
              dir = ".lake/packages/${entry.name}";
            }
          else
            entry
        ) (upstreamManifest.packages or [ ]);
      };
      overrideManifestJson = pkgs.writers.writeJSON "${sanitizeDrvName name}-overrides.json" overrideManifest;

      targetArgs = lib.optionalString (targets != [ ]) (" " + lib.escapeShellArgs targets);
      leanArgFlags = lib.optionalString (extraLeanArgs != [ ]) (
        " " + lib.escapeShellArgs (builtins.map (a: "--leanArgs=${a}") extraLeanArgs)
      );
    in
    stdenv.mkDerivation {
      pname = "truthlib-dep-${sanitizeDrvName cohortTag}-${sanitizeDrvName name}";
      version = cohortTag;
      src = repoSrc;

      buildInputs = [
        pkgs.rsync
        pkgs.git
        lean
      ] ++ extraBuildInputs;

      LAKE_NO_CACHE = "true";

      configurePhase = ''
        runHook preConfigure
        chmod -R +w .
        ${lib.optionalString (subDir != null) ''
          cd ${lib.escapeShellArg subDir}
        ''}
        mkdir -p .lake/packages
        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (
            depName: depDrv:
            let
              bare = stripGuillemets depName;
            in
            ''
              cp -rs "${depDrv}" ".lake/packages/${depName}"
              if [ -d "${depDrv}/.lake/config" ]; then
                chmod -R +w ".lake/packages/${depName}/.lake"
                rm -rf ".lake/packages/${depName}/.lake"/*
                cp -rP --no-preserve=mode "${depDrv}/.lake"/* ".lake/packages/${depName}/.lake/"
              fi
              ${lib.optionalString (bare != depName) ''
                if [ ! -e ".lake/packages/${bare}" ]; then
                  ln -s "${depName}" ".lake/packages/${bare}"
                fi
              ''}
            ''
          ) deps
        )}
        rm -f .lake/package-overrides.json
        ln -s ${overrideManifestJson} .lake/package-overrides.json
        runHook postConfigure
      '';

      buildPhase = ''
        runHook preBuild
        ${preBuild}
        lake build --no-cache${leanArgFlags}${targetArgs}
        ${postBuild}
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p "$out"
        rsync -a --exclude=".lake" --exclude=".git" ./ "$out/"
        cp -rP .lake "$out/"
        runHook postInstall
      '';
    };

  # Given a cohort directory (`lean-toolchain` + `lake-manifest.json`), produce:
  # - `lean`: the cohort's patched Lean toolchain derivation
  # - `deps`: attrset `{ <pkgName> = <derivation>; }` for every package in
  #   `lake-manifest.json`
  # - `closureOf pkgName`: ordered list of `[ deps.<pkgName> ...transitiveDeps ]`
  #   whose `.lake/build/lib/lean` directories form a complete `LEAN_PATH`.
  buildCohort =
    {
      cohortTag,
      lean,
      manifestFile,
      depOverrides ? { },
    }:
    let
      manifest = lib.importJSON manifestFile;
      packages = gitPackagesOf manifest;
      mergedOverrides = lib.recursiveUpdate defaultDepOverrides depOverrides;

      # Lazy per-package git fetch (`builtins.fetchGit` is only forced when a
      # package or one of its consumers is evaluated/built).
      repoFetches = builtins.listToAttrs (
        builtins.map (info: {
          name = stripGuillemets info.name;
          value = {
            inherit info;
            repo = builtins.fetchGit {
              inherit (info) url rev;
              shallow = true;
            };
          };
        }) packages
      );

       lookupEntry =
        rawName:
        let
          key = stripGuillemets rawName;
        in
        repoFetches.${key}
          or (throw "TruthLib (${cohortTag}): dependency '${rawName}' (normalized '${key}') missing from ${toString manifestFile}");

      directDepNamesOf =
        rawName:
        let
          entry = lookupEntry rawName;
          sub = entry.info.subDir or null;
          pkgRoot = if sub != null then "${entry.repo}/${sub}" else "${entry.repo}";
          m = readManifestOrEmpty "${pkgRoot}/lake-manifest.json";
        in
        builtins.map (p: p.name) (gitPackagesOf m);

      drvsByBareName = builtins.mapAttrs (
        bareName: entry:
        let
          ovr = mergedOverrides.${bareName} or mergedOverrides.${entry.info.name} or { };
          directNames = directDepNamesOf bareName;
          depAttrSet = builtins.listToAttrs (
            builtins.map (depRaw: {
              name = depRaw;
              value = drvsByBareName.${stripGuillemets depRaw};
            }) directNames
          );
        in
        mkLakePackageDrv {
          inherit cohortTag lean;
          inherit (entry.info) name;
          repoSrc = entry.repo;
          subDir = entry.info.subDir or null;
          deps = depAttrSet;
          targets = ovr.targets or [ ];
          extraLeanArgs = ovr.extraLeanArgs or [ ];
          extraBuildInputs = ovr.extraBuildInputs or [ ];
          preBuild = ovr.preBuild or "";
          postBuild = ovr.postBuild or "";
        }
      ) repoFetches;

      # Compute deduplicated transitive derivation closure `[ rootDrv dep1Drv ... ]`
      # for `LEAN_PATH` assembly without copying `.olean` artifacts.
      closureNamesOf =
        let
          go =
            seen: queue:
            if queue == [ ] then
              seen
            else
              let
                head = stripGuillemets (builtins.head queue);
                rest = builtins.tail queue;
              in
              if builtins.elem head seen then
                go seen rest
              else
                go (seen ++ [ head ]) (rest ++ directDepNamesOf head);
        in
        rootName: go [ ] [ rootName ];

      closureOf =
        rootName: builtins.map (n: drvsByBareName.${n}) (closureNamesOf rootName);
    in
    {
      inherit
        cohortTag
        lean
        manifestFile
        ;
      deps = drvsByBareName;
      getDep = rawName: drvsByBareName.${stripGuillemets rawName};
      inherit closureNamesOf closureOf;
    };
in
{
  inherit
    stripGuillemets
    sanitizeDrvName
    mkLakePackageDrv
    buildCohort
    ;
}
