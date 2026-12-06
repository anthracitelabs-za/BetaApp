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
    // Exercise the actual production TTL; short synthetic deadlines race
    // with simulator pasteboard service startup on loaded CI hosts.
    pasteboard.items = []
    XCTAssertTrue(code.copyToPasteboard(pasteboard))
    XCTAssertEqual(pasteboard.string, "FixtureNetwork")
    let malformed = SharedCode(
      raw: "WIFI:T:WPA;S:FixtureNetwork;;",
      format: "qrCode", left: 0, top: 0, right: 1, bottom: 1
    )
    XCTAssertFalse(malformed.copyToPasteboard(pasteboard))
    XCTAssertEqual(pasteboard.string, "FixtureNetwork")
    let deadline = Date().addingTimeInterval(150)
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
