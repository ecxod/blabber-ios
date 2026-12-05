import Foundation

@main
struct GroupNotificationPreferenceTests {
    struct LegacyRoom: Codable {
        var nick: String;
        var preference: GroupNotificationPreference;
        enum CodingKeys: String, CodingKey { case nick }
        init(from decoder: Decoder) throws {
            nick = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .nick);
            preference = try GroupNotificationPreference(from: decoder);
        }
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self);
            try container.encode(nick, forKey: .nick);
            try preference.encode(to: encoder);
        }
    }

    static func main() throws {
        let decoder = JSONDecoder();
        let inherited = try decoder.decode(GroupNotificationPreference.self, from: Data("{}".utf8));
        precondition(inherited.resolved(defaultValue: .mention) == .mention);
        precondition(inherited.resolved(defaultValue: .always) == .always);
        precondition(inherited.resolved(defaultValue: .none) == .none);
        for value in [ConversationNotification.none, .mention, .always] {
            let data = Data("{\"nick\":\"Member\",\"notifications\":\"\(value.rawValue)\"}".utf8);
            let room = try decoder.decode(LegacyRoom.self, from: data);
            for newDefault in [ConversationNotification.always, .mention, .none] {
                precondition(room.preference.resolved(defaultValue: newDefault) == value);
            }
            let encoded = try JSONEncoder().encode(room);
            let roundTrip = try decoder.decode(LegacyRoom.self, from: encoded);
            precondition(roundTrip.nick == "Member" && roundTrip.preference.explicit == value);
        }
        var room = try decoder.decode(LegacyRoom.self, from: Data("{\"nick\":\"Old member\"}".utf8));
        precondition(room.preference.explicit == nil);
        room.preference.explicit = ConversationNotification.none;
        precondition(room.preference.resolved(defaultValue: .always) == .none);
        room.preference.explicit = nil;
        precondition(room.preference.resolved(defaultValue: .mention) == .mention);
        precondition(GroupMention.nicknames(in: "hello @Bob, @Änne and @Bob.") == ["Bob", "Änne"]);
        precondition(GroupMention.nicknames(in: "email someone@xmpp.de; plain Bob") == []);
        precondition(GroupMention.nicknames(in: "🙂 @Jane Doe hello", knownNicknames: ["Jane", "Jane Doe"]) == ["Jane Doe"]);
        precondition(GroupMention.nicknames(in: "@Jane Doe and @Jane", knownNicknames: ["Jane", "Jane Doe"]) == ["Jane", "Jane Doe"]);
        precondition(GroupMention.nicknames(in: "@offline-member hello") == ["offline-member"]);
        precondition(GroupMention.nicknames(in: "@Bob.Smith", knownNicknames: ["Bob"]) == ["Bob.Smith"]);
        print("Group notification preferences passed: legacy defaults, explicit mute/mentions/all, round-trip and reset");
    }
}
