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

abbrev ScenarioKind := TestEnv.ScenarioKind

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

abbrev Observations := List Observation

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

abbrev NamedCase := TestEnv.CaseSpec Requirement

def namedCases : List NamedCase := [
  /-<user>a service registers and browser requests reach it with route headers-/
  ⟨"user-register-browse", .user, [.registerCall, .resolves, .proxyCall, .forwardedHeaders]⟩,
  /-<user>reregistering replaces one route while preserving another-/
  ⟨"user-reregister-new-port", .user, [.latestRegistrationWins, .lookupCall, .proxyCall]⟩,
  /-<user>websocket frames and uploads stream through the proxy-/
  ⟨"user-websocket-stream", .user, [.streamsForwarded, .proxyCall]⟩,
  /-<falls>registration before listening fails then succeeds on retry-/
  ⟨"falls-register-before-listening", .falls, [.registerCall, .latestRegistrationWins]⟩,
  /-<falls>bad registrations fail without changing routes-/
  ⟨"falls-bad-registrations", .falls, [.registerCall, .validLabel]⟩,
  /-<falls>stopped services fail until listening again-/
  ⟨"falls-stopped-service", .falls, [.upstreamFailure, .errorStatus]⟩,
  /-<falls>unknown routes return not found-/
  ⟨"falls-unknown-name", .falls, [.lookupCall, .resolves, .errorStatus]⟩,
  /-<edge>clients cannot spoof reserved identity headers-/
  ⟨"edge-spoofed-headers", .edge, [.forwardedHeaders]⟩,
  /-<edge>uppercase hosts resolve and malformed hosts fail-/
  ⟨"edge-host-shapes", .edge, [.validLabel, .resolves, .errorStatus]⟩,
  /-<edge>unsupported registry calls fail without proxying-/
  ⟨"edge-registry-host", .edge, [.otherRegistryCall, .resolves]⟩,
  /-<edge>network access and duplicate proxy startup fail-/
  ⟨"edge-loopback-single-proxy", .edge, [.loopbackOnly]⟩]

abbrev Msec := Nat

abbrev ByteCount := Nat

abbrev ExePath := String

abbrev FixtureFileName := String

abbrev FailureReason := String

abbrev Ports := List Port

abbrev RawHeaders := TestEnv.HttpHeaders

structure LhRegistryTestConfig where
  echoReadyMs : Msec
  proxyStartMs : Msec
  portReleaseMs : Msec
  forwardWaitMs : Msec
  failureGraceMs : Msec
  earlyBodyWaitMs : Msec
  secondProxyExitMs : Msec
  stepTimeoutMs : Msec
  firstErrorStatus : StatusCode
  switchingProtocolsStatus : StatusCode
  websocketTextOpcode : UInt8
  websocketKeyBytes : ByteCount
  frameMaskBytes : ByteCount
  uploadFillByte : UInt8
  lanAddressName : IpAddress
  echoCommand : String
  fixturesDir : String
  fixtureFiles : List FixtureFileName

def lhRegistryTestConfig : LhRegistryTestConfig :=
  { echoReadyMs := 5000, proxyStartMs := 10000, portReleaseMs := 5000,
    forwardWaitMs := 2000, failureGraceMs := 300, earlyBodyWaitMs := 5000,
    secondProxyExitMs := 5000, stepTimeoutMs := 60000, firstErrorStatus := 400,
    switchingProtocolsStatus := 101, websocketTextOpcode := 1, websocketKeyBytes := 16,
    frameMaskBytes := 4, uploadFillByte := 97, lanAddressName := "lan_ipv4",
    echoCommand := "echo", fixturesDir := "modules/microservices/localhost/LhRegistry/fixtures/LhRegistry",
    fixtureFiles := ["user.toml", "falls.toml", "edge.toml"] }

deriving instance DecidableEq for Header, RegistryResponse, HttpRequest, Requirement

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

def allRequirements : List Requirement :=
  [.validLabel, .latestRegistrationWins, .resolves, .loopbackOnly, .streamsForwarded, .upstreamFailure,
   .errorStatus, .forwardedHeaders, .registerCall, .lookupCall, .otherRegistryCall, .proxyCall]

theorem allRequirements_complete (requirement : Requirement) : requirement ∈ allRequirements := by
  cases requirement <;> simp [allRequirements]

deriving instance Lean.FromJson for Requirement, Header, RegistryRequest, RegistryResponse,
  HttpRequest, TestAction, ForwardExpectation, Expectation

@[instance_reducible] def derivedExpectation : Lean.FromJson Expectation := inferInstance

instance (priority := high) : Lean.FromJson Expectation where
  fromJson? json := match json.getObjVal? "proxyReplied" with
    | .ok replyFields => do
      let status ← replyFields.getObjValAs? StatusCode "status"
      let upstreamPort ← TestEnv.optionalField replyFields "upstreamPort"
      let forward ← TestEnv.optionalField replyFields "forward"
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

abbrev LoadedStep := FixtureStep

abbrev LoadedSteps := List LoadedStep

abbrev LoadedCase := TestEnv.LoadedCase Requirement FixtureStep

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

def rawHeadersOf (headers : Headers) : RawHeaders := headers.map (fun header => (header.name, header.value))

def registryBody (request : RegistryRequest) : HttpMethod × String :=
  let body := if request.method == "PUT" then
    match request.bodyPort with
    | some port => s!"\{\"port\": {port}}"
    | none => "{}"
    else ""
  (request.method, body)

def chunkFrame (config : LhRegistryTestConfig) (stream : StreamSize) : ByteArray :=
  let sizeLine := TestEnv.ascii (TestEnv.hexOf stream.chunkBytes ++ "\r\n")
  let filler := ByteArray.mk (Array.replicate stream.chunkBytes config.uploadFillByte)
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

/- IO -/

abbrev EchoChild := TestEnv.CapturedProcess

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
  let (cases, environment) ← TestEnv.loadCases (requirement := Requirement) (step := FixtureStep) path
  let proxyPort := (environment.getObjValAs? Port "proxy_port").toOption
  pure { cases, proxyPort }

def recordEcho (runner : RunnerState) (line : String) : IO Unit := do
  match echoRecordOf line with
  | some (.ready port) => runner.readyPorts.modify (fun ports => port :: ports)
  | some record => runner.records.modify (fun records => records.push record)
  | none => pure ()

def startEcho (runner : RunnerState) (port : Port) : IO Observation := do
  let arguments := #[runner.config.echoCommand, toString port]
  let child ← TestEnv.startCaptured runner.selfExe arguments (recordEcho runner)
  runner.echoes.modify (fun echoes => (port, child) :: echoes)
  let echoReady : IO Bool := do pure ((← runner.readyPorts.get).contains port)
  let ready ← TestEnv.waitFor runner.config.echoReadyMs echoReady
  pure (if ready then .done else .refused)

def stopEcho (runner : RunnerState) (port : Port) : IO Observation := do
  let (stopping, kept) := (← runner.echoes.get).partition (fun entry => entry.1 == port)
  stopping.forM (fun entry => TestEnv.stopCaptured entry.2)
  runner.echoes.set kept
  runner.readyPorts.modify (fun ports => ports.filter (fun readyPort => readyPort != port))
  let portReleased : IO Bool := not <$> TestEnv.canConnect (TestEnv.loopbackAt port)
  let released ← TestEnv.waitFor runner.config.portReleaseMs portReleased
  pure (if !stopping.isEmpty ∧ released then .done else .refused)

def spawnProxy (runner : RunnerState) : IO ProxyChild :=
  IO.Process.spawn { cmd := runner.proxyExe, args := #[toString runner.proxyPort], stdin := .null, stdout := .null, stderr := .null }

def startProxy (runner : RunnerState) : IO Unit := do
  runner.proxy.set (some (← spawnProxy runner))
  let proxyListening := TestEnv.canConnect (TestEnv.loopbackAt runner.proxyPort)
  unless ← TestEnv.waitFor runner.config.proxyStartMs proxyListening do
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
  discard <| TestEnv.waitFor runner.config.portReleaseMs proxyReleased
  runner.records.set #[]

def firstRecordSince (runner : RunnerState) (mark : Nat) (wanted : EchoRecord → Bool) : IO (Option EchoRecord) := do
  let recordsSinceMark := (← runner.records.get).extract mark
  pure (recordsSinceMark.find? wanted)

def callRegistry (runner : RunnerState) (request : RegistryRequest) : IO Observation := do
  let (method, body) := registryBody request
  let bodyHeaders : RawHeaders := if body.isEmpty then [] else [("Content-Type", "application/json"), ("Content-Length", toString body.utf8ByteSize)]
  let conn ← TestEnv.Conn.open (TestEnv.loopbackAt runner.proxyPort)
  conn.send (TestEnv.requestHead runner.proxyPort method request.path request.host (bodyHeaders ++ [("Connection", "close")]) ++ TestEnv.ascii body)
  let some head ← conn.readHead | throw (IO.userError "the registry closed without a reply")
  let reply := TestEnv.textOf (← conn.readWholeBody head (toEnd := true))
  conn.close
  pure (.registryReplied { status := TestEnv.statusOf head, bodyPort := bodyPort? reply })

def callProxy (runner : RunnerState) (request : HttpRequest) : IO StepOutcome := do
  let config := runner.config
  let mark := (← runner.records.get).size
  let upgradeRequested := request.headers.any (fun header => header.name.toLower == "upgrade")
  let websocketKey := TestEnv.base64 (← TestEnv.randomBytes config.websocketKeyBytes)
  let addedHeaders : RawHeaders := if upgradeRequested then [("Sec-WebSocket-Key", websocketKey), ("Sec-WebSocket-Version", "13")] else [("Connection", "close")]
  let conn ← TestEnv.Conn.open (TestEnv.loopbackAt runner.proxyPort)
  conn.send (TestEnv.requestHead runner.proxyPort request.method request.pathAndQuery request.host (rawHeadersOf request.headers ++ addedHeaders))
  let some head ← conn.readHead | return .broken "the proxy closed without a reply"
  let status := TestEnv.statusOf head
  let upgraded := upgradeRequested ∧ status = config.switchingProtocolsStatus
  let acceptValid := head.header? "sec-websocket-accept" == some (TestEnv.websocketAccept websocketKey)
  if upgraded ∧ !acceptValid then return .broken "the 101 reply has no valid Sec-WebSocket-Accept for the sent key"
  if upgraded then runner.upgraded.set (some conn) else do
    discard <| conn.readWholeBody head (toEnd := true)
    conn.close
  let forwardWaitMs := if status < config.firstErrorStatus then config.forwardWaitMs else config.failureGraceMs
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
  conn.send (TestEnv.requestHead runner.proxyPort request.method request.pathAndQuery request.host (rawHeadersOf request.headers ++ streamHeaders))
  let chunk := chunkFrame runner.config size
  (List.replicate (chunkCount - 1) chunk).forM conn.send
  let bodyStarted : IO Bool := do pure (← firstRecordSince runner mark isBodyStartRecord).isSome
  let firstChunkBeforeLastSent ← TestEnv.waitFor runner.config.earlyBodyWaitMs bodyStarted
  conn.send (chunk ++ TestEnv.ascii "0\r\n\r\n")
  let some head ← conn.readHead | return .broken "the proxy closed the upload without a reply"
  discard <| conn.readWholeBody head (toEnd := true)
  conn.close
  pure (.observed (.streamed firstChunkBeforeLastSent))

def sendFrame (runner : RunnerState) (frame : FrameText) : IO StepOutcome := do
  let some conn ← runner.upgraded.get | return .broken "no upgraded websocket connection"
  conn.send (TestEnv.frameBytes frame (some (← TestEnv.randomBytes runner.config.frameMaskBytes)))
  match ← conn.readFrame with
  | some (opcode, payload) =>
    let textFrame := opcode == runner.config.websocketTextOpcode
    pure (if textFrame then .observed (.frameReceived (TestEnv.textOf payload)) else .broken s!"expected a text frame got opcode {opcode}")
  | none => pure (.broken "the websocket closed before a frame arrived")

def connectFromNetwork (runner : RunnerState) (address : IpAddress) : IO StepOutcome := do
  if address != runner.config.lanAddressName then return .broken s!"unknown address {address}"
  let some lanAddress ← TestEnv.lanAddress? | return .skipped "no non-loopback IPv4 address on this machine"
  let reachedFromNetwork ← TestEnv.canConnect (.v4 ⟨lanAddress, runner.proxyPort⟩)
  pure (.observed (if reachedFromNetwork then .done else .refused))

def startSecondProxy (runner : RunnerState) : IO Observation := do
  let second ← spawnProxy runner
  let secondExited : IO Bool := do pure (← second.tryWait).isSome
  if ← TestEnv.waitFor runner.config.secondProxyExitMs secondExited then
    let exitCode ← second.wait
    pure (if exitCode == 0 then .done else .refused)
  else
    second.kill
    discard second.wait
    pure .done

def runAction (runner : RunnerState) (loaded : LoadedStep) : IO StepOutcome :=
  match loaded.action with
  | .startService port => .observed <$> startEcho runner port
  | .stopService port => .observed <$> stopEcho runner port
  | .callRegistry request => .observed <$> callRegistry runner request
  | .callProxy request => callProxy runner request
  | .streamProxy request => streamProxy runner request loaded.stream
  | .sendFrame frame => sendFrame runner frame
  | .connectFromNetwork address => connectFromNetwork runner address
  | .startSecondProxy => .observed <$> startSecondProxy runner

def runWithTimeout (runner : RunnerState) (loaded : LoadedStep) : IO StepOutcome := do
  try TestEnv.withTimeout runner.config.stepTimeoutMs (runAction runner loaded)
  catch failure => pure (.broken (toString failure))

def lhRegistryTestEnv (runner : RunnerState) : LhRegistryTestEnv :=
  { startProxy := startProxy runner, runStep := runWithTimeout runner, cleanup := cleanup runner }

def runSteps (env : LhRegistryTestEnv) (stepNumber : Nat) : LoadedSteps → IO (Except CaseVerdict Observations)
  | [] => pure (.ok [])
  | loaded :: rest => do
    match ← env.runStep loaded with
    | .observed observation =>
      let met := decide (Meets observation loaded.expected)
      IO.println s!"    {if met then "ok  " else "FAIL"} step {stepNumber} · {describe observation}"
      let later ← runSteps env (stepNumber + 1) rest
      pure (later.map (fun observations => observation :: observations))
    | .skipped reason =>
      IO.println s!"    SKIP step {stepNumber} · {reason}"
      pure (.error (.skipped reason))
    | .broken reason =>
      IO.println s!"    FAIL step {stepNumber} · {reason}"
      pure (.error (.failed reason))

def runCase (env : LhRegistryTestEnv) (loaded : LoadedCase) : IO CaseVerdict := do
  IO.println s!"  {loaded.caseId}"
  let stepResults ← try
    env.startProxy
    runSteps env 1 loaded.fixture.steps.toList
  finally env.cleanup
  let verdict := match stepResults with
    | .ok observed =>
      let steps := loaded.fixture.steps.toList
      let allMet := observed.length == steps.length && (observed.zip steps).all (fun (actual, step) => decide (Meets actual step.expected))
      if allMet then .passed else .failed "scenario observations do not meet expectations"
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
  let dir := fixturesDir.getD config.fixturesDir
  let files ← config.fixtureFiles.mapM (fun (fileName : FixtureFileName) => loadFixture (dir / fileName))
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
  IO.println s!"LhRegistry step 3 · {loadedCases.length} cases from {dir}"
  let tests : LSpec.Spec := do
    sequential do
      for loaded in loadedCases do
        it loaded.caseId do
          TestEnv.assertResult (TestEnv.checkCase namedCases loaded)
          let verdict ← runCase (lhRegistryTestEnv runner) loaded
          match verdict with
          | .passed => pure ()
          | .failed reason => LSpec.fail reason
          | .skipped reason => LSpec.pendingWith reason
      for (caseId, _) in missingNamedCases loadedCases do
        it caseId (LSpec.fail "named in step 3 but missing from the fixtures")
      it "every requirement is covered by a case" do
        LSpec.expect (TestEnv.coversAll allRequirements loadedCases) "a requirement has no covering case"
  LSpec.lspecMain tests []

end LhRegistry

def main (arguments : List String) : IO UInt32 :=
  match arguments with
  | [command, port] =>
    if command == LhRegistry.lhRegistryTestConfig.echoCommand then
      match port.toNat? with
      | some portNumber => TestEnv.runEcho portNumber.toUInt16
      | none => throw (IO.userError s!"bad echo port {port}")
    else LhRegistry.runTests command (some port)
  | [proxyExe] => LhRegistry.runTests proxyExe none
  | _ => do
    IO.eprintln "usage: lake exe lh-registry-verify PATH_TO_LH_REGISTRY_EXE [STEP3_FIXTURES_DIR]"
    pure 2
