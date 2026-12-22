import Lean.Data.Json
import Pipeline.Config

/-!
The `build` stage: check the member out at its pin, fetch the Mathlib cache when the project
depends on Mathlib, and build the member's targets with Lake. A member with `moduleArchives`
has its own modules unpacked from those archives instead of compiled.
-/

namespace Pipeline

open System

/-- The `rev` of the package named `name` in a `lake-manifest.json`, if it lists one. -/
def manifestRev? (manifest : FilePath) (name : String) : IO (Option String) := do
  unless ← manifest.pathExists do return none
  let .ok json := Lean.Json.parse (← readText manifest) | return none
  let .ok pkgs := json.getObjValAs? (Array Lean.Json) "packages" | return none
  for p in pkgs do
    if (p.getObjValAs? String "name").toOption == some name then
      return some ((p.getObjValAs? String "rev").toOption.getD "")
  return none

/-- Points the project at Mathlib revision `rev`: replaces the revision in the Lake
configuration files and lets `lake update` resolve Mathlib's own dependencies again. -/
def setMathlibRev (j : Job) (o : Out) (rev : String) : IO Unit := do
  let manifest := j.proj / "lake-manifest.json"
  let some old ← manifestRev? manifest "mathlib"
    | throw <| .userError s!"[build] {manifest} lists no mathlib package"
  if old == rev then return
  o.say s!"[build] mathlib {old} -> {rev}"
  for name in ["lakefile.lean", "lakefile.toml"] do
    let file := j.proj / name
    if ← file.pathExists then
      IO.FS.writeFile file ((← readText file).replace old rev)
  let log := j.logs / "lake-update.log"
  run o { prog := "lake", args := #["update"], cwd := j.proj } log log
  unless (← manifestRev? manifest "mathlib") == some rev do
    throw <| .userError s!"[build] `lake update` did not move mathlib to {rev}; see {log}"

/-- Downloads the member's module archives and unpacks them into the project's build
directory, stamping each module's trace with the recorded dependency hash. -/
def unpackModuleArchives (j : Job) (o : Out) (key : String) : IO Unit := do
  let dir := j.archives
  IO.FS.createDirAll dir
  let bucket ← j.cfg.requireBucket
  o.say s!"[build] module archives from {bucket}/{key}"
  run o (j.cfg.awsS3 #["sync", "--only-show-errors", "--size-only", s!"{bucket}/{key}/",
    s!"{dir}/"])
  let build := j.proj / ".lake" / "build"
  let mut entries : Array Lean.Json := #[]
  for line in lines (← readText (dir / "modules.jsonl")) do
    if line.trimAscii.isEmpty then continue
    let .ok #[mod, hash, archive] := Lean.Json.parse line >>= Lean.fromJson? (α := Array String)
      | throw <| .userError s!"[build] modules.jsonl: unexpected line {line}"
    let parent := (mod.splitOn ".").dropLast.foldl (· / ·) (FilePath.mk ".")
    let bases := [build / "lib" / "lean" / parent, build / "ir" / parent]
    for b in bases do IO.FS.createDirAll b
    entries := entries.push <| .mkObj [
      ("file", (dir / archive).toString), ("base", Lean.toJson (bases.map toString)),
      ("hash", hash)]
  let list := j.ws / "module-archives.json"
  IO.FS.writeFile list (Lean.Json.arr entries).compress
  o.say s!"[build] unpacking {entries.size} module archives"
  let prefix_ ← capture { prog := "lean", args := #["--print-prefix"], cwd := j.proj }
  let leantar := (FilePath.mk prefix_ / "bin" / "leantar").toString
  let c : Cmd := { prog := leantar, args := #["-x", "-j", "-"], stdin := some list }
  let rc ← measure o "build" "leantar" c
  unless rc == 0 do throw (exitError c rc)

def buildStage (j : Job) (o : Out) : IO Unit := do
  let some url := j.m.repoUrl | do
    IO.FS.createDirAll j.proj
    IO.FS.writeFile (j.proj / "lean-toolchain") s!"leanprover/lean4:{j.m.tag}\n"
    run o { prog := "lean", args := #["--version"], cwd := j.proj }
  checkoutPin j o url
  let head ← capture (git j.src #["rev-parse", "HEAD"])
  let toolchain ← try pure (← IO.FS.readFile (j.proj / "lean-toolchain")).trimAscii.copy
    catch _ => pure "(none)"
  o.say s!"[build] {j.m.label} at {head}, toolchain file: {toolchain}, expected {j.m.tag}"
  run o { prog := "lean", args := #["--version"], cwd := j.proj }
  if let some rev := j.m.mathlibRev then setMathlibRev j o rev
  let wantCache ← match j.m.cacheGet with
    | .always => pure true
    | .never => pure false
    | .auto => do pure (← manifestRev? (j.proj / "lake-manifest.json") "mathlib").isSome
  if wantCache then
    o.say "[build] lake exe cache get"
    let log := j.logs / "cache-get.log"
    let rc ← exec o { prog := "lake", args := #["exe", "cache", "get"], cwd := j.proj } log log
    if rc == 0 then
      for l in ← tailFile 4 log do o.say l
    else
      for l in ← tailFile 25 log do o.say l
      o.say "[build] cache get failed; Mathlib will build from source"
  let mut flags := #[]
  if let some key := j.m.moduleArchives then
    unpackModuleArchives j o key
    flags := #["--no-build"]
  o.say s!"[build] lake build {" ".intercalate (j.m.targets ++ flags.toList)}"
  let c : Cmd :=
    { prog := "lake", args := #["build"] ++ j.m.targets.toArray ++ flags, cwd := j.proj }
  let rc ← measure o "build" "lake build" c
  unless rc == 0 do throw (exitError c rc)

end Pipeline
