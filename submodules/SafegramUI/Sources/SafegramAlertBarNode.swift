import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SafegramCore

public enum SafegramAlertBarStyle {
    case info
    case warning
    case danger

    var backgroundColor: UIColor {
        switch self {
        case .info:
            return UIColor(red: 0.06, green: 0.56, blue: 0.42, alpha: 0.96)
        case .warning:
            return UIColor(red: 0.85, green: 0.52, blue: 0.08, alpha: 0.96)
        case .danger:
            return UIColor(red: 0.84, green: 0.16, blue: 0.18, alpha: 0.96)
        }
    }
}

public final class SafegramAlertBarNode: ASDisplayNode {
    private let textLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    public var onDismiss: (() -> Void)?

    public init(style: SafegramAlertBarStyle, text: String) {
        super.init()
        self.backgroundColor = style.backgroundColor
        self.cornerRadius = 10.0

        self.textLabel.numberOfLines = 3
        self.textLabel.font = UIFont.systemFont(ofSize: 13.0, weight: .semibold)
        self.textLabel.textColor = .white
        self.textLabel.text = text

        self.closeButton.setTitle("✕", for: .normal)
        self.closeButton.setTitleColor(.white, for: .normal)
        self.closeButton.titleLabel?.font = UIFont.systemFont(ofSize: 14.0, weight: .bold)
    }

    public override func didLoad() {
        super.didLoad()
        self.view.addSubview(self.textLabel)
        self.view.addSubview(self.closeButton)
        self.closeButton.addTarget(self, action: #selector(self.handleCloseTap), for: .touchUpInside)
    }

    @objc private func handleCloseTap() {
        self.onDismiss?()
    }

    public func updateLayout(width: CGFloat) -> CGFloat {
        let padding: CGFloat = 12.0
        let closeSize: CGFloat = 28.0
        let textMaxWidth = max(40.0, width - padding * 3.0 - closeSize)
        let textSize = self.textLabel.sizeThatFits(CGSize(width: textMaxWidth, height: 120.0))
        let height = max(44.0, ceil(textSize.height) + padding * 2.0)

        self.textLabel.frame = CGRect(
            x: padding,
            y: (height - ceil(textSize.height)) * 0.5,
            width: textMaxWidth,
            height: ceil(textSize.height)
        )
        self.closeButton.frame = CGRect(
            x: width - padding - closeSize,
            y: (height - closeSize) * 0.5,
            width: closeSize,
            height: closeSize
        )
        return height
    }
}
