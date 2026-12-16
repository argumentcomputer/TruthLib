# Per-toolchain patched `lean4export` (NDJSON 3.1.0) + pre-exported role-binding
# certificate bundle (`share/ix/certs.ndjson`) for cross-toolchain compilation via
# `ix dev compile-export --certificates`.
#
# Mirrors `Tests/Fixtures/toolchains/Regenerate.lean` in `ix`:
# - Applies the three `exporterPatches` so whole-library exports retain
#   `_private`/`_cstage`/`_unsafe_rec` declarations and `ExprStructEq` binder
#   names/annotations.
# - Compiles `${ixSrc}/IxCK/Kernel/PinGen/Certs.lean` (`<= v4.34.x`, stripping
#   the `String.back` section on `<= v4.29.x`) or
#   `${ixSrc}/Tests/Fixtures/toolchains/Certs-4.35.0.lean` (`>= v4.35.0`,
#   post-`structure Decidable` refactor) on the member toolchain and exports
#   `certs.ndjson` once per toolchain.
{
  pkgs,
  ixSrc,
  toolchainsLib,
}:
let
  inherit (pkgs) lib stdenv;

  exporterTable = {
    "v4.27.0" = {
      rev = "590dec59d93ab6becdf16fdd8aee5abbb99cb856";
      variant = "pre-4.30";
    };
    "v4.28.0" = {
      rev = "d065b0009aed0520e9e99752847a33b337661690";
      variant = "pre-4.30";
    };
    "v4.29.0" = {
      rev = "5a53b634f6a3e21e55b4852337c4fcf0781ad1aa";
      variant = "pre-4.30";
    };
    "v4.29.1" = {
      rev = "6f4e21dd70c3c11d7fbd07d39e3192792c657448";
      variant = "pre-4.30";
    };
    "v4.30.0" = {
      rev = "a3e35a584f59b390667db7269cd37fca8575e4bf";
      variant = "4.30-4.34";
    };
    "v4.31.0" = {
      rev = "8554815c2dc6b7abe99ec1f08849c9759ba77947";
      variant = "4.30-4.34";
    };
    "v4.32.0" = {
      rev = "4e7915201d3f9f04470d9eae002fa695f7cdc589";
      variant = "4.30-4.34";
    };
    "v4.32.2" = {
      rev = "86e4a339507466921dc8c5417c8cb1de1ce7df60";
      variant = "4.30-4.34";
    };
    "v4.33.0-rc1" = {
      rev = "af5aa64bb914c3c2c781f378088dbd38acf4f804";
      variant = "4.30-4.34";
    };
    "v4.33.0-rc2" = {
      rev = "9fb131bb100eb32ccf6836f14e4f8328d13b6792";
      variant = "4.30-4.34";
    };
    "v4.33.0" = {
      rev = "15f6055e299ad5b89345e533cc2192f4cc00f659";
      variant = "4.30-4.34";
    };
    "v4.33.1" = {
      rev = "15f6055e299ad5b89345e533cc2192f4cc00f659";
      variant = "4.30-4.34";
    };
    "v4.34.0-rc2" = {
      rev = "cacf989bd75f608700820f6afc595f32e7a99a4d";
      variant = "4.30-4.34";
    };
    "v4.34.0" = {
      rev = "076e8e57707e813375e8f9da8bf989799ace9680";
      variant = "4.30-4.34";
    };
    "v4.34.1" = {
      rev = "076e8e57707e813375e8f9da8bf989799ace9680";
      variant = "4.30-4.34";
    };
    "v4.35.0-rc4" = {
      rev = "05d43a2bc773b40ecfdebb32294192a5ef756951";
      variant = "4.35+";
    };
    "v4.35.0" = {
      rev = "5a9a355dc6c5fd82b69058d433e2ae2e8dfbf8fe";
      variant = "4.35+";
    };
    "v4.36.0-rc1" = {
      rev = "df81913eee5519d5a88ae5b0fd701b5298cc29ab";
      variant = "4.35+";
    };
    "v4.36.0-rc2" = {
      rev = "df81913eee5519d5a88ae5b0fd701b5298cc29ab";
      variant = "4.35+";
    };
    "v4.36.0" = {
      rev = "df81913eee5519d5a88ae5b0fd701b5298cc29ab";
      variant = "4.35+";
    };
    "v4.37.0-rc1" = {
      rev = "26cd00e9c7aee06dffe313226ada0edafb58a717";
      variant = "4.35+";
    };
    "v4.37.0-rc2" = {
      rev = "26cd00e9c7aee06dffe313226ada0edafb58a717";
      variant = "4.35+";
    };
    "v4.37.0" = {
      rev = "26cd00e9c7aee06dffe313226ada0edafb58a717";
      variant = "4.35+";
    };
  };

  mkExporter =
    rawToolchain:
    let
      tag = toolchainsLib.parseTag rawToolchain;
      lean = toolchainsLib.fromToolchain tag;
      spec =
        exporterTable.${tag}
          or (throw "TruthLib: no lean4export pin configured for toolchain '${tag}'");
      exporterSrc = builtins.fetchGit {
        url = "https://github.com/leanprover/lean4export";
        inherit (spec) rev;
        shallow = true;
      };
      certFile =
        if spec.variant == "4.35+" then
          "${ixSrc}/Tests/Fixtures/toolchains/Certs-4.35.0.lean"
        else
          "${ixSrc}/IxCK/Kernel/PinGen/Certs.lean";
    in
    stdenv.mkDerivation {
      pname = "truthlib-lean4export-${tag}";
      version = tag;
      src = exporterSrc;

      nativeBuildInputs = [
        lean
        pkgs.gnused
        pkgs.gawk
      ];

      LAKE_NO_CACHE = "true";

      patchPhase = ''
        runHook prePatch
        chmod -R +w .

        # 1. Export internal/private/auxiliary constants (`_private`, `_cstage`, `_unsafe_rec`).
        grep -qF 'env.constants.toList.map Prod.fst |>.filter (!·.isInternal)' Main.lean
        substituteInPlace Main.lean \
          --replace-fail \
            'env.constants.toList.map Prod.fst |>.filter (!·.isInternal)' \
            'env.constants.toList.map Prod.fst'

        # 2. Hash-cons expressions by structural equality (`ExprStructEq`) to retain binder info.
        grep -qF 'visitedExprs : HashMap Expr Nat' Export.lean
        grep -qF 'getIdx e "ie"' Export.lean
        substituteInPlace Export.lean \
          --replace-fail 'visitedExprs : HashMap Expr Nat' 'visitedExprs : HashMap ExprStructEq Nat' \
          --replace-fail 'getIdx e "ie"' 'getIdx (ExprStructEq.mk e) "ie"'

        printf 'leanprover/lean4:%s\n' ${lib.escapeShellArg tag} > lean-toolchain
        runHook postPatch
      '';

      buildPhase = ''
        runHook preBuild
        lake build --no-cache --wfail lean4export

        mkdir -p cert-src/IxCK/Kernel/PinGen cert-olean/IxCK/Kernel/PinGen
        ${
          if spec.variant == "pre-4.30" then
            ''
              awk '
                /^\/-- `String\.back \(ofList xs\)`/ { skip = 1 }
                !skip { print }
                END { if (skip) print "end Ix.Kernel.PinGen" }
              ' ${lib.escapeShellArg certFile} > cert-src/IxCK/Kernel/PinGen/Certs.lean
            ''
          else
            ''
              cp ${lib.escapeShellArg certFile} cert-src/IxCK/Kernel/PinGen/Certs.lean
            ''
        }

        (
          cd cert-src
          lean -E warning --root=. \
            -o ../cert-olean/IxCK/Kernel/PinGen/Certs.olean \
            IxCK/Kernel/PinGen/Certs.lean
        )

        LEAN_PATH="$PWD/cert-olean:${lean}/lib/lean" \
          .lake/build/bin/lean4export --export-mdata --export-unsafe \
          IxCK.Kernel.PinGen.Certs > certs.ndjson 2>certs.stderr

        if grep -q "PANIC" certs.stderr; then
          cat certs.stderr >&2
          echo "error: lean4export panicked while exporting IxCK.Kernel.PinGen.Certs on ${tag}" >&2
          exit 1
        fi
        test -s certs.ndjson
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p "$out/bin" "$out/share/ix"
        cp .lake/build/bin/lean4export "$out/bin/lean4export"
        cp -r cert-olean "$out/share/ix/cert-olean"
        cp certs.ndjson "$out/share/ix/certs.ndjson"
        runHook postInstall
      '';
    };

  exporters = builtins.mapAttrs (tag: _: mkExporter tag) exporterTable;

  exporterFor =
    rawToolchain:
    let
      tag = toolchainsLib.parseTag rawToolchain;
    in
    exporters.${tag}
      or (throw "TruthLib: no lean4export builder available for '${tag}'");
in
{
  inherit
    exporterTable
    exporters
    exporterFor
    ;
}
