# Assembles and deep-verifies a fat `Ix.Catalog` v3 (`.ixc`) directory from
# prebuilt member `.ixe` derivations using `ix catalog assemble` and
# `ix catalog verify --deep`.
{
  pkgs,
  ix,
  toolchainsLib,
}:
let
  inherit (pkgs) lib stdenv;

  # Render `--deps "1:0;2:0,1;..."` expected by `Ix.Cli.CatalogCmd.parseDeps`.
  formatDepsArg =
    members:
    let
      entries = builtins.filter (s: s != "") (
        builtins.map (
          m:
          if m.depIndices == [ ] then
            ""
          else
            "${toString m.idx}:${builtins.concatStringsSep "," (builtins.map toString m.depIndices)}"
        ) members
      );
    in
    builtins.concatStringsSep ";" entries;

  mkCatalog =
    {
      pname,
      catalogDirName ? "truthlib-0.1.ixc",
      members,
      piecesByLabel,
    }:
    let
      labelsArg = builtins.concatStringsSep "," (builtins.map (m: m.label) members);
      toolchainsArg = builtins.concatStringsSep "," (
        builtins.map (m: toolchainsLib.parseTag m.toolchain) members
      );
      pinsArg = builtins.concatStringsSep "," (builtins.map (m: m.pin) members);
      depsArg = formatDepsArg members;
      pieceFiles = builtins.map (m: "${piecesByLabel.${m.label}}/${m.label}.ixe") members;

      rosterJson = pkgs.writers.writeJSON "${pname}-roster.json" {
        schema = "truthlib/roster/1";
        catalogDir = catalogDirName;
        memberCount = builtins.length members;
        members = builtins.map (m: {
          inherit (m)
            idx
            label
            tier
            cohort
            toolchain
            repoUrl
            pin
            subDir
            catalogDeps
            depIndices
            axiomProfile
            description
            ;
        }) members;
      };
    in
    stdenv.mkDerivation {
      inherit pname;
      version = "0.1.0";
      dontUnpack = true;

      nativeBuildInputs = [
        ix
        pkgs.jq
      ];

      buildPhase = ''
        runHook preBuild
        mkdir -p "$out"

        ix catalog assemble \
          -o "$out/${catalogDirName}" \
          --labels ${lib.escapeShellArg labelsArg} \
          --toolchains ${lib.escapeShellArg toolchainsArg} \
          ${lib.optionalString (depsArg != "") "--deps ${lib.escapeShellArg depsArg}"} \
          --pins ${lib.escapeShellArg pinsArg} \
          ${lib.escapeShellArgs pieceFiles}

        ix catalog verify --deep "$out/${catalogDirName}"
        ix catalog info --json "$out/${catalogDirName}" | jq . > "$out/catalog-info.json"
        cp ${rosterJson} "$out/roster.json"
        runHook postBuild
      '';
    };
in
{
  inherit
    formatDepsArg
    mkCatalog
    ;
}
