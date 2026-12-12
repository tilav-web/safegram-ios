import Foundation
import UIKit
import AVFoundation
import SwiftSignalKit
import TelegramCore
import TelegramAudio
import AppBundle
import SafegramCore

/// The author shown for every Safegram service story (strip, viewer), whatever channel the server took it from.
let safegramServiceStoriesAuthorName = "Safegram"

public final class SafegramStoryViewerController: UIViewController {
    private let stories: [SafegramStoryItem]
    private let account: Account?
    /// Telegram's shared audio session (`context.sharedContext.mediaManager.audioSession`). A raw AVPlayer plays
    /// silently under the app's default (ambient) category with the ringer switch on silent, so an unmuted video
    /// pushes a `.play` holder; nil only plays without managing the session.
    private let audioSession: ManagedAudioSession?
    private let audioSessionDisposable = MetaDisposable()
    private var hasAudioSession: Bool = false
    private var audioSessionGeneration: Int = 0
    private var currentIndex: Int = 0
    private var isPaused: Bool = false
    private var isMuted: Bool = false
    private var likedStoryIds: Set<String> = []
    private var elapsed: TimeInterval = 0.0
    private var currentDuration: TimeInterval = 5.0
    private var progressTimer: Foundation.Timer?

    private let mediaContainer = UIView()
    private let textCardBackground = CAGradientLayer()
    private let textOnlyScrollView = UIScrollView()
    private let textOnlyLabel = UILabel()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var imageTask: URLSessionDataTask?
    private let channelMediaDisposable = MetaDisposable()
    private var tempVideoUrl: URL?
    private var playerItemStatusObservation: NSKeyValueObservation?
    private var playerEndObserver: NSObjectProtocol?
    private var isMediaReady: Bool = true

    private let topGradient = CAGradientLayer()
    private let bottomGradient = CAGradientLayer()
    private let progressStack = UIStackView()
    private var progressBars: [UIProgressView] = []

    private let avatarBadge = UILabel()
    private let avatarImageView = UIImageView()
    private let titleLabel = UILabel()
    private let muteButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    private let captionLabel = UILabel()
    private let ctaButton = UIButton(type: .system)
    private let likeButton = UIButton(type: .system)

    public init(stories: [SafegramStoryItem], account: Account? = nil, audioSession: ManagedAudioSession? = nil, initialIndex: Int = 0) {
        self.stories = stories
        self.account = account
        self.audioSession = audioSession
        self.currentIndex = max(0, min(initialIndex, max(0, stories.count - 1)))
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .overFullScreen
        self.modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var prefersStatusBarHidden: Bool {
        return true
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.09, alpha: 1.0)
        self.setupUI()
        self.setupGestures()
        self.showStory(at: self.currentIndex)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.textCardBackground.frame = self.mediaContainer.bounds
        self.playerLayer?.frame = self.mediaContainer.bounds
        self.topGradient.frame = CGRect(x: 0.0, y: 0.0, width: self.view.bounds.width, height: 150.0)
        self.bottomGradient.frame = CGRect(x: 0.0, y: self.view.bounds.height - 260.0, width: self.view.bounds.width, height: 260.0)
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.stopPlayback()
        self.releaseAudioSession()
        NotificationCenter.default.post(name: .safegramStoriesUpdated, object: nil)
    }

    deinit {
        self.stopPlayback()
        self.audioSessionDisposable.dispose()
    }

    /// Takes Telegram's audio session for playback (`.playback` category: audible with the ringer switch on silent).
    /// Held across stories while the viewer is open and the sound is on; released when muted or closed.
    private func acquireAudioSessionIfNeeded() {
        guard !self.isMuted, !self.hasAudioSession, let audioSession = self.audioSession else {
            return
        }
        self.hasAudioSession = true
        self.audioSessionGeneration += 1
        let generation = self.audioSessionGeneration
        self.audioSessionDisposable.set(audioSession.push(audioSessionType: .play(mixWithOthers: false), activate: { [weak self] _ in
            Queue.mainQueue().async {
                guard let self, self.hasAudioSession, self.audioSessionGeneration == generation, let player = self.player else {
                    return
                }
                // Re-apply after the category change, so a player started before the activation is heard.
                player.isMuted = self.isMuted
                if !self.isPaused {
                    player.play()
                }
            }
        }, deactivate: { [weak self] _ in
            Queue.mainQueue().async {
                // Another holder took the session: push again on the next unmuted video.
                guard let self, self.audioSessionGeneration == generation else {
                    return
                }
                self.hasAudioSession = false
            }
            return .complete()
        }))
    }

    private func releaseAudioSession() {
        self.hasAudioSession = false
        self.audioSessionGeneration += 1
        self.audioSessionDisposable.set(nil)
    }

    private func setupUI() {
        self.mediaContainer.translatesAutoresizingMaskIntoConstraints = false
        self.mediaContainer.backgroundColor = .black
        self.view.addSubview(self.mediaContainer)

        self.textCardBackground.colors = [
            UIColor(red: 0.04, green: 0.18, blue: 0.14, alpha: 1.0).cgColor,
            UIColor(red: 0.05, green: 0.30, blue: 0.23, alpha: 1.0).cgColor,
            UIColor(red: 0.02, green: 0.37, blue: 0.27, alpha: 1.0).cgColor
        ]
        self.textCardBackground.startPoint = CGPoint(x: 0.0, y: 0.0)
        self.textCardBackground.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.textCardBackground.isHidden = true
        self.mediaContainer.layer.addSublayer(self.textCardBackground)

        self.textOnlyScrollView.translatesAutoresizingMaskIntoConstraints = false
        self.textOnlyScrollView.isHidden = true
        self.textOnlyScrollView.showsVerticalScrollIndicator = false
        self.mediaContainer.addSubview(self.textOnlyScrollView)

        self.textOnlyLabel.translatesAutoresizingMaskIntoConstraints = false
        self.textOnlyLabel.textColor = .white
        self.textOnlyLabel.font = UIFont.systemFont(ofSize: 18.0, weight: .semibold)
        self.textOnlyLabel.textAlignment = .center
        self.textOnlyLabel.numberOfLines = 0
        self.textOnlyScrollView.addSubview(self.textOnlyLabel)

        self.imageView.translatesAutoresizingMaskIntoConstraints = false
        self.imageView.contentMode = .scaleAspectFit
        self.imageView.clipsToBounds = true
        self.mediaContainer.addSubview(self.imageView)

        self.spinner.translatesAutoresizingMaskIntoConstraints = false
        self.spinner.color = UIColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 1.0)
        self.mediaContainer.addSubview(self.spinner)

        self.topGradient.colors = [UIColor.black.withAlphaComponent(0.75).cgColor, UIColor.clear.cgColor]
        self.view.layer.addSublayer(self.topGradient)

        self.bottomGradient.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.88).cgColor]
        self.view.layer.addSublayer(self.bottomGradient)

        self.progressStack.translatesAutoresizingMaskIntoConstraints = false
        self.progressStack.axis = .horizontal
        self.progressStack.spacing = 4.0
        self.progressStack.distribution = .fillEqually
        self.view.addSubview(self.progressStack)

        for _ in self.stories {
            let bar = UIProgressView(progressViewStyle: .bar)
            bar.trackTintColor = UIColor.white.withAlphaComponent(0.28)
            bar.progressTintColor = UIColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 1.0)
            bar.layer.cornerRadius = 1.5
            bar.clipsToBounds = true
            self.progressStack.addArrangedSubview(bar)
            self.progressBars.append(bar)
        }

        self.avatarBadge.translatesAutoresizingMaskIntoConstraints = false
        self.avatarBadge.backgroundColor = UIColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 1.0)
        self.avatarBadge.textColor = .white
        self.avatarBadge.font = UIFont.systemFont(ofSize: 16.0, weight: .bold)
        self.avatarBadge.textAlignment = .center
        self.avatarBadge.text = "S"
        self.avatarBadge.layer.cornerRadius = 18.0
        self.avatarBadge.clipsToBounds = true
        self.view.addSubview(self.avatarBadge)

        // The 888000 chat's avatar (AvatarNode's `.safegramServiceIcon`); the "S" badge stays under it as a fallback.
        self.avatarImageView.translatesAutoresizingMaskIntoConstraints = false
        self.avatarImageView.image = UIImage(bundleImageName: "Safegram/ServiceAvatar")
        self.avatarImageView.contentMode = .scaleAspectFill
        self.avatarImageView.layer.cornerRadius = 18.0
        self.avatarImageView.clipsToBounds = true
        self.avatarImageView.isHidden = self.avatarImageView.image == nil
        self.view.addSubview(self.avatarImageView)

        self.titleLabel.translatesAutoresizingMaskIntoConstraints = false
        self.titleLabel.textColor = .white
        self.titleLabel.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
        self.view.addSubview(self.titleLabel)

        self.muteButton.translatesAutoresizingMaskIntoConstraints = false
        self.muteButton.tintColor = .white
        self.muteButton.isHidden = true
        self.muteButton.addTarget(self, action: #selector(self.muteTapped), for: .touchUpInside)
        self.view.addSubview(self.muteButton)

        self.closeButton.translatesAutoresizingMaskIntoConstraints = false
        self.closeButton.setTitle("✕", for: .normal)
        self.closeButton.setTitleColor(.white, for: .normal)
        self.closeButton.titleLabel?.font = UIFont.systemFont(ofSize: 20.0, weight: .semibold)
        self.closeButton.addTarget(self, action: #selector(self.closeTapped), for: .touchUpInside)
        self.view.addSubview(self.closeButton)

        self.captionLabel.translatesAutoresizingMaskIntoConstraints = false
        self.captionLabel.textColor = .white
        self.captionLabel.font = UIFont.systemFont(ofSize: 15.0, weight: .regular)
        self.captionLabel.numberOfLines = 4
        self.view.addSubview(self.captionLabel)

        var ctaConfig = UIButton.Configuration.filled()
        ctaConfig.baseBackgroundColor = UIColor(red: 0.06, green: 0.73, blue: 0.51, alpha: 1.0)
        ctaConfig.baseForegroundColor = .white
        ctaConfig.cornerStyle = .capsule
        ctaConfig.contentInsets = NSDirectionalEdgeInsets(top: 10.0, leading: 20.0, bottom: 10.0, trailing: 20.0)
        self.ctaButton.configuration = ctaConfig
        self.ctaButton.translatesAutoresizingMaskIntoConstraints = false
        self.ctaButton.addTarget(self, action: #selector(self.ctaTapped), for: .touchUpInside)
        self.view.addSubview(self.ctaButton)

        self.likeButton.translatesAutoresizingMaskIntoConstraints = false
        self.likeButton.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        self.likeButton.setTitleColor(.white, for: .normal)
        self.likeButton.titleLabel?.font = UIFont.systemFont(ofSize: 20.0)
        self.likeButton.layer.cornerRadius = 22.0
        self.likeButton.addTarget(self, action: #selector(self.likeTapped), for: .touchUpInside)
        self.view.addSubview(self.likeButton)

        let safe = self.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            self.mediaContainer.topAnchor.constraint(equalTo: self.view.topAnchor),
            self.mediaContainer.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            self.mediaContainer.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.mediaContainer.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),

            self.imageView.topAnchor.constraint(equalTo: self.mediaContainer.topAnchor),
            self.imageView.bottomAnchor.constraint(equalTo: self.mediaContainer.bottomAnchor),
            self.imageView.leadingAnchor.constraint(equalTo: self.mediaContainer.leadingAnchor),
            self.imageView.trailingAnchor.constraint(equalTo: self.mediaContainer.trailingAnchor),

            self.textOnlyScrollView.topAnchor.constraint(equalTo: safe.topAnchor, constant: 86.0),
            self.textOnlyScrollView.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -90.0),
            self.textOnlyScrollView.leadingAnchor.constraint(equalTo: self.mediaContainer.leadingAnchor, constant: 24.0),
            self.textOnlyScrollView.trailingAnchor.constraint(equalTo: self.mediaContainer.trailingAnchor, constant: -24.0),

            self.textOnlyLabel.topAnchor.constraint(equalTo: self.textOnlyScrollView.contentLayoutGuide.topAnchor, constant: 20.0),
            self.textOnlyLabel.bottomAnchor.constraint(equalTo: self.textOnlyScrollView.contentLayoutGuide.bottomAnchor, constant: -20.0),
            self.textOnlyLabel.leadingAnchor.constraint(equalTo: self.textOnlyScrollView.frameLayoutGuide.leadingAnchor),
            self.textOnlyLabel.trailingAnchor.constraint(equalTo: self.textOnlyScrollView.frameLayoutGuide.trailingAnchor),

            self.spinner.centerXAnchor.constraint(equalTo: self.mediaContainer.centerXAnchor),
            self.spinner.centerYAnchor.constraint(equalTo: self.mediaContainer.centerYAnchor),

            self.progressStack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 10.0),
            self.progressStack.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 12.0),
            self.progressStack.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -12.0),
            self.progressStack.heightAnchor.constraint(equalToConstant: 3.0),

            self.avatarBadge.topAnchor.constraint(equalTo: self.progressStack.bottomAnchor, constant: 12.0),
            self.avatarBadge.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 14.0),
            self.avatarBadge.widthAnchor.constraint(equalToConstant: 36.0),
            self.avatarBadge.heightAnchor.constraint(equalToConstant: 36.0),

            self.avatarImageView.topAnchor.constraint(equalTo: self.avatarBadge.topAnchor),
            self.avatarImageView.bottomAnchor.constraint(equalTo: self.avatarBadge.bottomAnchor),
            self.avatarImageView.leadingAnchor.constraint(equalTo: self.avatarBadge.leadingAnchor),
            self.avatarImageView.trailingAnchor.constraint(equalTo: self.avatarBadge.trailingAnchor),

            self.titleLabel.centerYAnchor.constraint(equalTo: self.avatarBadge.centerYAnchor),
            self.titleLabel.leadingAnchor.constraint(equalTo: self.avatarBadge.trailingAnchor, constant: 10.0),
            self.titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.muteButton.leadingAnchor, constant: -8.0),

            self.muteButton.centerYAnchor.constraint(equalTo: self.avatarBadge.centerYAnchor),
            self.muteButton.trailingAnchor.constraint(equalTo: self.closeButton.leadingAnchor, constant: -4.0),
            self.muteButton.widthAnchor.constraint(equalToConstant: 36.0),
            self.muteButton.heightAnchor.constraint(equalToConstant: 36.0),

            self.closeButton.centerYAnchor.constraint(equalTo: self.avatarBadge.centerYAnchor),
            self.closeButton.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -12.0),
            self.closeButton.widthAnchor.constraint(equalToConstant: 40.0),
            self.closeButton.heightAnchor.constraint(equalToConstant: 40.0),

            self.likeButton.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -16.0),
            self.likeButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -18.0),
            self.likeButton.widthAnchor.constraint(equalToConstant: 44.0),
            self.likeButton.heightAnchor.constraint(equalToConstant: 44.0),

            self.ctaButton.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 16.0),
            self.ctaButton.trailingAnchor.constraint(lessThanOrEqualTo: self.likeButton.leadingAnchor, constant: -12.0),
            self.ctaButton.centerYAnchor.constraint(equalTo: self.likeButton.centerYAnchor),
            self.ctaButton.heightAnchor.constraint(equalToConstant: 44.0),

            self.captionLabel.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 16.0),
            self.captionLabel.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -16.0),
            self.captionLabel.bottomAnchor.constraint(equalTo: self.likeButton.topAnchor, constant: -14.0)
        ])
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(self.handleTap(_:)))
        tap.cancelsTouchesInView = false
        self.mediaContainer.addGestureRecognizer(tap)

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(self.handleHold(_:)))
        hold.minimumPressDuration = 0.2
        self.mediaContainer.addGestureRecognizer(hold)

        let swipeDown = UISwipeGestureRecognizer(target: self, action: #selector(self.closeTapped))
        swipeDown.direction = .down
        self.view.addGestureRecognizer(swipeDown)
    }

    private func stopPlayback() {
        self.progressTimer?.invalidate()
        self.progressTimer = nil
        self.imageTask?.cancel()
        self.imageTask = nil
        self.channelMediaDisposable.set(nil)
        self.playerItemStatusObservation?.invalidate()
        self.playerItemStatusObservation = nil
        if let observer = self.playerEndObserver {
            NotificationCenter.default.removeObserver(observer)
            self.playerEndObserver = nil
        }
        self.isMediaReady = true
        self.player?.pause()
        self.player = nil
        self.playerLayer?.removeFromSuperlayer()
        self.playerLayer = nil
        if let tempUrl = self.tempVideoUrl {
            try? FileManager.default.removeItem(at: tempUrl)
            self.tempVideoUrl = nil
        }
    }

    private func showTextFallback(for story: SafegramStoryItem) {
        self.spinner.stopAnimating()
        self.muteButton.isHidden = true
        self.imageView.isHidden = true
        self.captionLabel.isHidden = true
        self.textCardBackground.isHidden = false
        self.textOnlyScrollView.isHidden = false
        let text = (story.caption?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? story.caption!
            : safegramServiceStoriesAuthorName
        self.textOnlyLabel.text = text
    }

    private func playVideo(url: URL) {
        self.textCardBackground.isHidden = true
        self.textOnlyScrollView.isHidden = true
        self.imageView.isHidden = true
        let item = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.isMuted = self.isMuted
        self.isMediaReady = false
        let storyIndex = self.currentIndex
        self.playerItemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let duration = observedItem.duration.seconds
            DispatchQueue.main.async {
                guard let self = self, self.currentIndex == storyIndex else { return }
                switch status {
                case .readyToPlay:
                    if duration.isFinite && duration > 0.0 {
                        self.currentDuration = duration
                    }
                    self.isMediaReady = true
                case .failed:
                    self.player?.pause()
                    self.playerLayer?.removeFromSuperlayer()
                    self.playerLayer = nil
                    self.isMediaReady = true
                    if storyIndex < self.stories.count {
                        self.showTextFallback(for: self.stories[storyIndex])
                    }
                default:
                    break
                }
            }
        }
        // If the item never leaves .unknown (stalled network, broken file), don't freeze the story forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self, weak item] in
            guard let self = self, let item = item, self.currentIndex == storyIndex, self.player?.currentItem === item, !self.isMediaReady else { return }
            self.isMediaReady = true
            if item.status != .readyToPlay {
                self.player?.pause()
                self.playerLayer?.removeFromSuperlayer()
                self.playerLayer = nil
                if storyIndex < self.stories.count {
                    self.showTextFallback(for: self.stories[storyIndex])
                }
            }
        }
        self.playerEndObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            guard let self = self, self.currentIndex == storyIndex else { return }
            self.elapsed = max(self.elapsed, self.currentDuration)
        }
        let layer = AVPlayerLayer(player: avPlayer)
        layer.videoGravity = .resizeAspect
        layer.frame = self.mediaContainer.bounds
        self.mediaContainer.layer.insertSublayer(layer, above: self.imageView.layer)
        self.player = avPlayer
        self.playerLayer = layer
        self.muteButton.isHidden = false
        self.updateMuteButton()
        self.acquireAudioSessionIfNeeded()
        avPlayer.play()
        self.spinner.stopAnimating()
    }

    private func updateMuteButton() {
        let symbol = self.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
        let config = UIImage.SymbolConfiguration(pointSize: 16.0, weight: .semibold)
        self.muteButton.setImage(UIImage(systemName: symbol, withConfiguration: config), for: .normal)
    }

    @objc private func muteTapped() {
        self.isMuted.toggle()
        self.player?.isMuted = self.isMuted
        self.updateMuteButton()
        if self.isMuted {
            // Let other apps' audio resume while the stories are muted.
            self.releaseAudioSession()
        } else if self.player != nil {
            self.acquireAudioSessionIfNeeded()
        }
    }

    private func showStory(at index: Int) {
        guard index >= 0 && index < self.stories.count else {
            self.dismiss(animated: true, completion: nil)
            return
        }
        self.stopPlayback()
        self.currentIndex = index
        let story = self.stories[index]

        for (i, bar) in self.progressBars.enumerated() {
            bar.progress = i < index ? 1.0 : 0.0
        }

        // Not the source channel's title (`channelTitle`, e.g. the Telegram channel the post came from).
        self.titleLabel.text = safegramServiceStoriesAuthorName
        self.captionLabel.text = story.caption
        self.captionLabel.isHidden = (story.caption ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let hasAction = !(story.actionUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        self.ctaButton.isHidden = !hasAction
        let fallbackCta = SafegramConfig.tr(uz: "Batafsil", ru: "Подробнее", en: "Learn More")
        let ctaLabel = (story.actionText?.isEmpty == false) ? story.actionText! : fallbackCta
        if var cfg = self.ctaButton.configuration {
            var titleAttr = AttributedString(ctaLabel)
            titleAttr.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
            cfg.attributedTitle = titleAttr
            self.ctaButton.configuration = cfg
        } else {
            self.ctaButton.setTitle(ctaLabel, for: .normal)
        }

        self.updateLikeButton(for: story)

        SafegramConfig.shared.markStoryViewed(id: story.id)
        SafegramSyncService.shared.recordStoryEvent(storyId: story.id, action: "view")

        self.currentDuration = TimeInterval(max(5, story.durationSeconds))
        self.elapsed = 0.0
        self.imageView.image = nil
        self.imageView.isHidden = false
        self.textCardBackground.isHidden = true
        self.textOnlyScrollView.isHidden = true
        self.muteButton.isHidden = true
        self.spinner.startAnimating()

        let trimmedMediaUrl = story.mediaUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let isTextOnly = story.mediaType.lowercased() == "text"
        let hasDirectTelegramChannel = !isTextOnly && trimmedMediaUrl.isEmpty && !(story.channelUsername ?? "").isEmpty && (story.telegramMessageId ?? 0) > 0

        if isTextOnly {
            self.showTextFallback(for: story)
        } else if hasDirectTelegramChannel, let account = self.account, let chUsername = story.channelUsername, let tgMsgId = story.telegramMessageId {
            self.channelMediaDisposable.set((safegramFetchChannelStoryMedia(account: account, channelUsername: chUsername, messageId: Int32(tgMsgId))
            |> deliverOnMainQueue).start(next: { [weak self] result in
                guard let self, self.currentIndex == index else {
                    // Story changed or viewer closed before the export arrived: drop the exported temp file.
                    if let staleVideoPath = result?.videoPath {
                        try? FileManager.default.removeItem(atPath: staleVideoPath)
                    }
                    return
                }
                guard let result = result else {
                    self.showTextFallback(for: story)
                    return
                }
                if let videoPath = result.videoPath {
                    let tempUrl = URL(fileURLWithPath: videoPath)
                    self.tempVideoUrl = tempUrl
                    self.playVideo(url: tempUrl)
                } else {
                    self.spinner.stopAnimating()
                    if let imageData = result.imageData, let img = UIImage(data: imageData) {
                        self.imageView.image = img
                    } else {
                        self.showTextFallback(for: story)
                    }
                }
            }))
        } else if !trimmedMediaUrl.isEmpty {
            let resolvedMediaUrlString = trimmedMediaUrl.hasPrefix("/")
                ? "\(SafegramSyncService.defaultBaseUrl)\(trimmedMediaUrl)"
                : trimmedMediaUrl
            if let mediaUrl = URL(string: resolvedMediaUrlString) {
                if story.mediaType.lowercased() == "video" {
                    self.playVideo(url: mediaUrl)
                } else {
                    let task = URLSession.shared.dataTask(with: mediaUrl) { [weak self] data, _, _ in
                        DispatchQueue.main.async {
                            guard let self = self, self.currentIndex == index else { return }
                            self.spinner.stopAnimating()
                            if let data = data, let img = UIImage(data: data) {
                                self.imageView.image = img
                            } else {
                                self.showTextFallback(for: story)
                            }
                        }
                    }
                    self.imageTask = task
                    task.resume()
                }
            } else {
                self.showTextFallback(for: story)
            }
        } else {
            self.showTextFallback(for: story)
        }

        self.progressTimer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self = self, !self.isPaused, self.isMediaReady else { return }
            self.elapsed += 0.05
            let fraction = min(1.0, Float(self.elapsed / self.currentDuration))
            if self.currentIndex < self.progressBars.count {
                self.progressBars[self.currentIndex].progress = fraction
            }
            if self.elapsed >= self.currentDuration {
                self.showStory(at: self.currentIndex + 1)
            }
        }
    }

    private func updateLikeButton(for story: SafegramStoryItem) {
        let isLiked = self.likedStoryIds.contains(story.id)
        let symbolName = isLiked ? "heart.fill" : "heart"
        let config = UIImage.SymbolConfiguration(pointSize: 18.0, weight: .semibold)
        self.likeButton.setImage(UIImage(systemName: symbolName, withConfiguration: config), for: .normal)
        self.likeButton.tintColor = isLiked ? UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1.0) : .white
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let loc = gesture.location(in: self.view)
        if loc.x < self.view.bounds.width * 0.3 {
            if self.currentIndex > 0 {
                self.showStory(at: self.currentIndex - 1)
            } else {
                self.showStory(at: 0)
            }
        } else {
            self.showStory(at: self.currentIndex + 1)
        }
    }

    @objc private func handleHold(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            self.isPaused = true
            self.player?.pause()
        } else if gesture.state == .ended || gesture.state == .cancelled {
            self.isPaused = false
            self.player?.play()
        }
    }

    @objc private func ctaTapped() {
        guard self.currentIndex < self.stories.count else { return }
        let story = self.stories[self.currentIndex]
        SafegramSyncService.shared.recordStoryEvent(storyId: story.id, action: "click")
        if let raw = story.actionUrl, let url = URL(string: raw) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    @objc private func likeTapped() {
        guard self.currentIndex < self.stories.count else { return }
        let story = self.stories[self.currentIndex]
        let nowLiked: Bool
        if self.likedStoryIds.contains(story.id) {
            self.likedStoryIds.remove(story.id)
            nowLiked = false
        } else {
            self.likedStoryIds.insert(story.id)
            nowLiked = true
        }
        self.updateLikeButton(for: story)
        SafegramSyncService.shared.recordStoryEvent(storyId: story.id, action: "like", liked: nowLiked)
    }

    @objc private func closeTapped() {
        self.dismiss(animated: true, completion: nil)
    }
}
