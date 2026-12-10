import TestEnv.Echo
import LSpec
import Lake.Toml
import Lean.Data.Json

open Lean Lake.Toml

namespace TestEnv

/- Pure code -/

def keyName (name : Lean.Name) : String := name.toString (escape := false)

partial def insertAt (json : Json) (path : List String) (value : Json) : Json :=
  match path with
  | [] => value
  | key :: rest => json.setObjVal! key (insertAt ((json.getObjVal? key).toOption.getD (Json.mkObj [])) rest value)

/-- toml as json · dotted keys become nested objects -/
partial def jsonOf : Value → Json
  | .string _ text => toJson text
  | .integer _ number => toJson number
  | .boolean _ flag => toJson flag
  | .array _ values => Json.arr (values.map jsonOf)
  | .table _ table => table.items.foldl (init := Json.mkObj []) fun json (name, value) =>
      insertAt json (name.components.map keyName) (jsonOf value)
  | _ => Json.null

/- IO -/

def assertRequirement (name : String) (requirement : Prop) [Decidable requirement] : LSpec.AssertM Unit :=
  LSpec.expect (decide requirement) name

def assertResult (result : Except String Unit) : LSpec.AssertM Unit :=
  match result with
  | .ok () => pure ()
  | .error reason => LSpec.fail reason

end TestEnv
