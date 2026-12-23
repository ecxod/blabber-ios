//
// CallManager.swift
//
// Siskin IM
// Copyright (C) 2020 "Tigase, Inc." <office@tigase.com>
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
import CallKit
import PushKit
import WebRTC
import Martin
import TigaseLogging
import Shared
import Combine
import Intents

class CallManager: NSObject, CXProviderDelegate {    
    
    static var isAvailable: Bool {
        let userLocale = NSLocale.current

        if (userLocale.regionCode?.contains("CN") ?? false) ||
            (userLocale.regionCode?.contains("CHN") ?? false) {

            return false
        } else {
            return true
        }
    }
    
    private(set) static var instance: CallManager? = nil;
    
    static func initializeCallManager() {
        if isAvailable {
            if instance == nil {
                instance = CallManager();
            }
        } else {
            instance = nil;
        }
    }
    
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "CallManager")
    
    let callNavigation = ActiveCallNavigation()

    private var navigableCall: Call? {
        activeCalls.compactMap { $0 as? Call }.first { $0.canPresentScreen }
    }

    func refreshActiveCallPresentation() {
        for call in activeCalls.compactMap({ $0 as? Call }) { call.presentCallIfActive() }
    }

    var hasActiveCall: Bool { navigableCall != nil }

    @discardableResult
    func returnToActiveCall() -> Bool {
        guard let call = navigableCall else { return false }
        call.presentCallIfActive(userInitiated: true)
        return true
    }

    private let pushRegistry: PKPushRegistry;
    
    private let provider: CXProvider;
    private let callController: CXCallController;
    
    @Published
    private var activeCalls: [CallBase] = [];
    private var activeCallsByUuid: [UUID: CallBase] = [:];
    private var cancellables: Set<AnyCancellable> = [];
    
    private override init() {
        let config = CXProviderConfiguration(localizedName: "Blabber");
        if #available(iOS 13.0, *) {
            if let image = UIImage(systemName: "message.fill") {
                config.iconTemplateImageData = image.pngData();
            }
        } else {
            if let image = UIImage(named: "message.fill") {
                config.iconTemplateImageData = image.pngData();
            }
        }
        config.includesCallsInRecents = false;
        config.supportsVideo = true;
        config.maximumCallsPerCallGroup = 1;
        config.maximumCallGroups = 1;
        config.supportedHandleTypes = [.generic];

        provider = CXProvider(configuration: config);
        callController = CXCallController();
        pushRegistry = PKPushRegistry(queue: nil);
        super.init();
        provider.setDelegate(self, queue: nil);
        #if !targetEnvironment(simulator)
        RTCAudioSession.sharedInstance().useManualAudio = true
        RTCAudioSession.sharedInstance().isAudioEnabled = false
        #endif

        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                for call in self?.activeCalls.compactMap({ $0 as? Call }) ?? [] { call.presentCallIfActive() }
            }.store(in: &cancellables)
        
        pushRegistry.delegate = self;
        pushRegistry.desiredPushTypes = [.voIP];
        $activeCalls.map({ !$0.isEmpty }).assign(to: \.onCall, on: XmppService.instance).store(in: &cancellables);
        $activeCalls.map({ !$0.isEmpty }).sink(receiveValue: { callInProgress in
            DispatchQueue.main.async {
                UIApplication.shared.isIdleTimerDisabled = callInProgress;
            }
        }).store(in: &cancellables);
        
    }
    
//    private func changeCallState(_ state: Call.State) {
//        currentCall?.state = state;
//        delegate?.callStateChanged(self);
//    }
    
    func reportIncomingCall(_ call: CallBase, source: IncomingCallDelivery.Source = .liveConnection,
                            completionHandler: @escaping(Result<Void,Error>)->Void) {
        DispatchQueue.main.async {
            let existing = self.activeCalls.first(where: { call.isEqual($0) })
            if IncomingCallDelivery.completeExisting(uuid: existing?.uuid, source: source,
                reportPush: { uuid, finished in
                    // Apple requires duplicate pushes to be reported with the
                    // existing UUID. Rejection as an existing call is expected;
                    // it must not decline the already ringing/connected session.
                    let update = self.incomingCallUpdate(existing ?? call)
                    self.provider.reportNewIncomingCall(with: uuid, update: update) { _ in
                        DispatchQueue.main.async { finished() }
                    }
                }, completion: { completionHandler(.success(Void())) }) { return }
            if #available(iOS 15.0, *) {
                let sender = INPerson(personHandle: INPersonHandle(value: call.jid.stringValue, type: .unknown), nameComponents: nil, displayName: call.name, image: AvatarManager.instance.avatar(for: call.jid, on: call.account)?.inImage(), contactIdentifier: nil, customIdentifier: call.jid.stringValue, isMe: false, suggestionType: .instantMessageAddress);
                let intent = INStartCallIntent(callRecordFilter: nil, callRecordToCallBack: nil, audioRoute: .unknown, destinationType: .unknown, contacts: [sender], callCapability: AVCaptureDevice.authorizationStatus(for: .video) == .authorized && call.media.contains(.video) ? .videoCall : .audioCall)
                let interaction = INInteraction(intent: intent, response: nil);
                interaction.direction = .incoming;
                interaction.donate(completion: nil);
            }
            
            self.activeCalls.append(call);
            self.activeCallsByUuid[call.uuid] = call
            if let call = call as? Call { call.diagnostics.record(.callkitRegistered) }
            call.ringing()
                    
            #if targetEnvironment(simulator)
            call.accept(offerMedia: call.media, completionHandler: completionHandler);
            #else
            let update = self.incomingCallUpdate(call)
                    
            self.logger.debug("reporting incoming call: \(call.uuid)")
            self.provider.reportNewIncomingCall(with: call.uuid, update: update, completion: { err in
                DispatchQueue.main.async {
                guard let error = err else {
                    
                    completionHandler(.success(Void()));
                    return;
                }

                if let call = call as? Call { call.diagnostics.recordError(.callkitAnswer, error: error); CallDiagnostics.report(.callkitAnswer, trace: call.diagnostics) }
                self.callEnded(call); call.reset()
                
                guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
                    completionHandler(.failure(ErrorCondition.not_authorized));
                    AVCaptureDevice.requestAccess(for: .audio, completionHandler: { _ in });
                    if call.media.contains(.video) {
                        AVCaptureDevice.requestAccess(for: .video, completionHandler: { _ in });
                    }
                    return;
                }

                completionHandler(.failure(error));
                }
            })
            #endif
        }
    }
    
    private func incomingCallUpdate(_ call: CallBase) -> CXCallUpdate {
        let update = CXCallUpdate()
        update.remoteHandle = call.remoteHandle
        update.localizedCallerName = call.name
        update.hasVideo = AVCaptureDevice.authorizationStatus(for: .video) == .authorized && call.media.contains(.video)
        return update
    }

    func reportOutgoingCall(_ call: CallBase, completionHandler: @escaping(Result<Void,Error>)->Void) {
        DispatchQueue.main.async {
            guard self.activeCalls.isEmpty else {
                completionHandler(.failure(XMPPError.conflict("Call already registered!")));
                return;
            }
            self.activeCalls.append(call);
            self.activeCallsByUuid[call.uuid] = call
            if let call = call as? Call { call.diagnostics.record(.callkitRegistered) }
            call.ringing()

            if #available(iOS 15.0, *) {
                let recipient = INPerson(personHandle: INPersonHandle(value: call.jid.stringValue, type: .unknown), nameComponents: nil, displayName: call.name, image: AvatarManager.instance.avatar(for: call.jid, on: call.account)?.inImage(), contactIdentifier: nil, customIdentifier: call.jid.stringValue, isMe: false, suggestionType: .instantMessageAddress);
                let intent = INStartCallIntent(callRecordFilter: nil, callRecordToCallBack: nil, audioRoute: .unknown, destinationType: .unknown, contacts: [recipient], callCapability: AVCaptureDevice.authorizationStatus(for: .video) == .authorized && call.media.contains(.video) ? .videoCall : .audioCall)
                let interaction = INInteraction(intent: intent, response: nil);
                interaction.direction = .incoming;
                interaction.donate(completion: nil);
            }
            
            let startCallAction = CXStartCallAction(call: call.uuid, handle: call.remoteHandle);
            startCallAction.isVideo = call.media.contains(.video);
            startCallAction.contactIdentifier = call.name;
            let transaction = CXTransaction(action: startCallAction);
            self.logger.debug("reporting outgoing call: \(call.uuid)")
            (call as? Call)?.diagnostics.record(.callkitRequested)
            self.callController.request(transaction, completion: { err in
                DispatchQueue.main.async {
                guard let error = err else {
                    completionHandler(.success(Void()));
                    return;
                }
                
                if let call = call as? Call {
                    call.diagnostics.recordError(.callkitStart, error: error)
                    CallDiagnostics.report(.callkitStart, trace: call.diagnostics)
                }
                self.callEnded(call);
                call.reset()
                completionHandler(.failure(error));
                }
            });
        }
    }
    
    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        RTCAudioSession.sharedInstance().audioSessionDidActivate(audioSession)
        RTCAudioSession.sharedInstance().isAudioEnabled = true
        for call in activeCalls.compactMap({ $0 as? Call }) { call.diagnostics.record(.audioActivated) }
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        RTCAudioSession.sharedInstance().isAudioEnabled = false
        RTCAudioSession.sharedInstance().audioSessionDidDeactivate(audioSession)
        for call in activeCalls.compactMap({ $0 as? Call }) { call.diagnostics.record(.audioDeactivated) }
    }

    func providerDidReset(_ provider: CXProvider) {
        self.logger.debug("provider did reset!");
        for call in activeCalls {
            (call as? Call)?.diagnostics.record(.providerReset)
            callEnded(call)
        }
    }
    
    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        self.logger.debug("starting call: \(action.uuid)")

        guard let call = activeCallsByUuid[action.callUUID] else {
            let trace = CallDiagnosticTrace(incoming: false, video: false)
            trace.record(.callkitMissingCall)
            CallDiagnostics.report(.missingCall, trace: trace)
            action.fail();
            return;
        }
        
        (call as? Call)?.diagnostics.record(.callkitStart)
        call.start(completionHandler: { result in
            switch result {
            case .success(_):
                action.fulfill(withDateStarted: Date());
            case .failure(let error):
                if let call = call as? Call {
                    call.diagnostics.recordError(.callkitStart, error: error)
                    CallDiagnostics.report(.callkitStart, trace: call.diagnostics)
                }
                action.fail();
                DispatchQueue.main.async { self.callEnded(call) }
                call.reset();
            }
        });
    }
    
    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        self.logger.debug("answering call: \(action.uuid)")

        guard let call = activeCallsByUuid[action.callUUID] else {
            let trace = CallDiagnosticTrace(incoming: false, video: false)
            trace.record(.callkitMissingCall)
            CallDiagnostics.report(.missingCall, trace: trace)
            action.fail();
            return;
        }
        
        // here we should wait till XMPPClient is connected..
        DispatchQueue.main.async {
            self.accountConnected = { account in
                guard XmppService.instance.getClient(for: call.account)?.state == .connected() else {
                    return;
                }
                self.accountConnected = nil;
                
                (call as? Call)?.diagnostics.record(.callkitAnswer)
                call.accept(offerMedia: call.media, completionHandler: { result in
                    switch result {
                    case .success(_):
                        (call as? Call)?.diagnostics.record(.callkitAnswerFulfilled)
                        action.fulfill();
                    case .failure(let error):
                        if let call = call as? Call {
                            call.diagnostics.recordError(.callkitAnswer, error: error)
                            CallDiagnostics.report(.callkitAnswer, trace: call.diagnostics)
                        }
                        DispatchQueue.main.async { self.callEnded(call) }
                        call.reset()
                        action.fail();
                    }
                });
            }
            
            self.connectionEstablished(for: call.account);
        }
    }
    
    private var accountConnected: ((BareJID)->Void)?;
    
    func connectionEstablished(for account: BareJID) {
        DispatchQueue.main.async {
            self.accountConnected?(account);
        }
    }
    
    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        self.logger.debug("ending call: \(action.uuid)")
        guard let call = activeCallsByUuid[action.callUUID] else {
            let trace = CallDiagnosticTrace(incoming: false, video: false)
            trace.record(.callkitMissingCall)
            CallDiagnostics.report(.missingCall, trace: trace)
            action.fail();
            return;
        }

        if let call = call as? Call, !call.remoteEndRequested { call.diagnostics.record(.userHangup) }
        call.end();
        callEnded(call);
        action.fulfill();
    }
    
    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        guard let call = activeCallsByUuid[action.callUUID] else {
            let trace = CallDiagnosticTrace(incoming: false, video: false)
            trace.record(.callkitMissingCall)
            CallDiagnostics.report(.missingCall, trace: trace)
            action.fail();
            return;
        }

        call.mute(value: action.isMuted);
        action.fulfill();
    }
    
    func provider(_ provider: CXProvider, timedOutPerforming action: CXAction) {
        self.logger.debug("operation timed out! for: \(action.uuid)");
        if let call = (action as? CXCallAction).flatMap({ activeCallsByUuid[$0.callUUID] }) as? Call {
            call.diagnostics.record(.callkitTimeout)
            CallDiagnostics.report(.callkitTimeout, trace: call.diagnostics)
        }
    }
    
    fileprivate func showCallController(for call: Call, userInitiated: Bool) {
        guard activeCallsByUuid[call.uuid] != nil else { return }
        callNavigation.show(id: call.uuid, title: call.name, automatically: !userInitiated) {
            let controller = UIStoryboard(name: "VoIP", bundle: nil)
                .instantiateViewController(withIdentifier: "VideoCallController") as! VideoCallController
            controller.loadViewIfNeeded()
            call.delegate = controller
            return controller
        }
    }

    func muteCall(_ call: Call, value: Bool) {
        let muteCallAction = CXSetMutedCallAction(call: call.uuid, muted: value);
        callController.request(CXTransaction(action: muteCallAction), completion: { error in
            if let error = error {
                call.diagnostics.recordError(.callkitStart, error: error)
                CallDiagnostics.report(.callkitStart, trace: call.diagnostics)
            }
        });
    }
    
    func endCall(_ call: CallBase) {
        if let call = call as? Call { call.remoteEndRequested = !call.diagnostics.userEnded }
        guard activeCallsByUuid[call.uuid] != nil else {
            return;
        }
        let endCallAction = CXEndCallAction(call: call.uuid);
        let transaction = CXTransaction(action: endCallAction);
        callController.request(transaction) { error in
            if let error = error {
                #if targetEnvironment(simulator)
                call.reset();
                #else
                if let call = call as? Call { CallDiagnostics.report(.callkitStart, trace: call.diagnostics) }
                call.reset()
                DispatchQueue.main.async { self.callEnded(call) }
                #endif
            }
        }
    }
    
    func endCall(on account: BareJID, with jid: BareJID, sid: String, completionHandler: @escaping ()->Void) {
        logger.debug("endCall(on account) called");
        DispatchQueue.main.async {
            guard let call = self.activeCalls.first(where: { $0.account == account && $0.jid == jid && $0.sid == sid }) else {
                completionHandler();
                return;
            }
            (call as? Call)?.remoteEndRequested = true
            let endCallAction = CXEndCallAction(call: call.uuid);
            let transaction = CXTransaction(action: endCallAction);
            self.callController.request(transaction) { error in
                call.reset();
                completionHandler();
            }
        }
    }
    
    func endCall(on account: BareJID, sid: String, completionHandler: (()->Void)? = nil) {
        logger.debug("endCall(on account) called");
        DispatchQueue.main.async {
            guard let call = self.activeCalls.first(where: { $0.account == account && $0.sid == sid }) else {
                completionHandler?();
                return;
            }
            (call as? Call)?.remoteEndRequested = true
            let endCallAction = CXEndCallAction(call: call.uuid);
            let transaction = CXTransaction(action: endCallAction);
            self.callController.request(transaction) { error in
                call.reset();
                completionHandler?();
            }
        }
    }

    func recordSignal(account: BareJID, sid: String, stage: CallDiagnosticTrace.Stage, from sender: JID) {
        DispatchQueue.main.async {
            let fromOwnAccount = sender.bareJid == account
            guard let call = self.activeCalls.first(where: { $0.account == account && $0.sid == sid && ($0.jid == sender.bareJid || fromOwnAccount) }) as? Call else { return }
            if fromOwnAccount && call.direction == .incoming && (stage == .messageAccept || stage == .messageReject) { call.handledElsewhere = true }
            call.diagnostics.record(stage, code: fromOwnAccount ? 1 : 0)
        }
    }

    fileprivate func finished(_ call: Call) {
        // reset calls this on the main queue. Remove the completed call before
        // queued session-termination callbacks can request a second CallKit end.
        assert(Thread.isMainThread)
        guard self.activeCallsByUuid[call.uuid] != nil else { return }
        self.provider.reportCall(with: call.uuid, endedAt: Date(), reason: call.diagnostics.shouldReportEarlyEnd ? .failed : .remoteEnded)
        self.callEnded(call)
    }
    private func callEnded(_ call: CallBase) {
        // Keep the call's connection demand until reset has sent termination
        // and released media. reset -> finished -> callEnded removes it once.
        if let call = call as? Call, call.state != .ended { call.reset(); return }
        callNavigation.end(id: call.uuid)
        self.activeCallsByUuid.removeValue(forKey: call.uuid);
        if let idx = self.activeCalls.firstIndex(where: { $0 === call }) {
            self.activeCalls.remove(at: idx);
        }
    }
}

protocol CallBase: AnyObject, CustomStringConvertible {
    
    var account: BareJID { get }
    var jid: BareJID { get }
    var sid: String { get }
    
    var uuid: UUID { get }
    
    var name: String { get }
    
    var remoteHandle: CXHandle { get }
    
    var media: [Call.Media] { get }
    
    func isEqual(_ call: CallBase) -> Bool;
    
    func reset();
    
    func start(completionHandler: @escaping (Result<Void,Error>)->Void);
    
    func accept(offerMedia: [Call.Media], completionHandler: @escaping (Result<Void,Error>)->Void);
    
    func ringing();
    
    func end();
    
    func mute(value: Bool);
}

class Call: NSObject, CallBase, JingleSessionActionDelegate {
    
    let uuid = UUID();
    
    var name: String {
        return DBRosterStore.instance.item(for: client, jid: JID(jid))?.name ?? jid.stringValue;
    }
    
    var remoteHandle: CXHandle {
        return CXHandle(type: .generic, value: jid.stringValue);
    }
    
    let client: XMPPClient;
    let jid: BareJID;
    let sid: String;
    let direction: Direction;
    let media: [Media]
    
    var account: BareJID {
        return client.userBareJid;
    }
    
    private(set) var state: State = .new;
    
    var webrtcSid: String? = String(UInt64.random(in: UInt64.min...UInt64.max));
    
    private(set) var currentConnection: RTCPeerConnection?;
    
    weak var delegate: CallDelegate? {
        didSet {
            delegate?.callDidStart(self);
            // Media may already be established by a locked-screen answer.
            if let track = localVideoTrack { delegate?.call(self, didReceiveLocalVideoTrack: track) }
            for receiver in currentConnection?.receivers ?? [] {
                if let track = receiver.track as? RTCVideoTrack {
                    delegate?.call(self, didReceiveRemoteVideoTrack: track, forStream: "RTCmS", fromReceiver: receiver.receiverId)
                }
            }
        }
    }
    fileprivate(set) var session: JingleManager.Session? {
        didSet {
            session?.$state.removeDuplicates().sink(receiveValue: { [weak self] state in
                guard let that = self else {
                    return;
                }
                that.diagnostics.record(.sessionState, code: state == .accepted ? 1 : (state == .terminated ? 2 : 0))
                switch state {
                case .accepted:
                    switch that.direction {
                    case .incoming:
                        break;
                    case .outgoing:
                        that.acceptedOutgingCall();
                    }
                case .terminated:
                    that.sessionTerminated()
                default:
                    break;
                }
            }).store(in: &cancellables);
        }
    }

    private var establishingSessions: [JingleManager.Session] = [];
    
    private var localCandidates = CallCandidateBuffer<RTCIceCandidate>()
    private var localCandidatesReady = false
    private var pendingRemoteCandidates = CallCandidateBuffer<(Jingle.Transport.ICEUDPTransport.Candidate, String)>()
    let diagnostics: CallDiagnosticTrace
    var remoteEndRequested = false
    var handledElsewhere = false
    private var answerRequested = false
    
    private(set) var localVideoSource: RTCVideoSource?;
    private(set) var localVideoTrack: RTCVideoTrack?;
    private(set) var localAudioTrack: RTCAudioTrack?;
    #if targetEnvironment(simulator)
    private(set) var localCapturer: RTCFileVideoCapturer?;
    #else
    private(set) var localCapturer: RTCCameraVideoCapturer?;
    #endif
    private(set) var localCameraDeviceID: String?;
    
    private var cancellables: Set<AnyCancellable> = [];
    
    override var description: String {
        return "Call[on: \(client.userBareJid), with: \(jid), sid: \(sid), id: \(uuid)]";
    }
    
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier!, category: "voip");
    
    init(client: XMPPClient, with jid: BareJID, sid: String, direction: Direction, media: [Media], trace: CallDiagnosticTrace? = nil) {
        self.client = client;
        self.jid = jid;
        self.sid = sid;
        self.media = media;
        self.direction = direction;
        self.diagnostics = trace ?? CallDiagnosticTrace(incoming: direction == .incoming, video: media.contains(.video), account: client.userBareJid.stringValue)
    }
    
    func isEqual(_ call: CallBase) -> Bool {
        guard let c = call as? Call else {
            return false;
        }
        return c.account == account && c.jid == jid && c.sid == sid;
    }
    
    func start(completionHandler: @escaping (Result<Void,Error>)->Void) {
        do { try prepareAudioSession() }
        catch { completionHandler(.failure(error)); return }
        presentCallIfActive()
        initiateOutgoingCall(completionHandler: completionHandler);
    }
    
    func accept(offerMedia: [Media], completionHandler: @escaping (Result<Void, Error>) -> Void) {
        // Discovery/WebRTC setup is asynchronous. Configure before returning
        // success to CallKit, which then activates audio even while locked.
        do { try prepareAudioSession() }
        catch { completionHandler(.failure(error)); return }
        self.accept(offerMedia: offerMedia);
        presentCallIfActive()
        completionHandler(.success(Void()));
    }

    fileprivate var canPresentScreen: Bool {
        state != .ended && (direction == .outgoing || answerRequested)
    }

    func presentCallIfActive(userInitiated: Bool = false) {
        DispatchQueue.main.async {
            guard self.canPresentScreen else { return }
            CallManager.instance?.showCallController(for: self, userInitiated: userInitiated)
        }
    }

    private func prepareAudioSession() throws {
        do {
            try AudioSesion.configureCall(video: media.contains(.video))
            audioSession = AudioSesion(preferSpeaker: media.contains(.video))
            diagnostics.record(.audioConfigured, code: UIApplication.shared.applicationState.rawValue)
        } catch {
            diagnostics.recordError(.audioConfigured, error: error)
            CallDiagnostics.report(.audioConfiguration, trace: diagnostics)
            throw error
        }
    }
    
    func end() {
        if self.state == .new || self.state == .ringing {
            self.reject();
        } else {
            self.reset();
        }
    }
    
    private(set) var isMuted = false

    func mute(value: Bool) {
        isMuted = value
        delegate?.callStateChanged(self)
        self.localAudioTrack?.isEnabled = !value;
        self.localVideoTrack?.isEnabled = !value;
        let infos: [Jingle.SessionInfo] = self.localSessionDescription?.contents.filter({ $0.description?.media == "audio" || $0.description?.media == "video" }).map({ $0.name }).map({ value ? .mute(contentName: $0) : .unmute(contentName: $0) }) ?? [];
        if !infos.isEmpty {
            session?.sessionInfo(infos);
        }
    }
    
    func ringing() {
        CallHistoryStore.shared.begin(id: uuid, account: account.stringValue, peer: jid.stringValue, sessionID: sid, incoming: direction == .incoming, video: media.contains(.video))
        if direction == .incoming {
            session = JingleManager.instance.session(forCall: self);
        }
        if webrtcSid == nil { webrtcSid = String(UInt64.random(in: UInt64.min...UInt64.max)) }
        changeState(.ringing);
    }
    
    func reset() {
         DispatchQueue.main.async {
             guard self.state != .ended else { return }
             CallHistoryStore.shared.finish(account: self.account.stringValue, peer: self.jid.stringValue, sessionID: self.sid, locallyEnded: self.diagnostics.userEnded, answered: self.answerRequested, elsewhere: self.handledElsewhere, remotelyDeclined: self.diagnostics.remotelyDeclined)
             self.diagnostics.record(.ended)
             if self.diagnostics.shouldReportEarlyEnd { CallDiagnostics.report(.endedBeforeConnected, trace: self.diagnostics) }
             CallDiagnostics.report(.callEnded, trace: self.diagnostics)
             if self.state == .connected { self.reportConnectionSnapshot() }
             self.currentConnection?.close();
             self.currentConnection = nil;
             if self.localCapturer != nil {
                #if targetEnvironment(simulator)
                self.localCapturer?.stopCapture();
                #else
                self.logger.debug("\(self), stopping local capturer: \(self.localCapturer)");
                self.localCapturer?.stopCapture(completionHandler: {
                    self.localCapturer = nil;
                })
                #endif
             }
             self.localVideoTrack = nil;
             self.localAudioTrack = nil;
             self.localVideoSource = nil;
             self.audioSession = nil
             self.delegate?.callDidEnd(self);
             _ = self.session?.terminate();
             self.session = nil;
             self.delegate = nil;
             for session in self.establishingSessions {
                 session.terminate();
             }
             self.establishingSessions.removeAll();
             self.state = .ended;
             CallManager.instance?.finished(self)
         }
     }
    
    enum Media: String {
        case audio
        case video
        
        static func from(string: String?) -> Media? {
            guard let v = string else {
                return nil;
            }
            return Media(rawValue: v);
        }
        
        var avmedia: AVMediaType {
            switch self {
            case .audio:
                return .audio
            case .video:
                return .video;
            }
        }
    }

    enum Direction {
        case incoming
        case outgoing
    }
    
    enum State {
        case new
        case ringing
        case connecting
        case connected
        case ended
    }

    func initiateOutgoingCall(with callee: JID? = nil, completionHandler: @escaping (Result<Void,Error>)->Void) {
        guard let client = XmppService.instance.getClient(for: account), client.isConnected else {
            diagnostics.record(.clientUnavailable)
            CallDiagnostics.report(.clientUnavailable, trace: diagnostics)
            completionHandler(.failure(ErrorCondition.item_not_found));
            return;
        }
        var withJingle: [JID] = [];
        var withJMI: [JID] = [];
        
        if let jid = callee {
            withJingle.append(jid);
        } else {
            let presences = PresenceStore.instance.presences(for: jid, context: client);
            for presence in presences {
                if let jid = presence.from, let capsNode = presence.capsNode {
                    if let features = DBCapabilitiesCache.instance.getFeatures(for: capsNode) {
                        if features.contains(JingleModule.XMLNS) && features.contains(Jingle.Transport.ICEUDPTransport.XMLNS) && features.contains("urn:xmpp:jingle:apps:rtp:audio") {
                            withJingle.append(jid);
                            if features.contains(JingleModule.MESSAGE_INITIATION_XMLNS) {
                                withJMI.append(jid);
                            }
                        }
                    }
                }
            }
        }
                
        self.diagnostics.record(.capabilities, count: withJingle.count)
        self.changeState(.ringing);
        initiateWebRTC(offerMedia: media, completionHandler: { result in
            switch result {
            case .success(_):
                completionHandler(.success(Void()));
                if withJMI.count == withJingle.count {
                    self.diagnostics.record(.messageInitiation, count: withJMI.count)
                    let session = JingleManager.instance.open(for: client, with: JID(self.jid), sid: self.sid, role: .initiator, initiationType: .message);
                    self.session = session;
                    session.initiate(descriptions: self.media.map({ Jingle.MessageInitiationAction.Description(xmlns: "urn:xmpp:jingle:apps:rtp:1", media: $0.rawValue) })).sink(receiveCompletion: { result in
                        if case .failure(let error) = result { self.diagnostics.recordError(.sessionInitiationFailed, error: error); CallDiagnostics.report(.sessionInitiation, trace: self.diagnostics) }
                    }, receiveValue: { _ in }).store(in: &self.cancellables)
                } else {
                    // we need to establish multiple 1-1 sessions...
                    guard let peerConnection = self.currentConnection else {
                        return;
                    }
                    self.generateOfferAndSet(peerConnection: peerConnection, creatorProvider: { _ in Jingle.Content.Creator.initiator }, localRole: .initiator,  completionHandler: { result in
                        switch result {
                        case .failure(_):
                            self.reset();
                        case .success(let sdp):
                            DispatchQueue.main.async {
                                self.diagnostics.record(.iqInitiation, count: withJingle.count)
                                for jid in withJingle {
                                    let session = JingleManager.instance.open(for: client, with: jid, sid: self.sid, role: .initiator, initiationType: .iq);
                                    session.$state.removeDuplicates().receive(on: DispatchQueue.main).sink(receiveValue: { state in
                                        switch state {
                                        case .accepted:
                                            guard self.session == nil else {
                                                session.terminate();
                                                return;
                                            }
                                            for sess in self.establishingSessions {
                                                if sess.account == session.account && sess.jid == session.jid && sess.sid == session.sid {
                                                } else {
                                                    sess.terminate();
                                                }
                                            }
                                            self.establishingSessions.removeAll();
                                            self.session = session;
                                            self.changeState(.connecting);
                                            self.connectRemoteSDPPublishers(session: session);
                                            self.enableLocalCandidates();
                                        case .terminated:
                                            if let idx = self.establishingSessions.firstIndex(where: { $0.account == session.account && $0.jid == session.jid && $0.sid == session.sid }) {
                                                self.establishingSessions.remove(at: idx);
                                            }
                                            if self.establishingSessions.isEmpty && self.session == nil {
                                                self.diagnostics.record(.sessionInitiationFailed)
                                                CallDiagnostics.report(.sessionInitiation, trace: self.diagnostics)
                                                self.reset();
                                            }
                                        default:
                                            break;
                                        }
                                    }).store(in: &self.cancellables);
                                    self.establishingSessions.append(session);
                                    session.initiate(contents: sdp.contents, bundle: sdp.bundle).sink(receiveCompletion: { result in
                                        if case .failure(let error) = result { self.diagnostics.recordError(.sessionInitiationFailed, error: error); CallDiagnostics.report(.sessionInitiation, trace: self.diagnostics) }
                                    }, receiveValue: { _ in }).store(in: &self.cancellables)
                                }
                            }
                        }
                    })
                }
            case .failure(let err):
                completionHandler(.failure(err));
            }
        })
    }
        
    private func acceptedOutgingCall() {
        guard let session = session, session.initiationType == .message, state == .ringing, let peerConnection = self.currentConnection else {
            return;
        }
        changeState(.connecting);
        generateOfferAndSet(peerConnection: peerConnection, creatorProvider: session.contentCreator(of:), localRole: session.role, completionHandler: { result in
            switch result {
            case .success(let sdp):
                guard let session = self.session else {
                    self.reset();
                    return
                }
                self.connectRemoteSDPPublishers(session: session);
                session.initiate(contents: sdp.contents, bundle: sdp.bundle).sink(receiveCompletion: { result in
                                        if case .failure(let error) = result { self.diagnostics.recordError(.sessionInitiationFailed, error: error); CallDiagnostics.report(.sessionInitiation, trace: self.diagnostics) }
                                    }, receiveValue: { _ in }).store(in: &self.cancellables)
                self.enableLocalCandidates()
            case .failure(_):
                self.reset();
            }
        });
    }
    
    private func connectRemoteSDPPublishers(session: JingleManager.Session) {
        session.setDelegate(self);
    }
        
    static let VALID_SERVICE_TYPES = ["stun", "stuns", "turn", "turns"];
    
    func initiateWebRTC(offerMedia media: [Media], completionHandler: @escaping (Result<Void,Error>)->Void) {
        diagnostics.record(.discoveryStarted)
        if let module: ExternalServiceDiscoveryModule = XmppService.instance.getClient(for: self.account)?.module(.externalServiceDiscovery), module.isAvailable {
            module.discover(from: nil, type: nil, completionHandler: { result in
                switch result {
                case .success(let services):
                    var servers: [RTCIceServer] = [];
                    for service in services {
                        if let server = service.rtcIceServer() {
                            servers.append(server);
                        }
                    }
                    self.diagnostics.record(.discoveryComplete, count: services.count)
                    self.diagnostics.record(.iceServicesRejected, count: services.count - servers.count)
                    self.diagnostics.record(.stunServers, count: servers.filter { $0.urlStrings.contains { $0.hasPrefix("stun:") || $0.hasPrefix("stuns:") } }.count)
                    self.diagnostics.record(.turnServers, count: servers.filter { $0.urlStrings.contains { $0.hasPrefix("turn:") || $0.hasPrefix("turns:") } }.count)
                    if servers.isEmpty { CallDiagnostics.report(.noIceServers, trace: self.diagnostics) }
                    self.initiateWebRTC(iceServers: servers, offerMedia: media, completionHandler: completionHandler);
                case .failure(let error):
                    self.diagnostics.recordError(.discoveryFailed, error: error)
                    CallDiagnostics.report(.discoveryFailed, trace: self.diagnostics)
                    self.initiateWebRTC(iceServers: [], offerMedia: media, completionHandler: completionHandler);
                }
            })
        } else {
            diagnostics.record(.discoveryUnavailable)
            CallDiagnostics.report(.noIceServers, trace: diagnostics)
            initiateWebRTC(iceServers: [], offerMedia: media, completionHandler: completionHandler);
        }
    }
    
    #if targetEnvironment(simulator)
//    var repeatingVideoTimer: Timer?;
    #endif
    
    private(set) var audioSession: AudioSesion?;
    
    private func initiateWebRTC(iceServers: [RTCIceServer], offerMedia media: [Media], completionHandler: @escaping (Result<Void,Error>)->Void) {
        self.currentConnection = VideoCallController.initiatePeerConnection(iceServers: iceServers, withDelegate: self);
        diagnostics.record(.peerCreated, code: currentConnection == nil ? 0 : 1)
        diagnostics.record(.microphonePermission, code: AVCaptureDevice.authorizationStatus(for: .audio).rawValue)
        if self.currentConnection != nil {
            if media.contains(.audio) {
                self.localAudioTrack = VideoCallController.peerConnectionFactory.audioTrack(withTrackId: "audio-" + UUID().uuidString);
                if let localAudioTrack = self.localAudioTrack {
                    localAudioTrack.isEnabled = !isMuted
                    self.currentConnection?.add(localAudioTrack, streamIds: ["RTCmS"]);
                }
            }
            #if targetEnvironment(simulator)
            let hasAvPermission = true;
            #else
            let hasAvPermission = AVCaptureDevice.authorizationStatus(for: .video) == .authorized;
            #endif
            if media.contains(.video) { diagnostics.record(.cameraPermission, code: hasAvPermission ? 1 : 0) }
            if media.contains(.video) && hasAvPermission {
                let videoSource = VideoCallController.peerConnectionFactory.videoSource();
                self.localVideoSource = videoSource;
                let localVideoTrack = VideoCallController.peerConnectionFactory.videoTrack(with: videoSource, trackId: "video-" + UUID().uuidString);
                localVideoTrack.isEnabled = !isMuted
                self.localVideoTrack = localVideoTrack;
                #if targetEnvironment(simulator)
                let localVideoCapturer = RTCFileVideoCapturer(delegate: videoSource)
                #else
                let localVideoCapturer = RTCCameraVideoCapturer(delegate: videoSource);
                #endif
                self.localCapturer = localVideoCapturer;
                
                #if targetEnvironment(simulator)
                localVideoCapturer.startCapturing(fromFileNamed: "foreman.mp4", onError: { error in
                    self.diagnostics.recordError(.cameraFailed, error: error)
                    CallDiagnostics.report(.cameraFailed, trace: self.diagnostics)
                    self.logger.debug("failed to start video capturer: \(error)");
                });
                self.delegate?.call(self, didReceiveLocalVideoTrack: localVideoTrack);
                self.currentConnection?.add(localVideoTrack, streamIds: ["RTCmS"]);
                completionHandler(.success(Void()))
                #else
                if let device = RTCCameraVideoCapturer.captureDevices().first(where: { $0.position == .front }), let format = RTCCameraVideoCapturer.format(for: device, preferredOutputPixelFormat: localVideoCapturer.preferredOutputPixelFormat()) {
                    self.logger.debug("\(self), starting video capture on: \(device), with: \(format), fps: \(RTCCameraVideoCapturer.fps(for: format))");
                    self.localCameraDeviceID = device.uniqueID;
                    localVideoCapturer.startCapture(with: device, format: format, fps: RTCCameraVideoCapturer.fps(for:  format), completionHandler: { error in
                        if let error = error { self.diagnostics.recordError(.cameraFailed, error: error); CallDiagnostics.report(.cameraFailed, trace: self.diagnostics) }
                        self.logger.debug("\(self), video capturer started!");

                    });
                    self.delegate?.call(self, didReceiveLocalVideoTrack: localVideoTrack);
                    self.currentConnection?.add(localVideoTrack, streamIds: ["RTCmS"]);
                    completionHandler(.success(Void()));
                } else {
                    diagnostics.record(.cameraUnavailable)
                    CallDiagnostics.report(.cameraFailed, trace: diagnostics)
                    completionHandler(.failure(ErrorCondition.not_authorized));
                }
                #endif
            } else {
                completionHandler(.success(Void()));
            }
        } else {
            CallDiagnostics.report(.peerCreation, trace: diagnostics)
            completionHandler(.failure(ErrorCondition.internal_server_error));
        }
    }

    func accept(offerMedia media: [Media]) {
        answerRequested = true
        guard let session = self.session else {
            reset();
            return;
        }
        changeState(.connecting);
        initiateWebRTC(offerMedia: media, completionHandler: { result in
            switch result {
            case .success(_):
                guard self.currentConnection != nil else {
                    self.reject();
                    return;
                }
                session.accept();
                self.connectRemoteSDPPublishers(session: session);
            case .failure(_):
                // there was an error, so we should reject this call
                self.reject();
            }
        })
    }
    
    func reject() {
        guard let session = self.session else {
            reset();
            return;
        }
        session.decline();
        reset();
    }
    
    private var localSessionDescription: SDP?;
    private var remoteSessionDescription: SDP?;
    
    private let remoteSessionSemaphore = DispatchSemaphore(value: 1);
    
    public func received(action: JingleManager.Session.Action) {
        guard let peerConnection = self.currentConnection, let session = self.session else {
            return;
        }
        
            
        remoteSessionSemaphore.wait();
            
        if case let .transportAdd(candidate, contentName) = action {
            diagnostics.record(.remoteCandidate)
            if remoteSessionDescription == nil {
                pendingRemoteCandidates.append((candidate, contentName))
                diagnostics.record(.remoteCandidateQueued, count: pendingRemoteCandidates.count)
            } else {
                addJingleCandidate(candidate, contentName: contentName, peerConnection: peerConnection)
            }
            remoteSessionSemaphore.signal();
            return;
        }
            
        let result = apply(action: action, on: self.remoteSessionDescription);
            
        guard let newSDP = result else {
            remoteSessionSemaphore.signal();
            return;
        }
            
        let prevLocalSDP = self.localSessionDescription;
        setRemoteDescription(newSDP, peerConnection: peerConnection, session: session, completionHandler: { result in
            self.remoteSessionSemaphore.signal();
            switch result {
            case .failure(let error):
                self.diagnostics.recordError(.remoteDescription, error: error)
                CallDiagnostics.report(.remoteDescription, trace: self.diagnostics)
                self.logger.error("error setting remote description: \(error)");
                self.reset();
            case .success(let localSDP):
                if let sdp = localSDP {
                    if prevLocalSDP != nil {
                        let changes = sdp.diff(from: prevLocalSDP!);
                        if let addSDP = changes[.add] {
                            _ = session.contentModify(action: .accept, contents: addSDP.contents, bundle: addSDP.bundle);
                        }
                        if let modifySDP = changes[.modify] {
                            // can we safely ignore this?
                        }
                    } else {
                        _ = session.accept(contents: sdp.contents, bundle: sdp.bundle)
                        self.enableLocalCandidates()
                    }
                }
                break;
            }
        });
    }
        
    private func apply(action: JingleManager.Session.Action, on prevSDP: SDP?) -> SDP? {
        switch action {
        case .contentSet(let newSDP):
            return newSDP;
        case .contentApply(let action, let diffSDP):
            switch action {
            case .add, .accept, .remove, .modify:
                return prevSDP?.applyDiff(action: action, diff: diffSDP);
            }
        case .transportAdd(_, _):
            return nil;
        case .sessionInfo(let infos):
            for info in infos {
                logger.debug("\(self), received session info: \(String(describing: info))")
            }
            return nil;
        }
    }
    
    private func setRemoteDescription(_ remoteDescription: SDP, peerConnection: RTCPeerConnection, session: JingleSession, completionHandler: @escaping (Result<SDP?,Error>)->Void) {
        logger.debug("\(self), setting remote description: \(remoteDescription.toString(withSid: "", localRole: session.role, direction: .incoming))");
        peerConnection.setRemoteDescription(RTCSessionDescription(type: self.direction == .incoming ? .offer : .answer, sdp: remoteDescription.toString(withSid: self.webrtcSid!, localRole: session.role, direction: .incoming)), completionHandler: { err in
            guard let error = err else {
                self.remoteSessionDescription = remoteDescription;
                self.diagnostics.record(.remoteDescription)
                for (candidate, contentName) in self.pendingRemoteCandidates.drain(ready: true) {
                    self.addJingleCandidate(candidate, contentName: contentName, peerConnection: peerConnection)
                }
                if peerConnection.signalingState == .haveRemoteOffer {
                    self.generateAnswerAndSet(peerConnection: peerConnection, creatorProvider: session.contentCreator(of:), localRole: session.role, completionHandler: { result in
                        switch result {
                        case .success(let localSDP):
                            completionHandler(.success(localSDP));
                        case .failure(let error):
                            completionHandler(.failure(error));
                        }
                    })
                } else {
                    completionHandler(.success(nil));
                }
                return;
            }
            completionHandler(.failure(error));
        });
    }
    
    private func generateOfferAndSet(peerConnection: RTCPeerConnection, creatorProvider: @escaping (String)->Jingle.Content.Creator, localRole: Jingle.Content.Creator, completionHandler: @escaping (Result<SDP,Error>)->Void) {
        logger.debug("\(self), generating offer");
        diagnostics.record(.localOffer)
        peerConnection.offer(for: VideoCallController.defaultCallConstraints, completionHandler: { sdpOffer, err in
            guard let error = err else {
                self.setLocalDescription(peerConnection: peerConnection, sdp: sdpOffer!, creatorProvider: creatorProvider, localRole: localRole, completionHandler: completionHandler);
                return;
            }
            self.diagnostics.recordError(.localOffer, error: error)
            CallDiagnostics.report(.offer, trace: self.diagnostics)
            completionHandler(.failure(error));
        });
    };
        
    private func generateAnswerAndSet(peerConnection: RTCPeerConnection, creatorProvider: @escaping (String)->Jingle.Content.Creator, localRole: Jingle.Content.Creator, completionHandler: @escaping (Result<SDP,Error>)->Void) {
        logger.debug("\(self), generating answer");
        diagnostics.record(.localAnswer)
        peerConnection.answer(for: VideoCallController.defaultCallConstraints, completionHandler: { sdpAnswer, err in
            guard let error = err else {
                self.setLocalDescription(peerConnection: peerConnection, sdp: sdpAnswer!, creatorProvider: creatorProvider, localRole: localRole, completionHandler: completionHandler);
                return;
            }
            self.diagnostics.recordError(.localAnswer, error: error)
            CallDiagnostics.report(.answer, trace: self.diagnostics)
            completionHandler(.failure(error));
        });
    }
    
    private func setLocalDescription(peerConnection: RTCPeerConnection, sdp localSDP: RTCSessionDescription, creatorProvider: @escaping (String)->Jingle.Content.Creator, localRole: Jingle.Content.Creator, completionHandler: @escaping (Result<SDP,Error>)->Void) {
        logger.debug("\(self), setting local description: \(localSDP.sdp)");
        peerConnection.setLocalDescription(localSDP, completionHandler: { err in
            guard let error = err else {
                // session may be unavailable, and we need it to get content creator from it.. or we may have many sessions for a single RTCPeerConnection (initiating outgoing call using plain Jingle)
                guard let (sdp, _) = SDP.parse(sdpString: JingleSDPParserInput.prepare(localSDP.sdp), creatorProvider: creatorProvider, localRole: localRole) else {
                    self.diagnostics.record(.localSDPInvalid)
                    CallDiagnostics.report(.localSDPInvalid, trace: self.diagnostics)
                    completionHandler(.failure(ErrorCondition.not_acceptable));
                    return;
                }
                self.localSessionDescription = sdp;
                self.diagnostics.record(.localDescription)
                completionHandler(.success(sdp));
                return;
            }
            self.diagnostics.recordError(.localDescription, error: error)
            CallDiagnostics.report(.localDescription, trace: self.diagnostics)
            completionHandler(.failure(error));
        });
    }
    
    func changeState(_ state: State) {
        self.state = state;
        let stage: CallDiagnosticTrace.Stage
        switch state {
        case .new: stage = .created
        case .ringing: stage = .ringing
        case .connecting: stage = .connecting
        case .connected: stage = .connected
        case .ended: stage = .ended
        }
        diagnostics.record(stage)
        if state == .connecting {
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                guard let self = self, self.state == .connecting else { return }
                CallDiagnostics.report(.connectionTimeout, trace: self.diagnostics)
            }
        }
        if state == .connected {
            CallHistoryStore.shared.connected(account: account.stringValue, peer: jid.stringValue, sessionID: sid)
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self = self, self.state == .connected else { return }
                self.reportConnectionSnapshot()
            }
        }
        self.delegate?.callStateChanged(self);
    }

    private func reportConnectionSnapshot() {
        guard CallDiagnostics.enabled else { return }
        diagnostics.record(.audioTrackEnabled, code: localAudioTrack?.isEnabled == true ? 1 : 0)
        guard let connection = currentConnection else { return }
        connection.statistics { report in
            for value in report.statistics.values {
                guard (value.values["kind"] as? String ?? value.values["mediaType"] as? String) == "audio" else { continue }
                if value.type == "outbound-rtp", let bytes = value.values["bytesSent"] as? NSNumber {
                    self.diagnostics.record(.audioBytesSent, count: bytes.intValue)
                }
                if value.type == "inbound-rtp", let bytes = value.values["bytesReceived"] as? NSNumber {
                    self.diagnostics.record(.audioBytesReceived, count: bytes.intValue)
                }
            }
            CallDiagnostics.report(.connectionSnapshot, trace: self.diagnostics)
        }
    }
    
    func switchCameraDevice() {
        #if targetEnvironment(simulator)
        #else
        if let localCapturer = self.localCapturer, let deviceID = self.localCameraDeviceID {
            let position = RTCCameraVideoCapturer.captureDevices().first(where: { $0.uniqueID == deviceID })?.position ?? .front;
            if let newCamera = RTCCameraVideoCapturer.captureDevices().first(where: { $0.position != position }), let format = RTCCameraVideoCapturer.format(for: newCamera, preferredOutputPixelFormat: localCapturer.preferredOutputPixelFormat()) {
                self.localCameraDeviceID = newCamera.uniqueID;
                localCapturer.startCapture(with: newCamera, format: format, fps: RTCCameraVideoCapturer.fps(for: format));
            }
        }
        #endif
    }

}

protocol CallDelegate: AnyObject {
    
    func callDidStart(_ sender: Call);
    func callDidEnd(_ sender: Call);
    
    func callStateChanged(_ sender: Call);
    
    func call(_ sender: Call, didReceiveLocalVideoTrack localTrack: RTCVideoTrack);
    func call(_ sender: Call, didReceiveRemoteVideoTrack remoteTrack: RTCVideoTrack, forStream stream: String, fromReceiver: String);

    func call(_ sender: Call, goneRemoteVideoTrack remoteTrack: RTCVideoTrack, fromReceiver: String);
    
}

extension CallManager: PKPushRegistryDelegate {
    
    func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
        let tokenString = pushCredentials.token.map { String(format: "%02.2hhx", $0) }.joined();
        logger.info("received updated VoIP push token");
        PushEventHandler.instance.pushkitDeviceId = tokenString;
    }
    
    func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        guard type == .voIP else { return }
        PushEventHandler.instance.pushkitDeviceId = nil
        logger.info("VoIP push token invalidated")
    }

    func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType, completion: @escaping () -> Void) {
        // need to redesign that.. it is impossible to cancel a call via pushkit..
        if let account = BareJID(payload.dictionaryPayload["account"] as? String) {
            logger.debug("received encrypted VoIP push");
            if let encryped = payload.dictionaryPayload["encrypted"] as? String, let ivStr = payload.dictionaryPayload["iv"] as? String {
                if let key = NotificationEncryptionKeys.key(for: account), let data = Data(base64Encoded: encryped), let iv = Data(base64Encoded: ivStr) {
                    logger.debug("got encrypted voip push with known key");
                    if let decoded = try? PushPayloadCipher.decrypt(iv: iv, key: key, payload: data) {
                        if let payload = try? JSONDecoder().decode(VoIPPayload.self, from: decoded) {
                            logger.debug("decoded voip payload successfully!");
                            if let sender = payload.sender, let client = XmppService.instance.getClient(for: account) {
                                // we require `media` to be present (even empty) in incoming push for jingle session initiation
                                if let media = payload.media {
                                    let trace = CallDiagnosticTrace(incoming: true, video: media.contains(.video), account: account.stringValue)
                                    trace.record(.voipPushReceived)
                                    trace.record(.voipPushDecoded)
                                    let call = Call(client: client, with: sender.bareJid, sid: payload.sid, direction: .incoming, media: media, trace: trace);
                                    let session = JingleManager.instance.open(for: client, with: sender,
                                        sid: payload.sid, role: .responder, initiationType: .message, reuseExisting: true)
                                    self.reportIncomingCall(call, source: .pushKit, completionHandler: { result in
                                        switch result {
                                        case .success(_):
                                            trace.record(.voipPushCallReported, code: 1)
                                        case .failure(_):
                                            trace.record(.voipPushCallReported, code: 0)
                                            session.decline();
                                        }
                                        completion();
                                    });
                                } else {
                                    self.endCall(on: account, with: sender.bareJid, sid: payload.sid, completionHandler: {
                                        self.logger.debug("ended call");
                                        completion()
                                    })
                                }
                                return;
                            }
                        }
                    }
                }
            }
        }
        
        let uuid = UUID();
        let update = CXCallUpdate();
        update.remoteHandle = CXHandle(type: .generic, value: "Unknown");
        provider.reportNewIncomingCall(with: uuid, update: update, completion: { error in
            if error == nil {
                self.provider.reportCall(with: uuid, endedAt: Date(), reason: .remoteEnded);
            }
            completion();
        })
    }
            
            
    class VoIPPayload: Decodable {
        public var sid: String;
        public var sender: JID?;
        public var media: [Call.Media]?;
        
        required public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self);
            sid = try container.decode(String.self, forKey: .sid)
            sender = try container.decodeIfPresent(JID.self, forKey: .sender);
            let media = try container.decodeIfPresent([String].self, forKey: .media);
            self.media = media?.map({ Call.Media.init(rawValue: $0)! });
            // -- and so on...
        }
        
        public enum CodingKeys: String, CodingKey {
            case sid
            case sender
            case media
        }
    }
}

extension Call: RTCPeerConnectionDelegate {
    
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
        diagnostics.record(.signalingState, code: stateChanged.rawValue)
        self.logger.debug("\(self), signaling state: \(stateChanged.rawValue)");
    }
        
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
    }
        
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
    }
        
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
        self.logger.debug("\(self), negotiation required");
    }
        
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        diagnostics.record(.iceState, code: newState.rawValue)
        switch newState {
        case .failed:
            CallDiagnostics.report(.iceFailed, trace: diagnostics)
        case .disconnected:
            break;
            //self.reset();
        case .connected, .completed:
            DispatchQueue.main.async {
                self.changeState(.connected);
            }
        default:
            break;
        }
    }
        
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        diagnostics.record(.gatheringState, code: newState.rawValue)
    }
        
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        diagnostics.record(.localCandidate)
        // Inspect only the standardized candidate type; never retain its address.
        let parts = candidate.sdp.split(separator: " ")
        if let index = parts.firstIndex(of: "typ"), index + 1 < parts.count {
            switch parts[index + 1] {
            case "relay": diagnostics.record(.localRelayCandidate)
            case "srflx": diagnostics.record(.localReflexiveCandidate)
            case "host": diagnostics.record(.localHostCandidate)
            default: break
            }
        }
        JingleManager.instance.dispatcher.async {
            self.localCandidates.append(candidate);
            self.sendLocalCandidates();
        }
    }
        
    private func enableLocalCandidates() {
        JingleManager.instance.dispatcher.async {
            self.localCandidatesReady = true
            self.sendLocalCandidates()
        }
    }

    private func sendLocalCandidates() {
        JingleManager.instance.dispatcher.async {
            guard self.localCandidatesReady, self.localSessionDescription != nil,
                  let session = self.session else { return }
            for candidate in self.localCandidates.drain(ready: true) {
                self.sendLocalCandidate(candidate, session: session)
            }
        }
    }

    private func addJingleCandidate(_ candidate: Jingle.Transport.ICEUDPTransport.Candidate,
                                    contentName: String, peerConnection: RTCPeerConnection) {
        guard let idx = remoteSessionDescription?.contents.firstIndex(where: { $0.name == contentName }) else {
            CallDiagnostics.report(.candidateRejected, trace: diagnostics)
            return
        }
        peerConnection.add(RTCIceCandidate(sdp: candidate.toSDP(), sdpMLineIndex: Int32(idx), sdpMid: contentName)) { error in
            if let error = error {
                self.diagnostics.recordError(.remoteCandidate, error: error)
                CallDiagnostics.report(.candidateRejected, trace: self.diagnostics)
            }
        }
    }
        
    private func sendLocalCandidate(_ candidate: RTCIceCandidate, session: JingleManager.Session) {
        guard let jingleCandidate = Jingle.Transport.ICEUDPTransport.Candidate(fromSDP: candidate.sdp) else {
            return;
        }
        guard let mid = candidate.sdpMid else {
            return;
        }
        guard let sdp = self.localSessionDescription else {
            return;
        }
        
        guard let content = sdp.contents.first(where: { c -> Bool in
            return c.name == mid;
        }), let transport = content.transports.first(where: {t -> Bool in
            return (t as? Jingle.Transport.ICEUDPTransport) != nil;
        }) as? Jingle.Transport.ICEUDPTransport else {
            return;
        }
        
        _ = session.transportInfo(contentName: mid, transport: Jingle.Transport.ICEUDPTransport(pwd: transport.pwd, ufrag: transport.ufrag, candidates: [jingleCandidate]));
    }
    
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {
            
    }
        
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
            
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams mediaStreams: [RTCMediaStream]) {
        diagnostics.record(rtpReceiver.track is RTCAudioTrack ? .remoteAudioTrack : .remoteVideoTrack)
        logger.debug("\(self), added receiver: \(rtpReceiver.receiverId)");
        if let track = rtpReceiver.track as? RTCVideoTrack, let stream = mediaStreams.first {
            let mid = peerConnection.transceivers.first(where: { $0.receiver.receiverId == rtpReceiver.receiverId })?.mid;
            logger.debug("\(self), added video track: \(track), \(peerConnection.transceivers.map({ "[\($0.mid) - stopped: \($0.isStopped), \($0.receiver.receiverId), \($0.direction.rawValue)]" }).joined(separator: ", "))");
            self.delegate?.call(self, didReceiveRemoteVideoTrack: track, forStream: mid ?? stream.streamId, fromReceiver: rtpReceiver.receiverId);
        }
    }
    
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove rtpReceiver: RTCRtpReceiver) {
        logger.debug("\(self), removed receiver: \(rtpReceiver.receiverId)");
        if let track = rtpReceiver.track as? RTCVideoTrack {
            logger.debug("\(self), removed video track: \(track)");
            self.delegate?.call(self, goneRemoteVideoTrack: track, fromReceiver: rtpReceiver.receiverId);
        }
    }
    
    func peerConnection(_ peerConnection: RTCPeerConnection, didStartReceivingOn transceiver: RTCRtpTransceiver) {
        if transceiver.direction == .recvOnly || transceiver.direction == .sendRecv {
            if transceiver.mediaType == .video {
                logger.debug("\(self), got video transceiver");
//                guard let track = transceiver.receiver.track as? RTCVideoTrack else {
//                    return;
//                }
//                self.delegate?.call(self, didReceiveRemoteVideoTrack: track)
            }
        }
        if transceiver.direction == .sendOnly || transceiver.direction == .sendRecv {
            if transceiver.mediaType == .video {
                guard let track = transceiver.sender.track as? RTCVideoTrack else {
                    return;
                }
                self.delegate?.call(self, didReceiveLocalVideoTrack: track)
            }
        }
    }
}

extension Call {
    
    func sessionTerminated() {
        diagnostics.record(.sessionTerminated)
        DispatchQueue.main.async {
            CallManager.instance?.endCall(self);
        }
    }
    
    func addRemoteCandidate(_ candidate: RTCIceCandidate) {
        DispatchQueue.main.async {
        guard let peerConnection = self.currentConnection else {
                return;
            }
            peerConnection.add(candidate);
        }
    }
    
    
}
