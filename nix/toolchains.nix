# Extends `argumentcomputer/lean4-nix` (`v4.11.0`..`v4.34.1`) with official
# `leanprover/lean4` release tarballs from `./extra-toolchains.json`
# (`v4.32.2`, `-rc` tags, and `v4.35.0`..`v4.37.0`), patched identically with
# nixpkgs `clang`, `lld`, and `cadical`.
{
  pkgs,
  lean4-nix,
}:
let
  inherit (pkgs) lib stdenv fetchurl;
  inherit (stdenv.hostPlatform) system;

  baseLib = lean4-nix.mkLib pkgs;
  extraData = builtins.fromJSON (builtins.readFile ./extra-toolchains.json);

  fetchBinaryLean =
    tag: toolchain:
    let
      version = builtins.substring 1 (-1) tag;
      systemTag = builtins.getAttr system {
        x86_64-linux = "linux";
        aarch64-linux = "linux_aarch64";
        x86_64-darwin = "darwin";
        aarch64-darwin = "darwin_aarch64";
      };
      tarball = fetchurl {
        url =
          toolchain.${system}.url
            or "https://github.com/leanprover/lean4/releases/download/${tag}/lean-${version}-${systemTag}.tar.zst";
        hash = toolchain.${system}.hash;
      };
      compileBin = lib.makeBinPath [
        pkgs.lld
        pkgs.cadical
      ];
    in
    stdenv.mkDerivation {
      pname = "lean";
      inherit version;
      src = tarball;
      nativeBuildInputs = [
        pkgs.zstd
        pkgs.makeWrapper
      ]
      ++ lib.optional stdenv.isDarwin pkgs.fixDarwinDylibNames
      ++ lib.optionals stdenv.isLinux [
        pkgs.autoPatchelfHook
        stdenv.cc.cc.lib
      ];
      installPhase = ''
        mkdir -p $out/
        rm -f bin/{clang,ld.lld,llvm-ar}
        ln -s ${pkgs.clang}/bin/clang bin/

        rm -r include/clang
        ln -s ${pkgs.clang}/resource-root/include include/clang

        rm -r lib/clang

        mv ./* $out/

        wrapProgram $out/bin/lean --prefix PATH : ${compileBin}
        wrapProgram $out/bin/leanmake --prefix PATH : ${compileBin}
        wrapProgram $out/bin/leanc --prefix PATH : ${compileBin}
        wrapProgram $out/bin/lake --prefix PATH : ${compileBin}
      '';
      meta.mainProgram = "lean";
    };

  extraToolchains = builtins.mapAttrs fetchBinaryLean extraData;

  toolchains = baseLib.toolchains // extraToolchains;

  parseTag =
    raw:
    let
      matched = builtins.match "^[[:space:]]*leanprover/lean4:([a-zA-Z0-9._-]+)[[:space:]]*$" raw;
    in
    if matched != null then
      builtins.head matched
    else if builtins.hasAttr raw toolchains then
      raw
    else
      throw "TruthLib: invalid Lean toolchain string '${raw}' (expected 'leanprover/lean4:<tag>')";

  fromToolchain =
    raw:
    let
      tag = parseTag raw;
    in
    toolchains.${tag}
      or (throw "TruthLib: Lean toolchain '${tag}' not found. Available: ${builtins.concatStringsSep ", " (builtins.attrNames toolchains)}");

  fromToolchainFile = file: fromToolchain (builtins.readFile file);
in
{
  inherit
    toolchains
    parseTag
    fromToolchain
    fromToolchainFile
    ;
}
