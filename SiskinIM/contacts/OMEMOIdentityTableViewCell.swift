//
// OMEMOIdentityTableViewCell.swift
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

class OMEMOIdentityTableViewCell: UITableViewCell {
    
    @IBOutlet var deviceLabel: UILabel?;
    
    @IBOutlet var identityLabel: UILabel!
    
    @IBOutlet var trustSwitch: UISwitch!
    
    var valueChangedListener: ((UISwitch) -> Void)?;

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        deviceLabel = UILabel(); identityLabel = UILabel(); trustSwitch = UISwitch()
        contentView.addSubview(identityLabel)
        trustSwitch.addTarget(self, action: #selector(valueChanged(_:)), for: .valueChanged)
        installFingerprintLayout()
    }
    required init?(coder: NSCoder) { super.init(coder: coder) }

    /// One regular iOS system font for every OMEMO fingerprint. Never shrink an
    /// individual value to fit: grow its row and wrap at the existing groups.
    static func styleFingerprint(_ label: UILabel) {
        let text = label.text;
        label.attributedText = nil;
        label.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 14, weight: .regular));
        label.adjustsFontForContentSizeCategory = true;
        label.adjustsFontSizeToFitWidth = false;
        label.minimumScaleFactor = 1;
        label.allowsDefaultTighteningForTruncation = false;
        label.numberOfLines = 0;
        label.lineBreakMode = .byWordWrapping;
        label.textAlignment = .left;
        label.semanticContentAttribute = .forceLeftToRight;
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal);
        label.setContentCompressionResistancePriority(.required, for: .vertical);
        label.text = text;
        NSLayoutConstraint.deactivate(label.constraints.filter {
            $0.firstItem === label && $0.secondItem == nil && $0.firstAttribute == .height
        });
    }

    override func awakeFromNib() {
        super.awakeFromNib();
        installFingerprintLayout()
    }

    private func installFingerprintLayout() {
        guard let identity = identityLabel, let toggle = trustSwitch else { return };
        let device = deviceLabel ?? UILabel();
        deviceLabel = device;
        let fields: [UIView] = [identity, toggle, device];
        NSLayoutConstraint.deactivate(contentView.constraints.filter { constraint in
            fields.contains { ($0 === constraint.firstItem) || ($0 === constraint.secondItem) }
        });
        NSLayoutConstraint.deactivate(toggle.constraints.filter {
            $0.firstItem === toggle && $0.secondItem == nil && ($0.firstAttribute == .width || $0.firstAttribute == .height)
        });
        Self.styleFingerprint(identity);
        device.font = .preferredFont(forTextStyle: .footnote);
        device.adjustsFontForContentSizeCategory = true;
        device.numberOfLines = 0;
        device.setContentCompressionResistancePriority(.defaultLow, for: .horizontal);
        toggle.setContentHuggingPriority(.required, for: .horizontal);
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal);
        // Give the native switch its own header row, with the full fingerprint
        // width below. Long fingerprints can never push the switch off screen.
        let header = UIStackView(arrangedSubviews: [device, toggle]);
        header.axis = .horizontal;
        header.alignment = .center;
        header.spacing = 12;
        header.translatesAutoresizingMaskIntoConstraints = false;
        contentView.addSubview(header);
        identity.translatesAutoresizingMaskIntoConstraints = false;
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            header.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            header.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            identity.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            identity.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            identity.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            identity.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)
        ]);
        identity.accessibilityIdentifier = "omemoFingerprintValue";
        toggle.accessibilityIdentifier = "omemoFingerprintTrust";
    }

    
    @IBAction func valueChanged(_ sender: UISwitch) {
        valueChangedListener?(sender);
    }
}
