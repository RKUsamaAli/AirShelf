import Foundation

/// The text of a "join this Wi-Fi network" QR code, which phone cameras
/// (iPhone, Android) offer to join when scanned:
/// `WIFI:T:WPA;S:<name>;P:<password>;;`
public enum WiFiQR {
    public static func payload(ssid: String, password: String) -> String {
        if password.isEmpty {
            return "WIFI:T:nopass;S:\(escape(ssid));;"
        }
        return "WIFI:T:WPA;S:\(escape(ssid));P:\(escape(password));;"
    }

    /// Backslash-escapes the characters that have a meaning in the format.
    static func escape(_ s: String) -> String {
        let backslash: Character = "\u{5C}"
        let special: Set<Character> = ["\u{5C}", ";", ",", ":", "\u{22}"]
        var out = ""
        for ch in s {
            if special.contains(ch) { out.append(backslash) }
            out.append(ch)
        }
        return out
    }
}
