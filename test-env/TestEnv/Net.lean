import Std.Internal.UV.TCP
import Std.Internal.UV.UDP

open Std.Internal.UV Std.Net

namespace TestEnv

/- Pure code -/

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

def hexOf (value : Nat) : String := String.ofList (Nat.toDigits 16 value)

/- IO -/

def await {α : Type} (start : IO (IO.Promise (Except IO.Error α))) : IO α := do
  let promise ← start
  match ← IO.wait promise.result! with
  | .ok value => pure value
  | .error failure => throw failure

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

def randomBytes (count : Nat) : IO ByteArray := IO.getRandomBytes count.toUSize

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

end TestEnv
