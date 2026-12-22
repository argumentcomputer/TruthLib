import Lean.Data.Json

/-! JSON output in the layout `jq` prints: two-space indentation, one member per line. -/

namespace Pipeline

open Lean

partial def renderJson (j : Json) (indent : String := "") : String :=
  let inner := indent ++ "  "
  match j with
  | .arr xs =>
    if xs.isEmpty then "[]"
    else "[\n" ++ ",\n".intercalate (xs.toList.map (inner ++ renderJson · inner)) ++ "\n" ++
      indent ++ "]"
  | .obj kvs =>
    if kvs.isEmpty then "{}"
    else "{\n" ++ ",\n".intercalate (kvs.toList.map fun (k, v) =>
      s!"{inner}{(Json.str k).compress}: {renderJson v inner}") ++ "\n" ++ indent ++ "}"
  | j => j.compress

/-- An object with its fields in the given order. -/
def renderObject (fields : List (String × Json)) : String :=
  let body := fields.map fun (k, v) => s!"  {(Json.str k).compress}: {renderJson v "  "}"
  "{\n" ++ ",\n".intercalate body ++ "\n}"

end Pipeline
