# Builds self-contained, role-bound `.ixe` pieces (`storage = .fat`) for each
# TruthLib catalog member and runs `ix check kernel` (`IxCK`) admission checks.
#
# - Same-toolchain (`v4.34.1`, matching `ix`): `mkNativePiece` runs
#   `ix compile --no-build` directly over a read-only `LEAN_PATH` pointing into
#   prebuilt Nix store `.olean` closures (zero `.olean` file copies), preserving
#   full Segment 4-5 nominal metadata.
# - Cross-toolchain (`v4.27`..`v4.37`): `mkExportedPiece` streams patched
#   `lean4export` NDJSON 3.1.0 into `ix dev compile-export --certificates`,
#   binding that toolchain's native role table (`E8 03`).
{
  pkgs,
  ix,
  ixToolchainTag ? "v4.34.1",
  toolchainsLib,
  exportersLib,
}:
let
  inherit (pkgs) lib stdenv;

  # Shell helper that converts `Foo/Bar/Baz.olean` under `$1` into Lean module
  # names (`Foo.Bar.Baz`, wrapping non-identifier segments in `«...»`) and drops
  # any prefix listed in `excludePrefixes`.
  discoverModulesScript =
    excludePrefixes:
    let
      excludeRegex =
        if excludePrefixes == [ ] then
          ""
        else
          "^(" + builtins.concatStringsSep "|" (builtins.map lib.escapeRegex excludePrefixes) + ")($|\\.)";
    in
    ''
      discover_pkg_modules() {
        local pkg_drv="$1"
        local olean_root=""
        if [ -d "$pkg_drv/.lake/build/lib/lean" ]; then
          olean_root="$pkg_drv/.lake/build/lib/lean"
        elif [ -d "$pkg_drv/.lake/build/lib" ]; then
          olean_root="$pkg_drv/.lake/build/lib"
        else
          echo "error: no .lake/build/lib[/lean] directory in $pkg_drv" >&2
          exit 1
        fi

        (
          cd "$olean_root"
          find . -type f -name '*.olean' | LC_ALL=C sort | sed 's|^\./||; s|\.olean$||' | awk -F'/' '
            {
              out = ""
              for (i = 1; i <= NF; i++) {
                seg = $i
                if (seg !~ /^[A-Za-z_][A-Za-z0-9_'\'''']*$/ && seg !~ /^«.*»$/) {
                  seg = "«" seg "»"
                }
                out = (i == 1) ? seg : (out "." seg)
              }
              print out
            }
          '
        ) ${
          lib.optionalString (excludeRegex != "") "| grep -Ev ${lib.escapeShellArg excludeRegex} || true"
        }
      }
    '';

  # Assemble a colon-separated `LEAN_PATH` over a list of prebuilt Lake package
  # derivations (`closureDrvs`) without copying `.olean` files.
  mkLeanPathExpr =
    closureDrvs:
    lib.concatStringsSep ":" (
      builtins.map (d: "${d}/.lake/build/lib/lean:${d}/.lake/build/lib") closureDrvs
    );

  mkNativePiece =
    {
      label,
      toolchain,
      pin,
      lean,
      closureDrvs ? [ ],
      driverFile ? null,
      rootModules ? [ ],
      discoverBuiltModules ? (closureDrvs != [ ] && rootModules == [ ]),
      excludeModulePrefixes ? [ ],
      workers ? 0,
      runKernelCheck ? true,
    }:
    let
      primaryDrv = if closureDrvs == [ ] then null else builtins.head closureDrvs;
      leanPath = mkLeanPathExpr closureDrvs;
      workerFlag = lib.optionalString (workers > 0) " --workers ${toString workers}";
    in
    stdenv.mkDerivation {
      pname = "truthlib-piece-${label}";
      version = toolchainsLib.parseTag toolchain;
      dontUnpack = true;

      nativeBuildInputs = [
        ix
        lean
        pkgs.jq
        pkgs.gawk
        pkgs.gnused
      ];

      buildPhase = ''
        runHook preBuild
        mkdir -p "$TMPDIR/driver" "$out"

        ${discoverModulesScript excludeModulePrefixes}

        driver="$TMPDIR/driver/${label}.lean"
        : > "$driver"

        ${
          if driverFile != null then
            ''
              cp ${driverFile} "$driver"
            ''
          else
            ""
        }

        ${lib.concatMapStringsSep "\n" (m: ''
          printf 'import %s\n' ${lib.escapeShellArg m} >> "$driver"
        '') rootModules}

        ${lib.optionalString (discoverBuiltModules && primaryDrv != null) ''
          while IFS= read -r mod; do
            [ -n "$mod" ] || continue
            printf 'import %s\n' "$mod" >> "$driver"
          done < <(discover_pkg_modules ${lib.escapeShellArg (toString primaryDrv)})
        ''}

        awk '!seen[$0]++' "$driver" > "$driver.dedup" && mv "$driver.dedup" "$driver"
        if [ ! -s "$driver" ]; then
          echo "error: empty import driver generated for ${label}" >&2
          exit 1
        fi
        cp "$driver" "$out/${label}.driver.lean"

        export LEAN_PATH="${leanPath}${lib.optionalString (leanPath != "") ":"}${lean}/lib/lean"

        ix compile "$driver" \
          --no-build \
          --out "$out/${label}.ixe" \
          --json${workerFlag} | tee "$out/compile.json"

        test -s "$out/${label}.ixe"

        ${lib.optionalString runKernelCheck ''
          ix check kernel "$out/${label}.ixe" | tee "$out/ixck.log"
        ''}
        runHook postBuild
      '';

      passthru = {
        inherit
          label
          toolchain
          pin
          ;
        ixePath = "${placeholder "out"}/${label}.ixe";
        mode = "native";
      };
    };

  mkExportedPiece =
    {
      label,
      toolchain,
      pin,
      lean,
      closureDrvs,
      rootModules ? [ ],
      discoverBuiltModules ? (rootModules == [ ]),
      excludeModulePrefixes ? [ ],
      workers ? 0,
      runKernelCheck ? true,
    }:
    let
      tag = toolchainsLib.parseTag toolchain;
      exporter = exportersLib.exporterFor tag;
      primaryDrv =
        if closureDrvs == [ ] then
          throw "TruthLib (${label}): cross-toolchain member must provide closureDrvs"
        else
          builtins.head closureDrvs;
      leanPath = mkLeanPathExpr closureDrvs;
      workerFlag = lib.optionalString (workers > 0) " --workers ${toString workers}";
    in
    stdenv.mkDerivation {
      pname = "truthlib-piece-${label}";
      version = tag;
      dontUnpack = true;

      nativeBuildInputs = [
        ix
        lean
        exporter
        pkgs.jq
        pkgs.gawk
        pkgs.gnused
      ];

      buildPhase = ''
        runHook preBuild
        mkdir -p "$TMPDIR/work" "$out"

        ${discoverModulesScript excludeModulePrefixes}

        roots_file="$TMPDIR/work/roots.txt"
        : > "$roots_file"

        ${lib.concatMapStringsSep "\n" (m: ''
          printf '%s\n' ${lib.escapeShellArg m} >> "$roots_file"
        '') rootModules}

        ${lib.optionalString discoverBuiltModules ''
          discover_pkg_modules ${lib.escapeShellArg (toString primaryDrv)} >> "$roots_file"
        ''}

        awk 'NF && !seen[$0]++' "$roots_file" > "$roots_file.dedup" && mv "$roots_file.dedup" "$roots_file"
        if [ ! -s "$roots_file" ]; then
          echo "error: no root modules resolved for cross-toolchain member ${label}" >&2
          exit 1
        fi
        cp "$roots_file" "$out/${label}.roots.txt"

        mapfile -t roots < "$roots_file"
        echo "[truthlib] exporting ${label} (${tag}, ''${#roots[@]} root module(s)) via lean4export..."

        export LEAN_PATH="${leanPath}:${lean}/lib/lean"
        ndjson="$TMPDIR/work/${label}.ndjson"
        lean4export --export-mdata --export-unsafe "''${roots[@]}" > "$ndjson" 2>"$TMPDIR/work/export.stderr"

        if grep -q "PANIC" "$TMPDIR/work/export.stderr"; then
          cat "$TMPDIR/work/export.stderr" >&2
          echo "error: lean4export panicked while exporting ${label}" >&2
          exit 1
        fi
        test -s "$ndjson"

        ix dev compile-export "$ndjson" \
          --certificates "${exporter}/share/ix/certs.ndjson" \
          --out "$out/${label}.ixe"${workerFlag} | tee "$out/compile-export.log"

        rm -f "$ndjson"
        test -s "$out/${label}.ixe"

        ${lib.optionalString runKernelCheck ''
          ix check kernel "$out/${label}.ixe" | tee "$out/ixck.log"
        ''}
        runHook postBuild
      '';

      passthru = {
        inherit
          label
          toolchain
          pin
          ;
        ixePath = "${placeholder "out"}/${label}.ixe";
        mode = "compile-export";
      };
    };

  # Dispatch automatically based on whether the member's toolchain matches `ix`'s.
  mkMemberPiece =
    args:
    let
      tag = toolchainsLib.parseTag args.toolchain;
    in
    if tag == ixToolchainTag then
      mkNativePiece (
        builtins.removeAttrs args [
          "cohort"
          "pkgName"
          "tier"
          "catalogDeps"
          "axiomProfile"
          "repoUrl"
          "subDir"
          "targets"
          "description"
        ]
      )
    else
      mkExportedPiece (
        builtins.removeAttrs args [
          "cohort"
          "pkgName"
          "tier"
          "catalogDeps"
          "axiomProfile"
          "repoUrl"
          "subDir"
          "targets"
          "description"
          "driverFile"
        ]
      );
in
{
  inherit
    mkNativePiece
    mkExportedPiece
    mkMemberPiece
    ;
}
