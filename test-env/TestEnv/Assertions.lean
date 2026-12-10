import LSpec

namespace TestEnv

/- IO -/

def assertRequirement (name : String) (requirement : Prop) [Decidable requirement] : LSpec.AssertM Unit :=
  LSpec.expect (decide requirement) name

def assertResult (result : Except String Unit) : LSpec.AssertM Unit :=
  match result with
  | .ok () => pure ()
  | .error reason => LSpec.fail reason

end TestEnv
