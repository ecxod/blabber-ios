import UIKit
import AVFoundation

/// In-chat presentation of files already managed by DownloadStore.
final class AttachmentContentView: UIView, AVAudioPlayerDelegate {
    var onDownload: (() -> Void)?;
    private let imageView = UIImageView();
    private let videoPlay = UIImageView(image: BlabberIconStyle.image(systemName: "play.circle.fill"));
    private let filename = UILabel();
    private let details = UILabel();
    private let actionButton = UIButton(type: .system);
    private let waveform = AttachmentWaveformView();
    private let spinner = UIActivityIndicatorView(style: .medium);
    private let body = UIStackView();
    private var itemID: Int?;
    private var fileURL: URL?;
    private var kind: AttachmentMediaKind = .file;
    private var previewOperation: Operation?;
    private var previewToken = UUID();
    private var duration: TimeInterval = 0;
    private var player: AVAudioPlayer?;
    private var playbackTimer: Timer?;
    private var downloading = false;
    private var generating = false;
    private var ownsAudioSession = false;
    private var presentation: UIView?;

    override init(frame: CGRect) {
        super.init(frame: frame);
        translatesAutoresizingMaskIntoConstraints = false;
        backgroundColor = .clear;
        body.translatesAutoresizingMaskIntoConstraints = false;
        body.axis = .vertical;
        body.spacing = 6;
        addSubview(body);
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            body.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            body.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            body.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        ]);
        filename.font = .preferredFont(forTextStyle: .subheadline);
        filename.numberOfLines = 1;
        filename.lineBreakMode = .byTruncatingMiddle;
        details.font = .preferredFont(forTextStyle: .caption1);
        details.textColor = .secondaryLabel;
        details.numberOfLines = 1;
        imageView.contentMode = .scaleAspectFill;
        imageView.setContentHuggingPriority(.defaultLow, for: .vertical);
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical);
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal);
        imageView.clipsToBounds = true;
        imageView.layer.cornerRadius = 8;
        imageView.translatesAutoresizingMaskIntoConstraints = false;
        let aspect = imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: 0.70);
        aspect.priority = .defaultHigh;
        NSLayoutConstraint.activate([
            imageView.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
            imageView.heightAnchor.constraint(lessThanOrEqualToConstant: 280), aspect
        ]);
        waveform.translatesAutoresizingMaskIntoConstraints = false;
        waveform.heightAnchor.constraint(equalToConstant: 44).isActive = true;
        videoPlay.translatesAutoresizingMaskIntoConstraints = false;
        NSLayoutConstraint.activate([
            videoPlay.widthAnchor.constraint(equalToConstant: 56),
            videoPlay.heightAnchor.constraint(equalToConstant: 56)
        ]);
        imageView.accessibilityIdentifier = "attachmentMediaThumbnail";
        imageView.isAccessibilityElement = true;
        videoPlay.tintColor = .white;
        videoPlay.layer.shadowColor = UIColor.black.cgColor;
        videoPlay.layer.shadowOpacity = 0.6;
        videoPlay.layer.shadowRadius = 4;
        videoPlay.layer.shadowOffset = .zero;
        videoPlay.contentMode = .scaleAspectFit;
        videoPlay.isAccessibilityElement = false;
        actionButton.translatesAutoresizingMaskIntoConstraints = false;
        BlabberIconStyle.configure(actionButton, pointSize: 32);
        actionButton.accessibilityIdentifier = "attachmentAudioPlayPause";
        actionButton.addTarget(self, action: #selector(toggleAudio), for: .touchUpInside);
        NSLayoutConstraint.activate([
            actionButton.widthAnchor.constraint(equalToConstant: 56),
            actionButton.heightAnchor.constraint(equalToConstant: 56)
        ]);
        waveform.accessibilityIdentifier = "attachmentAudioWaveform";
        waveform.addTarget(self, action: #selector(toggleAudio), for: .touchUpInside);
        spinner.translatesAutoresizingMaskIntoConstraints = false;
        spinner.hidesWhenStopped = true;
        addSubview(spinner);
        NSLayoutConstraint.activate([spinner.centerXAnchor.constraint(equalTo: centerXAnchor), spinner.centerYAnchor.constraint(equalTo: centerYAnchor)]);
        NotificationCenter.default.addObserver(self, selector: #selector(otherAudioWillPlay(_:)), name: .blabberAudioWillBegin, object: nil);
        NotificationCenter.default.addObserver(self, selector: #selector(audioInterrupted(_:)), name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance());
    }
    required init?(coder: NSCoder) { return nil }
    deinit {
        previewOperation?.cancel();
        playbackTimer?.invalidate();
        player?.stop();
        NotificationCenter.default.removeObserver(self);
    }

    func prepareForReuse() {
        previewOperation?.cancel();
        previewOperation = nil;
        previewToken = UUID();
        stopAudio();
        fileURL = nil;
        itemID = nil;
        imageView.image = nil;
        waveform.samples = [];
        downloading = false;
        generating = false;
        updateSpinner();
    }

    func set(item: ConversationEntry, url: String, appendix: ChatAttachmentAppendix) {
        let local = DownloadStore.instance.url(for: "\(item.id)");
        let name = appendix.filename ?? local?.lastPathComponent ?? URL(string: url)?.lastPathComponent ?? "";
        let newKind = AttachmentMediaKind.detect(mimeType: appendix.mimetype, filename: name);
        let displayName = name.isEmpty ? NSLocalizedString("Unknown file", comment: "unknown file label") : name;
        let size = local.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? appendix.filesize;
        let fileDetails = size.map { ByteCountFormatter.string(fromByteCount: Int64(max(0, $0)), countStyle: .file) } ?? "";
        filename.text = displayName;
        details.text = fileDetails;
        guard itemID != item.id || fileURL != local || kind != newKind else {
            updatePlaybackDisplay();
            return;
        };
        prepareForReuse();
        filename.text = displayName;
        details.text = fileDetails;
        itemID = item.id;
        fileURL = local;
        kind = newKind;
        duration = 0;
        rebuildPresentation();
        guard let local = local, kind != .file else { return };
        generating = true;
        updateSpinner();
        let token = previewToken;
        previewOperation = AttachmentPreviewLoader.shared.load(url: local, kind: kind) { [weak self] preview in
            guard let self = self, self.previewToken == token, self.fileURL == local else { return };
            self.generating = false;
            self.updateSpinner();
            if let image = preview?.image { self.imageView.image = UIImage(cgImage: image) };
            self.duration = preview?.duration ?? 0;
            self.waveform.samples = preview?.waveform ?? [];
            self.updatePlaybackDisplay();
        };
    }

    private func rebuildPresentation() {
        for view in body.arrangedSubviews { body.removeArrangedSubview(view); view.removeFromSuperview() };
        // Clear the previous container so its constraints cannot retain a reused image/button.
        presentation = nil;
        imageView.removeFromSuperview();
        videoPlay.removeFromSuperview();
        actionButton.removeFromSuperview();
        waveform.removeFromSuperview();
        switch kind {
        case .image, .video:
            let media = UIView();
            media.addSubview(imageView);
            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: media.leadingAnchor),
                imageView.trailingAnchor.constraint(equalTo: media.trailingAnchor),
                imageView.topAnchor.constraint(equalTo: media.topAnchor),
                imageView.bottomAnchor.constraint(equalTo: media.bottomAnchor)
            ]);
            imageView.backgroundColor = .tertiarySystemFill;
            imageView.image = BlabberIconStyle.image(systemName: kind == .video ? "video" : "photo");
            imageView.accessibilityLabel = NSLocalizedString(kind == .video ? "Video preview" : "Photo preview", comment: "attachment media preview");
            if kind == .video {
                media.addSubview(videoPlay);
                NSLayoutConstraint.activate([
                    videoPlay.centerXAnchor.constraint(equalTo: media.centerXAnchor),
                    videoPlay.centerYAnchor.constraint(equalTo: media.centerYAnchor)
                ]);
            };
            body.addArrangedSubview(media);
            presentation = media;
        case .audio:
            let row = UIStackView(arrangedSubviews: [actionButton, waveform]);
            row.axis = .horizontal;
            row.alignment = .center;
            row.spacing = 10;
            waveform.setContentHuggingPriority(.defaultLow, for: .horizontal);
            body.addArrangedSubview(row);
            presentation = row;
            updateAudioButton();
        case .file:
            let symbol = UIImageView(image: BlabberIconStyle.image(systemName: "doc.fill"));
            symbol.tintColor = .secondaryLabel;
            symbol.contentMode = .scaleAspectFit;
            symbol.heightAnchor.constraint(equalToConstant: 32).isActive = true;
            body.addArrangedSubview(symbol);
            presentation = symbol;
        };
        body.addArrangedSubview(filename);
        body.addArrangedSubview(details);
        bringSubviewToFront(spinner);
    }

    func progress(show: Bool) { downloading = show; updateSpinner() }
    private func updateSpinner() {
        if downloading || generating { spinner.startAnimating() } else { spinner.stopAnimating() };
    }
    private func updateAudioButton() {
        let playing = player?.isPlaying == true;
        actionButton.setImage(BlabberIconStyle.image(systemName: fileURL == nil ? "arrow.down.circle.fill" : (playing ? "pause.fill" : "play.fill")), for: .normal);
        actionButton.accessibilityLabel = NSLocalizedString(fileURL == nil ? "Download" : (playing ? "Pause" : "Listen"), comment: "audio attachment action");
    }
    private func updatePlaybackDisplay() {
        guard kind == .audio || kind == .video else { return };
        let total = player?.duration ?? duration;
        guard total.isFinite, total > 0 else { return };
        let position = player?.currentTime ?? 0;
        let formatter: (TimeInterval) -> String = { seconds in
            let value = Int(max(0, seconds));
            return String(format: "%d:%02d", value / 60, value % 60);
        };
        if kind == .audio {
            details.text = "\(formatter(position)) / \(formatter(total))";
            waveform.progress = CGFloat(position / total);
            waveform.accessibilityValue = details.text;
        } else { details.text = formatter(total) };
    }

    @objc private func toggleAudio() {
        guard let fileURL = fileURL else { onDownload?(); return };
        if player?.isPlaying == true { pauseAudio(); return };
        NotificationCenter.default.post(name: .blabberAudioWillBegin, object: self);
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default);
            try AVAudioSession.sharedInstance().setActive(true);
            ownsAudioSession = true;
            if player == nil {
                let player = try AVAudioPlayer(contentsOf: fileURL);
                player.delegate = self;
                self.player = player;
            };
            guard player?.play() == true else { stopAudio(); return };
            playbackTimer?.invalidate();
            let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.updatePlaybackDisplay() };
            playbackTimer = timer;
            RunLoop.main.add(timer, forMode: .common);
            updateAudioButton();
            updatePlaybackDisplay();
        } catch { stopAudio() };
    }
    private func pauseAudio() {
        player?.pause();
        playbackTimer?.invalidate();
        playbackTimer = nil;
        deactivateAudio();
        updateAudioButton();
        updatePlaybackDisplay();
    }
    private func stopAudio() {
        playbackTimer?.invalidate();
        playbackTimer = nil;
        let old = player;
        player = nil;
        old?.stop();
        deactivateAudio();
        updateAudioButton();
        updatePlaybackDisplay();
    }
    private func deactivateAudio() {
        guard ownsAudioSession else { return };
        ownsAudioSession = false;
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation);
    }
    @objc private func otherAudioWillPlay(_ notification: Notification) {
        guard (notification.object as AnyObject?) !== self else { return };
        pauseAudio();
    }
    @objc private func audioInterrupted(_ notification: Notification) {
        guard let value = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: value) == .began else { return };
        DispatchQueue.main.async { [weak self] in self?.pauseAudio() };
    }
    override func didMoveToWindow() {
        super.didMoveToWindow();
        if window == nil { pauseAudio() };
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard self.player === player else { return };
        stopAudio();
    }
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard self.player === player else { return };
        stopAudio();
    }
}

/// The envelope comes from decoded PCM samples, never a decorative/random signal.
private final class AttachmentWaveformView: UIControl {
    var samples: [Float] = [] { didSet { setNeedsDisplay() } }
    var progress: CGFloat = 0 { didSet { setNeedsDisplay() } }
    override init(frame: CGRect) {
        super.init(frame: frame);
        backgroundColor = .clear;
        isOpaque = false;
        isAccessibilityElement = true;
        accessibilityLabel = NSLocalizedString("Audio waveform", comment: "audio attachment waveform");
        accessibilityTraits = .button;
    }
    required init?(coder: NSCoder) { return nil }
    override func accessibilityActivate() -> Bool {
        sendActions(for: .touchUpInside);
        return true;
    }
    override var intrinsicContentSize: CGSize { CGSize(width: 160, height: 44) }
    override func draw(_ rect: CGRect) {
        let bars = samples.isEmpty ? [Float](repeating: 0.04, count: 48) : samples;
        let spacing = rect.width / CGFloat(bars.count);
        for (index, value) in bars.enumerated() {
            let x = (CGFloat(index) + 0.5) * spacing;
            let height = max(3, CGFloat(value) * (rect.height - 4));
            let path = UIBezierPath();
            path.lineWidth = max(1.5, min(3, spacing * 0.55));
            path.lineCapStyle = .round;
            path.move(to: CGPoint(x: x, y: rect.midY - height / 2));
            path.addLine(to: CGPoint(x: x, y: rect.midY + height / 2));
            (CGFloat(index) / CGFloat(bars.count) < progress ? tintColor : UIColor.secondaryLabel.withAlphaComponent(0.45)).setStroke();
            path.stroke();
        }
    }
}
