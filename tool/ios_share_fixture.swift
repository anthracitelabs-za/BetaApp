import CoreImage
import Foundation

@main
struct ShareFixture {
    static func require(_ condition: Bool, _ message: String) {
        if !condition { fatalError(message) }
    }

    @MainActor
    static func main() async throws {
        let wifi = SharedCode(raw: "WIFI:T:WPA;S:FixtureNetwork;P:fixture-password;;",
                              format: "qrCode", left: 0, top: 0, right: 1, bottom: 1)
        require(!wifi.canSave && wifi.clipboardText == "FixtureNetwork", "Wi-Fi credential privacy")
        let generator = CIFilter(name: "CIQRCodeGenerator")!
        generator.setValue(Data("BetaApp fixture".utf8), forKey: "inputMessage")
        let output = generator.outputImage!.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        try CIContext().writePNGRepresentation(of: output, to: url, format: .RGBA8,
                                               colorSpace: CGColorSpaceCreateDeviceRGB())
        let codes = try decodeSharedImage(url)
        require(codes.contains { $0.raw == "BetaApp fixture" }, "QR decode")
        do {
            _ = try await loadSharedImage(timeout: .milliseconds(50), load: { _ in
                Progress(totalUnitCount: 1)
            }, decode: { _ in [] })
            fatalError("Provider timeout was not enforced")
        } catch SharedDecodeError.providerTimeout {
            print("iOS share fixture passed")
        }
    }
}
