import Std.Data.HashSet

/-!
Running child processes and small file helpers.

Children never inherit the variables Lake exports for its own toolchain: members use other
toolchains, which elan selects from each project's `lean-toolchain`, and an inherited
`ELAN_TOOLCHAIN`, `LEAN_PATH` or `LD_LIBRARY_PATH` would override that choice. `PATH` is fixed
so that `lake` and `lean` resolve to elan's proxies.

`IO.Process` can only pipe or inherit a child's output, so commands whose output goes to a file
run under `sh -c 'exec "$@" >file'`. The child then writes the file itself: `lean4export`'s
multi-gigabyte stdout never passes through this process, and logs can be followed while a
command runs.
-/

namespace Pipeline

open System

/-- File contents as text; invalid UTF-8 bytes become `?`. -/
def readText (path : FilePath) : IO String := do
  let bytes ← IO.FS.readBinFile path
  match String.fromUTF8? bytes with
  | some s => pure s
  | none => pure <| String.ofList <| bytes.toList.map fun b =>
      if b < 128 then Char.ofNat b.toNat else '?'

def lines (s : String) : List String :=
  match s.splitOn "\n" with
  | [] => []
  | ls => if ls.getLast! == "" then ls.dropLast else ls

def tailLines (n : Nat) (s : String) : List String :=
  let ls := lines s
  ls.drop (ls.length - n)

/-- Variables Lake sets for the toolchain it runs on. -/
def lakeVars : List String := [
  "ELAN", "ELAN_TOOLCHAIN", "LAKE", "LAKE_HOME", "LAKE_CONFIG", "LAKE_CACHE_DIR",
  "LAKE_ARTIFACT_CACHE", "LAKE_NO_CACHE", "LAKE_PKG_URL_MAP", "LAKE_RESTORE_ARTIFACTS",
  "LEAN", "LEAN_AR", "LEAN_CC", "LEAN_GITHASH", "LEAN_PATH", "LEAN_SRC_PATH", "LEAN_SYSROOT",
  "LEAN_RECURSION_COUNT"]

/-- The environment changes applied to every child. `LD_LIBRARY_PATH` keeps the entries that
Lake did not add (those under its toolchain or a package's `.lake/build/lib`). -/
def childEnv : IO (Array (String × Option String)) := do
  let home := (← IO.getEnv "HOME").getD "/"
  let path := s!"{home}/.elan/bin:{home}/.nix-profile/bin:/nix/var/nix/profiles/default/bin:" ++
    "/usr/local/bin:/usr/bin:/bin"
  let sysroot ← IO.getEnv "LEAN_SYSROOT"
  let keep (dir : String) : Bool :=
    !dir.isEmpty && !dir.endsWith "/.lake/build/lib" &&
      !(sysroot.any fun r => !r.isEmpty && dir.startsWith r)
  let ldPath := ((← IO.getEnv "LD_LIBRARY_PATH").getD "").splitOn ":" |>.filter keep
  let ld := if ldPath.isEmpty then none else some (":".intercalate ldPath)
  return (lakeVars.map (·, none)).toArray ++ #[("PATH", some path), ("LD_LIBRARY_PATH", ld)]

/-- Where a command's messages and its children's output go. -/
inductive Out where
  /-- This process's stdout; children inherit it. -/
  | console
  /-- Appended to a log file. -/
  | file (path : FilePath)

def appendText (path : FilePath) (text : String) : IO Unit := do
  let h ← IO.FS.Handle.mk path .append
  h.putStr text
  h.flush

def Out.say (o : Out) (msg : String) : IO Unit :=
  match o with
  | .console => do IO.println msg; (← IO.getStdout).flush
  | .file p => appendText p (msg ++ "\n")

structure Cmd where
  prog : String
  args : Array String := #[]
  cwd : Option FilePath := none
  /-- Set on top of `childEnv`. -/
  vars : Array (String × String) := #[]
  /-- File the child reads as its standard input; without one it reads nothing. -/
  stdin : Option FilePath := none

/-- The command line for messages, with long argument lists (module roots) shortened. -/
def Cmd.show (c : Cmd) : String :=
  let shown := c.args.toList.take 8 ++ (if c.args.size > 8 then ["…"] else [])
  " ".intercalate (c.prog :: shown)

/-- Thrown when a child exits with a non-zero code. -/
def exitError (c : Cmd) (rc : UInt32) : IO.Error :=
  .otherError rc s!"`{c.show}` exited with code {rc}"

/-- Runs `c` and returns its exit code. Its stdout goes to `stdout` (truncated) when given, its
stderr to `stderr` (truncated; the same path as `stdout` merges the two); everything else goes
to `o`. -/
def exec (o : Out) (c : Cmd) (stdout stderr : Option FilePath := none) : IO UInt32 := do
  let outTarget := stdout.orElse fun _ => match o with | .file p => some p | .console => none
  let errTarget := stderr.orElse fun _ => match o with | .file p => some p | .console => none
  let outOp := match stdout, o with
    | some _, _ => " >\"$o\""
    | none, .file _ => " >>\"$o\""
    | none, .console => ""
  let errOp := match stderr, o with
    | some e, _ => if stdout == some e then " 2>&1" else " 2>\"$e\""
    | none, .file _ => if stdout.isSome then " 2>>\"$e\"" else " 2>&1"
    | none, .console => ""
  let inOp := if c.stdin.isSome then " <\"$i\"" else ""
  let (prog, args) :=
    if outOp.isEmpty && errOp.isEmpty && inOp.isEmpty then (c.prog, c.args)
    else
      let script := "o=$1 e=$2 i=$3; shift 3; exec \"$@\"" ++ inOp ++ outOp ++ errOp
      let paths := #[(outTarget.map toString).getD "", (errTarget.map toString).getD "",
        (c.stdin.map toString).getD ""]
      ("/bin/sh", #["-c", script, "sh"] ++ paths ++ #[c.prog] ++ c.args)
  let env := (← childEnv) ++ c.vars.map fun (k, v) => (k, some v)
  let child ← IO.Process.spawn {
    cmd := prog, args, cwd := c.cwd, env, stdin := .null, stdout := .inherit, stderr := .inherit }
  child.wait

/-- Like `exec`, but throws on a non-zero exit. -/
def run (o : Out) (c : Cmd) (stdout stderr : Option FilePath := none) : IO Unit := do
  let rc ← exec o c stdout stderr
  unless rc == 0 do throw (exitError c rc)

/-- Runs `c` and returns its stdout, by default with surrounding whitespace removed. -/
def capture (c : Cmd) (trim := true) : IO String := do
  let env := (← childEnv) ++ c.vars.map fun (k, v) => (k, some v)
  let r ← IO.Process.output { cmd := c.prog, args := c.args, cwd := c.cwd, env, stdin := .null }
  unless r.exitCode == 0 do
    throw <| .otherError r.exitCode
      s!"`{c.show}` exited with code {r.exitCode}: {r.stderr.trimAscii}"
  return if trim then r.stdout.trimAscii.copy else r.stdout

/-- Whether `c` exits with code 0; its output is discarded. -/
def succeeds (c : Cmd) : IO Bool := do
  let env := (← childEnv) ++ c.vars.map fun (k, v) => (k, some v)
  let child ← IO.Process.spawn {
    cmd := c.prog, args := c.args, cwd := c.cwd, env, stdin := .null, stdout := .null,
    stderr := .null }
  return (← child.wait) == 0

/-- Runs `c` and reports `[tag] what wall …s rss …kB` to `o`. The peak RSS comes from
`/usr/bin/time`, when installed and when the output goes to a file it can write beside. -/
def measure (o : Out) (tag what : String) (c : Cmd) (stdout stderr : Option FilePath := none) :
    IO UInt32 := do
  let start ← IO.monoMsNow
  let beside := stdout.orElse fun _ => match o with | .file p => some p | .console => none
  let timeFile ← if ← FilePath.pathExists "/usr/bin/time" then
      pure (beside.map fun p => FilePath.mk (p.toString ++ ".time"))
    else pure none
  let c' := match timeFile with
    | some t => { c with prog := "/usr/bin/time", args := #["-f", "%M", "-o", t.toString, c.prog] ++ c.args }
    | none => c
  let rc ← exec o c' stdout stderr
  let secs := (← IO.monoMsNow) - start
  let rss ← match timeFile with
    | some t =>
      try
        let ls := lines (← IO.FS.readFile t)
        IO.FS.removeFile t
        pure s!" rss {ls.getLast!.trimAscii}kB"
      catch _ => pure ""
    | none => pure ""
  o.say s!"[{tag}] {what} wall {secs / 1000}.{(secs % 1000) / 100}s{rss}"
  return rc

/-- The last `n` lines of a file, or none when it does not exist. -/
def tailFile (n : Nat) (path : FilePath) : IO (List String) := do
  if ← path.pathExists then return tailLines n (← readText path) else return []

def cut (n : Nat) (s : String) : String := String.ofList (s.toList.take n)

def fileSize (path : FilePath) : IO Nat := do
  try return (← path.metadata).byteSize.toNat catch _ => return 0

def nonEmpty (path : FilePath) : IO Bool := return (← fileSize path) > 0

def mtime? (path : FilePath) : IO (Option IO.FS.SystemTime) := do
  try
    let m ← path.metadata
    return if m.type == .file then some m.modified else none
  catch _ => return none

/-- Whether `a` exists and was modified after `b` (or `b` does not exist). -/
def newerThan (a b : FilePath) : IO Bool := do
  match ← mtime? a, ← mtime? b with
  | some ta, some tb => return ta > tb
  | some _, none => return true
  | none, _ => return false

/-- Calls `f` on every regular file below `dir`, without following symlinks. Entries that vanish
during the walk are skipped. -/
partial def forEachFile (dir : FilePath) (f : FilePath → IO Unit) : IO Unit := do
  let entries ← try dir.readDir catch _ => pure #[]
  for e in entries do
    match ← (e.path.symlinkMetadata.toBaseIO) with
    | .ok { type := .dir, .. } => forEachFile e.path f
    | .ok { type := .file, .. } => f e.path
    | _ => pure ()

def countNewlines (path : FilePath) : IO Nat := do
  let h ← IO.FS.Handle.mk path .read
  let mut n := 0
  repeat
    let chunk ← h.read 1048576
    if chunk.isEmpty then break
    for b in chunk do
      if b == 10 then n := n + 1
  return n

def sha256 (path : FilePath) : IO String := do
  let out ← capture { prog := "sha256sum", args := #[path.toString] }
  return (out.splitOn " ").head!

/-- Replaces the first occurrence of `pat` in `s`. -/
def replaceFirst (s pat repl : String) : String :=
  match s.splitOn pat with
  | a :: rest@(_ :: _) => a ++ repl ++ pat.intercalate rest
  | _ => s

/-- Distinct non-blank lines in their first order. -/
def dedupLines (ls : List String) (keepBlank := false) : List String := Id.run do
  let mut seen : Std.HashSet String := {}
  let mut out := #[]
  for l in ls do
    if (keepBlank || !l.trimAscii.isEmpty) && !seen.contains l then
      seen := seen.insert l
      out := out.push l
  return out.toList

def unlines (ls : List String) : String := String.join (ls.map (· ++ "\n"))

end Pipeline
