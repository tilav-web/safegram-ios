import Foundation
import UIKit
import Display
import TelegramCore
import AccountContext
import TelegramAudio
import SafegramCore

// The Safegram service chat's (888000) stories outside the chat list's story strip: the ring on its avatar (chat
// list row, chat title, profile) opens the active stories, and its profile lists the stories of the last 30 days.

/// The controller to present a modal on: the top of the presented chain of `source`'s window, else of the app's
/// main window.
private func safegramTopPresenter(source: UIViewController?, context: AccountContext) -> UIViewController? {
    var root: UIViewController? = source?.view.window?.rootViewController
    if root == nil, let mainController = context.sharedContext.mainWindow?.viewController as? UIViewController {
        root = mainController.view.window?.rootViewController ?? mainController
    }
    if root == nil {
        root = source
    }
    guard var presenter = root else {
        return nil
    }
    while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
        presenter = presented
    }
    return presenter
}

/// Opens the active Safegram stories at the first one not viewed yet (Android: `getFirstUnreadIndex`). Returns false,
/// and opens nothing, when there are none.
@discardableResult
public func presentSafegramServiceStories(context: AccountContext, from source: UIViewController?) -> Bool {
    let stories = SafegramSyncService.shared.getUnexpiredActiveStories()
    guard !stories.isEmpty, let presenter = safegramTopPresenter(source: source, context: context) else {
        return false
    }
    let viewer = SafegramStoryViewerController(
        stories: stories,
        account: context.account,
        audioSession: context.sharedContext.mediaManager.audioSession,
        initialIndex: SafegramSyncService.shared.firstUnseenStoryIndex(in: stories)
    )
    presenter.present(viewer, animated: true, completion: nil)
    return true
}

/// Opens the list of the service chat's stories of the last 30 days (`GET /api/safegram/stories/history`).
public func presentSafegramStoryHistory(context: AccountContext, from source: UIViewController? = nil) {
    guard let presenter = safegramTopPresenter(source: source, context: context) else {
        return
    }
    let controller = SafegramStoryHistoryController(account: context.account, audioSession: context.sharedContext.mediaManager.audioSession)
    let navigationController = UINavigationController(rootViewController: controller)
    navigationController.modalPresentationStyle = .pageSheet
    presenter.present(navigationController, animated: true, completion: nil)
}

final class SafegramStoryHistoryController: UITableViewController {
    private static let pageSize = 30
    private static let cellId = "SafegramStoryHistoryCell"

    private let account: Account
    private let audioSession: ManagedAudioSession
    private var stories: [SafegramStoryItem] = []
    private var isLoading = false
    private var hasMore = true
    private var didFail = false
    private var storiesObserver: NSObjectProtocol?

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    init(account: Account, audioSession: ManagedAudioSession) {
        self.account = account
        self.audioSession = audioSession
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let storiesObserver = self.storiesObserver {
            NotificationCenter.default.removeObserver(storiesObserver)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = SafegramConfig.tr(uz: "Hikoyalar", ru: "Истории", en: "Stories")
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(self.closePressed))
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: SafegramStoryHistoryController.cellId)
        self.tableView.rowHeight = UITableView.automaticDimension
        self.tableView.estimatedRowHeight = 64.0

        // The viewer posts this when it closes: refresh the viewed marks.
        self.storiesObserver = NotificationCenter.default.addObserver(forName: .safegramStoriesUpdated, object: nil, queue: .main) { [weak self] _ in
            self?.tableView.reloadData()
        }

        self.loadNextPage()
    }

    @objc private func closePressed() {
        self.dismiss(animated: true, completion: nil)
    }

    private func loadNextPage() {
        guard !self.isLoading, self.hasMore else {
            return
        }
        self.isLoading = true
        self.didFail = false
        self.updateBackgroundView()
        let offset = self.stories.count
        SafegramSyncService.shared.fetchStoryHistory(offset: offset, limit: SafegramStoryHistoryController.pageSize) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else {
                    return
                }
                self.isLoading = false
                if let result = result {
                    let knownIds = Set(self.stories.map(\.id))
                    self.stories.append(contentsOf: result.filter { !knownIds.contains($0.id) })
                    self.hasMore = result.count >= SafegramStoryHistoryController.pageSize
                } else {
                    self.didFail = true
                    if self.stories.isEmpty {
                        // Offline: show what the last sync cached rather than nothing.
                        self.stories = SafegramSyncService.shared.getActiveStories().reversed()
                    }
                    self.hasMore = false
                }
                self.updateBackgroundView()
                self.tableView.reloadData()
            }
        }
    }

    private func updateBackgroundView() {
        guard self.stories.isEmpty else {
            self.tableView.backgroundView = nil
            return
        }
        if self.isLoading {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            self.tableView.backgroundView = spinner
            return
        }
        let label = UILabel()
        label.textAlignment = .center
        label.numberOfLines = 0
        label.textColor = .secondaryLabel
        label.font = UIFont.systemFont(ofSize: 16.0)
        if self.didFail {
            label.text = SafegramConfig.tr(uz: "Hikoyalarni yuklab bo'lmadi", ru: "Не удалось загрузить истории", en: "Could not load stories")
        } else {
            label.text = SafegramConfig.tr(uz: "Hozircha hikoyalar yo'q", ru: "Историй пока нет", en: "No stories yet")
        }
        self.tableView.backgroundView = label
    }

    private func storyTitle(_ story: SafegramStoryItem) -> String {
        if let caption = story.caption?.trimmingCharacters(in: .whitespacesAndNewlines), !caption.isEmpty {
            let firstLine = caption.components(separatedBy: .newlines).first ?? caption
            return firstLine
        }
        switch story.mediaType {
        case "video":
            return SafegramConfig.tr(uz: "Video", ru: "Видео", en: "Video")
        case "text":
            return SafegramConfig.tr(uz: "Matn", ru: "Текст", en: "Text")
        default:
            return SafegramConfig.tr(uz: "Rasm", ru: "Фото", en: "Photo")
        }
    }

    private func storySubtitle(_ story: SafegramStoryItem) -> String {
        var parts: [String] = []
        if let date = SafegramSyncService.parseServerDate(story.createdAt) {
            parts.append(self.dateFormatter.string(from: date))
        }
        if let expiresAt = SafegramSyncService.parseServerDate(story.expiresAt), expiresAt > Date() {
            parts.append(SafegramConfig.tr(uz: "faol", ru: "активна", en: "active"))
        }
        if SafegramConfig.shared.isStoryViewed(id: story.id) {
            parts.append(SafegramConfig.tr(uz: "ko'rilgan", ru: "просмотрена", en: "viewed"))
        }
        return parts.joined(separator: " • ")
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.stories.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: SafegramStoryHistoryController.cellId, for: indexPath)
        let story = self.stories[indexPath.row]
        let isViewed = SafegramConfig.shared.isStoryViewed(id: story.id)

        var content = UIListContentConfiguration.subtitleCell()
        content.text = self.storyTitle(story)
        content.textProperties.numberOfLines = 2
        content.secondaryText = self.storySubtitle(story)
        content.secondaryTextProperties.color = .secondaryLabel
        let symbolName: String
        switch story.mediaType {
        case "video":
            symbolName = "play.circle.fill"
        case "text":
            symbolName = "text.bubble.fill"
        default:
            symbolName = "photo.circle.fill"
        }
        content.image = UIImage(systemName: symbolName)
        // Unviewed: Safegram's green, as the coloured story ring; viewed: grey.
        content.imageProperties.tintColor = isViewed ? .systemGray : UIColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 1.0)
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        if indexPath.row >= self.stories.count - 5 {
            self.loadNextPage()
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < self.stories.count else {
            return
        }
        let viewer = SafegramStoryViewerController(stories: [self.stories[indexPath.row]], account: self.account, audioSession: self.audioSession)
        self.present(viewer, animated: true, completion: nil)
    }
}
