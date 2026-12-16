# Builds the `truthlib-prove` and `truthlib-inspect` CLI utilities:
# - `truthlib-inspect`: inspects the declarative TruthLib 0.1 roster (`smoke`,
#   `core`, `full`) and prints the exact topological `ix catalog assemble` plan
#   without building anything.
# - `truthlib-prove`: orchestrates deterministic sharding (`ix shard split`),
#   per-binding role-table discharge (`ix prove binding`), shard-proof-cached
#   member proving (`ix prove env --skip-proven` sharing
#   `~/.ix/cache/formal-shard-proofs`), two-tier `Shape 15` + `Shape 16` catalog
#   aggregation (`ix aggregate --ixc --wrap-root`), verification, and `ix margin`
#   inclusion path generation on a CPU/GPU prover host.
{
  pkgs,
  ix,
  rosterLib,
  catalogLib,
  toolchainsLib,
}:
let
  inherit (pkgs) lib;

  mkTierSummaryJson =
    tierName: members:
    pkgs.writers.writeJSON "truthlib-${tierName}-plan.json" {
      tier = tierName;
      memberCount = builtins.length members;
      assembleFlags = {
        labels = builtins.concatStringsSep "," (builtins.map (m: m.label) members);
        toolchains = builtins.concatStringsSep "," (
          builtins.map (m: toolchainsLib.parseTag m.toolchain) members
        );
        pins = builtins.concatStringsSep "," (builtins.map (m: m.pin) members);
        deps = catalogLib.formatDepsArg members;
      };
      members = builtins.map (m: {
        inherit (m)
          idx
          label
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

  planFiles = {
    smoke = mkTierSummaryJson "smoke" rosterLib.smokeMembers;
    core = mkTierSummaryJson "core" rosterLib.coreMembers;
    full = mkTierSummaryJson "full" rosterLib.fullMembers;
  };

  inspectRoster = pkgs.writeShellApplication {
    name = "truthlib-inspect";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      tier="''${1:-core}"
      json_flag="''${2:-}"
      case "$tier" in
        smoke) plan="${planFiles.smoke}" ;;
        core)  plan="${planFiles.core}" ;;
        full)  plan="${planFiles.full}" ;;
        *)
          echo "usage: truthlib-inspect [smoke|core|full] [--json]" >&2
          exit 2
          ;;
      esac

      if [ "$json_flag" = "--json" ]; then
        cat "$plan"
        exit 0
      fi

      jq -r '
        "TruthLib 0.1 Roster — tier=\(.tier) (\(.memberCount) members)\n" +
        "========================================================================\n" +
        (.members[] |
          "[\(.idx)] \(.label)  (\(.toolchain), cohort=\(.cohort), axioms=\(.axiomProfile))\n" +
          "    repo: \(.repoUrl)" + (if .subDir != null then " [\(.subDir)]" else "" end) + " @ \(.pin[0:12])\n" +
          "    deps: " + (if (.catalogDeps | length) == 0 then "(root)" else (.catalogDeps | join(", ")) end) + "\n" +
          "    note: \(.description)"
        ),
        "\nTopological ix catalog assemble flags:",
        "  --labels     \"\(.assembleFlags.labels)\"",
        "  --toolchains \"\(.assembleFlags.toolchains)\"",
        "  --deps       \"\(.assembleFlags.deps)\""
      ' "$plan"
    '';
  };

  proveCatalog = pkgs.writeShellApplication {
    name = "truthlib-prove";
    runtimeInputs = [
      ix
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      set -euo pipefail

      usage() {
        cat >&2 <<'EOF'
      Usage: truthlib-prove <catalog.ixc> [options]

      Orchestrates sharding, shard-cached proving (~/.ix/cache/formal-shard-proofs),
      role-binding proof deduplication, and Shape 15/16 catalog aggregation for an
      assembled TruthLib .ixc directory.

      Options:
        -o, --out-dir <dir>    Working & output directory (default: ./out/truthlib-proofs)
        --store <dir>          Ix content-addressed proof store (default: ~/.ix/store)
        --lanes <N>            GPU prover lanes for `ix prove env` (0 = omit / default)
        --jobs <N>             CPU prover / planner jobs (default: 0 = available cores)
        --max-ram <GiB>        Optional process RAM cap in GiB
        --backend <name>       IxVM backend: ixvm-c (default) or ixvm-a
        --plan-only            Shard and print member + catalog aggregation plans without proving
        --exec-only            Execute IxVM circuits without starting the STARK prover
        -h, --help             Show this help message
      EOF
      }

      if [ $# -lt 1 ]; then
        usage
        exit 2
      fi

      ixc_input=""
      out_dir="./out/truthlib-proofs"
      store_dir="''${IX_STORE:-$HOME/.ix/store}"
      lanes="0"
      jobs="0"
      max_ram=""
      backend="ixvm-c"
      mode="prove"

      while [ $# -gt 0 ]; do
        case "$1" in
          -h|--help)
            usage
            exit 0
            ;;
          -o|--out-dir)
            out_dir="$2"
            shift 2
            ;;
          --store)
            store_dir="$2"
            shift 2
            ;;
          --lanes)
            lanes="$2"
            shift 2
            ;;
          --jobs)
            jobs="$2"
            shift 2
            ;;
          --max-ram)
            max_ram="$2"
            shift 2
            ;;
          --backend)
            backend="$2"
            shift 2
            ;;
          --plan-only)
            mode="plan-only"
            shift
            ;;
          --exec-only)
            mode="exec-only"
            shift
            ;;
          -*)
            echo "error: unknown flag '$1'" >&2
            usage
            exit 2
            ;;
          *)
            if [ -z "$ixc_input" ]; then
              ixc_input="$1"
              shift
            else
              echo "error: unexpected positional argument '$1'" >&2
              usage
              exit 2
            fi
            ;;
        esac
      done

      if [ -z "$ixc_input" ]; then
        echo "error: <catalog.ixc> path is required" >&2
        usage
        exit 2
      fi

      # Accept either `<result>/truthlib-0.1.ixc` or `<result>` containing a single `*.ixc` dir.
      if [ ! -f "$ixc_input/manifest" ]; then
        candidate=$(find "$ixc_input" -maxdepth 2 -type f -name manifest | head -n 1 || true)
        if [ -n "$candidate" ]; then
          ixc_input=$(dirname "$candidate")
        else
          echo "error: '$ixc_input' is not a valid .ixc directory (missing manifest)" >&2
          exit 1
        fi
      fi

      mkdir -p "$out_dir/work.ixc" "$out_dir/bindings" "$out_dir/reports" "$store_dir"

      # Stage a writable `.ixc` view with hard-linked/symlinked `.ixe` pieces so `.ixes`
      # shard manifests sit beside `<label>.ixe` as `CatalogAggregate.lean` expects.
      cp -f "$ixc_input/manifest" "$out_dir/work.ixc/manifest"
      chmod +w "$out_dir/work.ixc/manifest"
      for ixe in "$ixc_input"/*.ixe; do
        base=$(basename "$ixe")
        ln -sf "$(realpath "$ixe")" "$out_dir/work.ixc/$base"
      done

      work_ixc="$out_dir/work.ixc"
      ix --store "$store_dir" catalog verify --deep "$work_ixc"
      ix --store "$store_dir" catalog info --json "$work_ixc" > "$out_dir/catalog-info.json"

      mapfile -t labels < <(jq -r '.members[].label' "$out_dir/catalog-info.json")
      mapfile -t bindings < <(jq -r '.members[].binding' "$out_dir/catalog-info.json")

      ram_flags=()
      if [ -n "$max_ram" ]; then
        ram_flags=(--max-ram "$max_ram")
      fi

      echo "[truthlib-prove] Step 1/3: Sharding ''${#labels[@]} catalog members ($backend)..."
      for i in "''${!labels[@]}"; do
        lbl="''${labels[$i]}"
        ixe="$work_ixc/$lbl.ixe"
        ixes="$work_ixc/$lbl.ixes"
        if [ ! -s "$ixes" ]; then
          ix --store "$store_dir" shard split "$ixe" \
            --backend "$backend" \
            "''${ram_flags[@]}" \
            -o "$ixes"
        fi
      done

      if [ "$mode" = "plan-only" ]; then
        echo "[truthlib-prove] Step 2/3: Member shard plans (--plan-only)..."
        for lbl in "''${labels[@]}"; do
          ix --store "$store_dir" prove env "$work_ixc/$lbl.ixe" \
            --ixes "$work_ixc/$lbl.ixes" \
            --backend "$backend" \
            --plan-only
        done
        echo "[truthlib-prove] Step 3/3: Two-tier Shape 15/16 catalog aggregation plan..."
        ix --store "$store_dir" aggregate --ixc "$work_ixc" --plan-only
        exit 0
      fi

      if [ "$mode" = "exec-only" ]; then
        echo "[truthlib-prove] Executing IxVM circuits across ''${#labels[@]} members (--exec-only)..."
        for lbl in "''${labels[@]}"; do
          ix --store "$store_dir" prove env "$work_ixc/$lbl.ixe" \
            --ixes "$work_ixc/$lbl.ixes" \
            --backend "$backend" \
            --jobs "$jobs" \
            "''${ram_flags[@]}" \
            --exec-only \
            --report "$out_dir/reports/$lbl-exec.json"
        done
        exit 0
      fi

      echo "[truthlib-prove] Step 2/3: Proving role bindings & sharded member environments (--skip-proven)..."
      member_roots=()
      for i in "''${!labels[@]}"; do
        lbl="''${labels[$i]}"
        bhash="''${bindings[$i]}"
        ixe="$work_ixc/$lbl.ixe"
        ixes="$work_ixc/$lbl.ixes"
        bfile="$out_dir/bindings/$bhash.addr"

        if [ ! -s "$bfile" ]; then
          echo "[truthlib-prove] Discharging role binding $bhash (via $lbl)..."
          ix --store "$store_dir" prove binding "$ixe" --json \
            | jq -r '.proof // .proofAddr // .address' > "$bfile"
        fi
        bproof=$(cat "$bfile")

        lane_flags=(--jobs "$jobs")
        if [ "$lanes" != "0" ]; then
          lane_flags=(--lanes "$lanes")
        fi

        report="$out_dir/reports/$lbl-prove.json"
        ix --store "$store_dir" prove env "$ixe" \
          --ixes "$ixes" \
          --backend "$backend" \
          --skip-proven \
          --aggregate \
          --binding-proof "$bproof" \
          "''${lane_flags[@]}" \
          "''${ram_flags[@]}" \
          --report "$report"

        root_addr=$(jq -r '.rootProof // .aggregateRoot // .proof' "$report")
        member_roots+=("$root_addr")
      done

      echo "[truthlib-prove] Step 3/3: Folding ''${#member_roots[@]} member CheckEnv roots into single Catalog STARK..."
      ix --store "$store_dir" aggregate \
        --ixc "$work_ixc" \
        --wrap-root \
        --jobs "$jobs" \
        "''${ram_flags[@]}" \
        "''${member_roots[@]}" | tee "$out_dir/catalog-aggregate.log"

      echo "[truthlib-prove] Complete. Reports and catalog artifacts written to $out_dir"
    '';
  };
in
{
  inherit
    planFiles
    inspectRoster
    proveCatalog
    ;
}
