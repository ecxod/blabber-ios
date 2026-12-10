//
// BaseChatTableViewCell.swift
//
// Siskin IM
// Copyright (C) 2019 "Tigase, Inc." <office@tigase.com>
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
import Combine

class BaseChatTableViewCellFormatter {
    
    fileprivate static let todaysFormatter = ({()-> DateFormatter in
        var f = DateFormatter();
        f.dateStyle = .none;
        f.timeStyle = .short;
        return f;
    })();
    fileprivate static let defaultFormatter = ({()-> DateFormatter in
        var f = DateFormatter();
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "dd.MM", options: 0, locale: NSLocale.current);
        //        f.timeStyle = .NoStyle;
        return f;
    })();
    fileprivate static let fullFormatter = ({()-> DateFormatter in
        var f = DateFormatter();
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "dd.MM.yyyy", options: 0, locale: NSLocale.current);
        //        f.timeStyle = .NoStyle;
        return f;
    })();

}

class BaseChatTableViewCell: UITableViewCell, UIDocumentInteractionControllerDelegate {

    @IBOutlet var avatarView: AvatarView?
    @IBOutlet var nicknameView: UILabel?;
    @IBOutlet var timestampView: UILabel?
    @IBOutlet var stateView: UILabel?;

    private(set) var messageBubble: UIView!;
    private var bubbleWidth: NSLayoutConstraint!;
    private var bubbleLeft: NSLayoutConstraint!;
    private var bubbleRight: NSLayoutConstraint!;
    private var bubbleTop: NSLayoutConstraint!
    private var bubbleBottom: NSLayoutConstraint!
    private var reactionItem: ConversationEntry?
    private var reactionButton: MessageReactionBadge?
    private var hasReactions = false
    private var reactionHeight: NSLayoutConstraint?
    var reactionHost: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }
    private var metadataFooter: UIStackView?
    private var continuesOlder = false
    private var continuesNewer = false

    @discardableResult
    func configureBubbleGroup(older: Bool, newer: Bool) -> Bool {
        let changed = continuesOlder != older || continuesNewer != newer
        continuesOlder = older; continuesNewer = newer
        bubbleTop?.constant = older ? 0 : 4
        bubbleBottom?.constant = hasReactions ? 16 : (newer ? 0 : -4)
        messageBubble?.layer.maskedCorners = MessageBubbleGrouping.exposedCorners(older: older, newer: newer)
        metadataFooter?.isHidden = newer
        setNeedsLayout()
        return changed
    }

    private static let outgoingColor = UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 0.06, green: 0.30, blue: 0.23, alpha: 1);
        }
        return UIColor(red: 0.85, green: 0.96, blue: 0.78, alpha: 1);
    };
    private static let incomingColor = UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 0.17, green: 0.19, blue: 0.20, alpha: 1);
        }
        return UIColor(red: 0.91, green: 0.92, blue: 0.93, alpha: 1);
    };
    private static let metadataColor = UIColor { traits in
        UIColor(white: traits.userInterfaceStyle == .dark ? 0.78 : 0.32, alpha: 1)
    };
    
    private var cancellables: Set<AnyCancellable> = [];
    private var nameStyleAccount: String?
    private var nameStyleIdentity: String?
        
    func formatTimestamp(_ ts: Date) -> String {
        let flags: Set<Calendar.Component> = [.day, .year];
        let components = Calendar.current.dateComponents(flags, from: ts, to: Date());
        if (components.day! < 1) {
            return BaseChatTableViewCellFormatter.todaysFormatter.string(from: ts);
        }
        if (components.year! != 0) {
            return BaseChatTableViewCellFormatter.fullFormatter.string(from: ts);
        } else {
            return BaseChatTableViewCellFormatter.defaultFormatter.string(from: ts);
        }
        
    }

    private static let relativeForamtter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter();
        formatter.dateTimeStyle = .named;
        formatter.unitsStyle = .short;
        return formatter;
    }();
    
    static func formatTimestamp(_ ts: Date, _ now: Date, prefix: String?) -> String {
        let timestamp = formatTimestamp(ts, now);
        if let prefix = prefix {
            return "\(prefix) \(timestamp)";
        } else {
            return timestamp;
        }
    }
    
    static func formatTimestamp(_ ts: Date, _ now: Date) -> String {
        let flags: Set<Calendar.Component> = [.minute, .hour, .day, .year];
        var components = Calendar.current.dateComponents(flags, from: now, to: ts);
        if (components.day! >= -1) {
            components.second = 0;
            return relativeForamtter.localizedString(from: components);
        }
        if (components.year! != 0) {
            return BaseChatTableViewCellFormatter.fullFormatter.string(from: ts);
        } else {
            return BaseChatTableViewCellFormatter.defaultFormatter.string(from: ts);
        }
    }
    
    override func awakeFromNib() {
        super.awakeFromNib()
        // Initialization code
        if avatarView != nil {
            avatarView!.layer.masksToBounds = true;
            avatarView!.layer.cornerRadius = avatarView!.frame.height / 2;
        }
        stateView?.textColor = UIColor.secondaryLabel;
        nicknameView?.textColor = UIColor.secondaryLabel;
        nicknameView?.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: UIFont(descriptor: UIFont.preferredFont(forTextStyle: .footnote).fontDescriptor.withSymbolicTraits(.traitBold)!, size: 0));
        installMessageBubble();
        NotificationCenter.default.addObserver(self, selector: #selector(refreshNameStyle), name: GroupNameAppearance.changed, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func refreshNameStyle() {
        guard let label = nicknameView, let account = nameStyleAccount, let identity = nameStyleIdentity else { return }
        GroupNameAppearance.apply(to: label, account: account, identity: identity)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshNameStyle()
    }

    func makeMetadataFooter() -> UIStackView {
        if nicknameView == nil { nicknameView = UILabel() }
        if timestampView == nil { timestampView = UILabel() }
        if stateView == nil { stateView = UILabel() }
        nicknameView?.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .systemFont(ofSize: 11, weight: .semibold))
        nicknameView?.numberOfLines = 1
        nicknameView?.lineBreakMode = .byTruncatingTail
        nicknameView?.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        timestampView?.font = .preferredFont(forTextStyle: .caption2)
        stateView?.font = .preferredFont(forTextStyle: .caption2)
        timestampView?.setContentCompressionResistancePriority(.required, for: .horizontal)
        stateView?.setContentCompressionResistancePriority(.required, for: .horizontal)
        let footer = UIStackView(arrangedSubviews: [nicknameView!, UIView(), timestampView!, stateView!])
        footer.axis = .horizontal
        footer.alignment = .firstBaseline
        footer.spacing = 4
        metadataFooter = footer
        return footer
    }

    private func installMessageBubble() {
        let views = contentView.subviews;
        let constraints = contentView.constraints;
        NSLayoutConstraint.deactivate(constraints);
        views.forEach { $0.removeFromSuperview() };
        backgroundColor = .clear;
        contentView.backgroundColor = .clear;
        let bubble = UIView();
        bubble.translatesAutoresizingMaskIntoConstraints = false;
        bubble.layer.cornerRadius = 16;
        bubble.layer.masksToBounds = true;
        contentView.addSubview(bubble);
        messageBubble = bubble;
        bubbleWidth = bubble.widthAnchor.constraint(equalToConstant: 240);
        bubbleWidth.priority = .defaultHigh;
        bubbleLeft = bubble.leftAnchor.constraint(equalTo: contentView.leftAnchor, constant: 8);
        bubbleRight = bubble.rightAnchor.constraint(equalTo: contentView.rightAnchor, constant: -8);
        bubbleTop = bubble.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4)
        let reactions = MessageReactionBadge()
        reactions.translatesAutoresizingMaskIntoConstraints = false
        reactions.accessibilityIdentifier = "message-reactions"
        reactions.addTarget(self, action: #selector(openReactions), for: .touchUpInside)
        contentView.addSubview(reactions)
        reactionButton = reactions
        reactionHeight = reactions.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            // Physical right edge for incoming and outgoing bubbles, including RTL.
            reactions.leftAnchor.constraint(greaterThanOrEqualTo: bubble.leftAnchor, constant: 8),
            reactions.rightAnchor.constraint(equalTo: bubble.rightAnchor, constant: -8),
            reactions.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            reactionHeight!
        ])
        bubbleBottom = bubble.bottomAnchor.constraint(equalTo: reactions.topAnchor, constant: -4)
        NSLayoutConstraint.activate([
            bubbleTop, bubbleBottom,
            bubble.leftAnchor.constraint(greaterThanOrEqualTo: contentView.leftAnchor, constant: 8),
            bubble.rightAnchor.constraint(lessThanOrEqualTo: contentView.rightAnchor, constant: -8),
            bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.82),
            bubbleWidth, bubbleLeft
        ]);
        layoutMessageContent(in: bubble, views: views, constraints: constraints);
    }

    func layoutMessageContent(in bubble: UIView, views: [UIView], constraints: [NSLayoutConstraint]) {
        views.forEach { bubble.addSubview($0) };
        let rebound = constraints.map { constraint -> NSLayoutConstraint in
            // Preserve constraints between child views, including invitation outlets.
            guard constraint.firstItem === contentView || constraint.secondItem === contentView else {
                return constraint;
            }
            let first: Any = constraint.firstItem === contentView ? bubble : constraint.firstItem!;
            let second: Any? = constraint.secondItem === contentView ? bubble : constraint.secondItem;
            let replacement = NSLayoutConstraint(item: first, attribute: constraint.firstAttribute,
                relatedBy: constraint.relation, toItem: second, attribute: constraint.secondAttribute,
                multiplier: constraint.multiplier, constant: constraint.constant);
            replacement.priority = constraint.priority;
            replacement.identifier = constraint.identifier;
            return replacement;
        };
        NSLayoutConstraint.activate(rebound);
        avatarView?.isHidden = true;
        avatarView?.constraints.filter { $0.firstAttribute == .width || $0.firstAttribute == .height }
            .forEach { $0.constant = 0 };
    }

    func preferredBubbleWidth(availableWidth: CGFloat) -> CGFloat {
        return availableWidth * 0.82;
    }

    private func updateBubbleWidth(_ availableWidth: CGFloat) {
        guard availableWidth > 0, bubbleWidth != nil else { return };
        let width = continuesOlder || continuesNewer ? availableWidth * 0.82 : preferredBubbleWidth(availableWidth: availableWidth);
        if abs(bubbleWidth.constant - width) > 0.5 { bubbleWidth.constant = width };
    }

    override func layoutSubviews() {
        updateBubbleWidth(contentView.bounds.width);
        super.layoutSubviews();
    }

    override func systemLayoutSizeFitting(_ targetSize: CGSize,
        withHorizontalFittingPriority horizontalFittingPriority: UILayoutPriority,
        verticalFittingPriority: UILayoutPriority) -> CGSize {
        updateBubbleWidth(targetSize.width);
        return super.systemLayoutSizeFitting(targetSize,
            withHorizontalFittingPriority: horizontalFittingPriority,
            verticalFittingPriority: verticalFittingPriority);
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        if selected {
            let colors = contentView.subviews.map({ it -> UIColor in it.backgroundColor ?? UIColor.clear });
            super.setSelected(selected, animated: animated)
            selectedBackgroundView = UIView();
            contentView.subviews.enumerated().forEach { (offset, view) in
                if view .responds(to: #selector(setHighlighted(_:animated:))) {
                    view.setValue(false, forKey: "highlighted");
                }
                view.backgroundColor = colors[offset];
            }
        } else {
            super.setSelected(selected, animated: animated);
            selectedBackgroundView = nil;
        }
        // Configure the view for the selected state
    }
    

    private var avatar: Avatar?;
    
    func set(item: ConversationEntry) {
        reactionItem = item
        refreshReactions()
        configureBubbleGroup(older: false, newer: false)
        cancellables.removeAll();
        let outgoing = item.state.direction == .outgoing;
        NSLayoutConstraint.deactivate([bubbleLeft, bubbleRight]);
        (outgoing ? bubbleRight : bubbleLeft)?.isActive = true;
        messageBubble.backgroundColor = outgoing ? BaseChatTableViewCell.outgoingColor : BaseChatTableViewCell.incomingColor;
        
        if let avatarView = self.avatarView, let avatar = item.sender.avatar(for: item.conversation) {
            let name = item.sender.nickname;
            avatar.avatarPublisher.receive(on: DispatchQueue.main).sink(receiveValue: { image in
                avatarView.set(name: name, avatar: image);
            }).store(in: &cancellables);
            self.avatar = avatar;
        } else {
            self.avatar = nil;
        }
        
        if nicknameView != nil {
            switch item.options.recipient {
            case .none:
                self.nicknameView?.text = item.sender.nickname;
            case .occupant(let nickname):
                let val = NSMutableAttributedString(string: item.state.direction == .incoming ? "\(NSLocalizedString("From", comment: "conversation log groupchat direction label")) \(item.sender.nickname!) " : "\(NSLocalizedString("To", comment: "conversation log groupchat direction label")) \(nickname) ");
                let font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: UIFont(descriptor: UIFont.preferredFont(forTextStyle: .footnote).fontDescriptor.withSymbolicTraits([.traitBold, .traitItalic])!, size: 0));
                val.append(NSAttributedString(string: " \(NSLocalizedString("(private message)", comment: "conversation log groupchat direction label"))", attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel]));
                self.nicknameView?.attributedText = val;
            }
        }
        
        var timestampPrefix: String? = nil;
        // Use the message's recorded encryption, not the current chat setting.
        switch item.options.encryption.value {
        case .decrypted:
            timestampPrefix = "OMEMO \u{1F512}";
        case .otr:
            timestampPrefix = (item.options.encryption.fingerprint?.hasPrefix("otr:unverified:") == true ? NSLocalizedString("OTR · unverified", comment: "OTR message identity") : "OTR") + " \u{1F512}"
        case .openpgp:
            timestampPrefix = "OpenPGP \u{1F512}";
        case .openpgpLegacy:
            let label = item.options.encryption.fingerprint == "pgp27:unsigned"
                ? NSLocalizedString("PGP · unsigned", comment: "legacy encryption status") : "PGP";
            timestampPrefix = label + " \u{1F512}";
        case .notForThisDevice, .decryptionFailed:
            timestampPrefix = "\u{1F512}";
        case .none:
            break;
        }
        
        if let timestampView = self.timestampView {
            let timestamp = item.timestamp;
            CurrentTimePublisher.publisher.map({ now in BaseChatTableViewCell.formatTimestamp(timestamp, now, prefix: timestampPrefix) }).assign(to: \.text, on: timestampView).store(in: &cancellables);
        }

        if stateView != nil {
            switch item.state {
            case .none:
                self.stateView?.text = nil;
            case .incoming_error(_, _):
                self.stateView?.text = "\u{203c}";
            case .outgoing_error(_, _):
                self.stateView?.text = "\u{203c}";
            case .outgoing(let state):
                switch state {
                case .unsent:
                    self.stateView?.text = "\u{1f4e4}";
                case .delivered:
                    self.stateView?.text = "\u{2713}";
                case .displayed:
                    self.stateView?.text = "🔖";
                case .sent:
                    self.stateView?.text = nil;
                }
            case .incoming(_):
                self.stateView?.text = nil;
            }
//            if item.state.direction == .outgoing {
//                timestampView?.textColor = originalTimestampColor;
//                if item.state.isError {
//                    timestampView?.textColor = UIColor.red;
//                    timestamp = "\(timestamp) Not delivered\u{203c}";
//                } else if item.state == .outgoing_delivered {
//                    timestamp = "\(timestamp) \u{2713}";
//                }
//            }
        }
                
        if item.state.isError {
            if item.state.direction == .outgoing {
                self.accessoryType = .detailButton;
                self.tintColor = UIColor.red;
            } else {
                self.accessoryType = .none;
                self.tintColor = stateView?.tintColor;
            }
        } else {
            self.accessoryType = .none;
            self.tintColor = stateView?.tintColor;
        }
        
        nicknameView?.isHidden = !item.sender.isGroupchat || (nicknameView?.text?.isEmpty ?? true);
        nameStyleAccount = nil
        nameStyleIdentity = nil
        nicknameView?.backgroundColor = .clear
        if item.sender.isGroupchat {
            nameStyleAccount = item.conversation.account.stringValue
            nameStyleIdentity = item.sender.nameStyleIdentity(in: item.conversation, outgoing: outgoing)
            refreshNameStyle()
        } else { nicknameView?.textColor = BaseChatTableViewCell.metadataColor }
        self.stateView?.textColor = item.state.isError && item.state.direction == .incoming ? UIColor.red : BaseChatTableViewCell.metadataColor;
        self.timestampView?.textColor = item.state.isError && item.state.direction == .incoming ? UIColor.red : BaseChatTableViewCell.metadataColor;
        setNeedsLayout();
    }
    
    private func refreshReactions() {
        guard let button = reactionButton else { return }
        let reactors = reactionItem.map { MessageReactionStore.shared.reactors(for: $0) } ?? []
        var counts: [String: Int] = [:]
        for reactor in reactors { for emoji in reactor.emojis { counts[emoji, default: 0] += 1 } }
        let emojis = counts.keys.sorted()
        hasReactions = !emojis.isEmpty
        bubbleBottom?.constant = hasReactions ? 16 : (continuesNewer ? 0 : -4)
        button.isHidden = emojis.isEmpty
        reactionHeight?.constant = emojis.isEmpty ? 0 : max(44, UIFont.preferredFont(forTextStyle: .body).lineHeight + 16)
        var summary = emojis.prefix(4).map { "\($0) \(counts[$0]!)" }.joined(separator: "   ")
        if emojis.count > 4 { summary += "  …" }
        button.setSummary(summary, mine: reactors.contains { $0.mine && !$0.emojis.isEmpty })
        button.accessibilityLabel = NSLocalizedString("Reactions", comment: "message reactions title") + ": " + emojis.map { "\($0) \(counts[$0]!)" }.joined(separator: ", ")
        button.accessibilityHint = NSLocalizedString("Show reactions and choose your own", comment: "reaction accessibility")
    }

    @objc private func openReactions() {
        guard let item = reactionItem, let host = reactionHost else { return }
        MessageReactionsViewController.show(item: item, from: host)
    }

    @objc func actionMore(_ sender: UIMenuController) {
        NotificationCenter.default.post(name: NSNotification.Name("tableViewCellShowEditToolbar"), object: self);
    }
    
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        return super.canPerformAction(action, withSender: sender) || action == #selector(actionMore(_:));
    }
    
    override func didTransition(to state: UITableViewCell.StateMask) {
        super.didTransition(to: state);
        UIView.setAnimationsEnabled(false);
        if state.contains(.showingEditControl) {
            for view in self.subviews {
                if view != self.contentView {
                    view.transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 0);
                }
            }
        }
        UIView.setAnimationsEnabled(true);
    }
        
}
