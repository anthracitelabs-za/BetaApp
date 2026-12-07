import Foundation

struct SharedCode: Codable, Hashable {
    let raw: String
    let format: String
    let left: Double
    let top: Double
    let right: Double
    let bottom: Double

    var canSave: Bool {
        // Match Dart's isWifiCredential without changing the original value.
        let prefix = raw.unicodeScalars.drop(while: { scalar in
            switch scalar.value {
            case 0x0000...0x0020, 0x007F...0x009F, 0x00A0, 0x1680, 0x180E,
                 0x2000...0x200F, 0x2028...0x202F, 0x205F...0x206F, 0x3000, 0xFEFF:
                return true
            default:
                return false
            }
        })
        return !String(prefix).uppercased().hasPrefix("WIFI:")
    }
    var clipboardText: String? {
        if canSave { return raw }
        let ignored = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "\u{FEFF}"))
        let value = raw.trimmingCharacters(in: ignored)
        guard value.uppercased().hasPrefix("WIFI:") else { return nil }
        let body = String(value.dropFirst(5))
        guard body.hasSuffix(";;") else { return nil }
        var fields: [String: String] = [:]
        var field = ""
        var escaped = false
        for character in body.dropLast() {
            if escaped {
                guard "\\;,\":".contains(character) else { return nil }
                field.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == ";" {
                guard let separator = field.firstIndex(of: ":"),
                      separator != field.startIndex else { return nil }
                let key = String(field[..<separator]).uppercased()
                guard fields[key] == nil else { return nil }
                fields[key] = String(field[field.index(after: separator)...])
                field = ""
            } else {
                field.append(character)
            }
        }
        guard !escaped, field.isEmpty,
              fields.keys.allSatisfy({ ["S", "T", "P", "H"].contains($0) }),
              let ssid = fields["S"], !ssid.isEmpty,
              ssid.rangeOfCharacter(from: .controlCharacters) == nil else {
            return nil
        }
        let security = (fields["T"] ?? "nopass").uppercased()
        let password = fields["P"] ?? ""
        let hidden = (fields["H"] ?? "false").lowercased()
        guard ["NOPASS", "WEP", "WPA", "WPA2", "WPA3", "SAE"].contains(security),
              ["true", "false"].contains(hidden),
              password.rangeOfCharacter(from: .controlCharacters) == nil else {
            return nil
        }
        guard security == "NOPASS" ? password.isEmpty : !password.isEmpty else {
            return nil
        }
        return ssid
    }
}

#if canImport(UIKit)
import UIKit

extension SharedCode {
    @MainActor
    @discardableResult
    func copyToPasteboard(_ pasteboard: UIPasteboard, now: Date = Date()) -> Bool {
        guard let text = clipboardText else { return false }
        pasteboard.setScannerLocalText(text, now: now)
        return true
    }
}

extension UIPasteboard {
    @MainActor
    func setScannerLocalText(_ text: String, now: Date = Date()) {
        setItems(
            [["public.utf8-plain-text": text]],
            options: [
                .localOnly: true,
                .expirationDate: now.addingTimeInterval(120),
            ]
        )
    }
}
#endif
