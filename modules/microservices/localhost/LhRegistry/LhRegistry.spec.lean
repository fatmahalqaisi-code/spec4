import Std

namespace LhRegistry

open Classical

/-
<?why>reach local services by stable names instead of changing ports
<?what>name registry plus host based reverse proxy for local corpora services
<?how>services register a port listening on loopback and the proxy forwards by host
kind microservice singleton per machine
boundary loopback http only
-/

/- Pure code -/

abbrev Port := UInt16

abbrev Label := String

abbrev HostName := String

abbrev IpAddress := String

abbrev HeaderName := String

abbrev HeaderValue := String

abbrev StatusCode := Nat

abbrev Length := Nat

abbrev UrlPath := String

abbrev HttpMethod := String

abbrev RegistryMethod := HttpMethod

structure LhRegistryConfig where
  minPort : {value : Port // value = 1024}
  proxyPort : {value : Port // minPort.val ≤ value}
  loopbackAddress : {value : IpAddress // value = "127.0.0.1"}
  baseDomain : {value : HostName // value = "sapi4.localhost"}
  registryHost : {value : HostName // value = "registry.sapi4.localhost"}
  maxLabelLength : {value : Length // value = 63}
  reservedHeaderPrefix : {value : HeaderName // value = "X-Sapi4-"}
  corporaHeader : {value : HeaderName // value = "X-Sapi4-Corpora"}
  serviceHeader : {value : HeaderName // value = "X-Sapi4-Service"}

structure LhRegistryContractConfig where
  registrationsPath : {value : UrlPath // value = "/registrations"}

structure RouteKey where
  corporaId : Label
  serviceName : Label
deriving DecidableEq

structure Registration where
  routeKey : RouteKey
  port : Port

abbrev Registry := RouteKey → Option Port

structure Header where
  name : HeaderName
  value : HeaderValue

abbrev Headers := List Header

structure RegistryRequest where
  method : RegistryMethod
  host : HostName
  path : UrlPath
  bodyPort : Option Port

structure RegistryResponse where
  status : StatusCode
  bodyPort : Option Port

structure HttpRequest where
  method : HttpMethod
  host : HostName
  pathAndQuery : UrlPath
  headers : Headers

inductive ProxyError where
  | badHost
  | noRoute
  | upstreamDown

/-<proposition>a label is lowercase letters digits and inner hyphens within the length limit-/
def ValidLabel (config : LhRegistryConfig) (label : Label) : Prop :=
  let lengthAllowed : Prop := 0 < label.length ∧ label.length ≤ config.maxLabelLength.val
  let charactersAllowed : Prop := ∀ character ∈ label.toList, character.isLower ∨ character.isDigit ∨ character = '-'
  let hyphensInside : Prop := label.front ≠ '-' ∧ label.back ≠ '-'
  lengthAllowed ∧ charactersAllowed ∧ hyphensInside

/-<proposition>a route key is valid when corpora and service are valid labels-/
def ValidRouteKey (config : LhRegistryConfig) (routeKey : RouteKey) : Prop :=
  ValidLabel config routeKey.corporaId ∧ ValidLabel config routeKey.serviceName

/-<proposition>a valid listening registration replaces the earlier one for its key-/
def LatestRegistrationWins (config : LhRegistryConfig) (registryBefore registryAfter : Registry)
    (request : Registration) (listeningAtLoopback accepted : Bool) : Prop :=
  let keyValid : Prop := ValidRouteKey config request.routeKey
  let portAllowed : Prop := config.minPort.val ≤ request.port
  let requestValid : Prop := keyValid ∧ portAllowed ∧ listeningAtLoopback
  let requestStored : Prop := registryAfter request.routeKey = some request.port
  let othersKept : Prop :=
    ∀ routeKey, routeKey ≠ request.routeKey → registryAfter routeKey = registryBefore routeKey
  let requestReplaces : Prop := requestStored ∧ othersKept ∧ accepted
  let rejectedUnchanged : Prop := registryAfter = registryBefore ∧ ¬ accepted
  if requestValid then requestReplaces else rejectedUnchanged

/-<proposition>a lowercased host resolves to its registered port otherwise bad host or no route-/
def Resolves (config : LhRegistryConfig) (registry : Registry)
    (requestHost : HostName) (result : Except ProxyError Port) : Prop :=
  let host : HostName := requestHost.toLower
  let proxiedHost : Prop := host ≠ config.registryHost.val
  let hostKey (routeKey : RouteKey) : Prop :=
    let routeHost : HostName := routeKey.corporaId ++ "." ++ routeKey.serviceName ++ "." ++ config.baseDomain.val
    host = routeHost ∧ ValidRouteKey config routeKey
  let registered : Prop :=
    ∀ routeKey port, hostKey routeKey → registry routeKey = some port → result = .ok port
  let hostInvalid : Prop := ∀ routeKey, ¬ hostKey routeKey
  let keyUnknown : Prop := ∀ routeKey, hostKey routeKey → registry routeKey = none
  let resolution : Prop :=
    if hostInvalid then result = .error .badHost
    else if keyUnknown then result = .error .noRoute
    else registered
  proxiedHost → resolution

/-<proposition>the proxy binds probes and forwards only at loopback and starts only after an exclusive bind on its port-/
def LoopbackOnly (config : LhRegistryConfig) (boundAddress probedAddress forwardedAddress : IpAddress)
    (boundPort : Port) (bindExclusive started : Bool) : Prop :=
  let loopback : IpAddress := config.loopbackAddress.val
  /-<!security-check>listens only on loopback so other machines cannot reach the proxy-/
  let listensLocally : Prop := boundAddress = loopback ∧ boundPort = config.proxyPort.val
  /-<!security-check>an exclusive bind keeps a single proxy per machine-/
  let singleProxy : Prop := bindExclusive
  /-<!security-check>probes and forwards only to loopback never to another machine-/
  let servicesAtLoopback : Prop := probedAddress = loopback ∧ forwardedAddress = loopback
  (started → listensLocally ∧ singleProxy) ∧ servicesAtLoopback

/-<proposition>websocket upgrades stay upgrades and bodies stream without buffering-/
def StreamsForwarded (clientUpgrade forwardedUpgrade bodyBuffered : Bool) : Prop :=
  forwardedUpgrade = clientUpgrade ∧ ¬ bodyBuffered

/-<proposition>an unreachable upstream is reported as upstream down-/
def UpstreamFailure (upstreamReachable : Bool) (result : Except ProxyError Unit) : Prop :=
  ¬ upstreamReachable → result = .error .upstreamDown

/-<proposition>each proxy error answers with its http status code-/
def ErrorStatus (error : ProxyError) (status : StatusCode) : Prop :=
  match error with
  | .badHost => status = 400
  | .noRoute => status = 404
  | .upstreamDown => status = 502

/-<proposition>forwarded requests carry the route key and no client reserved headers-/
def ForwardedHeaders (config : LhRegistryConfig) (routeKey : RouteKey)
    (clientHeaders forwardedHeaders : Headers) : Prop :=
  let corporaAdded : Header := { name := config.corporaHeader.val, value := routeKey.corporaId }
  let serviceAdded : Header := { name := config.serviceHeader.val, value := routeKey.serviceName }
  let reservedPrefix : HeaderName := config.reservedHeaderPrefix.val.toLower
  let reserved (header : Header) : Prop := header.name.toLower.startsWith reservedPrefix
  let routeKeyAdded : Prop := corporaAdded ∈ forwardedHeaders ∧ serviceAdded ∈ forwardedHeaders
  let clientHeadersKept : Prop := ∀ header ∈ clientHeaders, ¬ reserved header → header ∈ forwardedHeaders
  /-<!security-check>clients cannot spoof the corpora or service identity headers-/
  let onlyProxyReserved : Prop :=
    ∀ header ∈ forwardedHeaders, reserved header → header = corporaAdded ∨ header = serviceAdded
  routeKeyAdded ∧ clientHeadersKept ∧ onlyProxyReserved

/- IO -/

structure LhRegistryIO where
  bindProxyExclusive : IpAddress → Port → IO Bool
  portListening : IpAddress → Port → IO Bool
  forwardStreaming : Port → IO (Except ProxyError Unit)

structure LhRegistryHttp where
  serveRegistry : RegistryRequest → IO RegistryResponse
  serveProxied : HttpRequest → IO StatusCode

end LhRegistry
