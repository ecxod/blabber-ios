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
    
    public static let RECENTS_TAB = 0;
    public static let ROSTER_TAB = 1;
    public static let BOOKMARKS_TAB = 2;
    
    private var cancellables: Set<AnyCancellable> = [];
    private let profileTab = UIViewController();
    
    override func viewDidLoad() {
        super.viewDidLoad();
        
        profileTab.tabBarItem = UITabBarItem(title: NSLocalizedString("Account", comment: "profile tab"), image: BlabberIconStyle.image(systemName: "person.crop.circle.fill"), tag: 3)
        profileTab.tabBarItem.accessibilityIdentifier = "account-profile-tab"
        if !(viewControllers ?? []).contains(where: { $0 === profileTab }) { viewControllers = (viewControllers ?? []) + [profileTab] }
        BlabberIconStyle.configure(profileTab.tabBarItem)
        self.delegate = self;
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
