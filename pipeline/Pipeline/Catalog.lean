import Lean.Data.Json
import Pipeline.Config
import Pipeline.Json

/-!
Assembling a fat `.ixc` catalog directory from members' local `.ixe` files
(`out/<Label>/<Label>.ixe`, from a run or a restore) and deep-verifying it.
-/

namespace Pipeline

open System

/-- `labels` must be in dependency order. -/
def assembleCatalog (cfg : Config) (out : FilePath) (labels : List String) : IO Unit := do
  let o := Out.console
  let jobs ← labels.mapM fun l => do pure (Job.mk cfg (← findMember l))
  for j in jobs do
    unless ← nonEmpty j.ixe do throw <| .userError s!"[catalog] missing {j.ixe}"
  let csv (f : Job → String) := ",".intercalate (jobs.map f)
  let ix := cfg.ix.toString
  run o { prog := ix, args := #["catalog", "assemble", "-o", out.toString,
    "--labels", csv (·.m.label), "--toolchains", csv (·.m.tag), "--pins", csv (·.m.pin)] ++
    (jobs.map (·.ixe.toString)).toArray }
  run o { prog := ix, args := #["catalog", "verify", "--deep", out.toString] }
  let info ← capture { prog := ix, args := #["catalog", "info", "--json", out.toString] }
  match Lean.Json.parse info with
  | .ok json => IO.FS.writeFile (out / "catalog-info.json") (renderJson json ++ "\n")
  | .error e => throw <| .userError s!"[catalog] `ix catalog info --json` printed invalid JSON: {e}"
  o.say s!"[catalog] wrote {out}: {jobs.length} member(s)"

end Pipeline
