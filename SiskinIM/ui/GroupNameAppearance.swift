import UIKit
import CryptoKit

enum GroupNameAppearance {
    static let changed = Notification.Name("blabberGroupNameAppearanceChanged")
    struct Colors {
        var foreground: UIColor
        var background: UIColor
    }

    static func identity(account: String, room: String, nickname: String, jid: String?, isMe: Bool = false) -> String {
        if isMe { return "jid:" + account.lowercased() }
        let anonymous = "room:\(room.utf8.count):\(room):nick:\(nickname)"
        let alias = key(account: account, identity: "alias:" + anonymous)
        if let jid = jid, !jid.isEmpty {
            let identity = "jid:" + jid.lowercased()
            UserDefaults.standard.set(identity, forKey: alias)
            return identity
        }
        return UserDefaults.standard.string(forKey: alias) ?? anonymous
    }

    private static func digest(_ value: String) -> [UInt8] { Array(SHA256.hash(data: Data(value.utf8))) }
    private static func key(account: String, identity: String) -> String {
        "blabber.group-name." + digest(account + "\u{0}" + identity).map { String(format: "%02x", $0) }.joined()
    }

    static func colors(account: String, identity: String, traits: UITraitCollection) -> Colors {
        if let stored = UserDefaults.standard.array(forKey: key(account: account, identity: identity)) as? [String],
           stored.count == 2, let foreground = color(hex: stored[0]), let background = color(hex: stored[1]) {
            return readable(Colors(foreground: foreground, background: background), preserveForeground: false)
        }
        let bytes = digest(identity)
        let hue = CGFloat(Int(bytes[0]) * 256 + Int(bytes[1])) / 65536
        let dark = traits.userInterfaceStyle == .dark
        let background = UIColor(hue: hue, saturation: dark ? 0.30 : 0.10, brightness: dark ? 0.16 : 0.96, alpha: 1)
        // A stable participant hue; tune its luminance to the actual background.
        for step in 0...20 {
            let brightness = dark ? 0.70 + CGFloat(step) * 0.015 : 0.62 - CGFloat(step) * 0.02
            let foreground = UIColor(hue: hue, saturation: dark ? 0.45 : 0.85, brightness: brightness, alpha: 1)
            if contrast(foreground, background) >= 4.5 { return Colors(foreground: foreground, background: background) }
        }
        return readable(Colors(foreground: .label.resolvedColor(with: traits), background: background), preserveForeground: false)
    }

    static func save(_ colors: Colors?, account: String, identity: String) {
        let preference = key(account: account, identity: identity)
        if let colors = colors {
            let safe = readable(colors, preserveForeground: false)
            UserDefaults.standard.set([hex(safe.foreground), hex(safe.background)], forKey: preference)
        } else { UserDefaults.standard.removeObject(forKey: preference) }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func apply(to label: UILabel, account: String, identity: String) {
        let colors = colors(account: account, identity: identity, traits: label.traitCollection)
        label.textColor = colors.foreground
        // A participant-list label can span the whole row. Paint only the glyphs,
        // so the chosen background stays directly behind the name in every view.
        label.backgroundColor = .clear
        let text = label.attributedText.map { NSMutableAttributedString(attributedString: $0) }
            ?? NSMutableAttributedString(string: label.text ?? "")
        text.addAttributes([.foregroundColor: colors.foreground, .backgroundColor: colors.background], range: NSRange(location: 0, length: text.length))
        label.attributedText = text
    }

    static func attributes(account: String, identity: String, traits: UITraitCollection) -> [NSAttributedString.Key: Any] {
        let colors = colors(account: account, identity: identity, traits: traits)
        return [.foregroundColor: colors.foreground, .backgroundColor: colors.background]
    }

    static func readable(_ colors: Colors, preserveForeground: Bool) -> Colors {
        guard contrast(colors.foreground, colors.background) < 4.5 else { return colors }
        if preserveForeground {
            let background: UIColor = contrast(colors.foreground, .black) > contrast(colors.foreground, .white) ? .black : .white
            return Colors(foreground: colors.foreground, background: background)
        }
        let foreground: UIColor = contrast(.black, colors.background) > contrast(.white, colors.background) ? .black : .white
        return Colors(foreground: foreground, background: colors.background)
    }

    static func contrast(_ first: UIColor, _ second: UIColor) -> CGFloat {
        func luminance(_ color: UIColor) -> CGFloat {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            func linear(_ value: CGFloat) -> CGFloat {
                let value = min(1, max(0, value))
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let a = luminance(first), b = luminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private static func hex(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(min(1, max(0, r)) * 255), Int(min(1, max(0, g)) * 255), Int(min(1, max(0, b)) * 255))
    }
    private static func color(hex: String) -> UIColor? {
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return UIColor(red: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}
