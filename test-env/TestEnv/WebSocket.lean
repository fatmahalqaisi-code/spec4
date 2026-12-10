import TestEnv.Net
import LeanWs.Frame
import LeanWs.Handshake

namespace TestEnv

/- Pure code -/

def frameBytes (text : String) (mask : Option ByteArray) : ByteArray :=
  let maskKey := mask.map (fun bytes => bytes.foldl (fun value byte => value * 256 + byte.toUInt32) 0)
  (LeanWs.Frame.text text maskKey).encode

def base64 (bytes : ByteArray) : String := LeanWs.Base64.encode bytes

def websocketAccept (key : String) : String := LeanWs.Handshake.acceptKey key

/- IO -/

partial def Conn.readFrame (conn : Conn) : IO (Option (UInt8 × ByteArray)) := do
  let buffer ← conn.pending.get
  match LeanWs.Frame.parse buffer with
  | .error failure => throw (IO.userError (toString failure))
  | .ok (some (frame, rest)) =>
    conn.pending.set rest
    pure (some (frame.opcode.toUInt8, frame.payload))
  | .ok none =>
    if ← conn.fill then conn.readFrame else pure none

end TestEnv
