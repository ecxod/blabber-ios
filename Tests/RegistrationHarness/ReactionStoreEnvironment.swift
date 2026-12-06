import Foundation
import Martin
import TigaseSQLite3

// Only the surrounding app model is substituted. Tests use the production
// reaction parser/store with the app-resolved Martin and SQLite packages.
protocol ConversationKey { var account: BareJID { get }; var jid: BareJID { get } }
protocol Conversation: ConversationKey, ConversationProtocol { var displayName: String { get } }
class Chat: ChatBase, Conversation { var displayName: String { jid.stringValue } }
class Room: RoomBase, Conversation { var displayName: String { jid.stringValue } }
class Channel: Chat { }
enum ReactionTestRecipient { case none, occupant }
struct ReactionTestState { var isError = false; var isUnsent = false }
enum ReactionTestPayload { case message, attachment, location, deleted }
struct ConversationEntry {
    let id: Int
    let conversation: ConversationKey
    var state = ReactionTestState()
    var payload = ReactionTestPayload.message
    struct Options { var recipient = ReactionTestRecipient.none }
    var options = Options()
}
enum ConversationEntrySender { case buddy }
extension BareJID: DatabaseConvertibleStringValue { public func encode() -> String { stringValue } }
extension Database {
    static let main: DatabasePool = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("reaction-regression-" + UUID().uuidString + ".sqlite")
        return try! DatabasePool(configuration: Configuration(path: url.path))
    }()
}
final class DBChatHistoryStore {
    static let instance = DBChatHistoryStore()
    func findItemId(for conversation: ConversationKey, originId: String, sender: ConversationEntrySender) -> Int? {
        try! Database.main.reader { database in
            try database.select("SELECT id FROM chat_history WHERE account = ? AND jid = ? AND (stanza_id = ? OR correction_stanza_id = ?)", params: [conversation.account, conversation.jid, originId, originId]).mapFirst { $0.int(at: 0) }
        }
    }
}
