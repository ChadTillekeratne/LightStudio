import Foundation

@main struct LeafChecks {
    static func main() async throws {
        let original = LeafAPI.identifier(host: "123456abcdef.local.", hardware: nil)
        precondition(LeafAPI.identifier(host: "Light with spaces.local.", hardware: "0000123456ABCDEF") == original)
        let base = URL(string: "http://127.0.0.1:\(CommandLine.arguments[1])/api/v1")!
        do {
            _ = try await LeafAPI.request(base.appendingPathComponent("closed"))
            fatalError("Pairing was not refused")
        } catch LeafAPI.Failure.pairingDenied(403) {}
        do {
            _ = try await LeafAPI.request(base, token: "invalid")
            fatalError("Bad token accepted")
        } catch LeafAPI.Failure.denied {}
        let response = try await LeafAPI.request(base)
        let token = try JSONDecoder().decode(LeafAPI.Pair.self, from: response).auth_token
        precondition(LeafAPI.validToken(token) && !LeafAPI.validToken("a/b"))
        let data = try await LeafAPI.request(base, token: token)
        let info = try JSONDecoder().decode(LeafAPI.Info.self, from: data)
        let look = info.look(Look())
        precondition(look.rgb && look.hue == 120 && look.saturation == 75 && look.brightness == 40)
        precondition(info.effects?.effectsList == ["Test scene"])
        let (names, palettes) = try await LeafAPI.scenes(base, token: token)
        precondition(palettes["Blue"] == [0x002EFF, 0x00EDFF])
        let active = try await LeafAPI.selectedScene(base, token: token)
        precondition(names == ["Blue", "Test scene"] && active == "Test scene")
        for cmd in [Command.power(true), .light(look), .light(Look(temp: 9000))] {
            let payload = LeafAPI.payload(cmd, info: info)!
            _ = try await LeafAPI.request(
                base, token: token, path: "state", body: JSONSerialization.data(withJSONObject: payload))
        }
        precondition(LeafAPI.payload(.light(Look(scene: Scene())), info: info) == nil)
        _ = try await LeafAPI.request(
            base, token: token, path: "effects",
            body: JSONSerialization.data(withJSONObject: ["select": "Test scene"]))
        do {
            _ = try await LeafAPI.request(base, token: token, path: "redirect")
            fatalError("Unexpected redirect")
        } catch LeafAPI.Failure.unavailable {}
        print(
            "Nanoleaf local pairing, state, color, temperature limits, power, scenes and redirect checks passed"
        )
    }
}
