import Pipeline.Members
import Pipeline.Proc

/-!
Settings read from the environment, and the per-member paths derived from them.

| Variable | Default |
| :--- | :--- |
| `TRUTHLIB_BUILD_ROOT` | `$HOME/repos/truthlib-build` |
| `TRUTHLIB_BUCKET` | *(none; required for S3 stages, e.g. `s3://my-bucket`)* |
| `TRUTHLIB_PREFIX` | `truthlib` |
| `TRUTHLIB_AWS` | `aws` |
| `TRUTHLIB_WORKERS` | all host CPUs (`nproc`) |
| `IX` | `<root>/ix-result/bin/ix` |
| `IX_REV` | the revision `ix-result` is built from |
-/

namespace Pipeline

open System

structure Config where
  /-- Work directory for workspaces, outputs, logs and state. Absolute. -/
  root : FilePath
  bucket : String
  /-- Key prefix inside the bucket under which members are published. -/
  keyPrefix : String
  /-- AWS CLI executable for S3 transfers (`TRUTHLIB_AWS`). -/
  awsBin : String
  /-- Worker count passed to parallel `ix` stages (`TRUTHLIB_WORKERS`, default `nproc`). -/
  workers : Nat
  ix : FilePath
  /-- Recorded in `meta.json`; must be the revision `ix` was built from. -/
  ixRev : String
  /-- This executable, which `launch` starts inside the unit. -/
  self : FilePath
  /-- The TruthLib checkout this executable was built in; `driverFile`s are relative to it. -/
  repo : FilePath

def defaultBucket : String := ""
def defaultIxRev : String := "c4a3bcaaefe048fac622e278b5164e2846661cd1"

def Config.requireBucket (c : Config) : IO String := do
  if c.bucket.isEmpty then
    throw <| .userError "TRUTHLIB_BUCKET must be set (e.g. s3://your-bucket) for S3 operations"
  return c.bucket

def Config.storeDir (c : Config) : FilePath := c.root / ".ix-store"

def Config.awsS3 (c : Config) (args : Array String) : Cmd :=
  { prog := c.awsBin, args := #["s3"] ++ args }

def detectWorkers : IO Nat := do
  match ← IO.getEnv "TRUTHLIB_WORKERS" with
  | some s =>
    match s.trimAscii.toNat? with
    | some n => if n > 0 then return n
    | none => pure ()
  | none => pure ()
  try
    let s ← capture { prog := "nproc" }
    return (s.toNat?.getD 32).max 1
  catch _ =>
    return 32

def Config.load : IO Config := do
  let home := (← IO.getEnv "HOME").getD "/"
  let env (k d : String) : IO String := do
    match ← IO.getEnv k with
    | some v => if v.isEmpty then pure d else pure v
    | none => pure d
  let rootStr ← env "TRUTHLIB_BUILD_ROOT" s!"{home}/repos/truthlib-build"
  let cwd ← IO.currentDir
  let root := FilePath.mk rootStr
  let root := if root.isAbsolute then root else cwd / root
  let root := FilePath.mk ((root.toString.dropEndWhile (· == '/')).copy)
  let self ← IO.appPath
  -- `<repo>/pipeline/.lake/build/bin/truthlib`
  let repo := ((self.parent >>= (·.parent) >>= (·.parent) >>= (·.parent) >>= (·.parent))).getD "."
  return {
    root
    bucket := ← env "TRUTHLIB_BUCKET" defaultBucket
    keyPrefix := ← env "TRUTHLIB_PREFIX" "truthlib"
    awsBin := ← env "TRUTHLIB_AWS" "aws"
    workers := ← detectWorkers
    ix := ← env "IX" (root / "ix-result" / "bin" / "ix").toString
    ixRev := ← env "IX_REV" defaultIxRev
    self, repo }

/-- Deletes one file, which must lie below the work root. Never deletes directories. -/
def Config.remove (c : Config) (path : FilePath) : IO Unit := do
  unless path.isAbsolute && path.toString.startsWith (c.root.toString ++ "/") &&
      !path.components.contains ".." do
    throw <| .userError s!"refusing to delete {path}: not below {c.root}"
  try IO.FS.removeFile path catch
    | .noFileOrDirectory .. => pure ()
    | e => throw e

/-- A member together with the settings it is processed under. -/
structure Job where
  cfg : Config
  m : Member

namespace Job

def ws (j : Job) : FilePath := j.cfg.root / "ws" / j.m.label
/-- The repository checkout. -/
def src (j : Job) : FilePath := j.ws / "src"
/-- The Lake project inside the checkout. -/
def proj (j : Job) : FilePath := match j.m.subDir with
  | some d => j.src / d
  | none => j.src
def out (j : Job) : FilePath := j.cfg.root / "out" / j.m.label
def logs (j : Job) : FilePath := j.cfg.root / "logs" / j.m.label
def state (j : Job) : FilePath := j.cfg.root / "state" / j.m.label
def ixe (j : Job) : FilePath := j.out / s!"{j.m.label}.ixe"
def tarball (j : Job) : FilePath := j.out / s!"{j.m.label}-dot-lake.tar.zst"
/-- Where the member's `moduleArchives` are downloaded. -/
def archives (j : Job) : FilePath := j.ws / "module-archives"

/-- `<bucket>/<prefix>/<Label>/<pin>/lean-<version>` -/
def dest (j : Job) : IO String := do
  let bucket ← j.cfg.requireBucket
  return s!"{bucket}/{j.cfg.keyPrefix}/{j.m.label}/{j.m.pin}/lean-{(j.m.tag.dropWhile (· == 'v')).copy}"

/-- Whether the member has a Lake project whose `.lake` is published. -/
def hasOleans (j : Job) : Bool := j.m.repoUrl.isSome && !j.m.noOleans

def mkDirs (j : Job) : IO Unit :=
  for d in [j.ws, j.out, j.logs, j.state] do IO.FS.createDirAll d

end Job

/-- `git` in `dir`. -/
def git (dir : FilePath) (args : Array String) : Cmd :=
  { prog := "git", args := #["-C", dir.toString] ++ args }

/-- Clones the member's repository into `ws/<Label>/src` if needed and checks out its pin. A
checkout whose `HEAD` is already at the pin is left alone, so local fixes survive. -/
def checkoutPin (j : Job) (o : Out) (url : String) : IO Unit := do
  unless ← (j.src / ".git").isDir do
    IO.FS.createDirAll j.src
    run o (git j.src #["init", "-q"])
    run o (git j.src #["remote", "add", "origin", url])
  let head ← try capture (git j.src #["rev-parse", "-q", "--verify", "HEAD"]) catch _ => pure ""
  if head != j.m.pin then
    run o (git j.src #["fetch", "-q", "--depth", "1", "origin", j.m.pin])
    run o (git j.src #["checkout", "-q", "FETCH_HEAD"])

end Pipeline
