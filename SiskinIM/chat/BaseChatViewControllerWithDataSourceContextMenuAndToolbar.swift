//
// BaseChatViewControllerWithDataSourceAndContextMenuAndToolbar.swift
//
// Siskin IM
// Copyright (C) 2017 "Tigase, Inc." <office@tigase.com>
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. Look for COPYING file in the top folder.
// If not, see https://www.gnu.org/licenses/.
//

import UIKit
import Martin

class BaseChatViewControllerWithDataSourceAndContextMenuAndToolbar: BaseChatViewControllerWithDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {

    fileprivate weak var timestampsSwitch: UIBarButtonItem? = nil;
    
    var contextActions: [ContextAction] = [.showMap, .reply, .selectText, .share, .copy, .deleteLocal, .report, .correct, .retract, .moderate, .deleteFailed, .more];
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        UIMenuController.shared.menuItems = UIMenuController.shared.menuItems?.filter({ it -> Bool in it.action != #selector(ChatTableViewCell.actionMore(_:))});

        super.viewDidDisappear(animated);
    }
    
    override func initialize(tableView: UITableView) {
        super.initialize(tableView: tableView);
        tableView.delegate = self;
        if #available(iOS 14.0, *) {
        let press = UILongPressGestureRecognizer(target: self, action: #selector(showQuickReactions(_:)))
        press.minimumPressDuration = 0.45
        press.delegate = self
        tableView.addGestureRecognizer(press)
        }
    }
            
    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        if #available(iOS 14.0, *), let item = dataSource.getItem(at: indexPath.row, loadMore: false), MessageReactionStore.shared.target(for: item) != nil { return nil }
        return UIContextMenuConfiguration(identifier: indexPath as NSIndexPath, previewProvider: {
            let cell = self.conversationLogController!.tableView(tableView, cellForRowAt: indexPath);
            cell.contentView.transform = .identity;
            let view = UIViewController();
            let size = self.conversationLogController!.tableView.rectForRow(at: indexPath).size;
            view.view = cell.contentView;
            view.preferredContentSize = size;
            return view;
        }) { suggestedActions -> UIMenu? in
            return self.prepareContextMenu(for: indexPath);
        };
    }
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let table = conversationLogController?.tableView,
              let path = table.indexPathForRow(at: gestureRecognizer.location(in: table)),
              let item = dataSource.getItem(at: path.row, loadMore: false) else { return false }
        return presentedViewController == nil && MessageReactionStore.shared.target(for: item) != nil
    }

    @available(iOS 14.0, *)
    @objc private func showQuickReactions(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let table = conversationLogController?.tableView,
              let path = table.indexPathForRow(at: gesture.location(in: table)),
              let item = dataSource.getItem(at: path.row, loadMore: false),
              let cell = table.cellForRow(at: path) as? BaseChatTableViewCell,
              let bubble = cell.messageBubble, presentedViewController == nil,
              MessageReactionStore.shared.target(for: item) != nil else { return }
        let sourceRect = bubble.convert(bubble.bounds, to: nil)
        let picker = MessageReactionPopover(item: item, host: self, sourceRect: sourceRect,
            snapshot: bubble.snapshotView(afterScreenUpdates: false) ?? UIView())
        let perform: (@escaping () -> Void) -> Void = { [weak picker] action in
            picker?.dismiss(animated: true, completion: action)
        }
        var actions = prepareContextMenu(for: path, includeReactions: false, perform: perform)?.children ?? []
        if let attachment = cell as? AttachmentChatTableViewCell {
            let fileActions = attachment.prepareContextMenu(includeReactions: false, perform: perform).children.filter {
                [NSLocalizedString("Preview", comment: ""), NSLocalizedString("Download", comment: "")].contains($0.title)
            }
            actions.append(contentsOf: fileActions)
        }
        picker.messageActions = UIMenu(title: "", children: actions)
        view.endEditing(true)
        UISelectionFeedbackGenerator().selectionChanged()
        present(picker, animated: true)
    }

    private func currentPath(for item: ConversationEntry) -> IndexPath? {
        guard conversation.account == item.conversation.account, conversation.jid == item.conversation.jid else { return nil }
        return (0..<dataSource.count).first(where: { dataSource.getItem(at: $0, loadMore: false)?.id == item.id }).map { IndexPath(row: $0, section: 0) }
    }

    private func executeCurrentContext(_ action: ContextAction, item: ConversationEntry, selectedText: String? = nil) {
        guard let path = currentPath(for: item), canExecuteContext(action: action, forItem: item, at: path) else { return }
        if action == .reply, let selectedText = selectedText {
            appendQuote(selectedText)
        } else {
            executeContext(action: action, forItem: item, at: path)
        }
    }

    private func selectedQuote(for item: ConversationEntry, at indexPath: IndexPath) -> String? {
        guard let cell = conversationLogController?.tableView.cellForRow(at: indexPath) as? ChatTableViewCell,
              cell.id == item.id else { return nil }
        let textView = cell.messageTextView.textView!
        return MessageQuote.selectedText(in: textView.text, range: textView.selectedRange)
    }

    private func appendQuote(_ quote: String) {
        messageText = MessageQuote.append(quote, to: messageText)
        let input = chatViewInputBar.inputTextView
        input.selectedRange = NSRange(location: (input.text as NSString).length, length: 0)
        input.becomeFirstResponder()
    }

    func prepareContextMenu(for indexPath: IndexPath, includeReactions: Bool = true, perform: ((@escaping () -> Void) -> Void)? = nil) -> UIMenu? {
        guard let item = self.conversationLogController!.dataSource.getItem(at: indexPath.row) else {
            return nil;
        }
        
        // Capture before the reaction popover dismisses the text selection.
        let selection = selectedQuote(for: item, at: indexPath)
        let dispatch: (@escaping () -> Void) -> Void = perform ?? { $0() }
        let actions = self.contextActions.filter({ self.canExecuteContext(action: $0, forItem: item, at: indexPath) });
        let items: [UIMenuElement] = actions.map({ action -> UIMenuElement in
            if action.isDesctructive {
                return UIMenu(title: action.title, image: action.image, options: .destructive, children: [
                    UIAction(title: NSLocalizedString("No", comment: "context menu action"), handler: { _ in }),
                    UIAction(title: NSLocalizedString("Yes", comment: "context menu action"), attributes: .destructive, handler: { _ in
                        dispatch { self.executeCurrentContext(action, item: item, selectedText: selection) }
                    })
                ]);
            } else {
                switch action {
                case .report:
                    return UIMenu(title: action.title, image: action.image, children: [
                        UIAction(title: NSLocalizedString("Report spam", comment: "context menu action"), attributes: .destructive, handler: { _ in
                            dispatch {
                            guard self.currentPath(for: item) != nil else { return }
                            self.conversation.context?.module(.blockingCommand).block(jid: JID(self.conversation.jid),
                                                                                      report: .init(cause: .spam), completionHandler: { _ in });
                            }
                        }),
                        UIAction(title: NSLocalizedString("Report abuse", comment: "context menu action"), attributes: .destructive, handler: { _ in
                            dispatch {
                            guard self.currentPath(for: item) != nil else { return }
                            self.conversation.context?.module(.blockingCommand).block(jid: JID(self.conversation.jid),
                                                                                      report: .init(cause: .abuse), completionHandler: { _ in });
                            }
                        }),
                        UIAction(title: NSLocalizedString("Block server", comment: "context menu action - block communication with server"), attributes: [.destructive], handler: { _ in
                            dispatch {
                            guard self.currentPath(for: item) != nil else { return }
                            self.conversation.context?.module(.blockingCommand).block(jid: JID(self.conversation.jid.domain), completionHandler: { _ in });
                            }
                        }),
                        UIAction(title: NSLocalizedString("Cancel", comment: "context menu action"), handler: { _ in })
                    ])
                default:
                    return UIAction(title: action.title, image: action.image, handler: { _ in
                        dispatch { self.executeCurrentContext(action, item: item, selectedText: selection) }
                    })
                }
            }
        })
        
        var result = items
        if includeReactions, let reaction = MessageReactionsViewController.menu(item: item, host: self) { result.insert(reaction, at: 0) }
        return UIMenu(title: "", children: result);
    }
    
    public func executeContext(action: ContextAction, forItem item: ConversationEntry, at indexPath: IndexPath) {
        switch action {
        case .deleteLocal:
            DBChatHistoryStore.instance.remove(item: item)
        case .deleteFailed:
            if item.state.isError && item.state.direction == .outgoing { DBChatHistoryStore.instance.remove(item: item) }
        case .showMap:
            self.conversationLogController?.showMap(item: item);
        case .copy:
            if case .attachment(let url, _) = item.payload { UIPasteboard.general.string = url }
            else { self.conversationLogController?.copyMessageInt(paths: [indexPath]) }
        case .reply:
            if let selection = selectedQuote(for: item, at: indexPath) {
                appendQuote(selection)
            } else if let media = DBChatHistoryStore.instance.mediaQuote(for: item) {
                appendQuote(media)
            } else {
                conversationLogController?.getTextOfSelectedRows(paths: [indexPath], withTimestamps: false) { [weak self] texts in
                    self?.appendQuote(texts.joined(separator: "\n"))
                }
            }
        case .selectText:
            guard case .message(let text, _) = item.payload else { return }
            let editor = MessageTextSelectionController(message: MessageQuote.displayText(text)) { [weak self] selection in
                guard let self = self, self.currentPath(for: item) != nil else { return }
                self.appendQuote(selection)
            }
            let navigation = UINavigationController(rootViewController: editor)
            navigation.modalPresentationStyle = .formSheet
            present(navigation, animated: true)
        case .share:
            self.conversationLogController?.shareMessageInt(paths: [indexPath]);
        case .correct:
            if case .message(let message, _) = item.payload {
                DBChatHistoryStore.instance.originId(for: item.conversation, id: item.id, completionHandler: { [weak self] originId in
                    DispatchQueue.main.async {
                        self?.startMessageCorrection(message: message, originId: originId)
                    }
                });
            }
        case .retract, .moderate:
            // that is per-chat-type sepecific
            break;
        case .more:
            guard let cell = self.conversationLogController?.tableView.cellForRow(at: indexPath) else {
                return;
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NotificationCenter.default.post(name: Notification.Name("tableViewCellShowEditToolbar"), object: cell);
            }
        case .report:
            // taken care of in `prepareContextMenu(for:)`
            break;
        }
    }
    
    public func canExecuteContext(action: ContextAction, forItem item: ConversationEntry, at indexPath: IndexPath) -> Bool {
        switch action {
        case .deleteLocal:
            if item.state.isError && item.state.direction == .outgoing { return false }
            switch item.payload {
            case .message, .attachment, .location: return true
            default: return false
            }
        case .deleteFailed: return item.state.isError && item.state.direction == .outgoing
        case .showMap:
            guard case .location(_) = item.payload else {
                return false;
            }
            return true;
        case .copy:
            return true;
        case .reply:
            switch item.payload { case .message, .attachment, .location: return true; default: return false }
        case .selectText:
            if case .message(let text, _) = item.payload { return !MessageQuote.displayText(text).isEmpty }
            return false
        case .report:
            return false;
        case .share:
            if case .attachment = item.payload { return DownloadStore.instance.url(for: "\(item.id)") != nil }
            return true;
        case .correct:
            if item.options.encryption.fingerprint?.hasPrefix("pgp27:") == true { return false }
            if item.state.direction == .outgoing, case .message(_,_) = item.payload, !dataSource.isAnyMatching({ it in
                if it.state.direction == .outgoing, case .message(_,_) = it.payload {
                    return true;
                } else {
                    return false;
                }
            }, in: 0..<indexPath.row) {
                return true;
            }
            return false;
        case .retract,.moderate:
            return false;
        case .more:
            return true;
        }
    }
    
    public enum ContextAction {
        case copy
        case reply
        case selectText
        case share
        case report
        case correct
        case retract
        case moderate
        case more
        case showMap
        case deleteFailed
        case deleteLocal
        
        var title: String {
            switch self {
            case .deleteLocal: return NSLocalizedString("Delete locally", comment: "delete message only on this device")
            case .deleteFailed: return NSLocalizedString("Delete failed message", comment: "delete local error bubble")
            case .showMap:
                return NSLocalizedString("Show map", comment: "context action label");
            case .copy:
                return NSLocalizedString("Copy", comment: "context action label");
            case .selectText:
                return NSLocalizedString("Select text…", comment: "select part of a message to quote")
            case .reply:
                return NSLocalizedString("Reply…", comment: "context action label");
            case .report:
                return NSLocalizedString("Report & block…", comment: "context action label")
            case .share:
                return NSLocalizedString("Forward…", comment: "forward using the system share sheet");
            case .correct:
                return NSLocalizedString("Correct…", comment: "context action label");
            case .retract:
                return NSLocalizedString("Retract", comment: "context action label");
            case .moderate:
                return NSLocalizedString("Moderate", comment: "context action label");
            case .more:
                return NSLocalizedString("More…", comment: "context action label");
            }
        }
        
        var image: UIImage? {
            switch self {
            case .deleteLocal: return BlabberIconStyle.image(systemName: "trash")
            case .deleteFailed: return BlabberIconStyle.image(systemName: "trash")
            case .showMap:
                return BlabberIconStyle.image(systemName: "map")
            case .copy:
                return BlabberIconStyle.image(systemName: "doc.on.doc");
            case .selectText:
                return BlabberIconStyle.image(systemName: "text.cursor")
            case .reply:
                return BlabberIconStyle.image(systemName: "arrowshape.turn.up.left");
            case .report:
                return BlabberIconStyle.image(systemName: "hand.raised")
            case .share:
                return BlabberIconStyle.image(systemName: "square.and.arrow.up");
            case .correct:
                return BlabberIconStyle.image(systemName: "pencil.and.ellipsis.rectangle");
            case .retract:
                return BlabberIconStyle.image(systemName: "trash");
            case .moderate:
                return BlabberIconStyle.image(systemName: "trash.circle");
            case .more:
                return BlabberIconStyle.image(systemName: "ellipsis");
            }
        }
        
        var isDesctructive: Bool {
            switch self {
            case .retract, .moderate, .deleteFailed, .deleteLocal:
                return true;
            default:
                return false;
            }
        }
    }
}
