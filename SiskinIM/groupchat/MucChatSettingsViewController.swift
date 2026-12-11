//
// MucChatSettingsViewController.swift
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
import Martin
import Combine
import Shared

class MucChatSettingsViewController: UITableViewController, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    
    @IBOutlet var roomNameField: UILabel!;
    @IBOutlet var roomAvatarView: AvatarView!
    @IBOutlet var roomSubjectField: UILabel!;
    @IBOutlet var pushNotificationsSwitch: UISwitch!;
    @IBOutlet var notificationsField: UILabel!;
    @IBOutlet var encryptionField: UILabel!;
        
    fileprivate var activityIndicator: UIActivityIndicatorView?;
    
    var room: Room!;
    
    @Published
    private var canEditVCard: Bool = false;
    
    private var cancellables: Set<AnyCancellable> = [];
    private let identityFooter = UIView();
    private let manageGroupButton = UIButton(type: .system)
    private let groupJIDText = UITextView();
    private let ownerJIDsText = UITextView();
    private let moderatorJIDsText = UITextView();
    private var ownerJIDs: [String]?;
    private var ownerRequestFinished = false;
    private var identityRequest = UUID();

    override func viewDidLoad() {
        super.viewDidLoad();
        setupIdentityFooter();
        roomAvatarView.isUserInteractionEnabled = true
        roomAvatarView.isAccessibilityElement = true
        roomAvatarView.accessibilityIdentifier = "group-profile-picture"
        roomAvatarView.accessibilityLabel = NSLocalizedString("View profile picture", comment: "profile avatar action")
        roomAvatarView.accessibilityTraits.insert(.button)
        roomAvatarView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(showGroupAvatar)))
        roomNameField.isUserInteractionEnabled = true
        roomNameField.accessibilityIdentifier = "group-bookmark-name"
        roomNameField.accessibilityTraits.insert(.button)
        roomNameField.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(editGroupBookmark)))
    }

    @objc private func showGroupAvatar() {
        guard presentedViewController == nil, let image = roomAvatarView.image else { return }
        present(ProfileAvatarViewController(image: image), animated: true)
    }

    private var selectedGroupEncryption: ChatEncryption {
        room.options.encryption ?? (room.features.contains(.omemo) ? Settings.messageEncryption : .none)
    }

    private var groupEncryptionLabel: String {
        let mode = selectedGroupEncryption
        let label = mode == .none ? NSLocalizedString("Without encryption", comment: "") : mode.description
        return String.localizedStringWithFormat(NSLocalizedString("Outgoing messages: %@", comment: "selected group encryption"), label)
    }

    @objc private func editGroupBookmark() {
        guard presentedViewController == nil else { return }
        guard room.context?.isConnected == true, let bookmarks = room.context?.module(.pepBookmarks) else {
            showBookmarkError(NSLocalizedString("Connect an account before editing bookmarks.", comment: "bookmark requires connection"))
            return
        }
        let existing = bookmarks.currentBookmarks.conference(for: JID(room.jid))
        let alert = UIAlertController(title: NSLocalizedString(existing == nil ? "Create bookmark" : "Edit bookmark", comment: "group bookmark action"), message: room.jid.stringValue + "\n\n" + groupEncryptionLabel, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = existing?.name ?? self.room.name ?? self.room.jid.localPart
            field.accessibilityLabel = NSLocalizedString("Bookmark name", comment: "group bookmark name")
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Save", comment: ""), style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            guard self.room.context?.isConnected == true else {
                self.showBookmarkError(NSLocalizedString("Connect an account before editing bookmarks.", comment: "bookmark requires connection"))
                return
            }
            // A bookmark stores room identity/join details, never a new room or
            // an encryption override. Preserve both the current join details
            // and the room's existing encryption choice when changing its name.
            let latest = bookmarks.currentBookmarks.conference(for: JID(self.room.jid))
            let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            let bookmark = Bookmarks.Conference(name: name?.isEmpty == false ? name : self.room.name,
                jid: JID(self.room.jid), autojoin: latest?.autojoin ?? false,
                nick: latest == nil ? self.room.nickname : latest?.nick,
                password: latest == nil ? self.room.password : latest?.password)
            bookmarks.addOrUpdate(bookmark: bookmark, completionHandler: { [weak self] result in
                DispatchQueue.main.async {
                    if case .failure(let error) = result { self?.showBookmarkError(error.localizedDescription) }
                }
            })
        })
        present(alert, animated: true)
    }

    private func showBookmarkError(_ message: String) {
        let alert = UIAlertController(title: NSLocalizedString("Bookmarks", comment: ""), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }

    private func setupIdentityFooter() {
        let stack = UIStackView();
        stack.translatesAutoresizingMaskIntoConstraints = false;
        stack.axis = .vertical;
        stack.spacing = 10;
        identityFooter.addSubview(stack);
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: identityFooter.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: identityFooter.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: identityFooter.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: identityFooter.bottomAnchor, constant: -20)
        ]);
        manageGroupButton.setTitle(NSLocalizedString("Manage group", comment: "MUC owner controls"), for: .normal)
        manageGroupButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        manageGroupButton.accessibilityIdentifier = "groupManagement"
        manageGroupButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        manageGroupButton.addTarget(self, action: #selector(manageGroup), for: .touchUpInside)
        manageGroupButton.isHidden = true
        stack.addArrangedSubview(manageGroupButton)
        let nameColors = UIButton(type: .system)
        nameColors.setTitle(NSLocalizedString("My name colors", comment: "group name settings"), for: .normal)
        nameColors.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        nameColors.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        nameColors.addTarget(self, action: #selector(editMyNameColors), for: .touchUpInside)
        stack.addArrangedSubview(nameColors)
        let fields: [(String, UITextView, String)] = [
            ("Group JID", groupJIDText, "groupJIDValue"),
            ("Owner JIDs", ownerJIDsText, "groupOwnerJIDs"),
            ("Moderator JIDs (present)", moderatorJIDsText, "groupModeratorJIDs")
        ];
        for (title, value, identifier) in fields {
            let heading = UILabel();
            heading.font = .preferredFont(forTextStyle: .headline);
            heading.text = NSLocalizedString(title, comment: "group address heading");
            heading.numberOfLines = 0;
            stack.addArrangedSubview(heading);
            value.backgroundColor = .clear;
            value.isEditable = false;
            value.isSelectable = true;
            value.isScrollEnabled = false;
            value.textContainerInset = .zero;
            value.textContainer.lineFragmentPadding = 0;
            value.font = .monospacedSystemFont(ofSize: 14, weight: .regular);
            value.textColor = .label;
            value.accessibilityIdentifier = identifier;
            value.accessibilityLabel = heading.text;
            stack.addArrangedSubview(value);
        };
        identityFooter.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 1);
        tableView.tableFooterView = identityFooter;
    }

    @objc private func manageGroup() {
        guard room.state == .joined, room.context?.isConnected == true else { return }
        if room.affiliation == .owner, let button = navigationItem.rightBarButtonItem { editClicked(button) }
        else if room.affiliation == .admin { navigationController?.pushViewController(MucMemberManagementController(room: room), animated: true) }
    }

    @objc private func editMyNameColors() {
        let identity = GroupNameAppearance.identity(account: room.account.stringValue, room: room.jid.stringValue, nickname: room.nickname, jid: room.account.stringValue, isMe: true)
        navigationController?.pushViewController(GroupNameAppearanceViewController(account: room.account.stringValue, identity: identity, nickname: room.nickname), animated: true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews();
        resizeIdentityFooter();
    }

    private func resizeIdentityFooter() {
        guard tableView.bounds.width > 0 else { return };
        let height = ceil(identityFooter.systemLayoutSizeFitting(
            CGSize(width: tableView.bounds.width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel).height);
        if identityFooter.frame.height != height || identityFooter.frame.width != tableView.bounds.width {
            identityFooter.frame.size = CGSize(width: tableView.bounds.width, height: height);
            tableView.tableFooterView = identityFooter;
        };
    }

    private func fetchOwnerJIDs() {
        guard room.state == .joined, let muc = room.context?.module(.muc) else {
            ownerRequestFinished = true;
            updateIdentityDetails();
            return;
        };
        let request = UUID();
        identityRequest = request;
        ownerRequestFinished = false;
        updateIdentityDetails();
        muc.getRoomAffiliations(from: room, with: .owner, completionHandler: { [weak self] result in
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.identityRequest == request else { return };
                self.ownerRequestFinished = true;
                switch result {
                case .success(let owners):
                    self.ownerJIDs = Array(Set(owners.map { $0.jid.bareJid.stringValue })).sorted();
                case .failure:
                    self.ownerJIDs = nil;
                };
                self.updateIdentityDetails();
            };
        });
    }

    private func updateIdentityDetails() {
        groupJIDText.text = room.jid.stringValue;
        let occupants = room.occupants;
        if let owners = ownerJIDs {
            ownerJIDsText.text = owners.isEmpty
                ? NSLocalizedString("Not provided by server", comment: "group addresses unavailable")
                : owners.joined(separator: "\n");
        } else {
            var visibleOwners = Set(occupants.filter { $0.affiliation == .owner }.compactMap { $0.jid?.bareJid.stringValue });
            if room.affiliation == .owner { visibleOwners.insert(room.account.stringValue) };
            let status = NSLocalizedString(ownerRequestFinished
                ? "The server has not made the complete owner list available."
                : "Loading…", comment: "group owner list status");
            ownerJIDsText.text = (visibleOwners.sorted() + [status]).joined(separator: "\n");
        };
        let moderators = occupants.filter { $0.role == .moderator };
        let rows = moderators.map { occupant -> String in
            if let jid = occupant.jid { return jid.bareJid.stringValue };
            if occupant.nickname == room.nickname { return room.account.stringValue };
            return String.localizedStringWithFormat(NSLocalizedString("%@ — JID hidden by room", comment: "anonymous group moderator"), occupant.nickname);
        };
        moderatorJIDsText.text = rows.isEmpty
            ? NSLocalizedString("No moderators currently visible", comment: "group moderators unavailable")
            : Array(Set(rows)).sorted().joined(separator: "\n");
        view.setNeedsLayout();
    }

    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar);
        roomAvatarView.layer.cornerRadius = roomAvatarView.frame.width / 2;
        roomAvatarView.layer.masksToBounds = true;
//        roomAvatarView.widthAnchor.constraint(equalTo: roomAvatarView.heightAnchor).isActive = true;
        room.optionsPublisher.map({ [weak self] in $0.name ?? self?.room.jid.stringValue }).receive(on: DispatchQueue.main).assign(to: \.text, on: roomNameField).store(in: &cancellables);
        room.avatarPublisher.map({ $0 ?? AvatarManager.instance.defaultGroupchatAvatar }).receive(on: DispatchQueue.main).assign(to: \.avatar, on: roomAvatarView).store(in: &cancellables);
        room.descriptionPublisher.receive(on: DispatchQueue.main).assign(to: \.text, on: roomSubjectField).store(in: &cancellables);
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(image: BlabberIconStyle.image(systemName: "pencil.circle"), style: .plain, target: self, action: #selector(MucChatSettingsViewController.editClicked(_:)));
//        room.$affiliation.map({ $0 == .admin || $0 == .owner }).receive(on: DispatchQueue.main).sink(receiveValue: { [weak self] value in
//            guard let that = self else {
//                return;
//            }
//            that.navigationItem.rightBarButtonItem = value ? UIBarButtonItem(barButtonSystemItem: .edit, target: that, action: #selector(MucChatSettingsViewController.editClicked(_:))) : nil;
//        }).store(in: &cancellables);
        pushNotificationsSwitch.isEnabled = false;
        pushNotificationsSwitch.isOn = false;
        room.optionsPublisher.combineLatest(room.featuresPublisher, Settings.$messageEncryption).receive(on: DispatchQueue.main).sink { [weak self] _, _, _ in
            guard let self = self else { return }
            let mode = self.selectedGroupEncryption
            self.encryptionField.text = mode == .none ? NSLocalizedString("Without encryption", comment: "") : mode.description
            self.roomNameField.accessibilityValue = self.groupEncryptionLabel
        }.store(in: &cancellables);
        roomNameField.accessibilityHint = NSLocalizedString("Edit bookmark", comment: "group bookmark action")
        room.optionsPublisher.map({ MucChatSettingsViewController.labelFor(conversationNotification: $0.notifications) }).receive(on: DispatchQueue.main).assign(to: \.text, on: notificationsField).store(in: &cancellables);
        refresh();
        ownerJIDs = nil;
        fetchOwnerJIDs();
        room.occupantsPublisher.receive(on: DispatchQueue.main).sink(receiveValue: { [weak self] _ in
            self?.updateIdentityDetails();
        }).store(in: &cancellables);
        room.$affiliation.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink(receiveValue: { [weak self] _ in
            self?.ownerJIDs = nil;
            self?.fetchOwnerJIDs();
        }).store(in: &cancellables);

        room.$affiliation.combineLatest(room.$role, $canEditVCard).receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.refreshEditMenu()
        }.store(in: &cancellables)
        if let bookmarks = room.context?.module(.pepBookmarks) {
            bookmarks.$currentBookmarks.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshEditMenu() }.store(in: &cancellables)
        }
        room.statePublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refreshEditMenu() }.store(in: &cancellables)
        refreshEditMenu()
    }

    private var canManageGroup: Bool { room.state == .joined && room.context?.isConnected == true && room.affiliation == .owner }
    private var canChangeSubject: Bool { room.state == .joined && room.context?.isConnected == true && (room.role == .moderator || [.owner, .admin].contains(room.affiliation)) }

    private func refreshEditMenu() {
        manageGroupButton.isHidden = !([MucAffiliation.owner, .admin].contains(room.affiliation) && room.state == .joined && room.context?.isConnected == true)
        view.setNeedsLayout()
        if #available(iOS 14.0, *) {
            navigationItem.rightBarButtonItem?.target = nil
            navigationItem.rightBarButtonItem?.action = nil
            navigationItem.rightBarButtonItem?.primaryAction = nil
            navigationItem.rightBarButtonItem?.menu = prepareEditContextMenu(isOwner: canManageGroup,
                canEditVCard: canManageGroup, bookmarks: room.context?.module(.pepBookmarks).currentBookmarks)
        }
    }

    @available(iOS 14.0, *)
    private func prepareEditContextMenu(isOwner: Bool, canEditVCard: Bool, bookmarks: Bookmarks?) -> UIMenu {
        var actions: [UIMenuElement] = [];
        
        if let pepBookmarksModule = room.context?.module(.pepBookmarks), let room = self.room, room.context?.isConnected ?? false {
            if let bookmark = bookmarks?.conference(for: JID(room.jid)) {
                actions.append(UIAction(title: NSLocalizedString("Remove bookmark", comment: "button label"), image: BlabberIconStyle.image(systemName: "bookmark.slash"), handler: { action in
                    pepBookmarksModule.remove(bookmark: bookmark);
                }));
            } else {
                actions.append(UIAction(title: NSLocalizedString("Create bookmark", comment: "button label"), image: BlabberIconStyle.image(systemName: "bookmark"), handler: { action in
                    pepBookmarksModule.addOrUpdate(bookmark: Bookmarks.Conference(name: room.name ?? room.jid.localPart ?? room.jid.stringValue, jid: JID(room.jid), autojoin: false, nick: room.nickname, password: room.password));
                }));
            }
        }

        if isOwner {
            actions.append(UIAction(title: NSLocalizedString("Rename group", comment: "button label"), handler: { _ in self.renameChat() }))
            actions.append(UIAction(title: NSLocalizedString("Prepare encrypted group", comment: "MUC encryption preparation"), image: UIImage(systemName: "lock.shield")) { _ in self.chooseEncryptedGroup() })
            actions.append(UIAction(title: NSLocalizedString("Moderated group", comment: "MUC moderation setting"), image: UIImage(systemName: "hand.raised")) { _ in self.changeModeration() })
        }
        if [.owner, .admin].contains(room.affiliation) {
            actions.append(UIAction(title: NSLocalizedString("Members and bans", comment: "MUC management"), image: UIImage(systemName: "person.2")) { _ in
                self.navigationController?.pushViewController(MucMemberManagementController(room: self.room), animated: true)
            })
        }
        
        if canEditVCard {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                actions.append(UIMenu(title: NSLocalizedString("Change avatar", comment: "button label"), children: [
                    UIAction(title: NSLocalizedString("Take photo", comment: "button label"), handler: { action in
                        self.selectPhoto(.camera);
                    }),
                    UIAction(title: NSLocalizedString("Select photo", comment: "button label"), handler: { action in
                        self.selectPhoto(.photoLibrary);
                    })
                ]));
            } else {
                actions.append(UIAction(title: NSLocalizedString("Change avatar", comment: "button label"), handler: { action in
                    self.selectPhoto(.photoLibrary);
                }));
            }
        }
        
        if canChangeSubject {
            actions.append(UIAction(title: NSLocalizedString("Change subject", comment: "button label"), handler: { _ in self.changeSubject() }))
        }
        
        return UIMenu(title: "", children: actions);
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        identityRequest = UUID();
        cancellables.removeAll();
        super.viewDidDisappear(animated);
    }
    
    @objc func dismissView() {
        self.dismiss(animated: true, completion: nil);
    }
    
    func refresh() {
        guard room.state == .joined, let context = room.context else {
            return;
        }
        showIndicator();
        
        let dispatchGroup = DispatchGroup();
        dispatchGroup.enter();
        context.module(.disco).getInfo(for: JID(room.jid), completionHandler: { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let info):
                    self.pushNotificationsSwitch.isEnabled = (context.module(.push) as! SiskinPushNotificationsModule).isEnabled && info.features.contains("jabber:iq:register");
                    if self.pushNotificationsSwitch.isEnabled {
                        self.room.checkTigasePushNotificationRegistrationStatus(completionHandler: { (result) in
                            switch result {
                            case .failure(_):
                                DispatchQueue.main.async {
                                    self.pushNotificationsSwitch.isEnabled = false;
                                    dispatchGroup.leave();
                                }
                            case .success(let value):
                                DispatchQueue.main.async {
                                    self.pushNotificationsSwitch.isOn = value;
                                    dispatchGroup.leave();
                                }
                            }
                        })
                    } else {
                        dispatchGroup.leave();
                    }
                case .failure(_):
                    self.pushNotificationsSwitch.isEnabled = false;
                    dispatchGroup.leave();
                }
            }
        });
        dispatchGroup.enter();
        context.module(.vcardTemp).retrieveVCard(from: JID(room.jid), completionHandler: { (result) in
            switch result {
            case .success(let vcard):
                DBVCardStore.instance.updateVCard(for: self.room.roomJid, on: self.room.account, vcard: vcard);
                DispatchQueue.main.async {
                    self.canEditVCard = true;
                    dispatchGroup.leave();
                }
            case .failure(_):
                DispatchQueue.main.async {
                    self.canEditVCard = false;
                    dispatchGroup.leave();
                }
            }
        })
        
        dispatchGroup.notify(queue: DispatchQueue.main, execute: self.hideIndicator);
    }
    
    @IBAction func pushNotificationSwitchChanged(_ sender: UISwitch) {
        self.room.registerForTigasePushNotification(sender.isOn) { (result) in
            switch result {
            case .failure(_):
                DispatchQueue.main.async {
                    sender.isOn = !sender.isOn;
                }
            case .success(_):
                // nothing to do..
                break;
            }
        }
    }
    
    func showIndicator() {
        if activityIndicator != nil {
            hideIndicator();
        }
        activityIndicator = UIActivityIndicatorView(style: .medium);
        activityIndicator?.center = CGPoint(x: view.frame.width/2, y: view.frame.height/2);
        activityIndicator!.isHidden = false;
        activityIndicator!.startAnimating();
        view.addSubview(activityIndicator!);
        view.bringSubviewToFront(activityIndicator!);
    }
    
    func hideIndicator() {
        activityIndicator?.stopAnimating();
        activityIndicator?.removeFromSuperview();
        activityIndicator = nil;
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        let count = super.tableView(tableView, numberOfRowsInSection: section);
        return section == 2 && room.features.contains(.openpgp) ? count + 1 : count;
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 2 && indexPath.row == super.tableView(tableView, numberOfRowsInSection: 2) {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil);
            cell.textLabel?.text = NSLocalizedString("OpenPGP fingerprints", comment: "");
            cell.accessoryType = .disclosureIndicator;
            return cell;
        };
        return super.tableView(tableView, cellForRowAt: indexPath);
    }
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 2 && indexPath.row == super.tableView(tableView, numberOfRowsInSection: 2) { return 64 };
        return super.tableView(tableView, heightForRowAt: indexPath);
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true);
        
        if indexPath.section == 2 {
            if indexPath.row == super.tableView(tableView, numberOfRowsInSection: 2) {
                room.resolveOpenPGPMembers { result in
                    DispatchQueue.main.async {
                        switch result {
                        case .failure(let error):
                            let alert = UIAlertController(title: "OpenPGP (OX)", message: error.localizedDescription, preferredStyle: .alert);
                            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default)); self.present(alert, animated: true);
                        case .success(let members):
                            let controller = OpenPGPGroupKeysViewController(account: self.room.account, members: members);
                            self.navigationController?.pushViewController(controller, animated: true);
                        };
                    };
                }; return;
            };
            if indexPath.row == 0 {
                let controller = TablePickerViewController<ConversationNotification?>(
                    options: [nil, .some(.always), .some(.mention), .some(.none)],
                    value: room.options.notificationOverride,
                    labelFn: NotificationSettingsViewController.labelForGroupOverride);
                controller.sink(receiveValue: { [weak self] value in
                    guard let room = self?.room else {
                        return;
                    }
                    room.updateOptions({ (options) in
                        options.notificationOverride = value;
                    }, completionHandler: {
                        if let pushModule = (room.context?.module(.push) as? SiskinPushNotificationsModule), let pushSettings = pushModule.pushSettings {
                            pushModule.reenable(pushSettings: pushSettings, completionHandler: { result in
                                switch result {
                                case .success(_):
                                    break;
                                case .failure(_):
                                    AccountSettings.pushHash(for: room.account, value: 0);
                                }
                            });
                        }
                    });
                });
                self.navigationController?.pushViewController(controller, animated: true);
            }
            if indexPath.row == 1 {
                var options: [ConversationEncryption] = []
                if room.features.contains(.openpgp) { options.append(.openpgp) }
                if room.features.contains(.omemo) { options.append(.omemo) }
                options.append(.none)
                // Keep "Without encryption" reachable if a room has changed
                // its permissions since an encrypted mode was selected.
                guard options.count > 1 || selectedGroupEncryption != .none else { return }
                let controller = TablePickerViewController<ConversationEncryption>(options: options, value: selectedGroupEncryption);
                controller.sink(receiveValue: { value in
                    self.room.updateOptions({ (options) in
                        options.encryption = value;
                    }, completionHandler: nil);
                });
                self.navigationController?.pushViewController(controller, animated: true);
            }
        }
    }
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if segue.identifier == "chatShowAttachments" {
            if let attachmentsController = segue.destination as? ChatAttachmentsController {
                attachmentsController.conversation = self.room;
            }
        }
    }
    
    @objc func editClicked(_ sender: UIBarButtonItem) {
        let alertController = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet);
        if room.context?.isConnected ?? false, let pepBookmarksModule = room.context?.module(.pepBookmarks) {
            if pepBookmarksModule.currentBookmarks.conference(for: JID(room.jid)) == nil {
                alertController.addAction(UIAlertAction(title: NSLocalizedString("Create bookmark", comment: "button label"), style: .default, handler: { action in
                    pepBookmarksModule.addOrUpdate(bookmark: Bookmarks.Conference(name: self.room.name, jid: JID(self.room.jid), autojoin: false, nick: self.room.nickname, password: self.room.password));
                }))
            } else {
                alertController.addAction(UIAlertAction(title: NSLocalizedString("Remove bookmark", comment: "button label"), style: .default, handler: { action in
                    pepBookmarksModule.remove(bookmark: Bookmarks.Conference(name: self.room.name, jid: JID(self.room.jid), autojoin: false));
                }))
            }
        }
        if canManageGroup {
            alertController.addAction(UIAlertAction(title: NSLocalizedString("Rename group", comment: ""), style: .default) { _ in self.renameChat() })
            alertController.addAction(UIAlertAction(title: NSLocalizedString("Prepare encrypted group", comment: ""), style: .default) { _ in self.chooseEncryptedGroup() })
            alertController.addAction(UIAlertAction(title: NSLocalizedString("Moderated group", comment: ""), style: .default) { _ in self.changeModeration() })
        }
        if [.owner, .admin].contains(room.affiliation) {
            alertController.addAction(UIAlertAction(title: NSLocalizedString("Members and bans", comment: ""), style: .default) { _ in
                self.navigationController?.pushViewController(MucMemberManagementController(room: self.room), animated: true)
            })
        }
        if canManageGroup {
            alertController.addAction(UIAlertAction(title: NSLocalizedString("Change avatar", comment: "button label"), style: .default, handler: { (action) in
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    let alert = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet);
                    alert.addAction(UIAlertAction(title: NSLocalizedString("Take photo", comment: "button label"), style: .default, handler: { (action) in
                        self.selectPhoto(.camera);
                    }));
                    alert.addAction(UIAlertAction(title: NSLocalizedString("Select photo", comment: "button label"), style: .default, handler: { (action) in
                        self.selectPhoto(.photoLibrary);
                    }));
                    alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: "button label"), style: .cancel, handler: nil));
                    alert.popoverPresentationController?.barButtonItem = sender;
                    self.present(alert, animated: true, completion: nil);
                } else {
                    self.selectPhoto(.photoLibrary);
                }
            }));
        }
        if canChangeSubject {
            alertController.addAction(UIAlertAction(title: NSLocalizedString("Change subject", comment: ""), style: .default) { _ in self.changeSubject() })
        }
        alertController.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: "button label"), style: .cancel, handler: nil));
        alertController.popoverPresentationController?.barButtonItem = sender;
        self.present(alertController, animated: true, completion: nil);
    }
    
    private func selectPhoto(_ source: UIImagePickerController.SourceType) {
        guard canManageGroup else { return }
        let picker = UIImagePickerController();
        picker.delegate = self;
        picker.allowsEditing = true;
        picker.sourceType = source;
        present(picker, animated: true, completion: nil);
    }
    
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
        guard canManageGroup, var photo = (info[UIImagePickerController.InfoKey.editedImage] as? UIImage) ?? (info[UIImagePickerController.InfoKey.originalImage] as? UIImage) else {
            picker.dismiss(animated: true)
            return
        }
        
        self.showIndicator();
        // scalling photo to max of 180px
        var size: CGSize! = nil;
        if photo.size.height > photo.size.width {
            size = CGSize(width: (photo.size.width/photo.size.height) * 180, height: 180);
        } else {
            size = CGSize(width: 180, height: (photo.size.height/photo.size.width) * 180);
        }
        UIGraphicsBeginImageContextWithOptions(size, false, 0);
        photo.draw(in: CGRect(x: 0, y: 0, width: size.width, height: size.height));
        photo = UIGraphicsGetImageFromCurrentImageContext()!;
        UIGraphicsEndImageContext();
        
        // saving photo
        guard let data = photo.jpegData(compressionQuality: 0.8) else {
            self.hideIndicator();
            return;
        }
        
        picker.dismiss(animated: true, completion: nil);

        guard let vcardTempModule = room.context?.module(.vcardTemp) else {
            hideIndicator();
            return;
        }
        
        func publish(_ vcard: VCard) {
            guard self.canManageGroup else { self.hideIndicator(); return }
            vcard.photos = [VCard.Photo(uri: nil, type: "image/jpeg", binval: data.base64EncodedString(), types: [.home])]
            vcardTempModule.publishVCard(vcard, to: self.room.roomJid) { result in
                DispatchQueue.main.async {
                    self.hideIndicator()
                    switch result {
                    case .success:
                        DBVCardStore.instance.updateVCard(for: self.room.roomJid, on: self.room.account, vcard: vcard)
                        self.roomAvatarView.image = self.squared(image: photo)
                    case .failure(let error):
                        self.showError(title: NSLocalizedString("Error", comment: ""), message: error.localizedDescription)
                    }
                }
            }
        }
        vcardTempModule.retrieveVCard(from: JID(room.jid)) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let vcard): publish(vcard)
                case .failure(let error):
                    if error.errorCondition == .item_not_found { publish(VCard()) }
                    else { self.hideIndicator(); self.showError(title: NSLocalizedString("Error", comment: ""), message: error.localizedDescription) }
                }
            }
        }
    }

    private func renameChat() {
        guard canManageGroup else { return }
        let alert = UIAlertController(title: NSLocalizedString("Rename group", comment: ""), message: NSLocalizedString("Enter new name for group chat", comment: ""), preferredStyle: .alert)
        alert.addTextField { $0.text = self.room.name; $0.accessibilityIdentifier = "groupServerName" }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Save", comment: ""), style: .default) { [weak self, weak alert] _ in
            guard let self = self, let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
            self.showIndicator()
            MucGroupConfiguration.rename(room: self.room, name: name, completion: self.configurationFinished)
        })
        present(alert, animated: true)
    }
    private func configurationFinished(_ result: Result<Void, Error>) {
        DispatchQueue.main.async {
            self.hideIndicator()
            self.refreshEditMenu()
            if case .failure(let error) = result { self.showError(title: NSLocalizedString("Group change failed", comment: ""), message: error.localizedDescription) }
        }
    }
    private func changeModeration() {
        guard canManageGroup else { return }
        let enabled = !room.roomFeatures.contains(.moderated)
        let alert = UIAlertController(title: NSLocalizedString("Moderated group", comment: ""), message: NSLocalizedString(enabled ? "Enable moderation so moderators can mute participants? Visitors need permission to speak." : "Disable moderation? Muted visitors may be allowed to speak again.", comment: "MUC moderation confirmation"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Apply", comment: ""), style: .default) { _ in
            self.showIndicator()
            MucGroupConfiguration.moderate(room: self.room, enabled: enabled, completion: self.configurationFinished)
        })
        present(alert, animated: true)
    }
    private func chooseEncryptedGroup() {
        guard canManageGroup else { return }
        let message = NSLocalizedString("The group becomes invitation-only and participant addresses become visible to its members. Current participants are kept as members. Encryption protects new messages sent from this device; other devices choose their own encryption settings.", comment: "MUC encryption scope and privacy")
        let alert = UIAlertController(title: NSLocalizedString("Prepare encrypted group", comment: ""), message: message, preferredStyle: .alert)
        for mode: ChatEncryption in [.omemo, .openpgp] {
            alert.addAction(UIAlertAction(title: mode.description, style: .default) { _ in
                self.showIndicator()
                MucGroupConfiguration.prepareEncryption(room: self.room, mode: mode, completion: self.configurationFinished)
            })
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        present(alert, animated: true)
    }

    private func changeSubject() {
        guard canChangeSubject else { return }
        let controller = UIAlertController(title: NSLocalizedString("Change subject", comment: "alert title"), message: NSLocalizedString("Enter new subject for group chat", comment: "alert body"), preferredStyle: .alert);
        controller.addTextField { (textField) in
            textField.text = self.room.subject ?? "";
        }
        let subjectField = controller.textFields![0];
        controller.addAction(UIAlertAction(title: NSLocalizedString("Change", comment: "button label"), style: .default, handler: { [weak self] (action) in
            guard let self = self, self.canChangeSubject, let room = self.room, let mucModule = self.room.context?.module(.muc) else {
                return;
            }
            mucModule.setRoomSubject(roomJid: room.roomJid, newSubject: subjectField.text);
            // The subject publisher updates after the server echoes the change.
        }));
        controller.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: "button label"), style: .cancel, handler: nil));
        self.present(controller, animated: true, completion: nil);
    }
    
    private func showError(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert);
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "button label"), style: .cancel, handler: nil));
        self.present(alert, animated: true, completion: nil);
    }
    
    private func squared(image inImage: UIImage?) -> UIImage? {
        guard let image = inImage else {
            return nil;
        }
        let origSize = image.size;
        guard origSize.width != origSize.height else {
            return image;
        }
        
        let size = min(origSize.width, origSize.height);
        
        let x = origSize.width > origSize.height ? ((origSize.width - origSize.height)/2) : 0.0;
        let y = origSize.width > origSize.height ? 0.0 : ((origSize.height - origSize.width)/2);
        
        UIGraphicsBeginImageContextWithOptions(CGSize(width: size, height: size), false, 0);
        image.draw(in: CGRect(x: x * (-1.0), y: y * (-1.0), width: origSize.width, height: origSize.height));
        let squared = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        
        return squared;
    }
    
    static func labelFor(conversationNotification type: ConversationNotification) -> String {
        switch type {
        case .none:
            return NSLocalizedString("Muted", comment: "conversation notifications status");
        case .mention:
            return NSLocalizedString("When mentioned", comment: "conversation notifications status");
        case .always:
            return NSLocalizedString("Always", comment: "conversation notifications status");
        }
    }

}
