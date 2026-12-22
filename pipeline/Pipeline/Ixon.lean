import Pipeline.Config

/-!
The `ixon` stage: compile a built member to a fat Ixon environment (`.ixe`) and kernel-check it.

On `ix`'s own toolchain the environment is compiled natively (`ix compile` on a driver that
imports the root modules). On every other toolchain the roots are exported with that
toolchain's patched `lean4export` and compiled with `ix dev compile-export`, using the role-binding
certificates exported on the same toolchain.
-/

namespace Pipeline

open System

def hasSubstr (s pat : String) : Bool := (s.splitOn pat).length > 1

/-- A module path segment as Lean spells it: `«»`-quoted unless it is a plain identifier. -/
def quoteSegment (seg : String) : String :=
  let plain := match seg.toList with
    | c :: cs => (c.isAlpha || c == '_') && cs.all fun c => c.isAlphanum || c == '_' || c == '\''
    | [] => false
  let quoted := seg.startsWith "«" && seg.endsWith "»" && seg.length ≥ 2
  if plain || quoted then seg else s!"«{seg}»"

/-- Every module the build produced, from `.lake/build/lib/lean/**/*.olean`, in byte order of
their paths, minus those under the member's `exclude` prefixes. -/
def discoverModules (j : Job) : IO (List String) := do
  let lib := j.proj / ".lake" / "build" / "lib" / "lean"
  unless ← lib.isDir do throw <| .userError s!"[ixon] {lib} does not exist; build first"
  let found ← IO.mkRef (#[] : Array String)
  let pfx := lib.toString ++ "/"
  forEachFile lib fun p => do
    let s := p.toString
    if s.endsWith ".olean" && s.startsWith pfx then
      found.modify (·.push (s.drop pfx.length).copy)
  let sorted := (← found.get).toList.mergeSort (fun a b => a ≤ b)
  let modules := sorted.map fun rel =>
    ".".intercalate (((rel.dropEnd ".olean".length).copy.splitOn "/").map quoteSegment)
  let excluded (m : String) := j.m.exclude.any fun p => m == p || m.startsWith (p ++ ".")
  return modules.filter (!excluded ·)

/-- `LEAN_PATH` for exporting or compiling the member: the project's (from `lake env`) followed
by the toolchain's library directory. -/
def memberLeanPath (j : Job) : IO String := do
  let libdir ← capture { prog := "lean", args := #["--print-libdir"], cwd := j.proj }
  if j.m.repoUrl.isNone then return libdir
  let lp ← capture { prog := "lake", args := #["env", "printenv", "LEAN_PATH"], cwd := j.proj }
  return s!"{lp}:{libdir}"

/-- Exports `modules` with the patched `lean4export` in `exporter` to `ndjson`. Fails when the
exporter fails or reports a panic. -/
def runExport (o : Out) (tag : String) (exporter : FilePath) (leanPath : String)
    (modules : List String) (ndjson stderr : FilePath) (cwd : FilePath) : IO Unit := do
  let c : Cmd := {
    prog := (exporter / ".lake" / "build" / "bin" / "lean4export").toString
    args := #["--export-mdata", "--export-unsafe"] ++ modules.toArray
    vars := #[("LEAN_PATH", leanPath)], cwd }
  let rc ← measure o tag "export" c ndjson stderr
  unless rc == 0 do
    for l in ← tailFile 20 stderr do o.say l
    throw (exitError c rc)
  for l in ← tailFile 2 stderr do o.say l
  if hasSubstr (← readText stderr) "PANIC" then
    throw <| .userError s!"[{tag}] lean4export panicked"

/-- `ix dev compile-export`, with its output in `log`. -/
def compileExport (cfg : Config) (o : Out) (tag : String) (ndjson certs ixe log : FilePath) :
    IO Unit := do
  IO.FS.createDirAll cfg.storeDir
  let c : Cmd := {
    prog := cfg.ix.toString
    args := #["dev", "compile-export", ndjson.toString, "--certificates", certs.toString,
      "--store", cfg.storeDir.toString, "--workers", toString cfg.workers,
      "--out", ixe.toString] }
  let rc ← measure o tag "compile-export" c log log
  unless rc == 0 do
    for l in ← tailFile 20 log do o.say l
    throw (exitError c rc)
  for l in ← tailFile 4 log do o.say (cut 400 l)

/-- `ix check kernel`, with its output in `ixck.log` and `ixck.err` under `logDir`. Returns the
exit code: 0 admitted, 9 admitted with a tier warning, 8 some subjects declined. -/
def kernelCheck (cfg : Config) (o : Out) (tag toolchain : String) (ixe logDir : FilePath) :
    IO UInt32 := do
  let log := logDir / "ixck.log"
  let err := logDir / "ixck.err"
  let c : Cmd := {
    prog := cfg.ix.toString
    args := #["check", "kernel", "--anon", "--workers", toString cfg.workers] ++
      kernelCheckFlags toolchain ++ #[ixe.toString] }
  let rc ← measure o tag "kernel check" c log err
  let pats := ["role binding:", "whole artifact", "subjects passed", "refused"]
  for f in [log, err] do
    if ← f.pathExists then
      for l in lines (← readText f) do
        if pats.any (hasSubstr l) then o.say (cut 300 l)
  for l in ← tailFile 2 err do o.say (cut 300 l)
  o.say s!"[{tag}] kernel check exit {rc} (0 = ok, 9 = ok with tier warning)"
  return rc

def ixonStage (j : Job) (o : Out) : IO Unit := do
  let label := j.m.label
  let lp ← memberLeanPath j
  let discovered ← if j.m.discover then discoverModules j else pure []
  let roots := dedupLines (j.m.roots ++ discovered)
  IO.FS.writeFile (j.out / s!"{label}.roots.txt") (unlines roots)
  if roots.isEmpty && j.m.driverFile.isNone then
    throw <| .userError s!"[ixon] no root modules for {label}"
  o.say s!"[ixon] {label}: {roots.length} root module(s), toolchain {j.m.tag}"
  j.cfg.remove j.ixe
  if j.m.tag == ixTag then
    let driver := j.out / s!"{label}.driver.lean"
    let seed ← match j.m.driverFile with
      | some f => do pure (lines (← readText (j.cfg.repo / f)))
      | none => pure []
    let imports := roots.map ("import " ++ ·)
    IO.FS.writeFile driver (unlines (dedupLines (seed ++ imports) (keepBlank := true)))
    IO.FS.createDirAll j.cfg.storeDir
    let json := j.logs / "compile.json"
    let c : Cmd := {
      prog := j.cfg.ix.toString
      args := #["compile", driver.toString, "--no-build", "--store", j.cfg.storeDir.toString,
        "--out", j.ixe.toString, "--json"]
      vars := #[("LEAN_PATH", lp)], cwd := j.out }
    let rc ← measure o "ixon" "native compile" c (stdout := json)
    unless rc == 0 do throw (exitError c rc)
    let text ← readText json
    o.say (String.ofList (text.toList.drop (text.length - 400)))
  else
    let exporter := j.cfg.root / "exporters" / j.m.tag
    let ndjson := j.out / s!"{label}.ndjson"
    let reuseExport ← do
      if ← nonEmpty ndjson then
        if ← (j.state / "build.ok").pathExists then
          newerThan ndjson (j.state / "build.ok")
        else pure true
      else pure false
    if reuseExport then
      o.say s!"[ixon] reusing existing export {ndjson} ({← fileSize ndjson} bytes)"
    else
      runExport o "ixon" exporter lp roots ndjson (j.logs / "export.stderr") j.proj
      o.say s!"[ixon] export: {← fileSize ndjson} bytes"
    compileExport j.cfg o "ixon" ndjson (exporter / "certs.ndjson") j.ixe
      (j.logs / "compile-export.log")
    j.cfg.remove ndjson
  unless ← nonEmpty j.ixe do throw <| .userError s!"[ixon] {j.ixe} is missing or empty"
  o.say s!"[ixon] wrote {← fileSize j.ixe} bytes to {j.ixe}"
  let rc ← kernelCheck j.cfg o "ixon" j.m.tag j.ixe j.logs
  IO.FS.writeFile (j.state / "ixck.rc") s!"{rc}\n"

end Pipeline
