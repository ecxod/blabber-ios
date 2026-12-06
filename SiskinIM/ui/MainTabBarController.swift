//
// MainTabBarController.swift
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
import Combine

class MainTabBarController: CustomTabBarController, UITabBarControllerDelegate {
    
    public static let CALLS_TAB = 0
    public static let RECENTS_TAB = 1
    public static let ROSTER_TAB = 2
    public static let PROFILE_TAB = 3

    private var cancellables: Set<AnyCancellable> = []
    private let profileTab = UIViewController()
    private var callsTab: UINavigationController?

    override func viewDidLoad() {
        super.viewDidLoad()
        // The storyboard supplies Chats, Contacts and the former Bookmarks tab.
        guard let original = viewControllers, original.count == 3,
              let chats = original[0] as? UINavigationController,
              let rosterNavigation = original[1] as? UINavigationController,
              let roster = rosterNavigation.viewControllers.first as? RosterViewController,
              let bookmarkNavigation = original[2] as? UINavigationController,
              let bookmarks = bookmarkNavigation.viewControllers.first as? BookmarksController else { return }
        rosterNavigation.setViewControllers([UIViewController()], animated: false)
        bookmarkNavigation.setViewControllers([UIViewController()], animated: false)
        let contacts = UINavigationController(rootViewController: ContactsViewController(roster: roster, bookmarks: bookmarks))
        contacts.tabBarItem = UITabBarItem(title: NSLocalizedString("Contacts", comment: "contacts tab"), image: BlabberIconStyle.image(systemName: "person.2.fill"), tag: Self.ROSTER_TAB)
        contacts.tabBarItem.accessibilityIdentifier = "contacts-tab"
        let calls = UINavigationController(rootViewController: CallsViewController())
        calls.tabBarItem = UITabBarItem(title: NSLocalizedString("Calls", comment: "calls tab"), image: BlabberIconStyle.image(systemName: "phone.fill"), tag: Self.CALLS_TAB)
        calls.tabBarItem.accessibilityIdentifier = "calls-tab"
        callsTab = calls
        profileTab.tabBarItem = UITabBarItem(title: NSLocalizedString("You", comment: "profile tab"), image: BlabberIconStyle.image(systemName: "person.crop.circle.fill"), tag: Self.PROFILE_TAB)
        profileTab.tabBarItem.accessibilityIdentifier = "account-profile-tab"
        viewControllers = [calls, chats, contacts, profileTab]
        selectedViewController = chats
        viewControllers?.forEach { BlabberIconStyle.configure($0.tabBarItem) }
        delegate = self
        NotificationCenter.default.publisher(for: CallHistoryStore.changed).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateCallBadge() }.store(in: &cancellables)
        AccountManager.accountEventsPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateCallBadge() }.store(in: &cancellables)
        updateCallBadge()
    }

    private func updateCallBadge() {
        let accounts = Set(AccountManager.getAccounts().map { $0.stringValue })
        let missed = CallHistoryStore.shared.snapshot(accounts: accounts).filter { $0.unread && $0.status == .missed }.count
        callsTab?.tabBarItem.badgeValue = missed == 0 ? nil : (missed > 99 ? "99+" : String(missed))
    }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        guard viewController === profileTab else { return true }
        guard presentedViewController == nil else { return false }
        let navigation = UINavigationController(rootViewController: AccountProfileViewController())
        navigation.modalPresentationStyle = .pageSheet
        if #available(iOS 15.0, *) { navigation.sheetPresentationController?.prefersGrabberVisible = true }
        present(navigation, animated: true)
        return false
    }
        
}
