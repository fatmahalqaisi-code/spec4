-- LhRegistry._.hs blueprint from step 1 spec and step 2 contract
-- declarations only · not compiled · excluded from build inputs
-- step 5 copies exports order and section comments one-to-one into LhRegistry.hs
-- no FFI: sockets http and streaming come from network warp wai and http-client

module LhRegistry
  ( Port, mkPort, RawPort (..), Length, Label, mkLabel, RawLabel (..), HostName, mkHostName, RawHost (..), IpAddress
  , HeaderName, Headers, HttpMethod, StatusCode, UrlPath (..)
  , RouteKey (..), mkRouteKey, Registration (..), Registry, RegistryState
  , ProxyError (..), RegisterRejection (..), RegistryMethod (..), RegistryRequest (..), RegistryResponse (..)
  , RequestTarget (..), LhRegistryConfig (..), LhRegistryConstants (..), lhRegistryConstants
  , routeHost, hostRouteKey, classifyRequest, resolve, registerValidated, validateRegistration
  , registerStatus, lookupResponse, errorStatus, isReservedHeader, forwardedHeaders
  , LhRegistryIO (..), lhRegistryIO, registerIO, registryApp, proxyApp, runLhRegistry
  ) where

import Control.Concurrent.STM (TVar)
import Data.ByteString (ByteString)
import Data.Map.Strict (Map)
import Data.Text (Text)
import Data.Word (Word16)
import Network.HTTP.Types (Method, RequestHeaders, Status)
import qualified Network.HTTP.Types.Header as Header
import Network.Socket (Socket)
import qualified Network.Wai as Wai

-- pure code.

-- port at or above minPort · constructor hidden
newtype Port = Port Word16 deriving (Eq, Ord, Show)

-- port as read from the json body before validation
newtype RawPort = RawPort Int deriving (Eq, Show)

type Length = Int

-- lowercase letters digits and inner hyphens within maxLabelLength · constructor hidden
newtype Label = Label Text deriving (Eq, Ord, Show)

-- label text from a url path before validation
newtype RawLabel = RawLabel Text deriving (Eq, Show)

-- lowercased host name without port · constructor hidden
newtype HostName = HostName Text deriving (Eq, Show)

-- Host header bytes before validation
newtype RawHost = RawHost ByteString deriving (Eq, Show)

newtype IpAddress = IpAddress Text deriving (Eq, Show)

-- case-insensitive header name
type HeaderName = Header.HeaderName

type Headers = RequestHeaders

type HttpMethod = Method

type StatusCode = Status

-- decoded url path segments as wai pathInfo gives them
newtype UrlPath = UrlPath [Text] deriving (Eq, Show)

data RouteKey = RouteKey { corporaId :: Label, serviceName :: Label } deriving (Eq, Ord, Show)

data Registration = Registration { routeKey :: RouteKey, port :: Port } deriving (Eq, Show)

-- one port per route key
type Registry = Map RouteKey Port

-- shared registry updated atomically by concurrent registrations
type RegistryState = TVar Registry

data ProxyError = BadHost | NoRoute | UpstreamDown deriving (Eq, Show)

-- invalid key or bad or missing port answers 400 · not listening answers 409
data RegisterRejection = InvalidRegistration | NotListening deriving (Eq, Show)

data RegistryMethod = RegistryGet | RegistryPut deriving (Eq, Show)

data RegistryRequest = RegistryRequest
  { requestMethod :: RegistryMethod, requestRouteKey :: Maybe RouteKey, requestBodyPort :: Maybe RawPort }

data RegistryResponse = RegistryResponse { responseStatus :: StatusCode, responseBodyPort :: Maybe Port }

-- registry api call · other registry host call answering 404 · or proxied host
data RequestTarget = ToRegistry RegistryRequest | ToRegistryUnknown | ToProxy HostName

-- settings supplied by the implementation
data LhRegistryConfig = LhRegistryConfig { proxyPort :: Port }

-- constants pinned by steps 1 and 2
data LhRegistryConstants = LhRegistryConstants
  { minPort :: Port, loopbackAddress :: IpAddress, baseDomain :: HostName, registryHost :: HostName
  , maxLabelLength :: Length, reservedHeaderPrefix :: HeaderName, corporaHeader :: HeaderName
  , serviceHeader :: HeaderName, registrationsPath :: UrlPath }

-- 1024 127.0.0.1 sapi4.localhost registry.sapi4.localhost 63 X-Sapi4- X-Sapi4-Corpora X-Sapi4-Service /registrations
lhRegistryConstants :: LhRegistryConstants

-- ValidLabel as runtime validation · raw text stays distinct from Label
mkLabel :: RawLabel -> Maybe Label

mkPort :: RawPort -> Maybe Port

-- lowercases and strips the :port suffix of a Host header
mkHostName :: RawHost -> Maybe HostName

mkRouteKey :: RawLabel -> RawLabel -> Maybe RouteKey

-- corpora.service.baseDomain
routeHost :: RouteKey -> HostName

-- hostKey from Resolves: exactly two valid labels then baseDomain
hostRouteKey :: HostName -> Maybe RouteKey

-- registry host and /registrations/{corporaId}/{serviceName} path from RegistryEndpoint
classifyRequest :: HostName -> HttpMethod -> UrlPath -> RequestTarget

-- Resolves for proxied hosts: BadHost when no route key fits otherwise NoRoute or the port
resolve :: Registry -> HostName -> Either ProxyError Port

-- RegisterCall shape check before the listening probe
validateRegistration :: Maybe RouteKey -> Maybe RawPort -> Either RegisterRejection Registration

-- LatestRegistrationWins after validation and probe: replaces the key and keeps every other key
registerValidated :: Registration -> Registry -> Registry

-- 200 on success · 400 invalid · 409 not listening
registerStatus :: Either RegisterRejection Registration -> StatusCode

-- LookupCall: 200 with port · 404 unknown · 400 bad key
lookupResponse :: Registry -> Maybe RouteKey -> RegistryResponse

-- ErrorStatus: 400 404 502
errorStatus :: ProxyError -> StatusCode

-- prefix compared case-insensitively
isReservedHeader :: HeaderName -> Bool

-- <!security-check>clients cannot spoof the corpora or service identity headers
-- drops every client reserved header then adds corporaHeader and serviceHeader
forwardedHeaders :: RouteKey -> Headers -> Headers

-- io.

data LhRegistryIO = LhRegistryIO
  { -- <!security-check>listens only on loopback so other machines cannot reach the proxy
    -- <!security-check>an exclusive bind keeps a single proxy per machine
    -- obligation: SO_EXCLUSIVEADDRUSE on windows and no SO_REUSEADDR or SO_REUSEPORT on any os
    bindProxyExclusive :: IpAddress -> Port -> IO (Maybe Socket)
    -- <!security-check>probes and forwards only to loopback never to another machine
  , portListening :: IpAddress -> Port -> IO Bool
    -- streams bodies without buffering and keeps websocket upgrades · UpstreamDown when unreachable
  , forwardStreaming :: Port -> RouteKey -> Wai.Request -> (Wai.Response -> IO Wai.ResponseReceived)
      -> IO (Either ProxyError Wai.ResponseReceived)
  }

lhRegistryIO :: LhRegistryIO

-- validate then probe loopback then update the registry atomically · registry unchanged on rejection
registerIO :: LhRegistryIO -> RegistryState -> Maybe RouteKey -> Maybe RawPort -> IO RegistryResponse

-- registry api on registryHost: PUT and GET /registrations/{corporaId}/{serviceName} · json body {"port": n}
registryApp :: LhRegistryIO -> RegistryState -> Wai.Application

-- every other host: resolve then forward with forwardedHeaders · errors via errorStatus
proxyApp :: LhRegistryIO -> RegistryState -> Wai.Application

-- exits with an error when the exclusive bind fails · runs warp on the bound socket
runLhRegistry :: LhRegistryIO -> LhRegistryConfig -> IO ()
