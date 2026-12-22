import Lean.Data.Json
import Pipeline.Publish

/-!
Restoring a published member: check the source out at its pin, apply the published fixups,
unpack the `.lake` tarball over the project, download the `.ixe`, and have Lake confirm that
every target is up to date. Lake validates traces by hash, so this needs the same toolchain and
platform as the build; the checkout path may differ.
-/

namespace Pipeline

open System

def restore (j : Job) : IO Unit := do
  let o := Out.console
  let label := j.m.label
  let dest ← j.dest
  j.mkDirs
  if ← succeeds (j.cfg.awsS3 #["ls", s!"{dest}/{label}.ixe"]) then
    run o (j.cfg.awsS3 #["cp", "--only-show-errors", s!"{dest}/{label}.ixe", j.ixe.toString])
  else
    o.say s!"[restore] no .ixe at {dest}/{label}.ixe"
  run o (j.cfg.awsS3 #["cp", "--only-show-errors", s!"{dest}/meta.json", (j.out / "meta.json").toString])
  let some url := j.m.repoUrl | return
  if j.m.noOleans then return

  checkoutPin j o url
  if ← succeeds (j.cfg.awsS3 #["ls", s!"{dest}/fixups.patch"]) then
    let patch := j.out / "fixups.patch"
    run o (j.cfg.awsS3 #["cp", "--only-show-errors", s!"{dest}/fixups.patch", patch.toString])
    if ← nonEmpty patch then run o (git j.src #["apply", patch.toString])

  let tarball := j.tarball
  run o (j.cfg.awsS3 #["cp", "--only-show-errors", s!"{dest}/{label}-dot-lake.tar.zst", tarball.toString])
  let want ← match Lean.Json.parse (← readText (j.out / "meta.json")) >>=
      (·.getObjValAs? String "tar_sha256") with
    | .ok s => pure s
    | .error e => throw <| .userError s!"[restore] meta.json: {e}"
  unless (← sha256 tarball) == want do throw <| .userError "[restore] tarball digest mismatch"
  run o { prog := "tar", args := #["-C", j.proj.toString, "-I", "zstd -T0", "-xf",
    tarball.toString] }

  run o { prog := "lake", args := #["build"] ++ j.m.targets.toArray ++ #["--no-build"]
          cwd := j.proj }
  IO.FS.writeFile (j.state / "build.ok") ""
  o.say s!"[restore] {label} is up to date in {j.proj}"

end Pipeline
