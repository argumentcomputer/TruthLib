import Lean.Data.Json
import Pipeline.Build
import Pipeline.Ixon
import Pipeline.Json

/-!
The `publish` stage: pack the member's `.lake` into a tarball and upload it, the `.ixe`, logs and
metadata to `<bucket>/<prefix>/<Label>/<pin>/lean-<version>/`.
-/

namespace Pipeline

open System Lean

/-- Lake writes a `.setup.json` (and `.irsetup.json`) per module, read only by the `lean`
process that compiles the module. -/
def isSetupFile (p : FilePath) : Bool :=
  p.toString.endsWith ".setup.json" || p.toString.endsWith ".irsetup.json"

/-- Deletes the setup files below `dir` whose module's `.trace` is newer than the file, i.e.
those whose `lean` process has finished. The trace lives at the same path with `/build/ir/`
replaced by `/build/lib/lean/`. -/
def sweepSetupFiles (cfg : Config) (dir : FilePath) : IO Unit :=
  forEachFile dir fun f => do
    if isSetupFile f then
      let s := f.toString
      let base := if s.endsWith ".irsetup.json" then (s.dropEnd ".irsetup.json".length).copy else s
      let base := if base.endsWith ".setup.json" then (base.dropEnd ".setup.json".length).copy else base
      let trace := FilePath.mk (replaceFirst base "/build/ir/" "/build/lib/lean/" ++ ".trace")
      if ← newerThan trace f then cfg.remove f

/-- The first `role binding[:] <64 hex digits>` digest in `text`. -/
def findBinding (text : String) : Option String := Id.run do
  let isHex (c : Char) := c.isDigit || ('a' ≤ c && c ≤ 'f')
  for chunk in (text.splitOn "role binding").drop 1 do
    let rest := if chunk.startsWith ":" then (chunk.drop 1).copy else chunk
    if rest.startsWith " " then
      let digest := (rest.drop 1).take 64 |>.copy
      if digest.length == 64 && digest.all isHex then return some digest
  return none

def readState (j : Job) (name : String) : IO String := do
  try pure (← IO.FS.readFile (j.state / name)).trimAscii.copy catch _ => pure ""

def publishStage (j : Job) (o : Out) : IO Unit := do
  let label := j.m.label
  let dest ← j.dest
  let tarball := j.tarball
  if j.hasOleans && (← (j.state / "build.ok").pathExists) then
    forEachFile j.ws fun f => do if isSetupFile f then j.cfg.remove f
    if !(← nonEmpty tarball) || (← newerThan (j.state / "build.ok") tarball) then
      o.say s!"[publish] packing {j.proj}/.lake"
      let tmp := FilePath.mk (tarball.toString ++ ".tmp")
      run o { prog := "tar", args := #["-C", j.proj.toString, "-I", "zstd -T0 -6 -q", "-cf",
        tmp.toString, ".lake"] }
      IO.FS.rename tmp tarball
    run o (git j.src #["diff"]) (stdout := j.out / "fixups.patch")
    let status ← capture (git j.src #["status", "--porcelain", "--untracked-files=all"])
      (trim := false)
    let status := (lines status).filter (!hasSubstr · ".lake/")
    IO.FS.writeFile (j.out / "worktree-status.txt") (unlines status)
  let manifest := j.proj / "lake-manifest.json"
  let mut mathlibRev := ""
  if ← manifest.pathExists then
    mathlibRev := (← manifestRev? manifest "mathlib").getD ""
    IO.FS.writeBinFile (j.out / "lake-manifest.json") (← IO.FS.readBinFile manifest)
  let ixe := j.ixe
  let mut binding := ""
  for f in [j.logs / "compile-export.log", j.logs / "ixck.log"] do
    if binding.isEmpty && (← f.pathExists) then
      binding := (findBinding (← readText f)).getD ""
  let sha (p : FilePath) : IO String := do
    if ← p.pathExists then sha256 p else pure ""
  let metaJson := renderObject [
    ("label", .str label), ("repo", .str (j.m.repoUrl.getD "")), ("pin", .str j.m.pin),
    ("subdir", .str (j.m.subDir.getD "")), ("toolchain", .str s!"leanprover/lean4:{j.m.tag}"),
    ("mathlib", .str mathlibRev), ("targets", .str (" ".intercalate j.m.targets)),
    ("ix_rev", .str j.cfg.ixRev), ("binding", .str binding),
    ("ixck_rc", .str (← readState j "ixck.rc")),
    ("build_secs", .str (← readState j "build.secs")),
    ("ixon_secs", .str (← readState j "ixon.secs")),
    ("tar_bytes", toJson (← fileSize tarball)), ("tar_sha256", .str (← sha tarball)),
    ("ixe_bytes", toJson (← fileSize ixe)), ("ixe_sha256", .str (← sha ixe)),
    ("has_fixups", .str (if ← nonEmpty (j.out / "fixups.patch") then "yes" else "no"))]
  IO.FS.writeFile (j.out / "meta.json") (metaJson ++ "\n")

  let logOut := j.out / "logs"
  IO.FS.createDirAll logOut
  for e in ← j.logs.readDir do
    let name := e.fileName
    let kept := [".log", ".err", ".json", ".stderr"].any (name.endsWith ·)
    if kept && name != "publish.log" && (← nonEmpty e.path) then
      run o { prog := "zstd", args := #["-q", "-f", "-T0", e.path.toString, "-o",
        (logOut / s!"{name}.zst").toString] }

  let upload (p : FilePath) (key : String) : IO Unit := do
    if ← nonEmpty p then
      run o (j.cfg.awsS3 #["cp", "--only-show-errors", p.toString, s!"{dest}/{key}"])
  upload tarball s!"{label}-dot-lake.tar.zst"
  upload ixe s!"{label}.ixe"
  upload (j.out / "meta.json") "meta.json"
  upload (j.out / s!"{label}.roots.txt") s!"{label}.roots.txt"
  upload (j.out / s!"{label}.driver.lean") s!"{label}.driver.lean"
  upload (j.out / "lake-manifest.json") "lake-manifest.json"
  upload (j.out / "fixups.patch") "fixups.patch"
  run o (j.cfg.awsS3 #["sync", "--only-show-errors", s!"{logOut}/", s!"{dest}/logs/"])

  o.say "[publish] remote listing:"
  let listing ← capture (j.cfg.awsS3 #["ls", s!"{dest}/"])
  for l in lines listing do o.say l
  for f in [tarball, ixe] do
    if ← nonEmpty f then
      let remote ← capture (j.cfg.awsS3 #["ls", s!"{dest}/{f.fileName.getD ""}"])
      let size := ((remote.splitOn " ").filter (· ≠ "")).getD 2 ""
      unless size == toString (← fileSize f) do
        throw <| .userError s!"[publish] size mismatch for {f} (remote {size})"
  o.say s!"[publish] ok: {dest}"

end Pipeline
