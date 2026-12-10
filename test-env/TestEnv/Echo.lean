import TestEnv.Network
import Std.Sync.Mutex
import Lean.Data.Json

open Std.Internal.UV Lean

namespace TestEnv

/- Pure code -/

abbrev CapturedChild := IO.Process.Child { stdin := .null, stdout := .piped, stderr := .null }

structure CapturedProcess where
  child : CapturedChild
  reader : Task (Except IO.Error Unit)

/- IO -/

partial def readLines (stream : IO.FS.Handle) (receive : String → IO Unit) : IO Unit := do
  let line ← stream.getLine
  unless line.isEmpty do
    receive line
    readLines stream receive

def startCaptured (executable : String) (arguments : Array String)
    (receive : String → IO Unit) : IO CapturedProcess := do
  let child ← IO.Process.spawn { cmd := executable, args := arguments, stdin := .null, stdout := .piped, stderr := .null }
  let reader ← IO.asTask (prio := .dedicated) (readLines child.stdout receive)
  pure { child, reader }

def stopCaptured (process : CapturedProcess) : IO Unit := do
  try process.child.kill catch _ => pure ()
  discard process.child.wait
  discard <| IO.wait process.reader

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
    conn.send (LeanWs.Frame.encode { opcode := .close })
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

end TestEnv
