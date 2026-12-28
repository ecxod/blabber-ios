//
// ChatViewInputBar.swift
//
// Siskin IM
// Copyright (C) 2021 "Tigase, Inc." <office@tigase.com>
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
import Combine

/// A compact vertical label works on iOS 13 as well as newer button APIs.
final class ComposerEncryptionButton: BlabberIconButton {
    static let captionFont = UIFont.systemFont(ofSize: 11, weight: .semibold)
    override var intrinsicContentSize: CGSize { CGSize(width: 56, height: 56) }

    override func imageRect(forContentRect rect: CGRect) -> CGRect {
        // UIKit asks for these rects while lazily creating titleLabel. Reading
        // titleLabel here re-enters titleRect and overflows the main stack.
        let labelHeight = min(Self.captionFont.lineHeight, 16)
        let top = rect.midY - (26 + 2 + labelHeight) / 2
        return CGRect(x: rect.midX - 13, y: top, width: 26, height: 26)
    }

    override func titleRect(forContentRect rect: CGRect) -> CGRect {
        let image = imageRect(forContentRect: rect)
        let labelHeight = min(Self.captionFont.lineHeight, 16)
        return CGRect(x: rect.minX + 4, y: image.maxY + 2, width: max(0, rect.width - 8), height: labelHeight)
    }
}

class ChatViewInputBar: UIView, UITextViewDelegate, NSTextStorageDelegate {
    let encryptionButton: UIButton = {
        let button = ComposerEncryptionButton(frame: .zero);
        button.translatesAutoresizingMaskIntoConstraints = false;
        button.backgroundColor = .secondarySystemBackground;
        button.layer.cornerRadius = 12;
        button.layer.borderWidth = 1.5;
        button.titleLabel?.font = ComposerEncryptionButton.captionFont;
        button.titleLabel?.textAlignment = .center;
        button.titleLabel?.adjustsFontSizeToFitWidth = true;
        button.titleLabel?.minimumScaleFactor = 0.8;
        button.setTitleColor(.label, for: .normal);
        button.setTitleColor(.secondaryLabel, for: .disabled);
        button.tintColor = UIColor(named: "tintColor");
        button.accessibilityIdentifier = "chatEncryptionSelector";
        button.accessibilityLabel = NSLocalizedString("Message encryption", comment: "");
        BlabberIconStyle.configure(button, pointSize: 24);
        return button;
    }();
    
    public let blurView: UIVisualEffectView = {
        let blurEffect = UIBlurEffect(style: .systemMaterial);
        let view = UIVisualEffectView(effect: blurEffect);
        view.translatesAutoresizingMaskIntoConstraints = false;
        return view;
    }();
    
    public let inputTextView: UITextView = {
        let layoutManager = MessageTextView.CustomLayoutManager();
        let textContainer = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude));
        textContainer.widthTracksTextView = true;
        let textStorage = NSTextStorage();
        textStorage.addLayoutManager(layoutManager);
        layoutManager.addTextContainer(textContainer);
        
        let view = ConversationKeyboardTextView(frame: .zero, textContainer: textContainer);
        layoutManager.allowsNonContiguousLayout = false;
        view.isOpaque = false;
        view.backgroundColor = UIColor.secondarySystemBackground;
        view.translatesAutoresizingMaskIntoConstraints = false;
        view.layer.masksToBounds = true;
        view.layer.cornerRadius = 12;
        view.layer.borderWidth = 1.5;
        view.accessibilityIdentifier = "chatMessageInput";
        view.textContainerInset = UIEdgeInsets(top: 16, left: 8, bottom: 16, right: 8);
//        view.delegate = self;
        view.isScrollEnabled = true;
        view.usesStandardTextScaling = false;
        view.font = Markdown.font(withTextStyle: .body, andTraits: []);
        view.returnKeyType = Settings.showSendButton ? .default : .send;
        view.enablesReturnKeyAutomatically = !Settings.showSendButton;
        view.setContentHuggingPriority(.defaultHigh, for: .horizontal);
        view.setContentCompressionResistancePriority(.defaultHigh, for: .vertical);
        return view;
    }()
    
    public let voiceRecordingView: VoiceRecordingView = {
        return VoiceRecordingView();
    }();
        
    public let placeholderLabel: UILabel = {
        let view = UILabel();
        view.numberOfLines = 0;
        view.textColor = UIColor.secondaryLabel;
        view.font = Markdown.font(withTextStyle: .body, andTraits: []);
        view.text = NSLocalizedString("Enter message…", comment: "placeholder");
        view.backgroundColor = .clear;
        view.translatesAutoresizingMaskIntoConstraints = false;
        return view;
    }();
    
    var placeholder: String? {
        get {
            return placeholderLabel.text;
        }
        set {
            placeholderLabel.text = newValue;
        }
    }
    
    var text: String? {
        get {
            return MessageQuoteComposer.serialize(inputTextView.attributedText);
        }
        set {
            inputTextView.attributedText = MessageQuoteComposer.attributedText(newValue ?? "", in: inputTextView, conversation: quoteConversation)
            inputTextView.invalidateIntrinsicContentSize()
            (inputTextView as? ConversationKeyboardTextView)?.revealSelectionAfterLayout()
            placeholderLabel.isHidden = !inputTextView.text.isEmpty;
        }
    }
    
    var quoteConversation: ConversationKey?

    weak var delegate: ChatViewInputBarDelegate?;
    private weak var installedSendButton: UIButton?
    private var inputTrailing: NSLayoutConstraint?
    private var sendButtonVisibility: AnyCancellable?
    
    convenience init() {
        self.init(frame: CGRect(origin: .zero, size: CGSize(width: 100, height: 30)));
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame);
        self.setup()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder);
        setup();
    }
        
    func setup() {
        updateInputBorder()
        inputTextView.textStorage.delegate = self;
        translatesAutoresizingMaskIntoConstraints = false;
        isOpaque = false;
        setContentHuggingPriority(.defaultHigh, for: .horizontal);
        setContentCompressionResistancePriority(.defaultHigh, for: .vertical);
        addSubview(blurView);
        addSubview(inputTextView);
        addSubview(encryptionButton);
        let trailing = inputTextView.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -62)
        inputTrailing = trailing
        NSLayoutConstraint.activate([
            blurView.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            blurView.topAnchor.constraint(equalTo: self.topAnchor),
            blurView.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            
            encryptionButton.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            encryptionButton.widthAnchor.constraint(equalToConstant: 56),
            encryptionButton.heightAnchor.constraint(equalTo: encryptionButton.widthAnchor),
            encryptionButton.bottomAnchor.constraint(equalTo: inputTextView.bottomAnchor),
            inputTextView.leadingAnchor.constraint(equalTo: encryptionButton.trailingAnchor, constant: 4),
            trailing,
            inputTextView.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 4),
            inputTextView.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
            inputTextView.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -4)
        ]);
        inputTextView.addSubview(placeholderLabel);
        NSLayoutConstraint.activate([
            placeholderLabel.leadingAnchor.constraint(equalTo: inputTextView.leadingAnchor, constant: 13),
            placeholderLabel.trailingAnchor.constraint(equalTo: inputTextView.trailingAnchor, constant: -13),
            placeholderLabel.topAnchor.constraint(equalTo: inputTextView.topAnchor, constant: 16),
            placeholderLabel.bottomAnchor.constraint(lessThanOrEqualTo: inputTextView.bottomAnchor, constant: -16)
        ]);
        inputTextView.delegate = self;
        updateSendButtonVisibility(Settings.showSendButton)
        sendButtonVisibility = Settings.$showSendButton.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] visible in
            self?.updateSendButtonVisibility(visible)
        }
    }
    
    @objc func startRecordingVoiceMessage(_ sender: Any) {
        guard voiceRecordingView.superview == nil else { return };
        addSubview(voiceRecordingView);
        NSLayoutConstraint.activate([
            voiceRecordingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            voiceRecordingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            voiceRecordingView.topAnchor.constraint(equalTo: topAnchor),
            voiceRecordingView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ]);
        layoutIfNeeded();
        voiceRecordingView.startRecording();
    }
    
    private func updateInputBorder() {
        let border = BlabberHeaderStyle.inputBorder.resolvedColor(with: traitCollection).cgColor
        inputTextView.layer.borderColor = border
        encryptionButton.layer.borderColor = border
    }

    private func updateSendButtonVisibility(_ visible: Bool) {
        installedSendButton?.isHidden = !visible
        inputTrailing?.constant = visible ? -62 : -6
        let returnKey: UIReturnKeyType = visible ? .default : .send
        let keyboardChanged = inputTextView.returnKeyType != returnKey
        inputTextView.returnKeyType = returnKey
        inputTextView.enablesReturnKeyAutomatically = !visible
        if keyboardChanged && inputTextView.isFirstResponder { inputTextView.reloadInputViews() }
        inputTextView.invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateInputBorder()
        inputTextView.textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: inputTextView.textStorage.length)) { value, _, _ in
            (value as? QuoteTextAttachment)?.updateAppearance(traitCollection)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let input = inputTextView as? ConversationKeyboardTextView, let container = superview else { return }
        // Leave room for chat history, including on a phone in landscape with
        // the software keyboard visible. The bottom edge follows the keyboard.
        let available = frame.maxY - safeAreaInsets.bottom - container.safeAreaLayoutGuide.layoutFrame.minY
        let sixLines = ceil((input.font?.lineHeight ?? 20) * 6 + input.textContainerInset.top + input.textContainerInset.bottom)
        input.maximumHeight = max(56, min(sixLines, available * 0.4))
    }

    override func layoutIfNeeded() {
        super.layoutIfNeeded();
        inputTextView.layoutIfNeeded();
    }
    
    override func resignFirstResponder() -> Bool {
        let val = super.resignFirstResponder();
        return val || inputTextView.resignFirstResponder();
    }
    
    func textViewDidChange(_ textView: UITextView) {
        textView.textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textView.textStorage.length)) { value, _, _ in
            (value as? QuoteTextAttachment)?.bind(to: quoteConversation)
        }
        placeholderLabel.isHidden = textView.hasText;
        textView.invalidateIntrinsicContentSize()
        (textView as? ConversationKeyboardTextView)?.revealSelectionAfterLayout()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        (textView as? ConversationKeyboardTextView)?.revealSelectionAfterLayout()
    }
        
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if text == "\n" && !Settings.showSendButton && textView.markedTextRange == nil {
            delegate?.sendMessage();
            return false;
        }
        if textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            delegate?.messageTextCleared();
        }
        return true;
    }
        
    func textViewDidEndEditing(_ textView: UITextView) {
        textView.resignFirstResponder();
    }

    func installSendButton(_ button: UIButton) {
        installedSendButton = button
        button.translatesAutoresizingMaskIntoConstraints = false
        button.accessibilityIdentifier = "chat-send-message"
        button.accessibilityLabel = NSLocalizedString("Send", comment: "")
        BlabberIconStyle.configure(button)
        addSubview(button)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 48),
            button.heightAnchor.constraint(equalToConstant: 48),
            button.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),
            button.bottomAnchor.constraint(equalTo: inputTextView.bottomAnchor, constant: -4)
        ])
        updateSendButtonVisibility(Settings.showSendButton)
    }

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorage.EditActions, range editedRange: NSRange, changeInLength delta: Int) {
        let fullRange = NSRange(0..<textStorage.length);
        textStorage.fixAttributes(in: fullRange);
        //textStorage.setAttributes([.font: self.font!], range: fullRange);
        textStorage.addAttributes([.foregroundColor: UIColor.label], range: fullRange);
        
        if Settings.enableMarkdownFormatting {
            Markdown.applyStyling(attributedString: textStorage, defTextStyle: .body, showEmoticons: false);
        }
    }
}



protocol ChatViewInputBarDelegate: AnyObject {
    
    func sendMessage();
    
    func messageTextCleared();
    
}


import AVFoundation
class VoiceRecordingView: UIView, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    public let blurView: UIVisualEffectView = {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial));
        view.translatesAutoresizingMaskIntoConstraints = false;
        return view;
    }();
    public let stackView = UIStackView();
    public let closeBtn = UIButton(type: .system);
    public let sendBtn = UIButton(type: .system);
    public let actionBtn = UIButton(type: .system);
    public let label = UILabel();

    private var session = VoiceRecordingState();
    private var recordingStartTime: Date?;
    private var recordingEndedTime: Date?;
    private var timer: Timer?;
    private var fileUrl: URL?;
    private var audioRecorder: AVAudioRecorder?;
    private var audioPlayer: AVAudioPlayer?;
    private var ownsAudioSession = false;
    weak var controller: BaseChatViewController?;

    convenience init() { self.init(frame: .zero) }
    override init(frame: CGRect) {
        super.init(frame: frame);
        setup();
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder);
        setup();
    }
    deinit {
        NotificationCenter.default.removeObserver(self);
        timer?.invalidate();
        audioRecorder?.stop();
        audioPlayer?.stop();
        if let fileUrl = fileUrl { try? FileManager.default.removeItem(at: fileUrl) };
    }

    private func setup() {
        translatesAutoresizingMaskIntoConstraints = false;
        // The compact text composer must expand for the recorder's status and
        // 64-point controls, rather than squeezing them into a single row.
        heightAnchor.constraint(greaterThanOrEqualToConstant: 144).isActive = true;

        addSubview(blurView);
        NSLayoutConstraint.activate([
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ]);
        stackView.translatesAutoresizingMaskIntoConstraints = false;
        stackView.axis = .vertical;
        stackView.alignment = .fill;
        stackView.spacing = 8;
        label.textAlignment = .center;
        label.font = .preferredFont(forTextStyle: .subheadline);
        label.adjustsFontForContentSizeCategory = true;
        label.accessibilityIdentifier = "voiceRecordingStatus";
        stackView.addArrangedSubview(label);
        let controls = UIStackView(arrangedSubviews: [closeBtn, actionBtn, sendBtn]);
        controls.axis = .horizontal;
        controls.distribution = .fillEqually;
        controls.spacing = 12;
        stackView.addArrangedSubview(controls);
        addSubview(stackView);
        NSLayoutConstraint.activate([
            stackView.centerYAnchor.constraint(equalTo: safeAreaLayoutGuide.centerYAnchor),
            stackView.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 8),
            stackView.bottomAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.bottomAnchor, constant: -8),
            stackView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 12),
            stackView.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -12)
        ]);
        for button in [closeBtn, actionBtn, sendBtn] {
            button.translatesAutoresizingMaskIntoConstraints = false;
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true;
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true;
            button.isExclusiveTouch = true;
            button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal);
            BlabberIconStyle.configure(button);
        }
        // Install instance targets after initialization, not in property closures.
        closeBtn.addTarget(self, action: #selector(hideVoiceRecordingView(_:)), for: .touchUpInside);
        actionBtn.addTarget(self, action: #selector(actionTapped(_:)), for: .touchUpInside);
        sendBtn.addTarget(self, action: #selector(sendTapped(_:)), for: .touchUpInside);
        closeBtn.accessibilityIdentifier = "voiceRecordingCancel";
        actionBtn.accessibilityIdentifier = "voiceRecordingAction";
        sendBtn.accessibilityIdentifier = "voiceRecordingSend";
        configure(closeBtn, symbol: "xmark", title: NSLocalizedString("Cancel", comment: "voice message button"));
        configure(sendBtn, symbol: "paperplane.fill", title: NSLocalizedString("Send", comment: "voice message button"));
        NotificationCenter.default.addObserver(self, selector: #selector(audioInterrupted(_:)), name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance());
        NotificationCenter.default.addObserver(self, selector: #selector(otherAudioWillBegin(_:)), name: .blabberAudioWillBegin, object: nil);
        updateActionButton();
    }

    private func configure(_ button: UIButton, symbol: String, title: String, color: UIColor? = nil) {
        let tint = color ?? UIColor(named: "tintColor") ?? .systemOrange;
        button.tintColor = tint;
        button.accessibilityLabel = title;
        if #available(iOS 15.0, *) {
            var configuration = UIButton.Configuration.plain();
            configuration.image = BlabberIconStyle.image(systemName: symbol);
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold);
            configuration.title = title;
            configuration.imagePlacement = .top;
            configuration.imagePadding = 4;
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4);
            configuration.baseForegroundColor = tint;
            configuration.background.backgroundColor = tint.withAlphaComponent(0.10);
            configuration.background.cornerRadius = 12;
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attributes = incoming;
                attributes.font = UIFont.systemFont(ofSize: 13, weight: .semibold);
                return attributes;
            };
            button.configuration = configuration;
        } else {
            button.setImage(BlabberIconStyle.image(systemName: symbol), for: .normal);
            button.backgroundColor = tint.withAlphaComponent(0.10);
            button.layer.cornerRadius = 12;
            button.contentEdgeInsets = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8);
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow();
        // Leaving the chat must not leave the microphone or a pending request active.
        if window == nil && superview != nil { hideVoiceRecordingView(self) };
    }

    @objc func hideVoiceRecordingView(_ sender: Any) {
        reset();
        removeFromSuperview();
    }

    func reset() {
        session.reset();
        timer?.invalidate();
        timer = nil;
        // Clear identity before stop: delayed delegate callbacks belong to the old session.
        let recorder = audioRecorder;
        audioRecorder = nil;
        recorder?.stop();
        let player = audioPlayer;
        audioPlayer = nil;
        player?.stop();
        deactivateAudioSession();
        if let fileUrl = fileUrl { try? FileManager.default.removeItem(at: fileUrl) };
        fileUrl = nil;
        recordingStartTime = nil;
        recordingEndedTime = nil;
        updateActionButton();
    }

    func startRecording() {
        reset();
        let request = session.begin();
        updateActionButton();
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.superview != nil, self.session.isAwaitingPermission(request) else { return };
                guard granted else {
                    self.failRecording(message: NSLocalizedString("Microphone access is required to record a voice message. Enable it in iPhone Settings.", comment: "microphone permission error"));
                    return;
                };
                guard self.session.authorize(request) else { return };
                self.startRecordingInt();
            }
        };
    }

    private func startRecordingInt() {
        NotificationCenter.default.post(name: .blabberAudioWillBegin, object: self);
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a");
        fileUrl = url;
        do {
            let audioSession = AVAudioSession.sharedInstance();
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker]);
            try audioSession.setActive(true);
            ownsAudioSession = true;
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1,
                AVSampleRateKey: 12000.0, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]);
            audioRecorder = recorder;
            recorder.delegate = self;
            guard recorder.record() else {
                failRecording();
                return;
            };
            recordingStartTime = Date();
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.updateTime() };
            updateActionButton();
        } catch { failRecording() };
    }

    func stopRecording() {
        guard session.phase == .recording else { return };
        let recorder = audioRecorder;
        audioRecorder = nil;
        recorder?.stop();
        session.stop();
        recordingEndedTime = Date();
        timer?.invalidate();
        timer = nil;
        deactivateAudioSession();
        updateActionButton();
    }

    func startPlaying() {
        guard let url = fileUrl, session.phase == .stopped else { return };
        NotificationCenter.default.post(name: .blabberAudioWillBegin, object: self);
        do {
            let audioSession = AVAudioSession.sharedInstance();
            try audioSession.setCategory(.playback, mode: .default);
            try audioSession.setActive(true);
            ownsAudioSession = true;
            let player = try AVAudioPlayer(contentsOf: url);
            audioPlayer = player;
            player.delegate = self;
            guard session.play(), player.play() else {
                failRecording();
                return;
            };
            updateActionButton();
        } catch { failRecording() };
    }

    func stopPlaying() {
        guard session.phase == .playing else { return };
        let player = audioPlayer;
        audioPlayer = nil;
        player?.stop();
        session.stop();
        deactivateAudioSession();
        updateActionButton();
    }

    private func deactivateAudioSession() {
        guard ownsAudioSession else { return };
        ownsAudioSession = false;
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation);
    }

    @objc private func otherAudioWillBegin(_ notification: Notification) {
        guard (notification.object as AnyObject?) !== self else { return };
        stopRecording();
        stopPlaying();
    }

    @objc private func audioInterrupted(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .began else { return };
        DispatchQueue.main.async { [weak self] in
            self?.stopRecording();
            self?.stopPlaying();
        };
    }

    private func failRecording(message: String? = nil) {
        hideVoiceRecordingView(self);
        let alert = UIAlertController(title: NSLocalizedString("Error", comment: "voice message error"), message: message ?? NSLocalizedString("The voice message could not be recorded or played. Please try again.", comment: "voice message error"), preferredStyle: .alert);
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "button label"), style: .default));
        controller?.present(alert, animated: true);
    }

    static let timeFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter();
        formatter.unitsStyle = .abbreviated;
        formatter.zeroFormattingBehavior = .dropAll;
        formatter.allowedUnits = [.minute, .second];
        return formatter;
    }();

    func updateTime() {
        guard let start = recordingStartTime else {
            label.text = NSLocalizedString("Preparing…", comment: "voice message state");
            return;
        };
        let duration = VoiceRecordingView.timeFormatter.string(from: (recordingEndedTime ?? Date()).timeIntervalSince(start)) ?? "";
        switch session.phase {
        case .recording:
            label.text = String.localizedStringWithFormat(NSLocalizedString("Recording… %@", comment: "voice message state"), duration);
        case .playing:
            label.text = NSLocalizedString("Playing…", comment: "voice message state");
        default:
            label.text = String.localizedStringWithFormat(NSLocalizedString("Recorded: %@", comment: "voice message state"), duration);
        }
    }

    func updateActionButton() {
        let active = session.phase == .recording || session.phase == .playing;
        configure(actionBtn, symbol: active ? "stop.fill" : "play.fill",
                  title: active ? NSLocalizedString("Stop", comment: "voice message button") : NSLocalizedString("Listen", comment: "voice message button"),
                  color: session.phase == .recording ? .systemRed : nil);
        if session.phase == .recording {
            actionBtn.accessibilityLabel = NSLocalizedString("Stop recording", comment: "voice message action");
        } else if session.phase == .playing {
            actionBtn.accessibilityLabel = NSLocalizedString("Stop playback", comment: "voice message action");
        };
        actionBtn.isEnabled = session.phase == .recording || session.phase == .stopped || session.phase == .playing;
        sendBtn.isEnabled = fileUrl != nil && actionBtn.isEnabled;
        updateTime();
    }

    @objc func actionTapped(_ sender: Any) {
        switch session.phase {
        case .recording: stopRecording();
        case .playing: stopPlaying();
        case .stopped: startPlaying();
        default: break;
        }
    }

    @objc func sendTapped(_ sender: Any) {
        guard let url = fileUrl, let controller = controller,
              session.phase == .recording || session.phase == .stopped || session.phase == .playing else { return };
        stopRecording();
        stopPlaying();
        // Transfer file ownership to the upload; dismissal must not delete it.
        fileUrl = nil;
        hideVoiceRecordingView(self);
        let encryption = controller.selectedEncryption;
        controller.share(filename: url.lastPathComponent, url: url, mimeType: "audio/mp4", encryption: encryption) { result in
            switch result {
            case .success(let uploadedUrl, let filesize, let mimetype):
                var appendix = ChatAttachmentAppendix();
                appendix.preparedEncryption = encryption;
                appendix.filename = url.lastPathComponent;
                appendix.filesize = filesize;
                appendix.mimetype = mimetype;
                appendix.state = .downloaded;
                controller.sendAttachment(originalUrl: url, uploadedUrl: uploadedUrl.absoluteString, appendix: appendix, completionHandler: {});
            case .failure(let error):
                try? FileManager.default.removeItem(at: url);
                controller.showAlert(shareError: error);
            }
        };
    }

    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        guard audioRecorder === recorder else { return };
        if flag { stopRecording() } else { failRecording() };
    }
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        guard audioRecorder === recorder else { return };
        failRecording();
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard audioPlayer === player else { return };
        if flag { stopPlaying() } else { failRecording() };
    }
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard audioPlayer === player else { return };
        failRecording();
    }
}
