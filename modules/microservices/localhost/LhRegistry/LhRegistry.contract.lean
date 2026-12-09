import «LhRegistry.spec»

namespace LhRegistry

open Classical

/-
<?why>services and browsers rely on one fixed registry api and stable named routes
<?what>localhost http contract for registering looking up and proxying local services
<?how>registry calls use the registry host and every other host is proxied at the proxy port
kind microservice singleton per machine
boundary localhost HTTP only
-/

/- Pure code -/

abbrev UrlPath := String

abbrev HttpMethod := String

structure LhRegistryContractConfig where
  registrationsPath : {value : UrlPath // value = "/registrations"}

inductive RegistryMethod where
  | get
  | put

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

/-<contract>registry.sapi4.localhost /registrations/c7/chat -> route key c7 chat-/
/-<contract>c7.chat.sapi4.localhost /registrations/c7/chat -> not a registry call-/
def RegistryEndpoint (config : LhRegistryConfig) (contractConfig : LhRegistryContractConfig)
    (routeKey : RouteKey) (request : RegistryRequest) : Prop :=
  let atRegistryHost : Prop := request.host.toLower = config.registryHost.val
  let routePath : UrlPath :=
    contractConfig.registrationsPath.val ++ "/" ++ routeKey.corporaId ++ "/" ++ routeKey.serviceName
  atRegistryHost ∧ request.path = routePath

/-<contract>PUT /registrations/c7/chat body {"port":51234} listening -> 200 and c7 chat maps to 51234-/
/-<contract>PUT /registrations/C7/chat body {"port":51234} -> 400 registry unchanged-/
/-<contract>PUT /registrations/c7/chat body {"port":80} -> 400 registry unchanged-/
/-<contract>PUT /registrations/c7/chat body {} -> 400 registry unchanged-/
/-<contract>PUT /registrations/c7/chat body {"port":51234} nothing listening -> 409 registry unchanged-/
def RegisterCall (config : LhRegistryConfig) (contractConfig : LhRegistryContractConfig)
    (routeKey : RouteKey) (request : RegistryRequest) (listeningAtLoopback accepted : Bool)
    (registryBefore registryAfter : Registry) (response : RegistryResponse) : Prop :=
  let isRegisterCall : Prop := RegistryEndpoint config contractConfig routeKey request ∧ request.method = .put
  let portInBody (port : Port) : Prop := request.bodyPort = some port
  let requestShapeValid : Prop :=
    ValidRouteKey config routeKey ∧ ∃ port, portInBody port ∧ config.minPort.val ≤ port
  let registryRule : Prop :=
    ∀ port, portInBody port →
      LatestRegistrationWins config registryBefore registryAfter { routeKey := routeKey, port := port }
        listeningAtLoopback accepted
  let missingPortUnchanged : Prop := request.bodyPort = none → registryAfter = registryBefore ∧ ¬ accepted
  let status : Prop :=
    if ¬ requestShapeValid then response.status = 400
    else if ¬ listeningAtLoopback then response.status = 409
    else response.status = 200
  isRegisterCall → registryRule ∧ missingPortUnchanged ∧ status

/-<contract>GET /registrations/c7/chat -> 200 {"port":51234}-/
/-<contract>GET /registrations/c7/unknown -> 404-/
/-<contract>GET /registrations/C7/chat -> 400-/
def LookupCall (config : LhRegistryConfig) (contractConfig : LhRegistryContractConfig)
    (routeKey : RouteKey) (request : RegistryRequest) (registry : Registry)
    (response : RegistryResponse) : Prop :=
  let isLookupCall : Prop := RegistryEndpoint config contractConfig routeKey request ∧ request.method = .get
  let keyValid : Prop := ValidRouteKey config routeKey
  let found : Prop :=
    match registry routeKey with
    | some port => response.status = 200 ∧ response.bodyPort = some port
    | none => response.status = 404
  isLookupCall → if keyValid then found else response.status = 400

/-<contract>DELETE /registrations/c7/chat -> 404-/
/-<contract>GET /status -> 404-/
def OtherRegistryCall (config : LhRegistryConfig) (contractConfig : LhRegistryContractConfig)
    (request : RegistryRequest) (response : RegistryResponse) : Prop :=
  let atRegistryHost : Prop := request.host.toLower = config.registryHost.val
  let knownEndpoint : Prop := ∃ routeKey, RegistryEndpoint config contractConfig routeKey request
  atRegistryHost ∧ ¬ knownEndpoint → response.status = 404

/-<contract>GET c7.chat.sapi4.localhost:8080/messages?after=5 -> GET 127.0.0.1:51234/messages?after=5 with X-Sapi4-Corpora c7 and X-Sapi4-Service chat-/
/-<contract>GET c7.chat.sapi4.localhost:8080/ with X-Sapi4-Corpora admin -> client value dropped and c7 sent-/
/-<contract>GET c7.unknown.sapi4.localhost:8080/ -> 404-/
/-<contract>GET C7_x.chat.sapi4.localhost:8080/ -> 400-/
/-<contract>GET c7.chat.sapi4.localhost:8080/ with chat stopped -> 502-/
def ProxyCall (config : LhRegistryConfig) (registry : Registry) (routeKey : RouteKey)
    (clientRequest forwardedRequest : HttpRequest) (result : Except ProxyError Port)
    (upstreamReachable : Bool) (status : StatusCode) : Prop :=
  let host : HostName := clientRequest.host.toLower
  let routeHost : HostName := routeKey.corporaId ++ "." ++ routeKey.serviceName ++ "." ++ config.baseDomain.val
  let proxied : Prop := host ≠ config.registryHost.val
  let resolved : Prop := Resolves config registry clientRequest.host result
  let failureStatus : Prop := ∀ error, result = .error error → ErrorStatus error status
  let sameCall : Prop :=
    forwardedRequest.method = clientRequest.method ∧ forwardedRequest.pathAndQuery = clientRequest.pathAndQuery
  let headersForwarded : Prop :=
    host = routeHost → ForwardedHeaders config routeKey clientRequest.headers forwardedRequest.headers
  let reachedOrDown : Prop :=
    if upstreamReachable then sameCall ∧ headersForwarded else ErrorStatus .upstreamDown status
  let forwarded : Prop := ∀ port, result = .ok port → reachedOrDown
  proxied → resolved ∧ failureStatus ∧ forwarded

/- IO -/

structure LhRegistryHttp where
  serveRegistry : RegistryRequest → IO RegistryResponse
  serveProxied : HttpRequest → IO StatusCode

end LhRegistry
