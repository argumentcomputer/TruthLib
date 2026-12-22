import Pipeline.Ixon

/-!
Per-toolchain exporters, as in `nix/exporters.nix` but on elan toolchains: a patched
`lean4export` and the role-binding certificates exported with it, under
`<root>/exporters/<tag>/`. Also a smoke test that exports, compiles and kernel-checks a small
Init+Std module on one toolchain.
-/

namespace Pipeline

open System

/-- Replaces every occurrence of each pattern, failing when a pattern is absent (the upstream
source changed and the patch no longer applies). -/
def patchFile (path : FilePath) (subs : List (String × String)) : IO Unit := do
  let mut text ← IO.FS.readFile path
  for (pat, repl) in subs do
    unless hasSubstr text pat do throw <| .userError s!"{path}: pattern not found: {pat}"
    text := text.replace pat repl
  IO.FS.writeFile path text

/-- Drops the certificates from `String.back (ofList xs)` on and closes the namespace. -/
def cutBeforeStringBack (text : String) : String :=
  let ls := lines text
  let kept := ls.takeWhile (!·.startsWith "/-- `String.back (ofList xs)`")
  unlines (if kept.length < ls.length then kept ++ ["end Ix.Kernel.PinGen"] else kept)

def certModuleDir : FilePath := "IxCK" / "Kernel" / "PinGen"

/-- Builds the exporter for one toolchain. `ixSrc` is a checkout of `ix` at the revision the
`ix` binary was built from; the certificate module is taken from it. -/
def buildExporter (cfg : Config) (e : Exporter) (ixSrc : FilePath) : IO Unit := do
  let o := Out.console
  let dir := cfg.root / "exporters" / e.tag
  unless ← (dir / ".git").isDir do
    IO.FS.createDirAll dir
    run o (git dir #["init", "-q"])
    run o (git dir #["remote", "add", "origin", "https://github.com/leanprover/lean4export"])
  run o (git dir #["fetch", "-q", "--depth", "1", "origin", e.rev])
  run o (git dir #["checkout", "-q", "-f", "FETCH_HEAD"])
  -- Keep `_private`/`_cstage`/`_unsafe_rec` constants in whole-library exports.
  patchFile (dir / "Main.lean") [
    ("env.constants.toList.map Prod.fst |>.filter (!·.isInternal)",
      "env.constants.toList.map Prod.fst")]
  -- Hash-cons by structural equality so binder names and annotations survive.
  patchFile (dir / "Export.lean") [
    ("visitedExprs : HashMap Expr Nat", "visitedExprs : HashMap ExprStructEq Nat"),
    ("getIdx e \"ie\"", "getIdx (ExprStructEq.mk e) \"ie\"")]
  IO.FS.writeFile (dir / "lean-toolchain") s!"leanprover/lean4:{e.tag}\n"
  run o { prog := "lake", args := #["build", "--wfail", "lean4export"], cwd := dir }

  let certFile := match e.variant with
    | .v435plus => ixSrc / "Tests" / "Fixtures" / "toolchains" / "Certs-4.35.0.lean"
    | _ => ixSrc / certModuleDir / "Certs.lean"
  let certText ← IO.FS.readFile certFile
  let certText := if e.variant == .pre430 then cutBeforeStringBack certText else certText
  IO.FS.createDirAll (dir / "cert-src" / certModuleDir)
  IO.FS.createDirAll (dir / "cert-olean" / certModuleDir)
  IO.FS.writeFile (dir / "cert-src" / certModuleDir / "Certs.lean") certText
  run o { prog := "lean", cwd := dir / "cert-src", args := #["-E", "warning", "--root=.", "-o",
    ("../cert-olean" / certModuleDir / "Certs.olean").toString,
    (certModuleDir / "Certs.lean").toString] }
  let libdir ← capture { prog := "lean", args := #["--print-libdir"], cwd := dir }
  let certs := dir / "certs.ndjson"
  runExport o e.tag dir ((dir / "cert-olean").toString ++ ":" ++ libdir) ["IxCK.Kernel.PinGen.Certs"] certs
    (dir / "certs.stderr") dir
  unless ← nonEmpty certs do throw <| .userError s!"{certs} is empty"
  let version ← capture { prog := "lean", args := #["--version"], cwd := dir }
  o.say s!"OK {e.tag}: {cut 60 version} | certs.ndjson {← fileSize certs} bytes, \
    {← countNewlines certs} lines"

/-- Builds the exporters for `tags`, or for every toolchain when `tags` is empty. -/
def buildExporters (cfg : Config) (ixSrc : FilePath) (tags : List String) : IO Unit := do
  for t in tags do
    unless exporters.any (·.tag == t) do throw <| .userError s!"no exporter for {t}"
  let cwd ← IO.currentDir
  let ixSrc := if ixSrc.isAbsolute then ixSrc else cwd / ixSrc
  for e in exporters do
    if tags.isEmpty || tags.contains e.tag then buildExporter cfg e ixSrc

def smokeSource : String := "import Std

namespace Smoke

def greeting : String := \"ixon\"

def total (xs : List Nat) : Nat := xs.foldl (· + ·) 0

theorem two_add_two : 2 + 2 = 4 := by decide

theorem add_comm' (a b : Nat) : a + b = b + a := Nat.add_comm a b

theorem total_nil : total [] = 0 := rfl

theorem excluded_middle (p : Prop) : p ∨ ¬p := Classical.em p

end Smoke
"

/-- Compiles `Smoke.lean` on toolchain `tag`, exports it with that toolchain's exporter, compiles
the export to an `.ixe` and kernel-checks it, under `<root>/smoke/<tag>/`. -/
def smoke (cfg : Config) (tag : String) : IO Unit := do
  let o := Out.console
  let dir := cfg.root / "smoke" / tag
  let exporter := cfg.root / "exporters" / tag
  unless ← (exporter / "certs.ndjson").pathExists do
    throw <| .userError s!"no exporter for {tag}; run `truthlib exporters <ix-src> {tag}`"
  IO.FS.createDirAll (dir / "src")
  IO.FS.createDirAll (dir / "olean")
  IO.FS.writeFile (dir / "src" / "Smoke.lean") smokeSource
  IO.FS.writeFile (dir / "lean-toolchain") s!"leanprover/lean4:{tag}\n"
  run o { prog := "lean", args := #["--root=.", "-o", "../olean/Smoke.olean", "Smoke.lean"]
          cwd := dir / "src" }
  let libdir ← capture { prog := "lean", args := #["--print-libdir"], cwd := dir }
  let ndjson := dir / "smoke.ndjson"
  runExport o "smoke" exporter ((dir / "olean").toString ++ ":" ++ libdir) ["Smoke"] ndjson
    (dir / "export.stderr") dir
  o.say s!"[smoke] smoke.ndjson {← fileSize ndjson} bytes, {← countNewlines ndjson} lines"
  let ixe := dir / "smoke.ixe"
  cfg.remove ixe
  compileExport cfg o "smoke" ndjson (exporter / "certs.ndjson") ixe (dir / "compile-export.log")
  let rc ← kernelCheck cfg o "smoke" tag ixe dir
  unless rc == 0 || rc == 9 do throw <| .userError s!"[smoke] kernel check exited with {rc}"
  o.say s!"OK {tag}: {← fileSize ixe} byte .ixe, kernel check exit {rc}"

end Pipeline
