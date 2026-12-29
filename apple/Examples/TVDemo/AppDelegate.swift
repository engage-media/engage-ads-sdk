import EngageAdsTV
import UIKit

@MainActor final class DemoViewController: UIViewController {
    private let adHost = EngageTVAdContainerView(), status = UILabel()
    private lazy var loadButton = UIButton(type: .system, primaryAction: UIAction(title: "Load instream pod") { [weak self] _ in self?.loadAd() })
    private var session: EngageTVInstreamAd?
    private lazy var client: EngageClient = {
        let value = ProcessInfo.processInfo.environment["ENGAGE_AD_ENDPOINT"] ?? Bundle.main.object(forInfoDictionaryKey: "EngageAdsEndpoint") as? String ?? "http://127.0.0.1:8787/openrtb/2.6/pod"
        let testMode = ProcessInfo.processInfo.environment["ENGAGE_TEST_MODE"] == "1"
        return EngageClient(configuration: .television(endpoint: .openRTB26(url: URL(string: value)!), app: AppMetadata(bundle: Bundle.main.bundleIdentifier ?? "com.engage.example.tv"), testMode: testMode))
    }()
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black; status.textColor = .white; status.numberOfLines = 0; status.text = "Set ENGAGE_AD_ENDPOINT, then load an instream pod."
        loadButton.titleLabel?.font = .preferredFont(forTextStyle: .title2); adHost.backgroundColor = .darkGray
        let stack = UIStackView(arrangedSubviews: [status, loadButton, adHost]); stack.axis = .vertical; stack.spacing = 30; view.addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor), stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), adHost.heightAnchor.constraint(equalTo: adHost.widthAnchor, multiplier: 9.0 / 16.0)])
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
        if ProcessInfo.processInfo.environment["ENGAGE_VIDEO_TEST"] == "pod" {
            Task {
                while view.window != nil && view.window?.windowScene?.activationState != .foregroundActive {
                    do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return }
                }
                if view.window != nil { loadAd() }
            }
        }
        #endif
    }
    private func loadAd() {
        guard loadButton.isEnabled else { return }
        loadButton.isEnabled = false
        session?.destroy()
        Task {
            do {
                let request = AdRequest(placementID: "sample-tv-pod", format: .instream,
                                        size: AdSize(width: 1920, height: 1080),
                                        video: VideoConstraints(podDuration: 180, maximumAds: 6))
                let creative = try await client.load(request)
                let ad = try EngageTVInstreamAd(creative: creative, contentPlayer: nil, adContainer: adHost,
                                               viewController: self, contentFocusView: loadButton,
                                               eventHandler: handleEvent)
                session = ad
                ad.load()
            } catch {
                print("EngageVideo error", error)
                status.text = "Load failed: \(error)"
                loadButton.isEnabled = true
            }
        }
    }

    private var handleEvent: EngageTVEventHandler {
        { [weak self] event in
            print("EngageVideo", event)
            self?.status.text = "Event: \(event)"
            switch event {
            case .breakCompleted, .error, .dismissed:
                self?.loadButton.isEnabled = true
                self?.setNeedsFocusUpdate()
            default: break
            }
        }
    }
}
