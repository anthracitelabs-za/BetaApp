import Foundation

private enum FixtureError: Error {
    case wrongClipboardPolicy
}

private func verifyClipboardPolicy() throws {
    func code(_ raw: String) -> SharedCode {
        SharedCode(raw: raw, format: "qrCode", left: 0, top: 0, right: 1, bottom: 1)
    }

    let cases: [(String, String?)] = [
        ("WIFI:T:WPA;S:Example;P:fixture-password;;", "Example"),
        (#"WIFI:T:WPA;S:Example\;WiFi;P:a\:b\\c;H:true;;"#, "Example;WiFi"),
        ("WIFI:T:nopass;S:Guest;;", "Guest"),
        ("\u{FEFF}  wifi:T:WPA;S:Example;P:fixture-password;;", "Example"),
        ("WIFI:T:WPA;S:Example;;", nil),
        ("WIFI:T:WPA;P:fixture-password;;", nil),
        ("WIFI:T:WPA;S:One;S:Two;P:fixture-password;;", nil),
        ("WIFI:T:nopass;S:Guest;P:fixture-password;;", nil),
    ]
    for (raw, expected) in cases {
        let value = code(raw)
        guard !value.canSave, value.clipboardText == expected else {
            throw FixtureError.wrongClipboardPolicy
        }
    }
    let text = code("  https://example.invalid/a%2Fb  ")
    guard text.canSave, text.clipboardText == text.raw else {
        throw FixtureError.wrongClipboardPolicy
    }
}

@main
struct ShareClipboardFixture {
    static func main() throws {
        try verifyClipboardPolicy()
    }
}
