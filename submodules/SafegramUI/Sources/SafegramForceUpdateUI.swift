import Foundation
import UIKit
import SafegramCore

/// The blocking "update required" screen: a window above the app (below the keyboard, which is dismissed first) that
/// cannot be closed. Its button opens the App Store link the admin set. Driven by `SafegramForceUpdate`.
public final class SafegramForceUpdateUI {
    public static let shared = SafegramForceUpdateUI()

    private var window: UIWindow?

    private init() {
    }

    /// AppDelegate's didBecomeActive: apply the last known answer at once, then refresh it from the server.
    public func check() {
        self.apply(SafegramForceUpdate.shared.requiredState())
        SafegramForceUpdate.shared.refresh { [weak self] state in
            self?.apply(state)
        }
    }

    private func apply(_ state: SafegramForceUpdateState?) {
        if let state {
            self.show(state)
        } else {
            self.hide()
        }
    }

    private func show(_ state: SafegramForceUpdateState) {
        if let controller = self.window?.rootViewController as? SafegramForceUpdateViewController {
            controller.update(state: state)
            return
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return
        }
        for existing in scene.windows {
            existing.endEditing(true)
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 100)
        window.rootViewController = SafegramForceUpdateViewController(state: state)
        window.makeKeyAndVisible()
        self.window = window
    }

    private func hide() {
        guard let window = self.window else {
            return
        }
        window.isHidden = true
        window.rootViewController = nil
        self.window = nil
    }
}

private final class SafegramForceUpdateViewController: UIViewController {
    private var state: SafegramForceUpdateState
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let button = UIButton(type: .system)

    init(state: SafegramForceUpdateState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
        self.isModalInPresentation = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground

        // Telegram's blocking update screen, Safegram's way: logo, title and text scroll at the top,
        // the button stays at the bottom.
        if let iconName = SafegramForceUpdateViewController.appIconName(), let icon = UIImage(named: iconName) {
            self.iconView.image = icon
            self.iconView.layer.cornerRadius = 24
            self.iconView.clipsToBounds = true
        } else {
            self.iconView.image = UIImage(systemName: "arrow.down.app.fill")
            self.iconView.tintColor = .systemGreen
        }
        self.iconView.contentMode = .scaleAspectFit

        self.titleLabel.text = SafegramForceUpdate.text(uz: "Safegram'ni yangilang", ru: "Обновите Safegram", en: "Update Safegram")
        self.titleLabel.font = .systemFont(ofSize: 24, weight: .bold)
        self.titleLabel.textColor = .label
        self.titleLabel.textAlignment = .center
        self.titleLabel.numberOfLines = 0

        self.messageLabel.font = .systemFont(ofSize: 16)
        self.messageLabel.textColor = .secondaryLabel
        self.messageLabel.numberOfLines = 0

        self.button.setTitle(SafegramForceUpdate.text(uz: "Yangilash", ru: "Обновить", en: "Update"), for: .normal)
        self.button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        self.button.setTitleColor(.white, for: .normal)
        self.button.backgroundColor = .systemGreen
        self.button.layer.cornerRadius = 12
        self.button.addTarget(self, action: #selector(self.openStore), for: .touchUpInside)
        self.button.translatesAutoresizingMaskIntoConstraints = false

        let iconContainer = UIView()
        iconContainer.addSubview(self.iconView)
        self.iconView.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [iconContainer, self.titleLabel, self.messageLabel])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 16
        stack.setCustomSpacing(28, after: iconContainer)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = UIScrollView()
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        self.view.addSubview(scrollView)
        self.view.addSubview(self.button)

        let guide = self.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            self.iconView.widthAnchor.constraint(equalToConstant: 108),
            self.iconView.heightAnchor.constraint(equalToConstant: 108),
            self.iconView.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
            self.iconView.topAnchor.constraint(equalTo: iconContainer.topAnchor),
            self.iconView.bottomAnchor.constraint(equalTo: iconContainer.bottomAnchor),

            scrollView.topAnchor.constraint(equalTo: guide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: self.button.topAnchor, constant: -16),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 72),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -32),

            self.button.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            self.button.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            self.button.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
            self.button.heightAnchor.constraint(equalToConstant: 50),
        ])

        self.update(state: self.state)
    }

    /// The app icon's asset name from Info.plist (CFBundleIcons), if any.
    private static func appIconName() -> String? {
        guard let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String] else {
            return nil
        }
        return files.last
    }

    func update(state: SafegramForceUpdateState) {
        self.state = state
        self.messageLabel.text = state.message
        // A short text is centered under the title; a longer one (a changelog) reads left-aligned, as Telegram's does.
        self.messageLabel.textAlignment = (state.message.count > 140 || state.message.contains("\n")) ? .natural : .center
        self.button.isEnabled = URL(string: state.storeUrl) != nil && !state.storeUrl.isEmpty
        self.button.alpha = self.button.isEnabled ? 1.0 : 0.5
    }

    @objc private func openStore() {
        guard !self.state.storeUrl.isEmpty, let url = URL(string: self.state.storeUrl) else {
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}
