import Dispatch
import Foundation

private enum FixtureError: Error {
    case wrongClipboardPolicy
    case wrongProviderResult
    case providerDidNotTimeOut
    case providerWasNotCancelled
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
        ("\u{0000}wifi:T:WPA;S:Example;P:fixture-password;;", nil),
        ("\u{202E}wifi:T:WPA;S:Example;P:fixture-password;;", nil),
        ("\u{2060}wifi:T:WPA;S:Example;P:fixture-password;;", nil),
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

@MainActor
private func verifyProviderDeadline() async throws {
    let url = URL(fileURLWithPath: "/fixture.png")
    let expected = SharedCode(raw: "00012345", format: "qrCode", left: 0, top: 0, right: 1, bottom: 1)
    let captures = try await loadSharedImage(load: { complete in
        complete(url)
        complete(nil)
        return Progress(totalUnitCount: 1)
    }, decode: { file in
        guard file == url else { throw FixtureError.wrongProviderResult }
        return [expected]
    })
    guard captures == [expected] else { throw FixtureError.wrongProviderResult }

    let cancelled = DispatchSemaphore(value: 0)
    do {
        _ = try await loadSharedImage(timeout: .milliseconds(20), load: { complete in
            let progress = Progress(totalUnitCount: 1)
            progress.cancellationHandler = {
                complete(url)
                cancelled.signal()
            }
            return progress
        }, decode: { _ in
            preconditionFailure("A timed-out provider reached the decoder")
        })
        throw FixtureError.providerDidNotTimeOut
    } catch SharedDecodeError.providerTimeout {
        guard cancelled.wait(timeout: .now() + .seconds(5)) == .success else {
            throw FixtureError.providerWasNotCancelled
        }
    }
}

@main
struct ShareFixture {
    static func main() async throws {
        try verifyClipboardPolicy()
        try await verifyProviderDeadline()
    }
}
