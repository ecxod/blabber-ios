//
// ChatTableViewCell.swift
//
// Siskin IM
// Copyright (C) 2016 "Tigase, Inc." <office@tigase.com>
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

class ChatTableViewCell: BaseChatTableViewCell, UITextViewDelegate {

    @IBOutlet var messageTextView: MessageTextView!
        
    var id: Int = 0;
    private var keyBlocks: [OpenPGPChatKey.Block] = []
    private var keyAccount: BareJID?
    private var keyOwner: BareJID?
    private let quotePreviews = QuotedMessagePreviewList()
    private var messageTopInset: NSLayoutConstraint?
    private var messageBottomInset: NSLayoutConstraint?

    override func prepareForReuse() {
        super.prepareForReuse()
        keyBlocks = []; keyAccount = nil; keyOwner = nil
        quotePreviews.set(text: "", conversation: nil)
    }

    override func layoutMessageContent(in bubble: UIView, views: [UIView], constraints: [NSLayoutConstraint]) {
        let footer = makeMetadataFooter()
        var content: [UIView] = [];
        content.append(quotePreviews);
        content.append(messageTextView);
        content.append(footer);
        let stack = UIStackView(arrangedSubviews: content);
        stack.axis = .vertical;
        stack.spacing = 4;
        stack.translatesAutoresizingMaskIntoConstraints = false;
        bubble.addSubview(stack);
        let topInset = stack.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 8)
        let bottomInset = stack.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -6)
        messageTopInset = topInset
        messageBottomInset = bottomInset
        NSLayoutConstraint.activate([
            topInset,
            bottomInset,
            stack.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12)
        ]);
    }

    @discardableResult
    override func configureBubbleGroup(older: Bool, newer: Bool) -> Bool {
        let changed = super.configureBubbleGroup(older: older, newer: newer)
        // A joined boundary has 3 + 4 pt instead of 6 + 8 pt of padding.
        messageTopInset?.constant = older ? 4 : 8
        messageBottomInset?.constant = newer ? -3 : -6
        return changed
    }

    override func preferredBubbleWidth(availableWidth: CGFloat) -> CGFloat {
        let maximum = availableWidth * 0.82;
        let text = messageTextView.attributedText ?? NSAttributedString(string: "");
        let bounds = text.boundingRect(with: CGSize(width: max(1, maximum - 24), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil);
        let timestampWidth = timestampView?.intrinsicContentSize.width ?? 0;
        let stateWidth = stateView?.intrinsicContentSize.width ?? 0;
        let nicknameWidth = nicknameView?.isHidden == false ? (nicknameView?.intrinsicContentSize.width ?? 0) : 0;
        let quoteWidth: CGFloat = quotePreviews.isHidden ? 0 : 240
        let contentWidth = max(quoteWidth, max(max(80, ceil(bounds.width) + 24), timestampWidth + stateWidth + nicknameWidth + 40));
        return min(maximum, contentWidth);
    }
    
    override var backgroundColor: UIColor? {
        didSet {
            self.messageTextView.backgroundColor = self.backgroundColor;
        }
    }
        
    func setRetracted(item: ConversationEntry) {
        set(item: item);
        
        
        let msg = NSAttributedString(string: NSLocalizedString("(this message has been removed)", comment: "conversation log label"), attributes: [.font: Markdown.font(withTextStyle: .body, andTraits: [.traitItalic, .traitBold]), .foregroundColor: UIColor.secondaryLabel]);
                
        self.messageTextView.attributedText = msg;
    }
    
    override func set(item: ConversationEntry) {
        super.set(item: item);
        messageTextView.backgroundColor = .clear;
        messageTextView.textView.backgroundColor = .clear;
        id = item.id;
        quotePreviews.set(text: "", conversation: nil)
        messageTextView.isHidden = false
        keyBlocks = []
        keyAccount = item.conversation.account
        let conversation = DBChatStore.instance.conversation(for: item.conversation.account, with: item.conversation.jid)
        keyOwner = conversation is Room || conversation is Channel ? nil : item.conversation.jid
    }
    
    func set(item: ConversationEntry, message inMessage: String, correctionTimestamp: Date?, nickname: String? = nil) {
        messageTextView.textView.delegate = self;
        set(item: item);
        
        let accessibilityLabel = NSMutableAttributedString(string: "")
        if let nickname = self.nicknameView?.text {
            accessibilityLabel.append(NSAttributedString(string: "\(nickname)"))
        }
        if let timestamp = self.timestampView?.text {
            accessibilityLabel.append(NSAttributedString(string: " \(timestamp)"))
        }
        
        if correctionTimestamp != nil, case .incoming(_) = item.state {
            self.stateView?.text = "✏️\(self.stateView!.text ?? "")";
        }
       
        let body = messageBody(item: item, message: inMessage);
        quotePreviews.set(text: body, conversation: item.conversation)
        let message = MessageQuote.displayText(body)
        messageTextView.isHidden = message.isEmpty

        let attrText = NSMutableAttributedString(string: message);
        
            
        if let detect = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.phoneNumber.rawValue | NSTextCheckingResult.CheckingType.address.rawValue | NSTextCheckingResult.CheckingType.date.rawValue) {
            let matches = detect.matches(in: message, options: .reportCompletion, range: NSRange(message.startIndex..., in: message));
            for match in matches {
                var url: URL? = nil;
                if match.url != nil {
                    url = match.url;
                }
                if match.phoneNumber != nil {
                    url = URL(string: "tel:\(match.phoneNumber!.replacingOccurrences(of: " ", with: "-"))");
                }
                if match.addressComponents != nil {
                    if let query = match.addressComponents!.values.joined(separator: ",").addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) {
                        url = URL(string: "http://maps.apple.com/?q=\(query)");
                    }
                }
                if match.date != nil {
                    url = URL(string: "calshow:\(match.date!.timeIntervalSinceReferenceDate)");
                }
                if let url = url {
                    attrText.setAttributes([.link : url], range: match.range);
                }
            }
        }
        attrText.addAttribute(.foregroundColor, value: UIColor(named: "chatMessageText") as Any, range: NSRange(location: 0, length: attrText.length));
        if Settings.enableMarkdownFormatting {
            Markdown.applyStyling(attributedString: attrText, defTextStyle: .body, showEmoticons: Settings.showEmoticons);
        } else {
            attrText.addAttribute(.font, value: UIFont.preferredFont(forTextStyle: .subheadline), range: NSRange(location: 0, length: attrText.length));
            attrText.fixAttributes(in: NSRange(location: 0, length: attrText.length));

        }
        if let emojiText = EmojiMessagePresentation.text(for: message) {
            attrText.setAttributedString(emojiText)
        }
        keyBlocks = OpenPGPChatKey.blocks(in: attrText.string)
        for (index, block) in keyBlocks.enumerated() {
            if let url = URL(string: "blabber-key-import://key/\(index)") {
                attrText.addAttribute(.link, value: url, range: block.range)
            }
        }
        self.messageTextView.attributedText = attrText;
        setNeedsLayout();
        
        if accessibilityLabel.length > 0 {
            accessibilityLabel.append(NSAttributedString(string: " "));
        }
        accessibilityLabel.append(attrText);
        
        self.accessibilityAttributedLabel = accessibilityLabel;
        self.isAccessibilityElement = true

//        if item.state.isError {
//            if (self.messageTextView.text?.isEmpty ?? true), let error = item.error {
//                self.messageTextView.text = "Error: \(error)";
//            }
//            if item.state.direction == .incoming {
//                self.messageTextView.textView.textColor = UIColor.red;
//            }
//        } else {
//            if item.encryption == .notForThisDevice || item.encryption == .decryptionFailed {
//                self.messageTextView.textView.textColor = UIColor(named: "chatMessageText");
//            }
//        }
    }
    
    func textView(_ textView: UITextView, shouldInteractWith URL: URL, in characterRange: NSRange, interaction: UITextItemInteraction) -> Bool {
        if URL.scheme == "blabber-key-import" {
            guard interaction == .invokeDefaultAction, URL.host == "key", let index = Int(URL.lastPathComponent), keyBlocks.indices.contains(index),
                  let account = keyAccount, let owner = OpenPGPKeysViewController.chatPresenter() else { return false }
            OpenPGPKeysViewController.presentChatImport(data: keyBlocks[index].data, account: account, suggestedOwner: keyOwner, on: owner)
            return false
        }
        UIApplication.shared.open(URL);
        return false;
    }
    
    fileprivate func messageBody(item: ConversationEntry, message: String) -> String {
        guard let msg = item.options.encryption.message() else {
            switch item.state {
            case .incoming_error(_, let errorMessage), .outgoing_error(_, let errorMessage):
                if let error = errorMessage {
                    return "\(message)\n-----\n\(error)"
                }
            default:
                break;
            }
            return message;
        }
        return msg;
    }
}

// Helper function inserted by Swift 4.2 migrator.
fileprivate func convertFromOptionalNSTextCheckingKeyDictionary(_ input: [NSTextCheckingKey: Any]?) -> [String: Any]? {
	guard let input = input else { return nil }
	return Dictionary(uniqueKeysWithValues: input.map {key, value in (key.rawValue, value)})
}

// Helper function inserted by Swift 4.2 migrator.
fileprivate func convertToOptionalNSAttributedStringKeyDictionary(_ input: [String: Any]?) -> [NSAttributedString.Key: Any]? {
	guard let input = input else { return nil }
	return Dictionary(uniqueKeysWithValues: input.map { key, value in (NSAttributedString.Key(rawValue: key), value)})
}

// Helper function inserted by Swift 4.2 migrator.
fileprivate func convertFromNSAttributedStringKey(_ input: NSAttributedString.Key) -> String {
	return input.rawValue
}
