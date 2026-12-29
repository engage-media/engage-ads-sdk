import EngageAdsMobile
import UIKit

@MainActor final class DemoViewController: UIViewController {
    private let bannerHost = UIView(), videoHost = UIView(), status = UILabel()
    private var banner: EngageBannerView?
    private var video: EngageInstreamAd?
    private var rewarded: EngageRewardedAd?
    private var videoLoad: Task<Void, Never>?
    private lazy var watchButton = UIButton(type: .system, primaryAction: UIAction(title: "Watch for one demo point") { [weak self] _ in
        self?.presentReward()
    })
    private var points = 0
    private lazy var client: EngageClient = {
        let value = ProcessInfo.processInfo.environment["ENGAGE_AD_ENDPOINT"] ?? Bundle.main.object(forInfoDictionaryKey: "EngageAdsEndpoint") as? String ?? "http://127.0.0.1:8787/openrtb/2.6/auto"
        let testMode = ProcessInfo.processInfo.environment["ENGAGE_TEST_MODE"] == "1"
        return EngageClient(configuration: .mobile(endpoint: .openRTB26(url: URL(string: value)!), app: AppMetadata(bundle: Bundle.main.bundleIdentifier ?? "com.engage.example.mobile"), testMode: testMode))
    }()

    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemBackground; videoHost.backgroundColor = .black; status.numberOfLines = 0
        let bannerButton = UIButton(type: .system, primaryAction: UIAction(title: "Load banner") { [weak self] _ in self?.loadBanner() })
        let videoButton = UIButton(type: .system, primaryAction: UIAction(title: "Load instream VAST") { [weak self] _ in self?.loadVideo() })
        let preload = UIButton(type: .system, primaryAction: UIAction(title: "Load rewarded") { [weak self] _ in self?.loadReward() })
        watchButton.isEnabled = false
        let stack = UIStackView(arrangedSubviews: [status, bannerButton, bannerHost, videoButton, preload, watchButton, videoHost]); stack.axis = .vertical; stack.spacing = 16
        view.addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20), stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20), stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20), bannerHost.heightAnchor.constraint(equalToConstant: 50), videoHost.heightAnchor.constraint(equalTo: videoHost.widthAnchor, multiplier: 9.0 / 16.0)])
        status.text = "Set ENGAGE_AD_ENDPOINT or EngageAdsEndpoint to your OpenRTB 2.6 endpoint."
    }

    private var handleEvent: EngageEventHandler {
        { [weak self] event in self?.show(event) }
    }

    private func loadBanner() { Task {
        do {
            let loaded = try await client.load(AdRequest(placementID: "sample-banner", format: .banner, size: AdSize(width: 320, height: 50)))
            banner?.destroy(); let ad = try EngageBannerView(creative: loaded, eventHandler: handleEvent); banner = ad
            bannerHost.addSubview(ad); ad.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([ad.leadingAnchor.constraint(equalTo: bannerHost.leadingAnchor), ad.trailingAnchor.constraint(equalTo: bannerHost.trailingAnchor), ad.topAnchor.constraint(equalTo: bannerHost.topAnchor), ad.bottomAnchor.constraint(equalTo: bannerHost.bottomAnchor)])
        } catch { status.text = "Banner: \(error)" }
    } }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
        if ProcessInfo.processInfo.environment["ENGAGE_VIDEO_TEST"] != nil { loadReward() }
        #endif
    }

    private func resetVideo() {
        videoLoad?.cancel()
        video?.destroy(); video = nil
        rewarded?.destroy(); rewarded = nil
        watchButton.isEnabled = false
        videoHost.isHidden = false
    }

    private func loadReward() {
        resetVideo()
        status.text = "Loading reward offer…"
        videoLoad = Task {
            do {
                var verification: RewardVerification?
                #if DEBUG
                let mode = ProcessInfo.processInfo.environment["ENGAGE_VIDEO_TEST"]
                if mode == "verified" || mode == "denied" {
                    // Simulator test double. Production apps must consult an authenticated backend.
                    verification = RewardVerification(opportunityID: UUID().uuidString) { _ in mode == "verified" }
                }
                #endif
                let request = AdRequest(placementID: "sample-rewarded", format: .rewarded,
                                        size: AdSize(width: 640, height: 360), rewardVerification: verification)
                let creative = try await client.load(request)
                guard !Task.isCancelled else { creative.destroy(); return }
                rewarded = try EngageRewardedAd(creative: creative, contentPlayer: nil, adContainer: videoHost,
                                                viewController: self, eventHandler: handleEvent)
                if creative.testMode {
                    status.text = "Ready. Test ads do not award points."
                    watchButton.setTitle("Watch test ad", for: .normal)
                } else {
                    status.text = "Ready. Watch the full ad to earn one demo point."
                }
                watchButton.isEnabled = true
                #if DEBUG
                if ProcessInfo.processInfo.environment["ENGAGE_VIDEO_TEST"] != nil {
                    print("EngageVideo ready")
                    try await Task.sleep(nanoseconds: 500_000_000)
                    presentReward()
                }
                #endif
            } catch {
                if Task.isCancelled { return }
                print("EngageVideo error", error)
                status.text = "Reward offer unavailable"
            }
        }
    }

    private func presentReward() {
        guard watchButton.isEnabled else { return }
        watchButton.isEnabled = false
        rewarded?.present()
    }

    private func loadVideo() {
        resetVideo()
        videoLoad = Task {
            do {
                let request = AdRequest(placementID: "sample-video", format: .instream,
                                        size: AdSize(width: 640, height: 360),
                                        video: VideoConstraints(podDuration: 120, maximumAds: 4))
                let loaded = try await client.load(request)
                guard !Task.isCancelled else { loaded.destroy(); return }
                let session = try EngageInstreamAd(creative: loaded, contentPlayer: nil, adContainer: videoHost,
                                                  viewController: self, eventHandler: handleEvent)
                video = session
                session.load()
            } catch {
                if !Task.isCancelled { status.text = "Video: \(error)" }
            }
        }
    }

    private func show(_ event: EngageEvent) {
        print("EngageVideo", event)
        if event == .rewardEarned { points += 1 }
        status.text = "Demo points: \(points) · \(event)"
        #if DEBUG
        if event == .displayed {
            switch ProcessInfo.processInfo.environment["ENGAGE_VIDEO_TEST"] {
            case "destroy": client.destroy()
            case "hide": videoHost.isHidden = true
            case "cancel": rewarded?.destroy()
            default: break
            }
        }
        #endif
    }
}
