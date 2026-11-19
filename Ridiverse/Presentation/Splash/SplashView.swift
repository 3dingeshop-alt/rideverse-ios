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
    final class Coordinator:NSObject,WKNavigationDelegate {
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
            decisionHandler(action.navigationType == .other && (action.request.url?.absoluteString=="about:blank" || action.request.url?.host=="intro.rideverse.invalid") ? .allow : .cancel)
        }
    }
    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) {
        view.evaluateJavaScript("window.__stopIntro && window.__stopIntro()",completionHandler:nil)
        view.stopLoading();view.navigationDelegate=nil
    }
}

struct SplashView: View {
    let contentReady:Bool
    let onFinished:()->Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var waiting=false
    var body:some View {
        ZStack(alignment:.bottom) {
            Color.black.ignoresSafeArea()
            IntroCanvas().ignoresSafeArea()
            VStack(spacing:RVSpacing.s) {
                if waiting && !contentReady {Text(featureText("Feed wird geladen …","Loading feed …")).font(.footnote)}
                Button(featureText("Weiter","Continue"),action:onFinished).padding(RVSpacing.m)
            }.foregroundColor(.white).padding(RVSpacing.l)
        }.environment(\.colorScheme,.dark)
        .task {
            do {
                try await Task.sleep(nanoseconds:reduced ? 350_000_000 : 6_500_000_000)
                waiting=true
                try await Task.sleep(nanoseconds:5_500_000_000)
                onFinished()
            }catch{}
        }
        .onChange(of:contentReady){value in if value && waiting {onFinished()}}
        .onChange(of:waiting){value in if value && contentReady {onFinished()}}
    }
}
