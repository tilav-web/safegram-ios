import Foundation
import UIKit
import AVFoundation
import SafegramCore

public final class SafegramStoryViewerController: UIViewController {
    private let stories: [SafegramStoryItem]
    private var currentIndex: Int = 0
    private var isPaused: Bool = false
    private var likedStoryIds: Set<String> = []
    private var elapsed: TimeInterval = 0.0
    private var currentDuration: TimeInterval = 5.0
    private var progressTimer: Timer?

    private let mediaContainer = UIView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var imageTask: URLSessionDataTask?

    private let topGradient = CAGradientLayer()
    private let bottomGradient = CAGradientLayer()
    private let progressStack = UIStackView()
    private var progressBars: [UIProgressView] = []

    private let avatarBadge = UILabel()
    private let titleLabel = UILabel()
    private let closeButton = UIButton(type: .system)

    private let captionLabel = UILabel()
    private let ctaButton = UIButton(type: .system)
    private let likeButton = UIButton(type: .system)

    public init(stories: [SafegramStoryItem], initialIndex: Int = 0) {
        self.stories = stories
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
        self.playerLayer?.frame = self.mediaContainer.bounds
        self.topGradient.frame = CGRect(x: 0.0, y: 0.0, width: self.view.bounds.width, height: 150.0)
        self.bottomGradient.frame = CGRect(x: 0.0, y: self.view.bounds.height - 260.0, width: self.view.bounds.width, height: 260.0)
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.stopPlayback()
        NotificationCenter.default.post(name: .safegramStoriesUpdated, object: nil)
    }

    deinit {
        self.stopPlayback()
    }

    private func setupUI() {
        self.mediaContainer.translatesAutoresizingMaskIntoConstraints = false
        self.mediaContainer.backgroundColor = .black
        self.view.addSubview(self.mediaContainer)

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

        self.titleLabel.translatesAutoresizingMaskIntoConstraints = false
        self.titleLabel.textColor = .white
        self.titleLabel.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
        self.view.addSubview(self.titleLabel)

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

            self.titleLabel.centerYAnchor.constraint(equalTo: self.avatarBadge.centerYAnchor),
            self.titleLabel.leadingAnchor.constraint(equalTo: self.avatarBadge.trailingAnchor, constant: 10.0),
            self.titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.closeButton.leadingAnchor, constant: -10.0),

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
        self.player?.pause()
        self.player = nil
        self.playerLayer?.removeFromSuperlayer()
        self.playerLayer = nil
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

        self.titleLabel.text = story.channelTitle.isEmpty ? "Safegram" : story.channelTitle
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
        self.spinner.startAnimating()

        let resolvedMediaUrlString: String
        if story.mediaUrl.hasPrefix("/") {
            resolvedMediaUrlString = "\(SafegramSyncService.defaultBaseUrl)\(story.mediaUrl)"
        } else {
            resolvedMediaUrlString = story.mediaUrl
        }
        if let mediaUrl = URL(string: resolvedMediaUrlString) {
            if story.mediaType.lowercased() == "video" {
                let avPlayer = AVPlayer(url: mediaUrl)
                let layer = AVPlayerLayer(player: avPlayer)
                layer.videoGravity = .resizeAspect
                layer.frame = self.mediaContainer.bounds
                self.mediaContainer.layer.insertSublayer(layer, above: self.imageView.layer)
                self.player = avPlayer
                self.playerLayer = layer
                avPlayer.play()
                self.spinner.stopAnimating()
            } else {
                let task = URLSession.shared.dataTask(with: mediaUrl) { [weak self] data, _, _ in
                    DispatchQueue.main.async {
                        guard let self = self, self.currentIndex == index else { return }
                        self.spinner.stopAnimating()
                        if let data = data, let img = UIImage(data: data) {
                            self.imageView.image = img
                        }
                    }
                }
                self.imageTask = task
                task.resume()
            }
        } else {
            self.spinner.stopAnimating()
        }

        self.progressTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self = self, !self.isPaused else { return }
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
