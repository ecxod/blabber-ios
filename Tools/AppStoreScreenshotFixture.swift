// CI-only bootstrap, appended to AppDelegate.swift after the signed release was
// archived. Never registered as a project source or included in the exported IPA.
#if BLABBER_STORE_SCREENSHOTS && targetEnvironment(simulator)
import TigaseSQLite3

extension AppDelegate {
    private static let storeClient = XMPPClient()

    func prepareStoreScreenshots() -> Bool {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        func checkpoint(_ value: String) {
            try? Data(value.utf8).write(to: documents.appendingPathComponent("store-screenshot-stage"))
            FileHandle.standardOutput.write(Data(("STORE: " + value + "\n").utf8))
        }
        checkpoint("preparing offline account")
        let account = BareJID("mia@xmpp.de")
        // AccountManager.save decides insert/update from its in-memory cache.
        // Reload persisted accounts before each fresh screenshot process.
        _ = AccountManager.getAccounts()
        var saved = AccountManager.Account(name: account)
        saved.password = "offline-screenshot-only"
        saved.active = false // No login, credentials, registration or outgoing stanza.
        saved.nickname = "Mia"
        try! AccountManager.save(account: saved, reconnect: false)
        checkpoint("account stored")
        AccountSettings.initialize()
        let client = Self.storeClient
        client.connectionConfiguration.userJid = account
        // Upload and blocking modules resolve discovery when registered, even
        // for an offline client. The chat header also observes blocking state.
        _ = client.modulesManager.register(DiscoveryModule())
        _ = client.modulesManager.register(BlockingCommandModule())
        _ = client.modulesManager.register(HttpFileUploadModule())
        _ = client.modulesManager.register(PresenceModule())
        checkpoint("offline modules registered")
        DBRosterStore.instance.initialize(context: client)
        let contacts = [("anna@xmpp.de", "Anna"), ("ben@xmpp.de", "Ben"), ("mia@xmpp.de", "Mia")]
        for (jid, name) in contacts {
            DBRosterStore.instance.updateItem(for: client, jid: JID(jid), name: name, subscription: .both, groups: [], ask: false, annotations: [])
        }
        checkpoint("contacts stored")
        let now = Date()
        try! Database.main.writer { database in
            try database.delete("DELETE FROM chat_history", params: [])
            try database.delete("DELETE FROM chats", params: [])
        }
        for (index, item) in contacts.enumerated() {
            _ = try! DBChatStore.instance.openConversation(account: account, jid: BareJID(item.0), type: .chat, options: ChatOptions())
            let texts: [(Bool, String)] = index == 0 ? [
                (false, "Hallo Mia! Hast du am Wochenende Zeit?"),
                (true, "Ja! Wie wäre es mit einem Spaziergang am See?"),
                (false, "Sehr gern. Samstag um 14 Uhr? ☀️"),
                (true, "Das passt! Ich freue mich darauf 😊")
            ] : (index == 1 ? [(false, "Die Bilder vom Ausflug schicke ich dir später. 📷")] : [(true, "Meine Notizen: Ideen für den nächsten Ausflug sammeln 📝")])
            for (offset, item) in texts.enumerated() {
                try! Database.main.writer { database in
                    try database.insert("INSERT INTO chat_history (account, jid, timestamp, item_type, data, stanza_id, state, encryption) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", params: [account.stringValue, contacts[index].0, now.addingTimeInterval(Double(-index * 600 - (texts.count - offset) * 70)), ItemType.message.rawValue, item.1, UUID().uuidString, item.0 ? ConversationEntryState.outgoing(.displayed).rawValue : ConversationEntryState.incoming(.displayed).rawValue, 0])
                }
            }
        }
        for (index, item) in contacts.prefix(2).enumerated() {
            let id = "store-fixture-\(index)"
            let start = now.addingTimeInterval(Double(-1800 - index * 3600))
            CallHistoryStore.shared.begin(id: UUID(), account: account.stringValue, peer: item.0, sessionID: id, incoming: index == 0, video: index == 1, at: start)
            CallHistoryStore.shared.connected(account: account.stringValue, peer: item.0, sessionID: id, at: start.addingTimeInterval(5))
            CallHistoryStore.shared.finish(account: account.stringValue, peer: item.0, sessionID: id, locallyEnded: true, answered: true, at: start.addingTimeInterval(185))
        }
        checkpoint("messages and call history stored")
        DBChatStore.instance.loadChats(for: account, context: client)
        if window?.rootViewController == nil {
            checkpoint("creating main window")
            let mainWindow = UIWindow(frame: UIScreen.main.bounds)
            mainWindow.rootViewController = UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController()
            window = mainWindow
            mainWindow.makeKeyAndVisible()
        }
        checkpoint("main window available")
        window?.overrideUserInterfaceStyle = .light
        (window?.rootViewController as? UISplitViewController)?.preferredDisplayMode = .allVisible
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self = self, let root = self.window?.rootViewController else { checkpoint("missing main window"); return }
            checkpoint("selecting screenshot scene")
            func tabs(_ controller: UIViewController) -> MainTabBarController? {
                if let result = controller as? MainTabBarController { return result }
                return controller.children.compactMap { tabs($0) }.first
            }
            let scene = ProcessInfo.processInfo.arguments.last ?? "chats"
            if scene == "calls" { tabs(root)?.selectedIndex = MainTabBarController.CALLS_TAB }
            if scene == "conversation",
               let chat = DBChatStore.instance.conversation(for: account, with: BareJID("anna@xmpp.de")) as? Chat,
               let navigation = UIStoryboard(name: "Main", bundle: nil).instantiateViewController(withIdentifier: "ChatViewNavigationController") as? UINavigationController,
               let controller = navigation.viewControllers.first as? ChatViewController {
                controller.conversation = chat
                controller.hidesBottomBarWhenPushed = true
                root.showDetailViewController(navigation, sender: self)
            }
            checkpoint("scene selected")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                try! Data(scene.utf8).write(to: documents.appendingPathComponent("store-screenshot-ready"))
            }
        }
        return true
    }
}
#endif
