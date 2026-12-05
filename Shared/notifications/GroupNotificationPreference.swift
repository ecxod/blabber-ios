import Foundation

/// A missing legacy key follows the app setting; an explicit choice, including
/// mute, survives subsequent changes to that default.
public struct GroupNotificationPreference: Codable, Equatable {
    public var explicit: ConversationNotification?;

    public init(explicit: ConversationNotification? = nil) {
        self.explicit = explicit;
    }

    public func resolved(defaultValue value: ConversationNotification) -> ConversationNotification {
        return explicit ?? value;
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self);
        explicit = try container.decodeIfPresent(String.self, forKey: .notifications)
            .flatMap(ConversationNotification.init(rawValue:));
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self);
        try container.encodeIfPresent(explicit?.rawValue, forKey: .notifications);
    }

    private enum CodingKeys: String, CodingKey { case notifications }
}

/// Preserve explicit @mentions as XEP-0372 metadata, including when OMEMO hides
/// the body from the server. Known nicknames may contain spaces or punctuation.
public enum GroupMention {
    public static func nicknames(in text: String, knownNicknames: [String] = []) -> [String] {
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text);
        var names = Set<String>();
        var covered: [NSRange] = [];
        for nickname in knownNicknames.sorted(by: { $0.count > $1.count }) where !nickname.isEmpty {
            let pattern = "(?<![\\p{L}\\p{N}_])@" + NSRegularExpression.escapedPattern(for: nickname) + "(?![\\p{L}\\p{N}_.-])";
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue };
            for match in regex.matches(in: text, range: fullRange) {
                if !covered.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
                    names.insert(nickname);
                    covered.append(match.range);
                }
            }
        }
        let pattern = "(?<![\\p{L}\\p{N}_])@([\\p{L}\\p{N}_](?:[\\p{L}\\p{N}_.-]*[\\p{L}\\p{N}_])?)";
        if let regex = try? NSRegularExpression(pattern: pattern) {
            for match in regex.matches(in: text, range: fullRange) {
                guard !covered.contains(where: { NSIntersectionRange($0, match.range).length > 0 }),
                      let range = Range(match.range(at: 1), in: text) else { continue };
                names.insert(String(text[range]));
            }
        }
        return names.sorted();
    }
}
