#if os(iOS)
import AVFoundation
@preconcurrency import GoogleInteractiveMediaAds
import UIKit

@MainActor public protocol EngageContentPlaybackController: AnyObject {
    var isPlaying: Bool { get }
    func pauseContent()
    func resumeContent()
}

@MainActor public final class EngageAVPlayerContentController: EngageContentPlaybackController {
    public let player: AVPlayer
    public init(player: AVPlayer) { self.player = player }
    public var isPlaying: Bool { player.timeControlStatus == .playing }
    public func pauseContent() { player.pause() }
    public func resumeContent() { player.play() }
}

@MainActor
public final class EngageVideoAdSession: NSObject, @preconcurrency IMAAdsLoaderDelegate, @preconcurrency IMAAdsManagerDelegate {
    private let creative: LoadedCreative
    private weak var contentPlayer: AVPlayer?
    private weak var contentController: (any EngageContentPlaybackController)?
    private weak var container: UIView?
    private weak var controller: UIViewController?
    private let rewarded: Bool
    private let vastMarkup: String
    private let ownsDisplayTransition: Bool
    private let handler: EngageEventHandler?
    private var friendlyObstructions: [EngageFriendlyObstruction]
    private let adsLoader = IMAAdsLoader(settings: nil)
    private var adsManager: IMAAdsManager?
    private var displayContainer: IMAAdDisplayContainer?
    private var contentPlayhead: IMAAVPlayerContentPlayhead?
    private var contentWasPlaying = false
    private var contentPausedForAd = false
    private var rewardSent = false
    private var creativeCompleted = false
    private var visibilityTask: Task<Void, Never>?
    private var verificationTask: Task<Void, Never>?
    private var rewardEligible = false
    private var displayStarted = false
    private var readinessTask: Task<Void, Never>?
    private var destroyed = false
    private var terminal = false
    private var loadRequested = false

    init(creative: LoadedCreative, contentPlayer: AVPlayer?, adContainer: UIView,
         viewController: UIViewController, rewarded: Bool = false, vastMarkup: String? = nil,
         contentController: (any EngageContentPlaybackController)? = nil,
         friendlyObstructions: [EngageFriendlyObstruction] = [],
         eventHandler: EngageEventHandler? = nil) throws {
        guard vastMarkup != nil || creative.kind == .vast || (creative.kind == .native && creative.native?.assets.contains(where: {
            if case .video = $0.value { return true }; return false
        }) == true) else { throw EngageError.unsupported("Video session requires VAST markup") }
        self.creative = creative; self.contentPlayer = contentPlayer; self.container = adContainer
        self.contentController = contentController
        self.controller = viewController; self.rewarded = rewarded; self.handler = eventHandler
        self.friendlyObstructions = friendlyObstructions
        self.vastMarkup = vastMarkup ?? creative.markup; self.ownsDisplayTransition = vastMarkup == nil
        if let contentPlayer { contentPlayhead = IMAAVPlayerContentPlayhead(avPlayer: contentPlayer) }
        super.init(); adsLoader.delegate = self
    }

    public func load() {
        guard !destroyed, !terminal, let container, let controller else { handler?(.error(.destroyed)); return }
        guard !loadRequested else { handler?(.error(.invalidState(expected: AdState.ready.rawValue, actual: "loading"))); return }
        guard let window = container.window, !container.bounds.isEmpty,
              !container.convert(container.bounds, to: window).intersection(window.bounds).isEmpty,
              UIApplication.shared.applicationState == .active, isVisible(container) else {
            handler?(.error(.rendering("Video ad container must be visible in the foreground before loading"))); return
        }
        do { try creative.bindPlayback { [weak self] in self?.destroy() } }
        catch { handler?(.error(error as? EngageError ?? .destroyed)); return }
        if rewarded, let scene = window.windowScene {
            NotificationCenter.default.addObserver(self, selector: #selector(backgrounded),
                name: UIScene.willDeactivateNotification, object: scene)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(backgrounded), name: UIApplication.didEnterBackgroundNotification, object: nil)
        loadRequested = true
        let display = IMAAdDisplayContainer(adContainer: container, viewController: controller, companionSlots: nil)
        displayContainer = display
        for obstruction in friendlyObstructions {
            guard obstruction.view.window === window else {
                fail(.rendering("Friendly obstruction must share the ad container window")); return
            }
            let purpose: IMAFriendlyObstructionPurpose = switch obstruction.purpose {
            case .mediaControls: .mediaControls
            case .closeAd: .closeAd
            case .notVisible: .notVisible
            case .other: .other
            }
            display.register(IMAFriendlyObstruction(view: obstruction.view, purpose: purpose,
                                                    detailedReason: obstruction.detailedReason))
        }
        friendlyObstructions.removeAll()
        let request = IMAAdsRequest(adsResponse: vastMarkup, adDisplayContainer: display,
                                    contentPlayhead: contentPlayhead, userContext: creative.requestID)
        adsLoader.requestAds(with: request)
        readinessTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(creative.creativeTimeout * 1_000_000_000))
            guard !Task.isCancelled, !self.displayStarted, !self.destroyed else { return }
            self.fail(.creativeTimeout)
        }
    }

    public func destroy() {
        guard !destroyed else { return }; destroyed = true; terminal = true
        removeBackgroundObserver()
        readinessTask?.cancel(); readinessTask = nil; rewardEligible = false
        releaseIMAResources()
        if ownsDisplayTransition { creative.destroy() }
        resumeContentIfNeeded()
    }

    public func adsLoader(_ loader: IMAAdsLoader, adsLoadedWith adsLoadedData: IMAAdsLoadedData) {
        guard active, let manager = adsLoadedData.adsManager else {
            adsLoadedData.adsManager?.destroy()
            return
        }
        adsManager = manager; manager.delegate = self; manager.initialize(with: nil)
    }

    public func adsLoader(_ loader: IMAAdsLoader, failedWith adErrorData: IMAAdLoadingErrorData) {
        fail(.rendering("IMA failed to load the ad"))
    }

    public func adsManager(_ adsManager: IMAAdsManager, didReceive event: IMAAdEvent) {
        guard active, self.adsManager === adsManager else { return }
        switch event.type {
        case .LOADED:
            if rewarded, event.ad?.adPodInfo.totalAds != 1 { fail(.rendering("Rewarded placements require exactly one creative")); return }
            creativeCompleted = false
            rewardEligible = rewarded
            handler?(.loaded)
            guard active, self.adsManager === adsManager else { return }
            adsManager.start()
        case .STARTED:
            if displayStarted { return }
            displayStarted = true
            readinessTask?.cancel(); readinessTask = nil
            guard let container, let window = container.window, UIApplication.shared.applicationState == .active,
                  !container.convert(container.bounds, to: window).intersection(window.bounds).isEmpty, isVisible(container) else {
                fail(.rendering("Video ad started without a visible foreground container")); return
            }
            guard ownsDisplayTransition else { handler?(.displayed); return }
            do {
                try creative.beginDisplayImmediately()
                guard active else { return }
                handler?(.displayed)
                if rewarded && active { observeRewardVisibility() }
            }
            catch let error as EngageError { fail(error) }
            catch { fail(.rendering("Video display transition failed")) }
        case .CLICKED, .TAPPED: handler?(.clicked)
        case .COMPLETE:
            guard displayStarted, !creativeCompleted else { return }
            if rewarded && !validateRewardVisibility() { return }
            creativeCompleted = true
            visibilityTask?.cancel(); visibilityTask = nil
            creative.recordVideoEvent("ad_completed")
            guard active else { return }
            handler?(.adCompleted)
            guard active, rewarded, rewardEligible, !rewardSent, validateRewardVisibility() else { return }
            rewardEligible = false
            if creative.testMode {
                creative.recordVideoEvent("test_reward_completed")
            } else if creative.rewardVerification == nil { sendReward() }
        case .ALL_ADS_COMPLETED:
            guard displayStarted else { fail(.rendering("IMA completed without starting playback")); return }
            if rewarded, !creativeCompleted { fail(.rendering("Rewarded video did not complete")); return }
            releaseIMAResources()
            resumeContentIfNeeded()
            guard active else { return }
            if rewarded, let verification = creative.rewardVerification {
                verifyReward(verification)
            } else {
                finishBreak()
            }
        case .SKIPPED:
            rewardEligible = false
            creative.recordVideoEvent("ad_skipped")
            guard active else { return }
            handler?(.dismissed)
            if rewarded {
                terminal = true; removeBackgroundObserver(); readinessTask?.cancel(); readinessTask = nil
                creative.finish(success: false); releaseIMAResources(); resumeContentIfNeeded()
            }
        default: break
        }
    }

    public func adsManager(_ adsManager: IMAAdsManager, didReceive error: IMAAdError) { fail(.rendering("IMA playback error")) }

    public func adsManagerDidRequestContentPause(_ adsManager: IMAAdsManager) {
        guard active, self.adsManager === adsManager, !contentPausedForAd else { return }
        contentPausedForAd = true
        if let contentController { contentWasPlaying = contentController.isPlaying; contentController.pauseContent() }
        else if let player = contentPlayer { contentWasPlaying = player.timeControlStatus == .playing; player.pause() }
    }

    public func adsManagerDidRequestContentResume(_ adsManager: IMAAdsManager) { resumeContentIfNeeded() }

    private var active: Bool { !destroyed && !terminal && creative.state != .destroyed }

    private func validateRewardVisibility() -> Bool {
        guard active, creative.state == .displaying else { return false }
        guard let container, let window = container.window, window.windowScene?.activationState == .foregroundActive,
              isVisible(container) else {
            fail(.rendering("Rewarded video left the visible foreground"))
            return false
        }
        var area = container.convert(container.bounds, to: window).intersection(window.bounds)
        var parent = container.superview
        while let ancestor = parent {
            if ancestor.clipsToBounds { area = area.intersection(ancestor.convert(ancestor.bounds, to: window)) }
            parent = ancestor.superview
        }
        if area.isEmpty { fail(.rendering("Rewarded video is offscreen")); return false }
        return true
    }

    private func observeRewardVisibility() {
        guard validateRewardVisibility() else { return }
        visibilityTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled, self?.validateRewardVisibility() == true else { return }
            }
        }
    }

    private func verifyReward(_ verification: RewardVerification) {
        let timeout = creative.verificationTimeout
        readinessTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.fail(.rendering("Reward verification timed out"))
        }
        verificationTask = Task { [weak self] in
            guard self?.active == true else { return }
            let approved = try? await verification.verify(verification.opportunityID)
            guard let self, active, !Task.isCancelled else { return }
            guard approved == true else { fail(.rendering("Reward verification failed")); return }
            sendReward()
            finishBreak()
        }
    }

    private func sendReward() {
        guard active, !rewardSent, creative.state == .displaying else { return }
        rewardSent = true
        creative.recordVideoEvent("reward_earned")
        if active { handler?(.rewardEarned) }
    }

    private func finishBreak() {
        guard active else { return }
        terminal = true
        removeBackgroundObserver()
        readinessTask?.cancel(); readinessTask = nil
        if ownsDisplayTransition { creative.finish() }
        creative.recordVideoEvent("break_completed")
        if !destroyed && creative.state != .destroyed { handler?(.breakCompleted) }
    }

    private func fail(_ error: EngageError) {
        guard active else { return }; terminal = true
        removeBackgroundObserver()
        rewardEligible = false; readinessTask?.cancel(); readinessTask = nil
        creative.reportRenderFailure(error); releaseIMAResources(); resumeContentIfNeeded()
        if !destroyed && creative.state != .destroyed { handler?(.error(error)) }
    }

    private func resumeContentIfNeeded() {
        guard contentPausedForAd else { return }; contentPausedForAd = false
        if contentWasPlaying { if let contentController { contentController.resumeContent() } else { contentPlayer?.play() } }
    }

    private func isVisible(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let candidate = current { if candidate.isHidden || candidate.alpha <= 0.01 { return false }; current = candidate.superview }
        return true
    }
    private func removeBackgroundObserver() {
        visibilityTask?.cancel(); visibilityTask = nil
        verificationTask?.cancel(); verificationTask = nil
        NotificationCenter.default.removeObserver(self)
    }
    private func releaseIMAResources() {
        adsManager?.delegate = nil
        adsManager?.destroy(); adsManager = nil
        displayContainer?.unregisterAllFriendlyObstructions(); displayContainer = nil
        friendlyObstructions.removeAll()
        adsLoader.delegate = nil
        contentPlayhead = nil
    }
    @objc private func backgrounded() { fail(.rendering("App entered the background during ad playback")) }
}

@MainActor
public final class EngageInstreamAd {
    private let session: EngageVideoAdSession

    public init(creative: LoadedCreative, contentPlayer: AVPlayer?, adContainer: UIView,
                viewController: UIViewController,
                contentController: (any EngageContentPlaybackController)? = nil,
                friendlyObstructions: [EngageFriendlyObstruction] = [],
                eventHandler: EngageEventHandler? = nil) throws {
        guard creative.format == .instream, creative.kind == .vast else {
            throw EngageError.unsupported("Instream ad requires an instream-format VAST creative")
        }
        session = try EngageVideoAdSession(creative: creative, contentPlayer: contentPlayer,
                                           adContainer: adContainer, viewController: viewController,
                                           contentController: contentController,
                                           friendlyObstructions: friendlyObstructions, eventHandler: eventHandler)
    }

    public func load() { session.load() }
    public func destroy() { session.destroy() }
}

@MainActor
public final class EngageRewardedAd {
    private let session: EngageVideoAdSession

    public init(creative: LoadedCreative, contentPlayer: AVPlayer?, adContainer: UIView,
                viewController: UIViewController,
                contentController: (any EngageContentPlaybackController)? = nil,
                friendlyObstructions: [EngageFriendlyObstruction] = [],
                eventHandler: EngageEventHandler? = nil) throws {
        guard creative.format == .rewarded, creative.kind == .vast else {
            throw EngageError.unsupported("Rewarded ad requires a rewarded-format VAST creative")
        }
        session = try EngageVideoAdSession(creative: creative, contentPlayer: contentPlayer,
                                           adContainer: adContainer, viewController: viewController,
                                           rewarded: true, contentController: contentController,
                                           friendlyObstructions: friendlyObstructions,
                                           eventHandler: eventHandler)
    }

    /// Call only after opt-in. Preload the creative separately with EngageClient.load.
    public func present() { session.load() }
    public func load() { present() }
    public func destroy() { session.destroy() }
}

@MainActor
public final class EngageVideoInterstitialAd {
    private let session: EngageVideoAdSession

    public init(creative: LoadedCreative, contentPlayer: AVPlayer?, adContainer: UIView,
                viewController: UIViewController,
                contentController: (any EngageContentPlaybackController)? = nil,
                friendlyObstructions: [EngageFriendlyObstruction] = [],
                eventHandler: EngageEventHandler? = nil) throws {
        guard creative.format == .interstitial, creative.kind == .vast else {
            throw EngageError.unsupported("Video interstitial requires an interstitial-format VAST creative")
        }
        session = try EngageVideoAdSession(creative: creative, contentPlayer: contentPlayer,
                                           adContainer: adContainer, viewController: viewController,
                                           contentController: contentController,
                                           friendlyObstructions: friendlyObstructions, eventHandler: eventHandler)
    }

    public func load() { session.load() }
    public func destroy() { session.destroy() }
}
#endif
