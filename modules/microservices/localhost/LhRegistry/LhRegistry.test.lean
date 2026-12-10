import «LhRegistry.contract»
import TestEnv

namespace LhRegistry

/-
<?why>prove the registry and proxy keep their spec and contract through real localhost calls
<?what>composite user falls and edge scenarios over the localhost HTTP contract with toml fixtures
<?how>each scenario runs ordered actions against a started proxy and echo services and decides each proposition on the observations
kind microservice tests at localhost HTTP
boundary loopback only with fixtures in fixtures/LhRegistry and shared helpers in test-env/
run lake exe lh-registry-verify PATH_TO_LH_REGISTRY_EXE from the spec4 root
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

abbrev Msec := Nat

abbrev ByteCount := Nat

abbrev ExePath := String

abbrev FixtureFileName := String

abbrev FailureReason := String

abbrev Ports := List Port

abbrev RawHeaders := List (HeaderName × HeaderValue)

abbrev LoadedSuite := List (CaseId × TestScenario)

structure LhRegistryTestConfig where
  echoReadyMs : {value : Msec // value = 5000}
  proxyStartMs : {value : Msec // value = 10000}
  portReleaseMs : {value : Msec // value = 5000}
  forwardWaitMs : {value : Msec // value = 2000}
  failureGraceMs : {value : Msec // value = 300}
  earlyBodyWaitMs : {value : Msec // value = 5000}
  secondProxyExitMs : {value : Msec // value = 5000}
  stepTimeoutMs : {value : Msec // value = 60000}
  firstErrorStatus : {value : StatusCode // value = 400}
  switchingProtocolsStatus : {value : StatusCode // value = 101}
  websocketTextOpcode : {value : UInt8 // value = 1}
  websocketKeyBytes : {value : ByteCount // value = 16}
  frameMaskBytes : {value : ByteCount // value = 4}
  uploadFillByte : {value : UInt8 // value = 97}
  lanAddressName : {value : IpAddress // value = "lan_ipv4"}
  echoCommand : {value : String // value = "echo"}
  fixturesDir : {value : String // value = "modules/microservices/localhost/LhRegistry/fixtures/LhRegistry"}
  fixtureFiles : {value : List FixtureFileName // value = ["user.toml", "falls.toml", "edge.toml"]}

def lhRegistryTestConfig : LhRegistryTestConfig :=
  { echoReadyMs := ⟨5000, rfl⟩, proxyStartMs := ⟨10000, rfl⟩, portReleaseMs := ⟨5000, rfl⟩,
    forwardWaitMs := ⟨2000, rfl⟩, failureGraceMs := ⟨300, rfl⟩, earlyBodyWaitMs := ⟨5000, rfl⟩,
    secondProxyExitMs := ⟨5000, rfl⟩, stepTimeoutMs := ⟨60000, rfl⟩, firstErrorStatus := ⟨400, rfl⟩,
    switchingProtocolsStatus := ⟨101, rfl⟩, websocketTextOpcode := ⟨1, rfl⟩, websocketKeyBytes := ⟨16, rfl⟩,
    frameMaskBytes := ⟨4, rfl⟩, uploadFillByte := ⟨97, rfl⟩, lanAddressName := ⟨"lan_ipv4", rfl⟩,
    echoCommand := ⟨"echo", rfl⟩, fixturesDir := ⟨"modules/microservices/localhost/LhRegistry/fixtures/LhRegistry", rfl⟩,
    fixtureFiles := ⟨["user.toml", "falls.toml", "edge.toml"], rfl⟩ }

deriving instance DecidableEq for Header, RegistryResponse, HttpRequest, Requirement, ScenarioKind

instance (forward : ForwardExpectation) (request : HttpRequest) : Decidable (ForwardMet forward request) := by
  dsimp only [ForwardMet]; infer_instance

instance (forwardedRequest : Option HttpRequest) (forward : ForwardExpectation) :
    Decidable (∃ request, forwardedRequest = some request ∧ ForwardMet forward request) :=
  match forwardedRequest with
  | none => isFalse (fun ⟨_, noneIsSome, _⟩ => nomatch noneIsSome)
  | some request =>
    if met : ForwardMet forward request then isTrue ⟨request, rfl, met⟩
    else isFalse (fun ⟨_, sameRequest, metOther⟩ => met (Option.some.inj sameRequest ▸ metOther))

instance (observation : Observation) (expectation : Expectation) : Decidable (Meets observation expectation) := by
  cases observation <;> cases expectation <;> dsimp only [Meets] <;> (try split) <;> infer_instance

instance (scenario : TestScenario) (observed : Observations) : Decidable (ScenarioPasses scenario observed) := by
  dsimp only [ScenarioPasses]; infer_instance

instance (suite : TestSuite) (caseId : CaseId) (kind : ScenarioKind) (observed : Observations)
    (covered : TestScenario → Prop) [DecidablePred covered] :
    Decidable (CasePasses suite caseId kind observed covered) :=
  match found : suite caseId with
  | none => isFalse (fun ⟨_, stored, _⟩ => by rw [found] at stored; exact nomatch stored)
  | some scenario =>
    if passes : scenario.kind = kind ∧ covered scenario ∧ ScenarioPasses scenario observed then
      isTrue ⟨scenario, found, passes⟩
    else isFalse (fun ⟨_, stored, rest⟩ => passes (by rw [found] at stored; cases stored; exact rest))

def allRequirements : List Requirement :=
  [.validLabel, .latestRegistrationWins, .resolves, .loopbackOnly, .streamsForwarded, .upstreamFailure,
   .errorStatus, .forwardedHeaders, .registerCall, .lookupCall, .otherRegistryCall, .proxyCall]

theorem allRequirements_complete (requirement : Requirement) : requirement ∈ allRequirements := by
  cases requirement <;> simp [allRequirements]

def suiteOf (loadedSuite : LoadedSuite) : TestSuite :=
  fun caseId =>
    let entry := loadedSuite.find? (fun candidate => candidate.1 == caseId)
    entry.map (fun found => found.2)

def coveredBy (suite : TestSuite) (caseId : CaseId) (requirement : Requirement) : Bool :=
  match suite caseId with
  | some scenario => scenario.covers requirement
  | none => false

theorem coveredBy_sound {suite : TestSuite} {caseId : CaseId} {requirement : Requirement}
    (covered : coveredBy suite caseId requirement = true) :
    ∃ scenario, suite caseId = some scenario ∧ scenario.covers requirement = true := by
  unfold coveredBy at covered
  split at covered
  next scenario found => exact ⟨scenario, found, covered⟩
  next => exact nomatch covered

instance (loadedSuite : LoadedSuite) : Decidable (SuiteCoversEveryRequirement (suiteOf loadedSuite)) :=
  if covered : ∀ requirement ∈ allRequirements, ∃ entry ∈ loadedSuite, coveredBy (suiteOf loadedSuite) entry.1 requirement = true then
    isTrue (fun requirement => by
      obtain ⟨entry, _, entryCovers⟩ := covered requirement (allRequirements_complete requirement)
      obtain ⟨scenario, stored, scenarioCovers⟩ := coveredBy_sound entryCovers
      exact ⟨entry.1, scenario, stored, scenarioCovers⟩)
  else isFalse (fun everyCovered => covered (fun requirement _ => by
      obtain ⟨caseId, scenario, stored, scenarioCovers⟩ := everyCovered requirement
      unfold suiteOf at stored
      match search : loadedSuite.find? (fun candidate => candidate.1 == caseId) with
      | none => simp only [search, Option.map_none] at stored; exact nomatch stored
      | some found =>
        simp only [search, Option.map_some, Option.some.injEq] at stored
        have sameId : found.1 = caseId := by simpa using List.find?_some search
        refine ⟨found, List.mem_of_find?_eq_some search, ?_⟩
        simp [coveredBy, suiteOf, sameId, search, stored, scenarioCovers]))

structure NamedCase where
  caseId : CaseId
  passes : TestSuite → Observations → Prop
  decidePasses : ∀ suite observed, Decidable (passes suite observed)

def namedCases : List NamedCase := [
  ⟨"user-register-browse", RegisterThenBrowse, fun _ _ => by dsimp only [RegisterThenBrowse]; infer_instance⟩,
  ⟨"user-reregister-new-port", ReregisterNewPort, fun _ _ => by dsimp only [ReregisterNewPort]; infer_instance⟩,
  ⟨"user-websocket-stream", WebsocketAndStreaming, fun _ _ => by dsimp only [WebsocketAndStreaming]; infer_instance⟩,
  ⟨"falls-register-before-listening", RegisterBeforeListening, fun _ _ => by dsimp only [RegisterBeforeListening]; infer_instance⟩,
  ⟨"falls-bad-registrations", BadRegistrations, fun _ _ => by dsimp only [BadRegistrations]; infer_instance⟩,
  ⟨"falls-stopped-service", StoppedService, fun _ _ => by dsimp only [StoppedService]; infer_instance⟩,
  ⟨"falls-unknown-name", UnknownName, fun _ _ => by dsimp only [UnknownName]; infer_instance⟩,
  ⟨"edge-spoofed-headers", SpoofedHeaders, fun _ _ => by dsimp only [SpoofedHeaders]; infer_instance⟩,
  ⟨"edge-host-shapes", HostShapes, fun _ _ => by dsimp only [HostShapes]; infer_instance⟩,
  ⟨"edge-registry-host", RegistryHostNotProxied, fun _ _ => by dsimp only [RegistryHostNotProxied]; infer_instance⟩,
  ⟨"edge-loopback-single-proxy", LoopbackAndSingleProxy, fun _ _ => by dsimp only [LoopbackAndSingleProxy]; infer_instance⟩]

instance : Lean.FromJson UInt16 where
  fromJson? json := do
    let portNumber : Nat ← Lean.fromJson? json
    let inRange : Bool := portNumber < UInt16.size
    if inRange then pure portNumber.toUInt16 else throw s!"port {portNumber} out of range"

deriving instance Lean.FromJson for ScenarioKind, Requirement, RegistryMethod, Header, RegistryRequest, RegistryResponse,
  HttpRequest, TestAction, ForwardExpectation, Expectation

@[instance_reducible] def derivedExpectation : Lean.FromJson Expectation := inferInstance

def optionalField {α : Type} [Lean.FromJson α] (json : Lean.Json) (key : String) : Except String (Option α) :=
  match json.getObjVal? key with
  | .ok value => some <$> Lean.fromJson? value
  | .error _ => pure none

instance (priority := high) : Lean.FromJson Expectation where
  fromJson? json := match json.getObjVal? "proxyReplied" with
    | .ok replyFields => do
      let status ← replyFields.getObjValAs? StatusCode "status"
      let upstreamPort ← optionalField replyFields "upstreamPort"
      let forward ← optionalField replyFields "forward"
      pure (.proxyReplied status upstreamPort forward)
    | .error _ => derivedExpectation.fromJson? json

structure StreamSize where
  bodyBytes : ByteCount
  chunkBytes : ByteCount
deriving Lean.FromJson

structure FixtureStep where
  action : TestAction
  expected : Expectation
  stream : Option StreamSize
deriving Lean.FromJson

structure FixtureCase where
  kind : ScenarioKind
  covers : List Requirement
  steps : Array FixtureStep
deriving Lean.FromJson

structure LoadedStep where
  step : TestStep
  stream : Option StreamSize

abbrev LoadedSteps := List LoadedStep

structure LoadedCase where
  caseId : CaseId
  scenario : TestScenario
  steps : LoadedSteps

abbrev LoadedCases := List LoadedCase

structure LoadedFile where
  cases : LoadedCases
  proxyPort : Option Port

inductive EchoRecord where
  | request (port : Port) (request : HttpRequest)
  | bodyStart (port : Port)
  | ready (port : Port)

abbrev EchoRecords := Array EchoRecord

inductive StepOutcome where
  | observed (observation : Observation)
  | skipped (reason : FailureReason)
  | broken (reason : FailureReason)

inductive CaseVerdict where
  | passed
  | failed (reason : FailureReason)
  | skipped (reason : FailureReason)

abbrev CaseVerdicts := List (CaseId × CaseVerdict)

def loadedCaseOf (caseId : CaseId) (fixture : FixtureCase) : LoadedCase :=
  let loadedStep (fixtureStep : FixtureStep) : LoadedStep :=
    { step := { action := fixtureStep.action, expected := fixtureStep.expected }, stream := fixtureStep.stream }
  let steps : LoadedSteps := fixture.steps.toList.map loadedStep
  let covers : Coverage := fun requirement => fixture.covers.contains requirement
  let testSteps : TestSteps := steps.map (fun loaded => loaded.step)
  { caseId, steps, scenario := { kind := fixture.kind, covers, steps := testSteps } }

def bodyPort? (body : String) : Option Port :=
  let json := (Lean.Json.parse body).toOption
  let portNumber := json.bind (fun parsed => (parsed.getObjValAs? Nat "port").toOption)
  portNumber.bind (fun number => if number < UInt16.size then some number.toUInt16 else none)

def echoRecordOf (line : String) : Option EchoRecord := do
  let json ← (Lean.Json.parse line).toOption
  let event ← (json.getObjValAs? String "event").toOption
  let port : Port := (← (json.getObjValAs? Nat "port").toOption).toUInt16
  let headerOf (pair : Array String) : Option Header :=
    match pair.toList with
    | [name, value] => some { name, value }
    | _ => none
  match event with
  | "ready" => some (.ready port)
  | "bodyStart" => some (.bodyStart port)
  | "request" =>
    let method ← (json.getObjValAs? String "method").toOption
    let pathAndQuery ← (json.getObjValAs? String "path").toOption
    let pairs ← (json.getObjValAs? (Array (Array String)) "headers").toOption
    let headers : Headers := pairs.toList.filterMap headerOf
    let hostHeader := headers.find? (fun header => header.name == "host")
    let host : HostName := (hostHeader.map (fun header => header.value)).getD ""
    some (.request port { method, host, pathAndQuery, headers })
  | _ => none

def isRequestRecord : EchoRecord → Bool
  | .request _ _ => true
  | _ => false

def isBodyStartRecord : EchoRecord → Bool
  | .bodyStart _ => true
  | _ => false

def headerLines (headers : RawHeaders) : String :=
  String.join (headers.map (fun (name, value) => s!"{name}: {value}\r\n"))

def requestHead (proxyPort : Port) (method : HttpMethod) (pathAndQuery : UrlPath) (host : HostName) (headers : RawHeaders) : ByteArray :=
  TestEnv.ascii s!"{method} {pathAndQuery} HTTP/1.1\r\nHost: {host}:{proxyPort}\r\n{headerLines headers}\r\n"

def statusOf (head : TestEnv.Head) : StatusCode := ((head.word 1).toNat?).getD 0

def rawHeadersOf (headers : Headers) : RawHeaders := headers.map (fun header => (header.name, header.value))

def registryBody (request : RegistryRequest) : HttpMethod × String :=
  match request.method, request.bodyPort with
  | .get, _ => ("GET", "")
  | .put, some port => ("PUT", s!"\{\"port\": {port}}")
  | .put, none => ("PUT", "{}")

def chunkFrame (config : LhRegistryTestConfig) (stream : StreamSize) : ByteArray :=
  let sizeLine := TestEnv.ascii (TestEnv.hexOf stream.chunkBytes ++ "\r\n")
  let filler := ByteArray.mk (Array.replicate stream.chunkBytes config.uploadFillByte.val)
  sizeLine ++ filler ++ TestEnv.ascii "\r\n"

def describe : Observation → String
  | .done => "done"
  | .refused => "refused"
  | .registryReplied response => s!"registry {response.status} port {response.bodyPort}"
  | .proxyReplied status port forwarded =>
    let headerText (header : Header) : String := header.name ++ ": " ++ header.value
    let seen := match forwarded with
      | some request => s!"{request.method} {request.pathAndQuery} {request.headers.map headerText}"
      | none => "nothing forwarded"
    s!"proxy {status} upstream {port} · {seen}"
  | .streamed early => s!"streamed first chunk before last sent {early}"
  | .frameReceived frame => s!"frame {frame}"

def caseVerdictOf (suite : TestSuite) (caseId : CaseId) (observed : Observations) : CaseVerdict :=
  match namedCases.find? (fun named => named.caseId == caseId) with
  | some named =>
    letI := named.decidePasses suite observed
    if decide (named.passes suite observed) then .passed else .failed "named case proposition does not hold"
  | none => .failed "no named step 3 proposition for this case id"

/- IO -/

abbrev EchoChild := IO.Process.Child { stdin := .null, stdout := .piped, stderr := .null }

abbrev ProxyChild := IO.Process.Child { stdin := .null, stdout := .null, stderr := .null }

abbrev EchoProcesses := List (Port × EchoChild)

structure RunnerState where
  config : LhRegistryTestConfig
  proxyExe : ExePath
  selfExe : ExePath
  proxyPort : Port
  proxy : IO.Ref (Option ProxyChild)
  echoes : IO.Ref EchoProcesses
  readyPorts : IO.Ref Ports
  records : IO.Ref EchoRecords
  upgraded : IO.Ref (Option TestEnv.Conn)

structure LhRegistryTestEnv where
  startProxy : IO Unit
  runStep : LoadedStep → IO StepOutcome
  cleanup : IO Unit

def loadFixture (path : System.FilePath) : IO LoadedFile := do
  let input := Lean.Parser.mkInputContext (← IO.FS.readFile path) path.toString
  let table ← match ← (Lake.Toml.loadToml input).toBaseIO with
    | .ok table => pure table
    | .error log => throw (IO.userError s!"{path}: {← log.toList.mapM (fun message => message.toString)}")
  let casesEntry := table.items.find? (fun entry => TestEnv.keyName entry.1 == "cases")
  let some (_, Lake.Toml.Value.table _ cases) := casesEntry | throw (IO.userError s!"{path}: no cases")
  let decodeCase (entry : Lean.Name × Lake.Toml.Value) : IO LoadedCase :=
    let caseId := TestEnv.keyName entry.1
    match (Lean.fromJson? (TestEnv.jsonOf entry.2) : Except String FixtureCase) with
    | .ok fixture => pure (loadedCaseOf caseId fixture)
    | .error message => throw (IO.userError s!"{path} {caseId}: {message}")
  let loaded ← cases.items.toList.mapM decodeCase
  let environment := (TestEnv.jsonOf (.table .missing table)).getObjValD "environment"
  let proxyPort := (environment.getObjValAs? Port "proxy_port").toOption
  pure { cases := loaded, proxyPort }

partial def readEcho (runner : RunnerState) (stream : IO.FS.Handle) : IO Unit := do
  let line ← stream.getLine
  if line.isEmpty then return
  match echoRecordOf line with
  | some (.ready port) => runner.readyPorts.modify (fun ports => port :: ports)
  | some record => runner.records.modify (fun records => records.push record)
  | none => pure ()
  readEcho runner stream

def startEcho (runner : RunnerState) (port : Port) : IO Observation := do
  let arguments := #[runner.config.echoCommand.val, toString port]
  let child ← IO.Process.spawn { cmd := runner.selfExe, args := arguments, stdin := .null, stdout := .piped, stderr := .null }
  runner.echoes.modify (fun echoes => (port, child) :: echoes)
  discard <| IO.asTask (prio := .dedicated) (readEcho runner child.stdout)
  let echoReady : IO Bool := do pure ((← runner.readyPorts.get).contains port)
  let ready ← TestEnv.waitFor runner.config.echoReadyMs.val echoReady
  pure (if ready then .done else .refused)

def stopEcho (runner : RunnerState) (port : Port) : IO Observation := do
  let (stopping, kept) := (← runner.echoes.get).partition (fun entry => entry.1 == port)
  stopping.forM (fun entry => do entry.2.kill; discard entry.2.wait)
  runner.echoes.set kept
  runner.readyPorts.modify (fun ports => ports.filter (fun readyPort => readyPort != port))
  let portReleased : IO Bool := not <$> TestEnv.canConnect (TestEnv.loopbackAt port)
  let released ← TestEnv.waitFor runner.config.portReleaseMs.val portReleased
  pure (if !stopping.isEmpty ∧ released then .done else .refused)

def spawnProxy (runner : RunnerState) : IO ProxyChild :=
  IO.Process.spawn { cmd := runner.proxyExe, args := #[toString runner.proxyPort], stdin := .null, stdout := .null, stderr := .null }

def startProxy (runner : RunnerState) : IO Unit := do
  runner.proxy.set (some (← spawnProxy runner))
  let proxyListening := TestEnv.canConnect (TestEnv.loopbackAt runner.proxyPort)
  unless ← TestEnv.waitFor runner.config.proxyStartMs.val proxyListening do
    throw (IO.userError s!"the proxy did not listen at 127.0.0.1:{runner.proxyPort}")

def cleanup (runner : RunnerState) : IO Unit := do
  if let some conn ← runner.upgraded.get then conn.close
  runner.upgraded.set none
  (← runner.echoes.get).forM (fun entry => discard (stopEcho runner entry.1))
  if let some child ← runner.proxy.get then
    child.kill
    discard child.wait
  runner.proxy.set none
  let proxyReleased : IO Bool := not <$> TestEnv.canConnect (TestEnv.loopbackAt runner.proxyPort)
  discard <| TestEnv.waitFor runner.config.portReleaseMs.val proxyReleased
  runner.records.set #[]

def firstRecordSince (runner : RunnerState) (mark : Nat) (wanted : EchoRecord → Bool) : IO (Option EchoRecord) := do
  let recordsSinceMark := (← runner.records.get).extract mark
  pure (recordsSinceMark.find? wanted)

def callRegistry (runner : RunnerState) (request : RegistryRequest) : IO Observation := do
  let (method, body) := registryBody request
  let bodyHeaders : RawHeaders := if body.isEmpty then [] else [("Content-Type", "application/json"), ("Content-Length", toString body.utf8ByteSize)]
  let conn ← TestEnv.Conn.open (TestEnv.loopbackAt runner.proxyPort)
  conn.send (requestHead runner.proxyPort method request.path request.host (bodyHeaders ++ [("Connection", "close")]) ++ TestEnv.ascii body)
  let some head ← conn.readHead | throw (IO.userError "the registry closed without a reply")
  let reply := TestEnv.textOf (← conn.readWholeBody head (toEnd := true))
  conn.close
  pure (.registryReplied { status := statusOf head, bodyPort := bodyPort? reply })

def callProxy (runner : RunnerState) (request : HttpRequest) : IO StepOutcome := do
  let config := runner.config
  let mark := (← runner.records.get).size
  let upgradeRequested := request.headers.any (fun header => header.name.toLower == "upgrade")
  let websocketKey := TestEnv.base64 (← TestEnv.randomBytes config.websocketKeyBytes.val)
  let addedHeaders : RawHeaders := if upgradeRequested then [("Sec-WebSocket-Key", websocketKey), ("Sec-WebSocket-Version", "13")] else [("Connection", "close")]
  let conn ← TestEnv.Conn.open (TestEnv.loopbackAt runner.proxyPort)
  conn.send (requestHead runner.proxyPort request.method request.pathAndQuery request.host (rawHeadersOf request.headers ++ addedHeaders))
  let some head ← conn.readHead | return .broken "the proxy closed without a reply"
  let status := statusOf head
  let upgraded := upgradeRequested ∧ status = config.switchingProtocolsStatus.val
  let acceptValid := head.header? "sec-websocket-accept" == some (TestEnv.websocketAccept websocketKey)
  if upgraded ∧ !acceptValid then return .broken "the 101 reply has no valid Sec-WebSocket-Accept for the sent key"
  if upgraded then runner.upgraded.set (some conn) else do
    discard <| conn.readWholeBody head (toEnd := true)
    conn.close
  let forwardWaitMs := if status < config.firstErrorStatus.val then config.forwardWaitMs.val else config.failureGraceMs.val
  let requestRecorded : IO Bool := do pure (← firstRecordSince runner mark isRequestRecord).isSome
  discard <| TestEnv.waitFor forwardWaitMs requestRecorded
  match ← firstRecordSince runner mark isRequestRecord with
  | some (.request port forwarded) => pure (.observed (.proxyReplied status (some port) (some forwarded)))
  | _ => pure (.observed (.proxyReplied status none none))

def streamProxy (runner : RunnerState) (request : HttpRequest) (stream : Option StreamSize) : IO StepOutcome := do
  let some size := stream | return .broken "a stream step needs stream body and chunk sizes"
  let chunkCount := size.bodyBytes / size.chunkBytes
  if size.chunkBytes = 0 ∨ chunkCount = 0 then return .broken "a stream step needs a body of at least one chunk"
  let mark := (← runner.records.get).size
  let conn ← TestEnv.Conn.open (TestEnv.loopbackAt runner.proxyPort)
  let streamHeaders : RawHeaders := [("Transfer-Encoding", "chunked"), ("Connection", "close")]
  conn.send (requestHead runner.proxyPort request.method request.pathAndQuery request.host (rawHeadersOf request.headers ++ streamHeaders))
  let chunk := chunkFrame runner.config size
  (List.replicate (chunkCount - 1) chunk).forM conn.send
  let bodyStarted : IO Bool := do pure (← firstRecordSince runner mark isBodyStartRecord).isSome
  let firstChunkBeforeLastSent ← TestEnv.waitFor runner.config.earlyBodyWaitMs.val bodyStarted
  conn.send (chunk ++ TestEnv.ascii "0\r\n\r\n")
  let some head ← conn.readHead | return .broken "the proxy closed the upload without a reply"
  discard <| conn.readWholeBody head (toEnd := true)
  conn.close
  pure (.observed (.streamed firstChunkBeforeLastSent))

def sendFrame (runner : RunnerState) (frame : FrameText) : IO StepOutcome := do
  let some conn ← runner.upgraded.get | return .broken "no upgraded websocket connection"
  conn.send (TestEnv.frameBytes frame (some (← TestEnv.randomBytes runner.config.frameMaskBytes.val)))
  match ← conn.readFrame with
  | some (opcode, payload) =>
    let textFrame := opcode == runner.config.websocketTextOpcode.val
    pure (if textFrame then .observed (.frameReceived (TestEnv.textOf payload)) else .broken s!"expected a text frame got opcode {opcode}")
  | none => pure (.broken "the websocket closed before a frame arrived")

def connectFromNetwork (runner : RunnerState) (address : IpAddress) : IO StepOutcome := do
  if address != runner.config.lanAddressName.val then return .broken s!"unknown address {address}"
  let some lanAddress ← TestEnv.lanAddress? | return .skipped "no non-loopback IPv4 address on this machine"
  let reachedFromNetwork ← TestEnv.canConnect (.v4 ⟨lanAddress, runner.proxyPort⟩)
  pure (.observed (if reachedFromNetwork then .done else .refused))

def startSecondProxy (runner : RunnerState) : IO Observation := do
  let second ← spawnProxy runner
  let secondExited : IO Bool := do pure (← second.tryWait).isSome
  if ← TestEnv.waitFor runner.config.secondProxyExitMs.val secondExited then
    let exitCode ← second.wait
    pure (if exitCode == 0 then .done else .refused)
  else
    second.kill
    discard second.wait
    pure .done

def runAction (runner : RunnerState) (loaded : LoadedStep) : IO StepOutcome :=
  match loaded.step.action with
  | .startService port => .observed <$> startEcho runner port
  | .stopService port => .observed <$> stopEcho runner port
  | .callRegistry request => .observed <$> callRegistry runner request
  | .callProxy request => callProxy runner request
  | .streamProxy request => streamProxy runner request loaded.stream
  | .sendFrame frame => sendFrame runner frame
  | .connectFromNetwork address => connectFromNetwork runner address
  | .startSecondProxy => .observed <$> startSecondProxy runner

def runWithTimeout (runner : RunnerState) (loaded : LoadedStep) : IO StepOutcome := do
  let timeoutMs := runner.config.stepTimeoutMs.val
  let work ← IO.asTask (prio := .dedicated) (runAction runner loaded)
  let timer ← IO.asTask (prio := .dedicated) (do IO.sleep timeoutMs.toUInt32; pure (StepOutcome.broken s!"timed out after {timeoutMs} ms"))
  match ← IO.waitAny [work, timer] with
  | .ok outcome => pure outcome
  | .error failure => pure (.broken (toString failure))

def lhRegistryTestEnv (runner : RunnerState) : LhRegistryTestEnv :=
  { startProxy := startProxy runner, runStep := runWithTimeout runner, cleanup := cleanup runner }

def runSteps (env : LhRegistryTestEnv) (stepNumber : Nat) : LoadedSteps → IO (Except CaseVerdict Observations)
  | [] => pure (.ok [])
  | loaded :: rest => do
    match ← env.runStep loaded with
    | .observed observation =>
      let met := decide (Meets observation loaded.step.expected)
      IO.println s!"    {if met then "ok  " else "FAIL"} step {stepNumber} · {describe observation}"
      let later ← runSteps env (stepNumber + 1) rest
      pure (later.map (fun observations => observation :: observations))
    | .skipped reason =>
      IO.println s!"    SKIP step {stepNumber} · {reason}"
      pure (.error (.skipped reason))
    | .broken reason =>
      IO.println s!"    FAIL step {stepNumber} · {reason}"
      pure (.error (.failed reason))

def runCase (env : LhRegistryTestEnv) (suite : TestSuite) (loaded : LoadedCase) : IO CaseVerdict := do
  IO.println s!"  {loaded.caseId}"
  let stepResults ← try
    env.startProxy
    runSteps env 1 loaded.steps
  finally env.cleanup
  let verdict := match stepResults with
    | .ok observed => caseVerdictOf suite loaded.caseId observed
    | .error stopped => stopped
  let verdictText := match verdict with
    | .passed => s!"PASS {loaded.caseId}"
    | .failed reason => s!"FAIL {loaded.caseId} · {reason}"
    | .skipped reason => s!"SKIP {loaded.caseId} · {reason}"
  IO.println s!"  {verdictText}"
  pure verdict

def missingNamedCases (loadedCases : LoadedCases) : CaseVerdicts :=
  let loadedIds := loadedCases.map (fun loaded => loaded.caseId)
  let missing := namedCases.filter (fun named => !loadedIds.contains named.caseId)
  missing.map (fun named => (named.caseId, .failed "named in step 3 but missing from the fixtures"))

open LSpec in
def runTests (proxyExe : ExePath) (fixturesDir : Option System.FilePath) : IO UInt32 := do
  let config := lhRegistryTestConfig
  unless ← System.FilePath.pathExists proxyExe do
    IO.println s!"unavailable prerequisite · no proxy executable at {proxyExe}"
    IO.println "total 0 · passed 0 · failed 0 · skipped 0 · unavailable 1"
    return 1
  let dir := fixturesDir.getD config.fixturesDir.val
  let files ← config.fixtureFiles.val.mapM (fun (fileName : FixtureFileName) => loadFixture (dir / fileName))
  let loadedCases : LoadedCases := (files.map (fun file => file.cases)).flatten
  let caseIds := loadedCases.map (fun loaded => loaded.caseId)
  if caseIds.eraseDups.length ≠ caseIds.length then throw (IO.userError "duplicate case ids in the fixtures")
  let proxyPorts := (files.filterMap (fun file => file.proxyPort)).eraseDups
  let [proxyPort] := proxyPorts | throw (IO.userError s!"fixtures must agree on one proxy_port, found {proxyPorts}")
  let selfExe := (← IO.appPath).toString
  let proxy ← IO.mkRef none
  let echoes ← IO.mkRef []
  let readyPorts ← IO.mkRef []
  let records ← IO.mkRef #[]
  let upgraded ← IO.mkRef none
  let runner : RunnerState := { config, proxyExe, selfExe, proxyPort, proxy, echoes, readyPorts, records, upgraded }
  let suite := suiteOf (loadedCases.map (fun loaded => (loaded.caseId, loaded.scenario)))
  IO.println s!"LhRegistry step 3 · {loadedCases.length} cases from {dir}"
  let tests : LSpec.Spec := do
    sequential do
      for loaded in loadedCases do
        it loaded.caseId do
          let verdict ← runCase (lhRegistryTestEnv runner) suite loaded
          match verdict with
          | .passed => pure ()
          | .failed reason => LSpec.fail reason
          | .skipped reason => LSpec.pendingWith reason
      for (caseId, _) in missingNamedCases loadedCases do
        it caseId (LSpec.fail "named in step 3 but missing from the fixtures")
      it "every requirement is covered by a case" do
        TestEnv.assertRequirement "a requirement has no covering case" (SuiteCoversEveryRequirement suite)
  LSpec.lspecMain tests []

end LhRegistry

def main (arguments : List String) : IO UInt32 :=
  match arguments with
  | [command, port] =>
    if command == LhRegistry.lhRegistryTestConfig.echoCommand.val then
      match port.toNat? with
      | some portNumber => TestEnv.runEcho portNumber.toUInt16
      | none => throw (IO.userError s!"bad echo port {port}")
    else LhRegistry.runTests command (some port)
  | [proxyExe] => LhRegistry.runTests proxyExe none
  | _ => do
    IO.eprintln "usage: lake exe lh-registry-verify PATH_TO_LH_REGISTRY_EXE [STEP3_FIXTURES_DIR]"
    pure 2
