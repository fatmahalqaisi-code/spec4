import TestEnv.Net
import Std.Http
import Std.Http.Protocol.H1.Parser

namespace TestEnv

/- Pure code -/

/-- request or status line plus headers with names in lower case · http names are case insensitive -/
structure Head where
  startLine : String
  headers : List (String × String)

def Head.header? (head : Head) (name : String) : Option String :=
  (head.headers.find? (·.1 == name.toLower)).map (·.2)

def Head.word (head : Head) (index : Nat) : String :=
  ((head.startLine.splitOn " ").toArray.getD index "")

-- standard-library parsers validate the complete head and preserve duplicate headers

def parseHead (bytes : ByteArray) : Except String Head := do
  let lines := (textOf bytes).splitOn "\r\n"
  let startLine := lines.headD ""
  let parser : Std.Internal.Parsec.ByteArray.Parser (List (String × String)) := do
    if startLine.startsWith "HTTP/" then
      discard <| Std.Http.Protocol.H1.parseStatusLine {}
    else
      discard <| Std.Http.Protocol.H1.parseRequestLine {}
    let mut headers := []
    repeat
      match ← Std.Http.Protocol.H1.parseSingleHeader {} with
      | none => break
      | some (name, value) => headers := (name.toLower, value) :: headers
    return headers.reverse
  let headers ← parser.run bytes
  return { startLine, headers }

def hexValue? (text : String) : Option Nat :=
  ((Std.Http.Protocol.H1.parseChunkSize {}).run text.toUTF8).toOption.map Prod.fst

/- IO -/

def Conn.readHead (conn : Conn) : IO (Option Head) := do
  let some bytes ← conn.readUntil (ascii "\r\n\r\n") | return none
  match parseHead bytes with
  | .ok head => pure (some head)
  | .error message => throw (IO.userError message)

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

end TestEnv
