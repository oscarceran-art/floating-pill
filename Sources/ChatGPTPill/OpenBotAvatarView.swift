import Combine
import SwiftUI
import WebKit

extension Personality {
    var avatarID: String {
        switch self {
        case .direct: return "chat"
        case .friendly: return "sprout"
        case .creative: return "lightbulb"
        case .relaxed: return "mug"
        }
    }

    var avatarColor: AvatarColor {
        switch self {
        case .direct: return .blue
        case .friendly: return .green
        case .creative: return .gold
        case .relaxed: return .violet
        }
    }

    var appearance: AvatarAppearance { AvatarAppearance(id: avatarID, color: avatarColor) }

    // The four idle silhouettes have different amounts of transparent space on the right.
    var opticalOffset: CGFloat {
        switch self {
        case .direct: return -2
        case .friendly: return -0.5
        case .creative: return 0
        case .relaxed: return -1.5
        }
    }
}

struct AvatarAppearance: Equatable {
    let id: String
    let color: AvatarColor
    var material: AvatarMaterial = .flat
    var eyes: AvatarEyes = .happy
}

/// A transparent, non-interactive host for the official Open Bot Avatar DOM renderer.
/// A single web view draws the entire selector, leaving the hit targets to SwiftUI.
struct OpenBotAvatarView: NSViewRepresentable {
    let avatars: [AvatarAppearance]
    let pointer: CurrentValueSubject<CGPoint?, Never>
    var active = true
    var state: AvatarState = .idle
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeNSView(context: Context) -> AvatarWebView {
        let view = AvatarWebView(frame: .zero, configuration: WKWebViewConfiguration())
        view.underPageBackgroundColor = .clear
        view.setValue(false, forKey: "drawsBackground")
        view.navigationDelegate = view
        view.allowsBackForwardNavigationGestures = false
        view.setAccessibilityElement(false)
        view.track(pointer)
        view.loadRenderer()
        return view
    }

    func updateNSView(_ view: AvatarWebView, context: Context) {
        view.configure(avatars, active: active, reduced: reduced, state: state)
    }

    static func dismantleNSView(_ view: AvatarWebView, coordinator: ()) {
        view.stop()
    }
}

final class AvatarWebView: WKWebView, WKNavigationDelegate {
    private var subscription: AnyCancellable?
    private var avatars: [AvatarAppearance] = []
    private var active = false
    private var state: AvatarState = .idle
    private var reduced = false
    private var ready = false
    private var lastPoint: CGPoint?

    override var acceptsFirstResponder: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func loadRenderer() {
        guard let url = PillAssets.url("OpenBotAvatars/index.html") else { return }
        ready = false
        loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        applyConfiguration()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loadRenderer()
    }

    func track(_ pointer: CurrentValueSubject<CGPoint?, Never>) {
        subscription = pointer.sink { [weak self] point in
            self?.lastPoint = point
            self?.aim()
        }
    }

    func configure(_ options: [AvatarAppearance], active: Bool, reduced: Bool, state: AvatarState = .idle) {
        guard options != avatars || active != self.active || reduced != self.reduced || state != self.state else { return }
        avatars = options
        self.active = active
        self.reduced = reduced
        self.state = state
        applyConfiguration()
    }

    private func applyConfiguration() {
        guard ready else { return }
        let items = avatars.map {
            ["id": $0.id, "color": $0.color.hex, "material": $0.material.rawValue, "eyes": $0.eyes.rawValue]
        }
        callAsyncJavaScript("window.configureAvatars(items, active, reduced, state)",
                            arguments: ["items": items, "active": active, "reduced": reduced, "state": state.rawValue],
                            in: nil, in: .page, completionHandler: nil)
        aim()
    }

    private func aim() {
        guard ready, active, !reduced else { return }
        if let lastPoint, window != nil {
            let local = convert(lastPoint, from: nil)
            let y = isFlipped ? local.y : bounds.height - local.y
            evaluateJavaScript("window.aimAvatars({x: \(local.x), y: \(y)})")
        } else {
            evaluateJavaScript("window.aimAvatars(null)")
        }
    }

    func stop() {
        subscription = nil
        navigationDelegate = nil
        stopLoading()
    }
}
