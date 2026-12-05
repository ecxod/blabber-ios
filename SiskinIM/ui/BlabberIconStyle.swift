import UIKit

/// Keep app-owned action symbols in one family and one optical weight.
enum BlabberIconStyle {
    static let configuration = UIImage.SymbolConfiguration(weight: .semibold)

    static func image(systemName: String) -> UIImage? {
        return UIImage(systemName: systemName, withConfiguration: configuration)
    }

    static func configure(_ button: UIButton, pointSize: CGFloat = 28) {
        button.setPreferredSymbolConfiguration(
            UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold), forImageIn: .normal)
        button.imageView?.contentMode = .scaleAspectFit
    }

    static func configure(_ item: UIBarItem) {
        if let image = item.image, image.isSymbolImage {
            item.image = image.applyingSymbolConfiguration(configuration)
        }
        if let item = item as? UITabBarItem,
           let image = item.selectedImage, image.isSymbolImage {
            item.selectedImage = image.applyingSymbolConfiguration(configuration)
        }
    }
}

class BlabberBarButtonItem: UIBarButtonItem {
    override func awakeFromNib() {
        super.awakeFromNib()
        BlabberIconStyle.configure(self)
    }
}

class BlabberIconButton: UIButton {
    override init(frame: CGRect) {
        super.init(frame: frame)
        BlabberIconStyle.configure(self)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        BlabberIconStyle.configure(self)
    }
}
