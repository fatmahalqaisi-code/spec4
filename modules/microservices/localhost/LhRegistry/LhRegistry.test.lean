import «LhRegistry.contract»
import Std.Internal.UV.TCP
import Lean.Data.Json
import Std.Sync.Mutex
import Lake.Toml
import Std.Internal.UV.UDP

namespace LhRegistry

open Classical

/-
<?why>prove the registry and proxy keep their spec and contract through real localhost calls
<?what>composite user falls and edge scenarios over the localhost HTTP contract with toml fixtures
<?how>each scenario runs ordered actions against a started proxy and echo services and compares observations
kind microservice tests at localhost HTTP
boundary loopback only with fixtures in fixtures/LhRegistry
-/

/- Pure code -/

abbrev CaseId := String

abbrev FrameText := String

inductive ScenarioKind where
  | user
  | falls
  | edge

inductive Requirement where
  | validLabel
  | latestRegistrationWins
  | resolves
  | loopbackOnly
  | streamsForwarded
  | upstreamFailure
  | errorStatus
  | forwardedHeaders
  | registerCall
  | lookupCall
  | otherRegistryCall
  | proxyCall

abbrev Coverage := Requirement → Bool

inductive TestAction where
  | startService (port : Port)
  | stopService (port : Port)
  | callRegistry (request : RegistryRequest)
  | callProxy (request : HttpRequest)
  | streamProxy (request : HttpRequest)
  | sendFrame (frame : FrameText)
  | connectFromNetwork (address : IpAddress)
  | startSecondProxy

inductive Observation where
  | done
  | refused
  | registryReplied (response : RegistryResponse)
  | proxyReplied (status : StatusCode) (upstreamPort : Option Port) (forwardedRequest : Option HttpRequest)
  | streamed (firstChunkBeforeLastSent : Bool)
  | frameReceived (frame : FrameText)

structure ForwardExpectation where
  method : HttpMethod
  pathAndQuery : UrlPath
  headersPresent : Headers
  headersAbsent : Headers

inductive Expectation where
  | done
  | refused
  | registryReplied (response : RegistryResponse)
  | proxyReplied (status : StatusCode) (upstreamPort : Option Port) (forward : Option ForwardExpectation)
  | streamed (firstChunkBeforeLastSent : Bool)
  | frameReceived (frame : FrameText)

structure TestStep where
  action : TestAction
  expected : Expectation

abbrev TestSteps := List TestStep

abbrev Observations := List Observation

abbrev StepResults := List (Observation × TestStep)

structure TestScenario where
  kind : ScenarioKind
  covers : Coverage
  steps : TestSteps

abbrev TestSuite := CaseId → Option TestScenario

/-<proposition>the upstream received the expected method path and query with required and forbidden headers-/
def ForwardMet (forward : ForwardExpectation) (request : HttpRequest) : Prop :=
  let sameCall : Prop := request.method = forward.method ∧ request.pathAndQuery = forward.pathAndQuery
  let presentKept : Prop := ∀ header ∈ forward.headersPresent, header ∈ request.headers
  let absentDropped : Prop := ∀ header ∈ forward.headersAbsent, header ∉ request.headers
  sameCall ∧ presentKept ∧ absentDropped

/-<proposition>an observation meets its expectation and nothing reaches the upstream unless a forward is expected-/
def Meets (observation : Observation) (expectation : Expectation) : Prop :=
  match observation, expectation with
  | .done, .done => True
  | .refused, .refused => True
  | .registryReplied response, .registryReplied expectedResponse => response = expectedResponse
  | .proxyReplied status upstreamPort forwardedRequest, .proxyReplied expectedStatus expectedPort expectedForward =>
    let statusMatches : Prop := status = expectedStatus ∧ upstreamPort = expectedPort
    let forwardMatches : Prop :=
      match expectedForward with
      | none => forwardedRequest = none
      | some forward => ∃ request, forwardedRequest = some request ∧ ForwardMet forward request
    statusMatches ∧ forwardMatches
  | .streamed early, .streamed expectedEarly => early = expectedEarly
  | .frameReceived frame, .frameReceived expectedFrame => frame = expectedFrame
  | _, _ => False

/-<proposition>a scenario passes when every step observation meets its expectation in order-/
def ScenarioPasses (scenario : TestScenario) (observed : Observations) : Prop :=
  let sameLength : Prop := observed.length = scenario.steps.length
  let pairs : StepResults := observed.zip scenario.steps
  let everyStepMet : Prop := ∀ pair ∈ pairs, Meets pair.1 pair.2.expected
  sameLength ∧ everyStepMet

/-<proposition>a case exists in the suite with its kind and coverage and passes-/
def CasePasses (suite : TestSuite) (caseId : CaseId) (kind : ScenarioKind) (observed : Observations)
    (covered : TestScenario → Prop) : Prop :=
  ∃ scenario, suite caseId = some scenario ∧ scenario.kind = kind ∧ covered scenario ∧ ScenarioPasses scenario observed

/-<proposition>every requirement is covered by at least one case-/
def SuiteCoversEveryRequirement (suite : TestSuite) : Prop :=
  ∀ requirement, ∃ caseId scenario, suite caseId = some scenario ∧ scenario.covers requirement

/-<user>a service registers and a browser request by name reaches it with route headers-/
def RegisterThenBrowse (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop :=
    scenario.covers .registerCall ∧ scenario.covers .resolves ∧ scenario.covers .proxyCall ∧ scenario.covers .forwardedHeaders
  CasePasses suite "user-register-browse" .user observed covered

/-<user>a restarted service registers a new port and lookup and browsing follow it while a second service keeps its route-/
def ReregisterNewPort (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop :=
    scenario.covers .latestRegistrationWins ∧ scenario.covers .lookupCall ∧ scenario.covers .proxyCall
  CasePasses suite "user-reregister-new-port" .user observed covered

/-<user>a websocket upgrade exchanges frames and a streamed upload passes through without buffering-/
def WebsocketAndStreaming (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop := scenario.covers .streamsForwarded ∧ scenario.covers .proxyCall
  CasePasses suite "user-websocket-stream" .user observed covered

/-<falls>registering before listening fails with 409 and the retry after start succeeds-/
def RegisterBeforeListening (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop := scenario.covers .registerCall ∧ scenario.covers .latestRegistrationWins
  CasePasses suite "falls-register-before-listening" .falls observed covered

/-<falls>privileged or missing ports and bad keys fail with 400 and leave the registry unchanged-/
def BadRegistrations (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop := scenario.covers .registerCall ∧ scenario.covers .validLabel
  CasePasses suite "falls-bad-registrations" .falls observed covered

/-<falls>a stopped service answers 502 until the same port listens again-/
def StoppedService (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop := scenario.covers .upstreamFailure ∧ scenario.covers .errorStatus
  CasePasses suite "falls-stopped-service" .falls observed covered

/-<falls>unknown names answer 404 on lookup and on browsing-/
def UnknownName (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop :=
    scenario.covers .lookupCall ∧ scenario.covers .resolves ∧ scenario.covers .errorStatus
  CasePasses suite "falls-unknown-name" .falls observed covered

/-<edge>client supplied reserved headers in any letter case are dropped and the real route key sent-/
def SpoofedHeaders (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop := scenario.covers .forwardedHeaders
  CasePasses suite "edge-spoofed-headers" .edge observed covered

/-<edge>uppercase hosts resolve while malformed extra or foreign suffixed hosts answer 400-/
def HostShapes (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop :=
    scenario.covers .validLabel ∧ scenario.covers .resolves ∧ scenario.covers .errorStatus
  CasePasses suite "edge-host-shapes" .edge observed covered

/-<edge>the registry host is never proxied and unknown registry calls answer 404-/
def RegistryHostNotProxied (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop := scenario.covers .otherRegistryCall ∧ scenario.covers .resolves
  CasePasses suite "edge-registry-host" .edge observed covered

/-<edge>the proxy refuses network connections and a second proxy cannot start on the same port-/
def LoopbackAndSingleProxy (suite : TestSuite) (observed : Observations) : Prop :=
  let covered (scenario : TestScenario) : Prop := scenario.covers .loopbackOnly
  CasePasses suite "edge-loopback-single-proxy" .edge observed covered

/- IO -/

structure LhRegistryTestEnv where
  startProxy : LhRegistryConfig → IO Unit
  loadSuite : System.FilePath → IO TestSuite
  runAction : TestAction → IO Observation
  cleanup : IO Unit

end LhRegistry

/- step 5 verification · runs the cases above against the built proxy over loopback http
every verdict is `decide` on a proposition above: Meets · the named case via CasePasses · SuiteCoversEveryRequirement
from the spec4 root: lake exe lh-registry-verify PATH_TO_LH_REGISTRY_EXE [STEP3_FIXTURES_DIR] -/

/-! decision procedures for the step 3 propositions · each verdict is `decide` on the spec's own Prop -/

namespace LhRegistry

deriving instance DecidableEq for Header
deriving instance DecidableEq for RegistryResponse
deriving instance DecidableEq for HttpRequest
deriving instance DecidableEq for Requirement
deriving instance DecidableEq for ScenarioKind

instance (forward : ForwardExpectation) (request : HttpRequest) : Decidable (ForwardMet forward request) := by
  dsimp only [ForwardMet]; infer_instance

instance (forwardedRequest : Option HttpRequest) (forward : ForwardExpectation) :
    Decidable (∃ request, forwardedRequest = some request ∧ ForwardMet forward request) :=
  match forwardedRequest with
  | none => isFalse (fun ⟨_, h, _⟩ => nomatch h)
  | some request =>
    if met : ForwardMet forward request then isTrue ⟨request, rfl, met⟩
    else isFalse (fun ⟨_, h, h'⟩ => met (Option.some.inj h ▸ h'))

instance (observation : Observation) (expectation : Expectation) : Decidable (Meets observation expectation) := by
  cases observation <;> cases expectation <;> dsimp only [Meets] <;> (try split) <;> infer_instance

instance (scenario : TestScenario) (observed : Observations) : Decidable (ScenarioPasses scenario observed) := by
  dsimp only [ScenarioPasses]; infer_instance

instance (suite : TestSuite) (caseId : CaseId) (kind : ScenarioKind) (observed : Observations)
    (covered : TestScenario → Prop) [DecidablePred covered] :
    Decidable (CasePasses suite caseId kind observed covered) :=
  match found : suite caseId with
  | none => isFalse (fun ⟨_, h, _⟩ => by rw [found] at h; exact nomatch h)
  | some scenario =>
    if passes : scenario.kind = kind ∧ covered scenario ∧ ScenarioPasses scenario observed then
      isTrue ⟨scenario, found, passes⟩
    else isFalse (fun ⟨other, h, rest⟩ => passes (by rw [found] at h; cases h; exact rest))

/-- every requirement constructor · completeness is proved below so coverage cannot skip one -/
def allRequirements : List Requirement :=
  [.validLabel, .latestRegistrationWins, .resolves, .loopbackOnly, .streamsForwarded, .upstreamFailure,
   .errorStatus, .forwardedHeaders, .registerCall, .lookupCall, .otherRegistryCall, .proxyCall]

theorem allRequirements_complete (requirement : Requirement) : requirement ∈ allRequirements := by
  cases requirement <;> simp [allRequirements]

/-- a suite built from loaded cases -/
def suiteOf (cases : List (CaseId × TestScenario)) : TestSuite :=
  fun caseId => (cases.find? (fun entry => entry.1 == caseId)).map (·.2)

/-- the scenario stored under a case id covers a requirement -/
def coveredBy (suite : TestSuite) (caseId : CaseId) (requirement : Requirement) : Bool :=
  match suite caseId with
  | some scenario => scenario.covers requirement
  | none => false

theorem coveredBy_sound {suite : TestSuite} {caseId : CaseId} {requirement : Requirement}
    (h : coveredBy suite caseId requirement = true) :
    ∃ scenario, suite caseId = some scenario ∧ scenario.covers requirement = true := by
  unfold coveredBy at h
  split at h
  next scenario found => exact ⟨scenario, found, h⟩
  next => exact nomatch h

instance (cases : List (CaseId × TestScenario)) : Decidable (SuiteCoversEveryRequirement (suiteOf cases)) :=
  if covered : ∀ requirement ∈ allRequirements, ∃ entry ∈ cases, coveredBy (suiteOf cases) entry.1 requirement = true then
    isTrue (fun requirement => by
      obtain ⟨entry, _, hc⟩ := covered requirement (allRequirements_complete requirement)
      obtain ⟨scenario, hs, hcov⟩ := coveredBy_sound hc
      exact ⟨entry.1, scenario, hs, hcov⟩)
  else isFalse (fun h => covered (fun requirement _ => by
      obtain ⟨caseId, scenario, hs, hc⟩ := h requirement
      unfold suiteOf at hs
      match hf : cases.find? (fun e => e.1 == caseId) with
      | none => rw [hf] at hs; exact nomatch hs
      | some found =>
        rw [hf] at hs; cases hs
        have same : found.1 = caseId := by simpa using List.find?_some hf
        refine ⟨found, List.mem_of_find?_eq_some hf, ?_⟩
        simp [coveredBy, suiteOf, same, hf, hc]))

/-- each named step 3 case proposition with the case id it names inside -/
structure NamedCase where
  caseId : CaseId
  passes : TestSuite → Observations → Prop
  decidePasses : ∀ suite observed, Decidable (passes suite observed)

def namedCases : List NamedCase := [
  ⟨"user-register-browse", RegisterThenBrowse, fun suite observed => by dsimp only [RegisterThenBrowse]; infer_instance⟩,
  ⟨"user-reregister-new-port", ReregisterNewPort, fun suite observed => by dsimp only [ReregisterNewPort]; infer_instance⟩,
  ⟨"user-websocket-stream", WebsocketAndStreaming, fun suite observed => by dsimp only [WebsocketAndStreaming]; infer_instance⟩,
  ⟨"falls-register-before-listening", RegisterBeforeListening, fun suite observed => by dsimp only [RegisterBeforeListening]; infer_instance⟩,
  ⟨"falls-bad-registrations", BadRegistrations, fun suite observed => by dsimp only [BadRegistrations]; infer_instance⟩,
  ⟨"falls-stopped-service", StoppedService, fun suite observed => by dsimp only [StoppedService]; infer_instance⟩,
  ⟨"falls-unknown-name", UnknownName, fun suite observed => by dsimp only [UnknownName]; infer_instance⟩,
  ⟨"edge-spoofed-headers", SpoofedHeaders, fun suite observed => by dsimp only [SpoofedHeaders]; infer_instance⟩,
  ⟨"edge-host-shapes", HostShapes, fun suite observed => by dsimp only [HostShapes]; infer_instance⟩,
  ⟨"edge-registry-host", RegistryHostNotProxied, fun suite observed => by dsimp only [RegistryHostNotProxied]; infer_instance⟩,
  ⟨"edge-loopback-single-proxy", LoopbackAndSingleProxy, fun suite observed => by dsimp only [LoopbackAndSingleProxy]; infer_instance⟩]

end LhRegistry

/-! loopback tcp · http/1.1 heads and bodies · websocket frames · used by the client and the echo service -/

namespace Verify

open Std.Internal.UV Std.Net

def await {α : Type} (start : IO (IO.Promise (Except IO.Error α))) : IO α := do
  let promise ← start
  match ← IO.wait promise.result! with
  | .ok value => pure value
  | .error failure => throw failure

def loopbackAt (port : UInt16) : SocketAddress := .v4 ⟨IPv4Addr.ofParts 127 0 0 1, port⟩

def ascii (text : String) : ByteArray := text.toUTF8

def textOf (bytes : ByteArray) : String := (String.fromUTF8? bytes).getD ""

def trimText (text : String) : String :=
  ((text.toList.dropWhile Char.isWhitespace).reverse.dropWhile Char.isWhitespace).reverse |> String.ofList

/-- first index of `needle` in `haystack` at or after `start` -/
def findBytes (haystack needle : ByteArray) (start : Nat := 0) : Option Nat := Id.run do
  if needle.size = 0 then return some start
  let mut index := start
  while index + needle.size ≤ haystack.size do
    let mut same := true
    for offset in [0:needle.size] do
      if haystack.get! (index + offset) != needle.get! offset then
        same := false
        break
    if same then return some index
    index := index + 1
  return none

structure Conn where
  socket : TCP.Socket
  pending : IO.Ref ByteArray

def Conn.ofSocket (socket : TCP.Socket) : IO Conn := do
  socket.noDelay
  pure { socket, pending := ← IO.mkRef .empty }

def Conn.open (address : SocketAddress) : IO Conn := do
  let socket ← TCP.Socket.new
  await (socket.connect address)
  Conn.ofSocket socket

def Conn.send (conn : Conn) (bytes : ByteArray) : IO Unit :=
  await (conn.socket.send #[bytes])

def Conn.close (conn : Conn) : IO Unit := do
  try discard <| await conn.socket.shutdown catch _ => pure ()

/-- receive more bytes into the buffer · false at end of stream -/
def Conn.fill (conn : Conn) : IO Bool := do
  match ← (try await (conn.socket.recv? 65536) catch _ => pure none) with
  | some bytes =>
    if bytes.size = 0 then return false
    conn.pending.modify (· ++ bytes)
    return true
  | none => return false

def Conn.take (conn : Conn) (count : Nat) : IO ByteArray := do
  let buffer ← conn.pending.get
  conn.pending.set (buffer.extract count buffer.size)
  pure (buffer.extract 0 count)

/-- bytes up to and including the delimiter · none when the stream ends first -/
partial def Conn.readUntil (conn : Conn) (delimiter : ByteArray) : IO (Option ByteArray) := do
  match findBytes (← conn.pending.get) delimiter with
  | some index => some <$> conn.take (index + delimiter.size)
  | none => if ← conn.fill then conn.readUntil delimiter else pure none

partial def Conn.readExact (conn : Conn) (count : Nat) : IO (Option ByteArray) := do
  if (← conn.pending.get).size ≥ count then some <$> conn.take count
  else if ← conn.fill then conn.readExact count else pure none

partial def Conn.readToEnd (conn : Conn) : IO ByteArray := do
  if ← conn.fill then conn.readToEnd else conn.take (← conn.pending.get).size

/-- request or status line plus headers with names in lower case · http names are case insensitive -/
structure Head where
  startLine : String
  headers : List (String × String)

def Head.header? (head : Head) (name : String) : Option String :=
  (head.headers.find? (·.1 == name.toLower)).map (·.2)

def Head.word (head : Head) (index : Nat) : String :=
  ((head.startLine.splitOn " ").toArray.getD index "")

def parseHeaderLine (line : String) : Option (String × String) :=
  match line.splitOn ":" with
  | name :: rest@(_ :: _) => some (trimText name, trimText (":".intercalate rest))
  | _ => none

def Conn.readHead (conn : Conn) : IO (Option Head) := do
  let some bytes ← conn.readUntil (ascii "\r\n\r\n") | return none
  let lines := ((textOf bytes).splitOn "\r\n").filter (· ≠ "")
  match lines with
  | [] => return none
  | startLine :: rest =>
    let headers := rest.filterMap parseHeaderLine
    return some { startLine, headers := headers.map (fun (name, value) => (name.toLower, value)) }

def hexValue? (text : String) : Option Nat :=
  let digits := trimText ((text.splitOn ";").headD "")
  if digits.isEmpty then none else
  digits.foldl (fun acc ch => acc.bind fun value =>
    if ch.isDigit then some (value * 16 + (ch.toNat - '0'.toNat))
    else if 'a' ≤ ch.toLower ∧ ch.toLower ≤ 'f' then some (value * 16 + (ch.toLower.toNat - 'a'.toNat + 10))
    else none) (some 0)

/-- pass `count` body bytes to `onData` as they arrive · false when the stream ends first -/
partial def Conn.relay (conn : Conn) (count : Nat) (onData : ByteArray → IO Unit) : IO Bool := do
  if count = 0 then return true
  if (← conn.pending.get).size = 0 then
    if !(← conn.fill) then return false
  let data ← conn.take (min count (← conn.pending.get).size)
  onData data
  conn.relay (count - data.size) onData

/-- read a message body · chunked · content-length · or until close when `toEnd` -/
partial def Conn.readBody (conn : Conn) (head : Head) (onData : ByteArray → IO Unit) (toEnd : Bool) : IO Bool := do
  if (head.header? "transfer-encoding").any (·.toLower.startsWith "chunked") then
    let some sizeLine ← conn.readUntil (ascii "\r\n") | return false
    let some size := hexValue? (textOf sizeLine) | return false
    if size = 0 then
      repeat
        let some line ← conn.readUntil (ascii "\r\n") | return false
        if line.size = 2 then return true
      return true
    unless ← conn.relay size onData do return false
    let some _ ← conn.readExact 2 | return false
    conn.readBody head onData toEnd
  else match (head.header? "content-length").bind (fun value => (trimText value).toNat?) with
    | some length => conn.relay length onData
    | none => do
      if toEnd then onData (← conn.readToEnd)
      return true

def Conn.readWholeBody (conn : Conn) (head : Head) (toEnd : Bool) : IO ByteArray := do
  let body ← IO.mkRef ByteArray.empty
  discard <| conn.readBody head (fun data => body.modify (· ++ data)) toEnd
  body.get

/-! websocket frames · rfc 6455 · client frames are masked -/

def frameBytes (text : String) (mask : Option ByteArray) : ByteArray := Id.run do
  let payload := ascii text
  let length := payload.size
  let maskBit : UInt8 := if mask.isSome then 0x80 else 0
  let mut frame : ByteArray := ByteArray.empty.push 0x81
  if length < 126 then
    frame := frame.push (maskBit ||| length.toUInt8)
  else
    frame := (frame.push (maskBit ||| 126)).push (length / 256).toUInt8 |>.push (length % 256).toUInt8
  match mask with
  | none => frame ++ payload
  | some key =>
    let mut masked := frame ++ key
    for index in [0:length] do
      masked := masked.push (payload.get! index ^^^ key.get! (index % 4))
    masked

/-- opcode and unmasked payload of the next frame -/
def Conn.readFrame (conn : Conn) : IO (Option (UInt8 × ByteArray)) := do
  let some first ← conn.readExact 2 | return none
  let opcode := first.get! 0 &&& 0x0f
  let masked := (first.get! 1 &&& 0x80) != 0
  let short := (first.get! 1 &&& 0x7f).toNat
  let length ← if short = 126 then do
      let some extended ← conn.readExact 2 | return none
      pure ((extended.get! 0).toNat * 256 + (extended.get! 1).toNat)
    else if short = 127 then do
      let some extended ← conn.readExact 8 | return none
      pure (extended.foldl (fun acc byte => acc * 256 + byte.toNat) 0)
    else pure short
  let key ← if masked then conn.readExact 4 else pure (some .empty)
  let some key := key | return none
  let some payload ← conn.readExact length | return none
  if !masked then return some (opcode, payload)
  let mut plain := ByteArray.empty
  for index in [0:length] do
    plain := plain.push (payload.get! index ^^^ key.get! (index % 4))
  return some (opcode, plain)

/-! sha-1 and base64 · only for the Sec-WebSocket-Accept handshake value -/

def rotl (value : UInt32) (count : UInt32) : UInt32 := (value <<< count) ||| (value >>> (32 - count))

def sha1 (message : ByteArray) : ByteArray := Id.run do
  let bitLength := message.size * 8
  let mut padded := message.push 0x80
  while padded.size % 64 ≠ 56 do padded := padded.push 0
  for shift in [0:8] do padded := padded.push (bitLength >>> (8 * (7 - shift))).toUInt8
  let mut state : Array UInt32 := #[0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0]
  for block in [0:padded.size / 64] do
    let mut words : Array UInt32 := #[]
    for index in [0:16] do
      let at_ := block * 64 + index * 4
      words := words.push ((padded.get! at_).toUInt32 <<< 24 ||| (padded.get! (at_ + 1)).toUInt32 <<< 16 |||
        (padded.get! (at_ + 2)).toUInt32 <<< 8 ||| (padded.get! (at_ + 3)).toUInt32)
    for index in [16:80] do
      words := words.push (rotl (words[index - 3]! ^^^ words[index - 8]! ^^^ words[index - 14]! ^^^ words[index - 16]!) 1)
    let mut (a, b, c, d, e) := (state[0]!, state[1]!, state[2]!, state[3]!, state[4]!)
    for index in [0:80] do
      let (f, k) : UInt32 × UInt32 :=
        if index < 20 then ((b &&& c) ||| (~~~b &&& d), 0x5A827999)
        else if index < 40 then (b ^^^ c ^^^ d, 0x6ED9EBA1)
        else if index < 60 then ((b &&& c) ||| (b &&& d) ||| (c &&& d), 0x8F1BBCDC)
        else (b ^^^ c ^^^ d, 0xCA62C1D6)
      let next := rotl a 5 + f + e + k + words[index]!
      (a, b, c, d, e) := (next, a, rotl b 30, c, d)
    state := #[state[0]! + a, state[1]! + b, state[2]! + c, state[3]! + d, state[4]! + e]
  let mut digest := ByteArray.empty
  for word in state do
    for shift in [0:4] do digest := digest.push (word >>> (8 * (3 - shift).toUInt32)).toUInt8
  return digest

def base64 (bytes : ByteArray) : String := Id.run do
  let alphabet := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".toList.toArray
  let mut out := ""
  for group in [0:(bytes.size + 2) / 3] do
    let at_ := group * 3
    let count := min 3 (bytes.size - at_)
    let value := (bytes.get! at_).toNat * 65536 + (if count > 1 then (bytes.get! (at_ + 1)).toNat * 256 else 0) +
      (if count > 2 then (bytes.get! (at_ + 2)).toNat else 0)
    for index in [0:4] do
      out := out.push (if index ≤ count then alphabet[(value >>> (6 * (3 - index))) % 64]! else '=')
  return out

def websocketAccept (key : String) : String :=
  base64 (sha1 (ascii (key ++ "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")))

-- rfc 6455 section 1.3 example
#guard websocketAccept "dGhlIHNhbXBsZSBub25jZQ==" == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="

end Verify

/-! echo service of the step 3 environment · one process per port
listens at 127.0.0.1:port · replies 200 or 101 for websocket upgrades then echoes each text frame
records each received request as one json line on stdout -/

namespace Verify

open Std.Internal.UV Lean

def emit (lock : Std.BaseMutex) (event : Json) : IO Unit := do
  lock.lock
  try
    let out ← IO.getStdout
    out.putStrLn event.compress
    out.flush
  finally lock.unlock

partial def echoFrames (conn : Conn) : IO Unit := do
  let some (opcode, payload) ← conn.readFrame | return
  if opcode == 8 then
    conn.send (ByteArray.mk #[0x88, 0])
    return
  if opcode == 1 then conn.send (frameBytes (textOf payload) none)
  echoFrames conn

partial def serveConnection (lock : Std.BaseMutex) (port : UInt16) (conn : Conn) : IO Unit := do
  let some head ← conn.readHead | conn.close
  let headers := head.headers.map (fun (name, value) => Json.arr #[toJson name, toJson value])
  emit lock (Json.mkObj [("event", "request"), ("port", toJson port.toNat), ("method", toJson (head.word 0)),
    ("path", toJson (head.word 1)), ("headers", Json.arr headers.toArray)])
  if (head.header? "upgrade").any (·.toLower == "websocket") then
    let accept := websocketAccept ((head.header? "sec-websocket-key").getD "")
    conn.send (ascii s!"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n\r\n")
    echoFrames conn
    conn.close
    return
  let started ← IO.mkRef false
  let complete ← conn.readBody head (toEnd := false) fun _ => do
    if !(← started.get) then
      started.set true
      emit lock (Json.mkObj [("event", "bodyStart"), ("port", toJson port.toNat)])
  if !complete then
    conn.close
    return
  conn.send (ascii "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 2\r\n\r\nok")
  if (head.header? "connection").any (·.toLower == "close") then conn.close
  else serveConnection lock port conn

partial def acceptLoop (lock : Std.BaseMutex) (port : UInt16) (server : TCP.Socket) : IO Unit := do
  let socket ← await server.accept
  let conn ← Conn.ofSocket socket
  discard <| IO.asTask (prio := .dedicated) (try serveConnection lock port conn catch _ => conn.close)
  acceptLoop lock port server

def runEcho (port : UInt16) : IO UInt32 := do
  let lock ← Std.BaseMutex.new
  let server ← TCP.Socket.new
  server.bind (loopbackAt port)
  server.listen 128
  emit lock (Json.mkObj [("event", "ready"), ("port", toJson port.toNat)])
  acceptLoop lock port server
  return 0

end Verify

/-! step 3 toml fixtures → the step 3 Lean types · decoded by derived FromJson so each fixture value is a Lean value -/

namespace LhRegistry

open Lean

instance : FromJson UInt16 where
  fromJson? json := do
    let value : Nat ← fromJson? json
    if value < 65536 then pure value.toUInt16 else throw s!"port {value} out of range"

deriving instance FromJson for ScenarioKind, Requirement, RegistryMethod, Header, RegistryRequest, RegistryResponse,
  HttpRequest, TestAction, ForwardExpectation, Expectation

@[instance_reducible] def derivedExpectation : FromJson Expectation := inferInstance

/-- an absent key is none · derived constructor decoding would reject it -/
def optionalField {α : Type} [FromJson α] (json : Json) (key : String) : Except String (Option α) :=
  match json.getObjVal? key with
  | .ok value => some <$> fromJson? value
  | .error _ => pure none

instance (priority := high) : FromJson Expectation where
  fromJson? json := match json.getObjVal? "proxyReplied" with
    | .ok args => do
      let status ← args.getObjValAs? StatusCode "status"
      return .proxyReplied status (← optionalField args "upstreamPort") (← optionalField args "forward")
    | .error _ => derivedExpectation.fromJson? json

end LhRegistry

namespace Verify

open LhRegistry Lean Lake.Toml

/-- upload sizes of a stream step · the typed action cannot carry them -/
structure StepExtras where
  bodyBytes : Nat := 0
  chunkBytes : Nat := 0
deriving FromJson

structure FixtureStep where
  action : TestAction
  expected : Expectation
  stream : Option StepExtras
deriving FromJson

structure FixtureCase where
  kind : ScenarioKind
  covers : List Requirement
  steps : Array FixtureStep
deriving FromJson

structure LoadedStep where
  step : TestStep
  extras : StepExtras

structure LoadedCase where
  caseId : CaseId
  scenario : TestScenario
  steps : Array LoadedStep

structure LoadedFile where
  cases : Array LoadedCase
  proxyPort : Option Nat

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

/-- {"port": n} → some n · anything else → none -/
def bodyPort? (body : String) : Option Port := do
  let port ← ((Json.parse body).toOption >>= (·.getObjValAs? Nat "port" |>.toOption))
  if port < 65536 then some port.toUInt16 else none

def loadedCaseOf (caseId : CaseId) (fixture : FixtureCase) : LoadedCase :=
  let steps := fixture.steps.map fun raw =>
    ({ step := { action := raw.action, expected := raw.expected }, extras := raw.stream.getD {} } : LoadedStep)
  { caseId, steps, scenario := { kind := fixture.kind, covers := (fixture.covers.contains ·), steps := (steps.map (·.step)).toList } }

def loadFixture (path : System.FilePath) : IO LoadedFile := do
  let input := Lean.Parser.mkInputContext (← IO.FS.readFile path) path.toString
  let table ← match ← (loadToml input).toBaseIO with
    | .ok table => pure table
    | .error log => throw (IO.userError s!"{path}: {← log.toList.mapM (·.toString)}")
  let some (Value.table _ cases) := (table.items.find? (keyName ·.1 == "cases")).map (·.2)
    | throw (IO.userError s!"{path}: no cases")
  let loaded ← cases.items.mapM fun (name, value) =>
    match (fromJson? (jsonOf value) : Except String FixtureCase) with
    | .ok fixture => pure (loadedCaseOf (keyName name) fixture)
    | .error message => throw (IO.userError s!"{path} {keyName name}: {message}")
  let environment := (jsonOf (.table .missing table)).getObjValD "environment"
  pure { cases := loaded, proxyPort := (environment.getObjValAs? Nat "proxy_port").toOption }

end Verify

/-! the step 3 `LhRegistryTestEnv` · starts the proxy and echo services · runs actions · observes -/

namespace Verify

open LhRegistry Lean Std.Internal.UV Std.Net

inductive Record where
  | request (port : Port) (request : HttpRequest)
  | bodyStart (port : Port)

abbrev EchoChild := IO.Process.Child { stdin := .null, stdout := .piped, stderr := .null }
abbrev ProxyChild := IO.Process.Child { stdin := .null, stdout := .null, stderr := .null }

structure Env where
  proxyExe : String
  selfExe : String
  proxyPort : Port
  proxy : IO.Ref (Option ProxyChild)
  echoes : IO.Ref (List (Port × EchoChild))
  ready : IO.Ref (List Port)
  records : IO.Ref (Array Record)
  upgraded : IO.Ref (Option Conn)

inductive StepOutcome where
  | observed (observation : Observation)
  | skipped (reason : String)
  | broken (reason : String)

def waitFor (milliseconds : Nat) (condition : IO Bool) : IO Bool := do
  let deadline := (← IO.monoMsNow) + milliseconds
  repeat
    if ← condition then return true
    if (← IO.monoMsNow) ≥ deadline then return false
    IO.sleep 20
  return false

def canConnect (address : SocketAddress) : IO Bool := do
  try
    let conn ← Conn.open address
    conn.close
    return true
  catch _ => return false

/-! echo services -/

def recordOf (line : String) : Option (String × Port × Option Record) := do
  let json ← (Json.parse line).toOption
  let event ← (json.getObjValAs? String "event").toOption
  let portNumber ← (json.getObjValAs? Nat "port").toOption
  let port := portNumber.toUInt16
  match event with
  | "request" =>
    let method ← (json.getObjValAs? String "method").toOption
    let path ← (json.getObjValAs? String "path").toOption
    let pairs ← (json.getObjValAs? (Array (Array String)) "headers").toOption
    let headers : Headers := pairs.toList.filterMap fun pair => match pair.toList with
      | [name, value] => some { name, value }
      | _ => none
    let host := ((headers.find? (·.name == "host")).map (·.value)).getD ""
    some (event, port, some (.request port { method, host, pathAndQuery := path, headers }))
  | "bodyStart" => some (event, port, some (.bodyStart port))
  | _ => some (event, port, none)

partial def readEcho (env : Env) (stream : IO.FS.Handle) : IO Unit := do
  let line ← stream.getLine
  if line.isEmpty then return
  match recordOf line with
  | some ("ready", port, _) => env.ready.modify (port :: ·)
  | some (_, _, some record) => env.records.modify (·.push record)
  | _ => pure ()
  readEcho env stream

def startEcho (env : Env) (port : Port) : IO Observation := do
  let child ← IO.Process.spawn { cmd := env.selfExe, args := #["echo", toString port], stdin := .null, stdout := .piped, stderr := .null }
  env.echoes.modify ((port, child) :: ·)
  discard <| IO.asTask (prio := .dedicated) (readEcho env child.stdout)
  if ← waitFor 5000 (return (← env.ready.get).contains port) then return .done else return .refused

def stopEcho (env : Env) (port : Port) : IO Observation := do
  let (stopping, kept) := (← env.echoes.get).partition (·.1 == port)
  for (_, child) in stopping do
    child.kill
    discard child.wait
  env.echoes.set kept
  env.ready.modify (·.filter (· != port))
  if stopping.isEmpty then return .refused
  if ← waitFor 5000 (not <$> canConnect (loopbackAt port)) then return .done else return .refused

/-! the proxy under test -/

def spawnProxy (env : Env) : IO ProxyChild :=
  IO.Process.spawn { cmd := env.proxyExe, args := #[toString env.proxyPort], stdin := .null, stdout := .null, stderr := .null }

def startProxy (env : Env) : IO Unit := do
  env.proxy.set (some (← spawnProxy env))
  unless ← waitFor 10000 (canConnect (loopbackAt env.proxyPort)) do
    throw (IO.userError s!"the proxy did not listen at 127.0.0.1:{env.proxyPort}")

def cleanup (env : Env) : IO Unit := do
  if let some conn ← env.upgraded.get then conn.close
  env.upgraded.set none
  for (port, _) in ← env.echoes.get do discard (stopEcho env port)
  if let some child ← env.proxy.get then
    child.kill
    discard child.wait
  env.proxy.set none
  discard <| waitFor 5000 (not <$> canConnect (loopbackAt env.proxyPort))
  env.records.set #[]

/-! the http client · sets the Host header · sends to the proxy at loopback -/

def headerBlock (lines : List (String × String)) : String :=
  String.join (lines.map fun (name, value) => s!"{name}: {value}\r\n")

def requestHead (env : Env) (method path host : String) (headers : List (String × String)) : ByteArray :=
  ascii s!"{method} {path} HTTP/1.1\r\nHost: {host}:{env.proxyPort}\r\n{headerBlock headers}\r\n"

def statusOf (head : Head) : StatusCode := (head.word 1).toNat?.getD 0

def callRegistry (env : Env) (request : RegistryRequest) : IO Observation := do
  let (method, body) := match request.method with
    | .get => ("GET", "")
    | .put => ("PUT", match request.bodyPort with
      | some port => s!"\{\"port\": {port}}"
      | none => "{}")
  let conn ← Conn.open (loopbackAt env.proxyPort)
  let lengthHeader := if method == "PUT" then [("Content-Type", "application/json"), ("Content-Length", toString body.utf8ByteSize)] else []
  conn.send (requestHead env method request.path request.host (lengthHeader ++ [("Connection", "close")]) ++ ascii body)
  let some head ← conn.readHead | throw (IO.userError "the registry closed without a reply")
  let reply := textOf (← conn.readWholeBody head (toEnd := true))
  conn.close
  return .registryReplied { status := statusOf head, bodyPort := bodyPort? reply }

def firstRecordSince (env : Env) (mark : Nat) (wanted : Record → Bool) : IO (Option Record) := do
  return ((← env.records.get).extract mark).find? wanted

def isRequest : Record → Bool
  | .request _ _ => true
  | _ => false

def isBodyStart : Record → Bool
  | .bodyStart _ => true
  | _ => false

def randomBytes (count : Nat) : IO ByteArray := do
  let mut bytes := ByteArray.empty
  for _ in [0:count] do bytes := bytes.push (← IO.rand 0 255).toUInt8
  return bytes

def callProxy (env : Env) (request : HttpRequest) : IO (Except String Observation) := do
  let mark := (← env.records.get).size
  let upgrade := request.headers.any (·.name.toLower == "upgrade")
  let key := base64 (← randomBytes 16)
  let added := if upgrade then [("Sec-WebSocket-Key", key), ("Sec-WebSocket-Version", "13")] else [("Connection", "close")]
  let conn ← Conn.open (loopbackAt env.proxyPort)
  let sent := request.headers.map fun header => (header.name, header.value)
  conn.send (requestHead env request.method request.pathAndQuery request.host (sent ++ added))
  let some head ← conn.readHead | return .error "the proxy closed without a reply"
  let status := statusOf head
  if upgrade ∧ status = 101 then
    if head.header? "sec-websocket-accept" != some (websocketAccept key) then
      return .error "the 101 reply has no valid Sec-WebSocket-Accept for the sent key"
    env.upgraded.set (some conn)
  else
    discard <| conn.readWholeBody head (toEnd := true)
    conn.close
  -- a forwarded request is recorded before the echo replies · failures get a short grace for late arrivals
  discard <| waitFor (if status < 400 then 2000 else 300) (return (← firstRecordSince env mark isRequest).isSome)
  match ← firstRecordSince env mark isRequest with
  | some (.request port forwarded) => return .ok (.proxyReplied status (some port) (some forwarded))
  | _ => return .ok (.proxyReplied status none none)

def hexOf (value : Nat) : String := String.ofList (Nat.toDigits 16 value)

def streamProxy (env : Env) (request : HttpRequest) (extras : StepExtras) : IO (Except String Observation) := do
  if extras.chunkBytes = 0 ∨ extras.bodyBytes < extras.chunkBytes then return .error "stream step needs body_bytes and chunk_bytes"
  let mark := (← env.records.get).size
  let conn ← Conn.open (loopbackAt env.proxyPort)
  let sent := request.headers.map fun header => (header.name, header.value)
  conn.send (requestHead env request.method request.pathAndQuery request.host
    (sent ++ [("Transfer-Encoding", "chunked"), ("Connection", "close")]))
  let chunk := ascii (hexOf extras.chunkBytes ++ "\r\n") ++ ByteArray.mk (Array.replicate extras.chunkBytes 97) ++ ascii "\r\n"
  let count := extras.bodyBytes / extras.chunkBytes
  for _ in [0:count - 1] do conn.send chunk
  -- the echo must see body bytes while the last chunk is still unsent
  let early ← waitFor 5000 (return (← firstRecordSince env mark isBodyStart).isSome)
  conn.send (chunk ++ ascii "0\r\n\r\n")
  let some head ← conn.readHead | return .error "the proxy closed the upload without a reply"
  discard <| conn.readWholeBody head (toEnd := true)
  conn.close
  return .ok (.streamed early)

def sendFrame (env : Env) (frame : FrameText) : IO (Except String Observation) := do
  let some conn ← env.upgraded.get | return .error "no upgraded websocket connection"
  conn.send (frameBytes frame (some (← randomBytes 4)))
  match ← conn.readFrame with
  | some (1, payload) => return .ok (.frameReceived (textOf payload))
  | some (opcode, _) => return .error s!"expected a text frame got opcode {opcode}"
  | none => return .error "the websocket closed before a frame arrived"

/-- first non-loopback ipv4 of this machine · a udp connect sends nothing -/
def lanAddress? : IO (Option IPv4Addr) := do
  try
    let socket ← UDP.Socket.new
    socket.connect (.v4 ⟨IPv4Addr.ofParts 192 0 2 1, 9⟩)
    match ← socket.getSockName with
    | .v4 address =>
      let text := toString address.addr
      if text.startsWith "127." ∨ text == "0.0.0.0" then return none else return some address.addr
    | _ => return none
  catch _ => return none

def connectFromNetwork (env : Env) (address : IpAddress) : IO StepOutcome := do
  if address != "lan_ipv4" then return .broken s!"unknown address {address}"
  let some lan ← lanAddress? | return .skipped "no non-loopback IPv4 address on this machine"
  if ← canConnect (.v4 ⟨lan, env.proxyPort⟩) then return .observed .done else return .observed .refused

def startSecondProxy (env : Env) : IO Observation := do
  let second ← spawnProxy env
  let exited ← waitFor 5000 (return (← second.tryWait).isSome)
  if exited then
    let code ← second.wait
    return if code == 0 then .done else .refused
  second.kill
  discard second.wait
  return .done

def runAction (env : Env) (loaded : LoadedStep) : IO StepOutcome := do
  let fromExcept (result : Except String Observation) : StepOutcome := match result with
    | .ok observation => .observed observation
    | .error reason => .broken reason
  match loaded.step.action with
  | .startService port => .observed <$> startEcho env port
  | .stopService port => .observed <$> stopEcho env port
  | .callRegistry request => .observed <$> callRegistry env request
  | .callProxy request => fromExcept <$> callProxy env request
  | .streamProxy request => fromExcept <$> streamProxy env request loaded.extras
  | .sendFrame frame => fromExcept <$> sendFrame env frame
  | .connectFromNetwork address => connectFromNetwork env address
  | .startSecondProxy => .observed <$> startSecondProxy env

def runWithTimeout (env : Env) (loaded : LoadedStep) (milliseconds : Nat) : IO StepOutcome := do
  let work ← IO.asTask (prio := .dedicated) (runAction env loaded)
  let timer ← IO.asTask (prio := .dedicated) (do IO.sleep milliseconds.toUInt32; return StepOutcome.broken s!"timed out after {milliseconds} ms")
  match ← IO.waitAny [work, timer] with
  | .ok outcome => return outcome
  | .error failure => return .broken (toString failure)

end Verify

/-! step 5 verification of LhRegistry · runs the spec4 step 3 cases against the built proxy
every verdict is `decide` on a step 3 proposition: Meets · CasePasses via the named case · SuiteCoversEveryRequirement -/

open LhRegistry Verify

def describe : Observation → String
  | .done => "done"
  | .refused => "refused"
  | .registryReplied response => s!"registry {response.status} port {response.bodyPort}"
  | .proxyReplied status port forwarded =>
    let seen := match forwarded with
      | some request => s!"{request.method} {request.pathAndQuery} {request.headers.map fun (header : Header) => header.name ++ ": " ++ header.value}"
      | none => "nothing forwarded"
    s!"proxy {status} upstream {port} · {seen}"
  | .streamed early => s!"streamed first chunk before last sent {early}"
  | .frameReceived frame => s!"frame {frame}"

def fixtureFiles : List String := ["user.toml", "falls.toml", "edge.toml"]

def findFixtureDir (chosen : Option String) : IO System.FilePath :=
  pure (chosen.getD "modules/microservices/localhost/LhRegistry/fixtures/LhRegistry")

/-- run one case · observations in step order or the reason it could not be observed -/
def runCase (env : Env) (loaded : LoadedCase) : IO (Except String Observations) := do
  startProxy env
  let mut observed : Array Observation := #[]
  let mut stopped : Option String := none
  for (loadedStep, index) in loaded.steps.zipIdx do
    match ← runWithTimeout env loadedStep 60000 with
    | .observed observation =>
      let met := decide (Meets observation loadedStep.step.expected)
      IO.println s!"    {if met then "ok  " else "FAIL"} step {index + 1} · {describe observation}"
      observed := observed.push observation
    | .skipped reason =>
      IO.println s!"    SKIP step {index + 1} · {reason}"
      stopped := some s!"skipped: {reason}"
      break
    | .broken reason =>
      IO.println s!"    FAIL step {index + 1} · {reason}"
      stopped := some reason
      break
  cleanup env
  match stopped with
  | some reason => return .error reason
  | none => return .ok observed.toList

def verify (proxyExe : String) (fixturesArg : Option String) : IO UInt32 := do
  let dir ← findFixtureDir fixturesArg
  let files ← fixtureFiles.mapM fun (name : String) => loadFixture (dir / name)
  let cases := (files.map (·.cases.toList)).flatten
  let ids := cases.map (·.caseId)
  if ids.eraseDups.length ≠ ids.length then throw (IO.userError "duplicate case ids in the fixtures")
  let ports := (files.filterMap (·.proxyPort)).eraseDups
  let some proxyPort := ports.head? | throw (IO.userError "no environment proxy_port in the fixtures")
  if ports.length ≠ 1 then throw (IO.userError s!"fixtures disagree on proxy_port {ports}")
  let env : Env := { proxyExe, selfExe := (← IO.appPath).toString, proxyPort := proxyPort.toUInt16, proxy := ← IO.mkRef none, echoes := ← IO.mkRef [], ready := ← IO.mkRef [], records := ← IO.mkRef #[], upgraded := ← IO.mkRef none }
  let suite := suiteOf (cases.map fun loaded => (loaded.caseId, loaded.scenario))
  IO.println s!"LhRegistry step 3 · {cases.length} cases from {dir}"
  let mut passed := 0
  let mut total := 0
  for loaded in cases do
    total := total + 1
    IO.println s!"  {loaded.caseId}"
    let verdict ← match ← runCase env loaded with
      | .error reason => pure (false, reason)
      | .ok observed =>
        match namedCases.find? (·.caseId == loaded.caseId) with
        | some named =>
          have := named.decidePasses suite observed
          pure (decide (named.passes suite observed), "named case proposition")
        | none => pure (false, "no named step 3 proposition for this case id")
    IO.println s!"  {if verdict.1 then "PASS" else "FAIL"} {loaded.caseId} · {verdict.2}"
    if verdict.1 then passed := passed + 1
  for named in namedCases do
    unless ids.contains named.caseId do
      total := total + 1
      IO.println s!"  FAIL {named.caseId} · named in step 3 but missing from the fixtures"
  total := total + 1
  let covered := decide (SuiteCoversEveryRequirement suite)
  IO.println s!"  {if covered then "PASS" else "FAIL"} every requirement is covered by a case"
  if covered then passed := passed + 1
  IO.println s!"{passed} of {total} passed"
  return if passed = total then 0 else 1

def main (arguments : List String) : IO UInt32 := do
  match arguments with
  | ["echo", port] => match port.toNat? with
    | some number => runEcho number.toUInt16
    | none => throw (IO.userError s!"bad echo port {port}")
  | [proxyExe] => verify proxyExe none
  | [proxyExe, fixtures] => verify proxyExe (some fixtures)
  | _ =>
    IO.eprintln "usage: lake exe lh-registry-verify PATH_TO_LH_REGISTRY_EXE [STEP3_FIXTURES_DIR]"
    return 2
