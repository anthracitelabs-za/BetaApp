import Foundation
import UIKit

enum ScannerPrivateStorage {
  enum Failure: Error {
    case backupExclusionUnavailable
  }

  static func databaseDirectory() throws -> URL {
    let files = FileManager.default
    let support = try files.url(
      for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true
    )
    var directory = support.appendingPathComponent("scanner", isDirectory: true)
    try files.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
    )
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    let verified = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
    guard verified.isExcludedFromBackup == true else {
      throw Failure.backupExclusionUnavailable
    }
    return directory
  }
}
