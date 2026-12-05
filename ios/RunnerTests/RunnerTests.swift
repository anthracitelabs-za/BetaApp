import XCTest
import UIKit
@testable import Runner

final class RunnerTests: XCTestCase {
  @MainActor
  func testShareClipboardCopiesOnlyNetworkNameAndExpires() async throws {
    let pasteboard = UIPasteboard.general
    defer { pasteboard.items = [] }
    let code = SharedCode(
      raw: "WIFI:T:WPA;S:FixtureNetwork;P:fixture-password;;",
      format: "qrCode", left: 0, top: 0, right: 1, bottom: 1
    )
    // Production adds 120 seconds. Shift the test clock so expiration
    // exercises UIKit in seconds rather than making the CI job wait two minutes.
    XCTAssertTrue(code.copyToPasteboard(pasteboard, now: Date().addingTimeInterval(-116)))
    XCTAssertEqual(pasteboard.string, "FixtureNetwork")
    let malformed = SharedCode(
      raw: "WIFI:T:WPA;S:FixtureNetwork;;",
      format: "qrCode", left: 0, top: 0, right: 1, bottom: 1
    )
    XCTAssertFalse(malformed.copyToPasteboard(pasteboard))
    XCTAssertEqual(pasteboard.string, "FixtureNetwork")
    let deadline = Date().addingTimeInterval(15)
    while pasteboard.hasStrings && Date() < deadline {
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    XCTAssertNil(pasteboard.string, "The OS must expire the synthetic clipboard entry.")
  }

  func testPrivateDatabaseDirectoryIsExcludedFromBackup() throws {
    let directory = try ScannerPrivateStorage.databaseDirectory()
    let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
    XCTAssertEqual(values.isExcludedFromBackup, true)
  }
}
