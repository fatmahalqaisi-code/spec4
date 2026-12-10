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

/- IO -/

def main (args : List String) : IO UInt32 := LSpec.lspecMain checks args
