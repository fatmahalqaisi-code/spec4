import TestEnv

open LSpec TestEnv

/- Pure code -/

def checks : Spec := do
  describe "shared test environment" do
    it "http keeps duplicate headers and path query" do
      let head ← LSpec.expectOk (parseHead "GET /messages?after=5 HTTP/1.1\r\nHost: example.localhost\r\nX-Trace: first\r\nX-Trace: second\r\n\r\n".toUTF8)
      shouldBe (head.word 1) "/messages?after=5"
      shouldBe (head.headers.filter (fun entry => entry.1 == "x-trace")).length 2
    it "http rejects malformed response status" do
      expect (parseHead "HTTP/1.1 invalid\r\n\r\n".toUTF8).toOption.isNone
    it "chunk extensions use standard HTTP parsing" do
      shouldBe (hexValue? "10;name=value\r\n") (some 16)
    it "websocket handshake matches RFC example" do
      shouldBe (websocketAccept "dGhlIHNhbXBsZSBub25jZQ==") "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
    it "masked websocket frame preserves unicode and extended length" do
      let text := String.ofList (List.replicate 200 'λ')
      let encoded := frameBytes text (some (ByteArray.mk #[1, 2, 3, 4]))
      let parsed ← LSpec.expectOk (LeanWs.Frame.parse encoded)
      let (frame, remaining) ← LSpec.expectSome parsed
      shouldBe (textOf frame.payload) text
      shouldBe frame.mask (some 0x01020304)
      shouldBe remaining.size 0
    it "toml fixture values use Lake parser" do
      let input := Lean.Parser.mkInputContext "[case]\nport = 51234\naccepted = true\n" "fixture.toml"
      let result ← (Lake.Toml.loadToml input).toBaseIO
      match result with
      | .error _ => LSpec.fail "valid fixture did not parse"
      | .ok table =>
        let json := jsonOf (.table .missing table)
        let fields ← LSpec.expectOk (json.getObjVal? "case")
        shouldBe (fields.getObjValAs? Nat "port").toOption (some 51234)
        shouldBe (fields.getObjValAs? Bool "accepted").toOption (some true)
    it "case metadata rejects unknown ids categories and missing coverage" do
      let named : List (CaseSpec String) := [⟨"register", .user, ["registerCall"]⟩]
      let valid : LoadedCase String Unit := ⟨"register", ⟨.user, ["registerCall"], #[()]⟩⟩
      expect (checkCase named valid).toOption.isSome
      expect (checkCase named { valid with caseId := "unknown" }).toOption.isNone
      expect (checkCase named { valid with fixture := { valid.fixture with kind := .edge } }).toOption.isNone
      expect (checkCase named { valid with fixture := { valid.fixture with covers := [] } }).toOption.isNone
      expect (coversAll ["registerCall"] [valid])
      expect (!(coversAll ["lookupCall"] [valid]))
    it "successful actions do not wait for long timeout timers" do
      let started ← IO.monoMsNow
      let result ← withTimeout 60000 (pure 42)
      shouldBe result 42
      expect ((← IO.monoMsNow) - started < 1000)
    it "action errors are preserved" do
      let result ← (withTimeout 60000 (throw (IO.userError "action failed") : IO Unit)).toBaseIO
      match result with
      | .ok _ => LSpec.fail "expected action failure"
      | .error error => expect ((toString error).contains "action failed")
    it "timed out work stops before returning to the caller" do
      let stopped ← IO.mkRef false
      let pending : IO.Promise (Except IO.Error Unit) ← IO.Promise.new
      let action : IO Unit := do
        try await (pure pending)
        finally stopped.set true
      let result ← (withTimeout 20 action).toBaseIO
      pending.resolve (.ok ())
      expect result.toOption.isNone
      expect (← stopped.get)
    it "a stalled socket read is cancelled before the next action" do
      let server ← Std.Internal.UV.TCP.Socket.new
      server.bind (loopbackAt 0)
      server.listen 1
      let client ← Conn.open (← server.getSockName)
      let peer ← Conn.ofSocket (← await server.accept)
      try
        let result ← (withTimeout 20 (client.readExact 1)).toBaseIO
        expect result.toOption.isNone
        peer.send (ascii "x")
        let next ← withTimeout 1000 (client.readExact 1)
        shouldBe (next.map textOf) (some "x")
      finally
        client.close
        peer.close

/- IO -/

def main (args : List String) : IO UInt32 := LSpec.lspecMain checks args
