import «LhRegistry.contract»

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
