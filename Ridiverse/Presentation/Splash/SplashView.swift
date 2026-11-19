import SwiftUI
import WebKit

@MainActor final class StartupReadiness: ObservableObject {
    static let shared=StartupReadiness()
    @Published var ready=false
}

/// The supplied animation is bundled identically on both platforms; no network or navigation.
private struct IntroCanvas: UIViewRepresentable {
    func makeUIView(context:Context)->WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view=WKWebView(frame:.zero,configuration:config)
        view.isOpaque=false;view.backgroundColor = .black;view.scrollView.isScrollEnabled=false
        view.navigationDelegate=context.coordinator
        if let url=Bundle.main.url(forResource:"rideverse-intro",withExtension:"html"),let html=try? String(contentsOf:url,encoding:.utf8) {
            view.loadHTMLString(html,baseURL:URL(string:"https://intro.rideverse.invalid/"))
        }
        return view
    }
    func updateUIView(_ view:WKWebView,context:Context) {}
    func makeCoordinator()->Coordinator{Coordinator()}
    @MainActor final class Coordinator:NSObject,WKNavigationDelegate {
        var disposed=false
        private var started=false
        func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {
            guard !disposed,!started else{return};started=true
            webView.evaluateJavaScript("window.__introElapsed ? window.__introElapsed() : 6.5"){[weak self] value,_ in
                Task{@MainActor in guard self?.disposed==false else{return};IntroSound.shared.start(at:(value as? NSNumber)?.doubleValue ?? 6.5)}
            }
        }
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
            decisionHandler(action.navigationType == .other && (action.request.url?.absoluteString=="about:blank" || action.request.url?.host=="intro.rideverse.invalid") ? .allow : .cancel)
        }
    }
    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) {
        coordinator.disposed=true;IntroSound.shared.stop()
        view.evaluateJavaScript("window.__stopIntro && window.__stopIntro()",completionHandler:nil)
        view.stopLoading();view.navigationDelegate=nil
    }
}

struct SplashView: View {
    let contentReady:Bool
    let onFinished:()->Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @State private var waiting=false
    var body:some View {
        ZStack(alignment:.bottom) {
            Color.black.ignoresSafeArea()
            IntroCanvas().ignoresSafeArea()
        }.environment(\.colorScheme,.dark)
        .task {
            do {
                try await Task.sleep(nanoseconds:reduced ? 350_000_000 : 6_500_000_000)
                waiting=true
                try await Task.sleep(nanoseconds:5_500_000_000)
                onFinished()
            }catch{}
        }
        .onChange(of:scenePhase){phase in if phase != .active {IntroSound.shared.stop()}}
        .onChange(of:contentReady){value in if value && waiting {onFinished()}}
        .onChange(of:waiting){value in if value && contentReady {onFinished()}}
    }
}
