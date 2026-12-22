import Lean.Data.Json
import Pipeline

open Pipeline Lean

def usage : String := "truthlib: build TruthLib members with elan + Lake, compile them to Ixon
environments (`.ixe`) with `ix`, and publish both to S3.

usage: truthlib <command> [args]

  members [--json]                 list the members
  status [Label...]                stage markers per member (default: all)
  run [--stages S] <Label>...      run stages for each member in turn, in this process
  launch [--stages S] [--mem-max SIZE] [--threads N] [--unit NAME] [--wait] <Label>...
                                   run them in a memory-capped systemd user unit
                                   (default unit tl-<labels>, log <root>/logs/<unit>.log);
                                   print the unit name, and with --wait block until it ends
  wait <unit> [Label...]           block until a launched unit ends, then show the outcome
  restore <Label>...               fetch a published member's oleans and .ixe into the work root
  catalog <out.ixc> <Label>...     assemble and deep-verify a catalog from local .ixe files
                                   (labels in dependency order)
  exporters <ix-src> [tag...]      build the patched lean4export and certificates per toolchain
  smoke <tag>                      export, compile and kernel-check a small module on one toolchain
  help                             this text

S is a comma-separated subset of build,ixon,publish (default: all three). SIZE defaults to 880G;
N sets LEAN_NUM_THREADS inside the unit.

environment:
  TRUTHLIB_BUILD_ROOT  work directory (default ~/repos/truthlib-build)
  TRUTHLIB_BUCKET      S3 bucket URI (required for publish, restore, and module archives)
  TRUTHLIB_PREFIX      key prefix inside the bucket (default truthlib)
  TRUTHLIB_AWS         AWS CLI executable for S3 transfers (default aws)
  TRUTHLIB_WORKERS     worker count for parallel ix stages (default nproc)
  IX, IX_REV           the ix binary (default <root>/ix-result/bin/ix) and its revision
"

structure Args where
  opts : List (String × String) := []
  flags : List String := []
  rest : List String := []

/-- Splits `args` into options that take a value, flags, and positional arguments. -/
def parseArgs (valued flags : List String) : List String → Except String Args
  | [] => .ok {}
  | a :: as =>
    if valued.contains a then
      match as with
      | v :: as' => do let r ← parseArgs valued flags as'; pure { r with opts := (a, v) :: r.opts }
      | [] => .error s!"{a} needs a value"
    else if flags.contains a then do
      let r ← parseArgs valued flags as
      pure { r with flags := a :: r.flags }
    else if a.startsWith "--" then .error s!"unknown option {a}"
    else do
      let r ← parseArgs valued flags as
      pure { r with rest := a :: r.rest }

def Args.opt? (a : Args) (k : String) : Option String := (a.opts.find? (·.1 == k)).map (·.2)

def Args.stages (a : Args) : Except String (List Stage) :=
  match a.opt? "--stages" with
  | some s => parseStages s
  | none => .ok allStages

def memberFields (m : Member) : List (String × Json) :=
  let opt (o : Option String) : Json := match o with | some s => .str s | none => .null
  [("label", .str m.label), ("repo", opt m.repoUrl), ("pin", .str m.pin),
    ("subdir", opt m.subDir), ("toolchain", .str m.tag), ("targets", toJson m.targets),
    ("roots", toJson m.roots), ("discover", .bool m.discover), ("exclude", toJson m.exclude),
    ("cache_get", .str m.cacheGet.name), ("driver_file", opt m.driverFile),
    ("no_oleans", .bool m.noOleans)]

def listMembers (json : Bool) : IO Unit := do
  if json then
    let objs := members.map fun m => "  " ++ (renderObject (memberFields m)).replace "\n" "\n  "
    IO.println ("[\n" ++ ",\n".intercalate objs ++ "\n]")
  else
    for m in members do
      let src := match m.repoUrl, m.subDir with
        | some r, some d => s!"{r} ({d})"
        | some r, none => r
        | none, _ => s!"(no repository; driver {m.driverFile.getD "-"})"
      IO.println s!"{pad 24 m.label}{pad 13 m.tag}{pad 14 (cut 12 m.pin)}{src}"

def need (cond : Bool) (msg : String) : Except String Unit :=
  if cond then .ok () else .error msg

def dispatch (cmd : String) (args : List String) : IO UInt32 := do
  let fail (msg : String) : IO UInt32 := do IO.eprintln s!"truthlib {cmd}: {msg}"; pure 2
  let parse (valued flags : List String) : IO (Except String Args) :=
    pure (parseArgs valued flags args)
  match cmd with
  | "help" | "--help" | "-h" => IO.print usage; return 0
  | "members" =>
    let .ok a ← parse [] ["--json"] | fail "usage: members [--json]"
    listMembers (a.flags.contains "--json"); return 0
  | "status" =>
    let .ok a ← parse [] [] | fail "usage: status [Label...]"
    let cfg ← Config.load
    let labels := if a.rest.isEmpty then members.map (·.label) else a.rest
    printStatus cfg labels; return 0
  | "run" =>
    let .ok a ← parse ["--stages"] [] | fail "usage: run [--stages S] <Label>..."
    let stages ← match a.stages with
      | .ok s => pure s
      | .error e => return (← fail e)
    if a.rest.isEmpty then fail "usage: run [--stages S] <Label>..." else
    let cfg ← Config.load
    return if ← runMembers cfg stages a.rest then 0 else 1
  | "launch" =>
    let .ok a ← parse ["--stages", "--mem-max", "--threads", "--unit"] ["--wait"]
      | fail "usage: launch [--stages S] [--mem-max SIZE] [--threads N] [--unit NAME] [--wait] <Label>..."
    let stages ← match a.stages with
      | .ok s => pure s
      | .error e => return (← fail e)
    if a.rest.isEmpty then fail "no members given" else
    let cfg ← Config.load
    let opts : LaunchOpts := {
      stages
      memMax := (a.opt? "--mem-max").getD "880G"
      threads := a.opt? "--threads"
      unit := a.opt? "--unit"
      wait := a.flags.contains "--wait" }
    launch cfg opts a.rest
    return 0
  | "wait" =>
    let .ok { rest := unit :: labels, .. } ← parse [] [] | fail "usage: wait <unit> [Label...]"
    waitUnit (← Config.load) unit labels; return 0
  | "restore" =>
    let .ok { rest := labels@(_ :: _), .. } ← parse [] [] | fail "usage: restore <Label>..."
    let cfg ← Config.load
    for l in labels do restore (Job.mk cfg (← findMember l))
    return 0
  | "catalog" =>
    let .ok { rest := out :: labels@(_ :: _), .. } ← parse [] []
      | fail "usage: catalog <out.ixc> <Label>..."
    assembleCatalog (← Config.load) out labels; return 0
  | "exporters" =>
    let .ok { rest := ixSrc :: tags, .. } ← parse [] [] | fail "usage: exporters <ix-src> [tag...]"
    buildExporters (← Config.load) ixSrc tags; return 0
  | "smoke" =>
    let .ok { rest := [tag], .. } ← parse [] [] | fail "usage: smoke <tag>"
    smoke (← Config.load) tag; return 0
  | _ => IO.eprint usage; return 2

def main (args : List String) : IO UInt32 := do
  match args with
  | [] => IO.print usage; return 0
  | cmd :: rest =>
    try dispatch cmd rest
    catch e => IO.eprintln s!"truthlib {cmd}: {errorText e}"; return 1
