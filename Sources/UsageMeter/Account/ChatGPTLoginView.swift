#if !APPSTORE
import SwiftUI
import WebKit
import UsageMeterKit

@MainActor
final class ChatGPTLoginWebController: ObservableObject {
    fileprivate weak var webView: WKWebView?
    @Published var hasLoadedOnce = false
    @Published var isProbingUsage = false

    func reload() { webView?.reload() }

    func probeUsageNow() {
        isProbingUsage = true
        webView?.evaluateJavaScript(ChatGPTLoginView.usageProbeScript) { _, _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                self.isProbingUsage = false
            }
        }
    }
}

/// Embedded `WKWebView` for signing into chatgpt.com. Mirrors `AccountLoginView`
/// for Claude: isolated cookie store, Safari UA, OAuth popup support, and a
/// usage-only first-party response capture hook.
struct ChatGPTLoginView: NSViewRepresentable {
    let auth: ChatGPTAuth
    let controller: ChatGPTLoginWebController

    func makeCoordinator() -> Coordinator { Coordinator(auth: auth, controller: controller) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = auth.dataStore
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let userContent = WKUserContentController()
        userContent.add(context.coordinator, name: Self.messageName)
        userContent.addUserScript(WKUserScript(
            source: Self.captureScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController = userContent

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.customUserAgent = AccountLoginView.safariUserAgent
        controller.webView = webView

        webView.load(URLRequest(url: Self.startURL))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: messageName)
        nsView.configuration.userContentController.removeAllUserScripts()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        private let auth: ChatGPTAuth
        private let controller: ChatGPTLoginWebController
        private var popupWindow: NSWindow?
        private var popupWebView: WKWebView?

        init(auth: ChatGPTAuth, controller: ChatGPTLoginWebController) {
            self.auth = auth
            self.controller = controller
        }

        func userContentController(_ controller: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == ChatGPTLoginView.messageName,
                  let dict = message.body as? [String: Any],
                  let url = dict["url"] as? String, !url.isEmpty else { return }
            let status = (dict["status"] as? Int) ?? 0
            let body = (dict["body"] as? String) ?? ""
            let auth = self.auth
            Task { @MainActor in auth.ingestCapture(url: url, status: status, body: body) }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            MainActor.assumeIsolated { controller.hasLoadedOnce = true }
            if webView === popupWebView, let title = webView.title, !title.isEmpty {
                MainActor.assumeIsolated { popupWindow?.title = title }
            }
            guard webView !== popupWebView,
                  let url = webView.url,
                  let host = url.host?.lowercased(),
                  host == "chatgpt.com" || host.hasSuffix(".chatgpt.com") else { return }
            let path = url.path.lowercased()
            if path.contains("auth") || path.contains("login") { return }
            // Once landed on chatgpt.com after sign-in, probe /api/auth/session +
            // /backend-api/wham/usage in-page so the usage numbers are captured right away.
            webView.evaluateJavaScript(ChatGPTLoginView.usageProbeScript)
        }

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            let popup = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 680),
                                  configuration: configuration)
            popup.customUserAgent = AccountLoginView.safariUserAgent
            popup.navigationDelegate = self
            popup.uiDelegate = self

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false)
            window.title = "Sign In"
            window.contentView = popup
            if let parent = webView.window {
                let pf = parent.frame
                let x = pf.midX - 260
                let y = pf.midY - 340
                window.setFrameOrigin(NSPoint(x: x, y: y))
            } else {
                window.center()
            }
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
            popupWindow = window
            popupWebView = popup
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            if webView === popupWebView {
                popupWindow?.close()
                popupWindow = nil
                popupWebView = nil
            }
        }
    }

    static let messageName = "usageMeterChatGPTCapture"
    static let startURL = URL(string: "https://chatgpt.com/")!

    /// Intercepts only first-party usage-shaped responses on chatgpt.com.
    static let captureScript = """
    (function() {
      const post = (url, status, body) => {
        try {
          if (!url) return;
          const u = new URL(url, location.href);
          if (!u.hostname.endsWith('chatgpt.com') && !u.hostname.endsWith('openai.com')) return;
          const p = u.pathname.toLowerCase();
          if (!/(wham\\/usage|rate_limit|ratelimit|rate-limit|usage|quota)/.test(p)) return;
          window.webkit.messageHandlers.\(messageName).postMessage({
            url: u.href,
            status: status || 0,
            body: (body || '').slice(0, 20000)
          });
        } catch (_) {}
      };

      const origFetch = window.fetch;
      if (typeof origFetch === 'function') {
        window.fetch = function(input, init) {
          const url = typeof input === 'string' ? input : (input && input.url) || '';
          return origFetch.apply(this, arguments).then(res => {
            try {
              const clone = res.clone();
              clone.text().then(t => post(res.url || url, res.status, t)).catch(() => {});
            } catch (_) {}
            return res;
          });
        };
      }
    })();
    """

    /// Uses the signed-in page's own first-party session to fetch `wham/usage`
    /// so the capture hook immediately records the live limits without making the
    /// user hunt for a settings page.
    static let usageProbeScript = """
    (async function() {
      try {
        const s = await fetch('/api/auth/session', { credentials: 'include' });
        if (!s.ok) return;
        const j = await s.json();
        const token = j && j.accessToken;
        if (!token) return;
        await fetch('/backend-api/wham/usage', {
          credentials: 'include',
          headers: { 'Authorization': 'Bearer ' + token, 'Accept': 'application/json' }
        });
      } catch (_) {}
    })();
    """
}

/// Host window for signing into ChatGPT; auto-closes once usage is captured.
struct ChatGPTLoginScreen: View {
    @ObservedObject var auth: ChatGPTAuth
    @EnvironmentObject private var model: AppModel
    @StateObject private var controller = ChatGPTLoginWebController()
    @Environment(\.dismiss) private var dismiss
    @State private var didAutoClose = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if auth.lastCaptured != nil {
                    Label("Usage captured — closing…", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.ok)
                        .font(.callout.weight(.medium))
                } else {
                    Text("Sign in to your ChatGPT account. UsageMeter reads only usage limits and reset times — never your chats.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button("Fetch Usage") { controller.probeUsageNow() }
                    .controlSize(.small)
                    .disabled(controller.isProbingUsage)
                Button("Reload") { controller.reload() }
                    .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            ZStack {
                ChatGPTLoginView(auth: auth, controller: controller)
                if !controller.hasLoadedOnce {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Loading chatgpt.com…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background)
                }
            }
        }
        .frame(minWidth: 560, minHeight: 620)
        .managesActivationPolicy()
        .onChange(of: auth.lastCaptured) { _, captured in
            guard captured != nil, !didAutoClose else { return }
            didAutoClose = true
            Task {
                await model.refresh()
                try? await Task.sleep(for: .milliseconds(700))
                dismiss()
            }
        }
    }
}
#endif
