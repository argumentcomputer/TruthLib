import Std.Time
import Pipeline.Publish

/-!
Running the stages for members, in this process or in a memory-capped systemd user unit, and
reporting their state.

Each stage leaves `state/<Label>/<stage>.ok` (and `<stage>.secs`) or `<stage>.fail` holding the
exit code; a stage with an `.ok` marker is skipped. A stage that runs to success clears the `.ok`
markers of the stages after it, so a rebuilt member is recompiled and a recompiled environment is
republished. A failed `build` stops the member, a failed `ixon` does not stop `publish`, and the
next member runs either way.
-/

namespace Pipeline

open System

inductive Stage where
  | build
  | ixon
  | publish
  deriving BEq

def Stage.name : Stage → String
  | .build => "build"
  | .ixon => "ixon"
  | .publish => "publish"

def allStages : List Stage := [.build, .ixon, .publish]

/-- Parses a comma-separated stage list such as `build,publish`. -/
def parseStages (s : String) : Except String (List Stage) :=
  (s.splitOn ",").filter (· ≠ "") |>.mapM fun n =>
    match allStages.find? (·.name == n) with
    | some st => .ok st
    | none => .error s!"unknown stage {n} (stages: build, ixon, publish)"

def Stage.run : Stage → Job → Out → IO Unit
  | .build => buildStage
  | .ixon => ixonStage
  | .publish => publishStage

def timestamp : IO String := do
  let now ← Std.Time.DateTime.now
  return now.format "uuuu-MM-dd'T'HH:mm:ssxxx"

/-- The cgroup (v2) directory of this process; inside a unit, the unit's cgroup. -/
def cgroupDir : IO (Option FilePath) := do
  try
    let entry := (lines (← IO.FS.readFile "/proc/self/cgroup")).find? (·.startsWith "0::")
    return entry.map fun l => FilePath.mk ("/sys/fs/cgroup" ++ (l.drop 3).copy)
  catch _ => return none

def oomKills (cg : Option FilePath) : IO Nat := do
  let some dir := cg | return 0
  try
    let events := lines (← IO.FS.readFile (dir / "memory.events"))
    match events.find? (·.startsWith "oom_kill ") with
    | some l => return (l.drop "oom_kill ".length).copy.trimAscii.copy.toNat!
    | none => return 0
  catch _ => return 0

def errorText : IO.Error → String
  | .otherError _ details => details
  | e => toString e

/-- Runs `stages` for one member, sweeping its setup files in the background meanwhile.
Returns whether every stage succeeded. -/
def runMember (cfg : Config) (stages : List Stage) (label : String) : IO Bool := do
  let j := Job.mk cfg (← findMember label)
  j.mkDirs
  let runLog := Out.file (j.logs / "run.log")
  let say (msg : String) : IO Unit := do Out.console.say msg; runLog.say msg
  let stop ← IO.mkRef false
  let sweeper ← IO.asTask (prio := .dedicated) do
    while !(← stop.get) do
      try sweepSetupFiles cfg j.ws catch _ => pure ()
      for _ in [0:20] do
        if ← stop.get then break
        IO.sleep 1000
  let cg ← cgroupDir
  let oomBefore ← oomKills cg
  let mut ok := true
  for s in stages do
    let marker (ext : String) := j.state / s!"{s.name}.{ext}"
    if ← (marker "ok").pathExists then
      say s!"[run] {label}: {s.name} already done"
      continue
    cfg.remove (marker "fail")
    let start ← IO.monoMsNow
    say s!"[run] {label}: {s.name} started {← timestamp}"
    let log := j.logs / s!"{s.name}.log"
    IO.FS.writeFile log ""
    let result ← (s.run j (.file log)).toBaseIO
    let secs := ((← IO.monoMsNow) - start) / 1000
    match result with
    | .ok () =>
      IO.FS.writeFile (marker "secs") s!"{secs}\n"
      IO.FS.writeFile (marker "ok") ""
      for later in (allStages.dropWhile (· != s)).drop 1 do
        cfg.remove (j.state / s!"{later.name}.ok")
      say s!"[run] {label}: {s.name} ok in {secs}s"
    | .error e =>
      let rc := match e with | .otherError rc _ => rc | _ => 1
      Out.say (.file log) (errorText e)
      IO.FS.writeFile (marker "fail") s!"{rc}\n"
      say s!"[run] {label}: {s.name} FAILED (exit {rc}) after {secs}s; tail of {log}:"
      for l in ← tailFile 20 log do say s!"[run] | {cut 300 l}"
      let kills ← oomKills cg
      if kills > oomBefore then say s!"[run] cgroup oom_kill {kills - oomBefore}"
      ok := false
      unless s == .ixon do break
  stop.set true
  let _ ← IO.wait sweeper
  IO.FS.writeFile (j.state / "oom_kill") s!"oom_kill {(← oomKills cg) - oomBefore}\n"
  let peak ← match cg with
    | some dir => do try pure (← IO.FS.readFile (dir / "memory.peak")).trimAscii.copy catch _ => pure "?"
    | none => pure "?"
  say s!"[run] cgroup memory peak: {peak} bytes"
  try
    let df ← capture { prog := "df", args := #["-h", cfg.root.toString] }
    say s!"[run] disk: {(lines df).getLast!}"
  catch _ => pure ()
  return ok

/-- Runs the stages for each member in turn. Returns whether all succeeded. -/
def runMembers (cfg : Config) (stages : List Stage) (labels : List String) : IO Bool := do
  for l in labels do discard (findMember l)
  let mut ok := true
  for l in labels do
    ok := (← runMember cfg stages l) && ok
  return ok

def pad (n : Nat) (s : String) : String := s ++ String.ofList (List.replicate (n - s.length) ' ')

def stageCell (j : Job) (s : Stage) : IO String := do
  let f (ext : String) := j.state / s!"{s.name}.{ext}"
  let read (ext : String) : IO String := do
    try pure (← IO.FS.readFile (f ext)).trimAscii.copy catch _ => pure ""
  if ← (f "ok").pathExists then
    let secs ← read "secs"
    let extra ← if s == .ixon then do
        let rc ← readState j "ixck.rc"
        pure (if rc.isEmpty then "" else s!", ixck {rc}")
      else pure ""
    return s!"ok{if secs.isEmpty then "" else s!" {secs}s"}{extra}"
  else if ← (f "fail").pathExists then
    return s!"FAILED ({← read "fail"})"
  else return "-"

def printStatus (cfg : Config) (labels : List String) : IO Unit := do
  IO.println s!"{pad 20 "member"}{pad 16 "build"}{pad 24 "ixon"}{pad 12 "publish"}"
  for l in labels do
    let j := Job.mk cfg (← findMember l)
    let mut row := pad 20 l
    for (s, w) in [(Stage.build, 16), (.ixon, 24), (.publish, 12)] do
      row := row ++ pad w (← stageCell j s)
    let oom := (← readState j "oom_kill").splitOn " "
    if oom.length == 2 && oom[1]! != "0" then row := row ++ s!"oom_kill {oom[1]!}"
    IO.println row.trimAsciiEnd.copy

/-- The default unit name: `tl-` and the lower-cased labels. -/
def unitName (labels : List String) : String := "tl-" ++ "-".intercalate (labels.map (·.toLower))

def systemctl (args : Array String) : Cmd := { prog := "systemctl", args := #["--user"] ++ args }

/-- Blocks until `unit` is no longer active, then prints the members' state and the end of the
unit's log. -/
def waitUnit (cfg : Config) (unit : String) (labels : List String) : IO Unit := do
  while ← succeeds (systemctl #["is-active", "-q", unit]) do IO.sleep 10000
  IO.println s!"== {unit} is no longer active"
  unless labels.isEmpty do printStatus cfg labels
  for l in ← tailFile 20 (cfg.root / "logs" / s!"{unit}.log") do IO.println l

structure LaunchOpts where
  stages : List Stage := allStages
  memMax : String := "880G"
  threads : Option String := none
  unit : Option String := none
  wait : Bool := false

/-- Starts `truthlib run` for `labels` as a transient systemd user unit whose output is appended
to `<root>/logs/<unit>.log`. The memory cap, without swap and with `OOMPolicy=continue`, makes
a runaway build die inside its own cgroup. -/
def launch (cfg : Config) (opts : LaunchOpts) (labels : List String) : IO Unit := do
  for l in labels do discard (findMember l)
  let unit := opts.unit.getD (unitName labels)
  let log := cfg.root / "logs" / s!"{unit}.log"
  IO.FS.createDirAll (cfg.root / "logs")
  discard <| succeeds (systemctl #["reset-failed", unit])
  let threads ← match opts.threads with
    | some t => pure (some t)
    | none => IO.getEnv "LEAN_NUM_THREADS"
  let vars := [("TRUTHLIB_BUILD_ROOT", cfg.root.toString), ("TRUTHLIB_BUCKET", cfg.bucket),
    ("TRUTHLIB_PREFIX", cfg.keyPrefix), ("IX", cfg.ix.toString), ("IX_REV", cfg.ixRev)] ++
    (threads.filter (· ≠ "")).toList.map (("LEAN_NUM_THREADS", ·))
  let props := [s!"MemoryMax={opts.memMax}", "MemorySwapMax=0", "OOMPolicy=continue",
    "TasksMax=infinity", "LimitNOFILE=1048576", s!"StandardOutput=append:{log}",
    s!"StandardError=append:{log}"]
  let stages := ",".intercalate (opts.stages.map (·.name))
  run .console { prog := "systemd-run", args :=
    #["--user", s!"--unit={unit}", "--collect", s!"--working-directory={cfg.root}"] ++
    (props.map (#["-p", ·])).toArray.flatten ++
    (vars.map fun (k, v) => s!"--setenv={k}={v}").toArray ++
    #[cfg.self.toString, "run", "--stages", stages] ++ labels.toArray }
  IO.println unit
  if opts.wait then waitUnit cfg unit labels

end Pipeline
