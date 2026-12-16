import AppKit
import SwiftUI
import WebKit

enum EditorZoom {
    static let range = 0.5...2.0
    static let presets = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(range.upperBound, max(range.lowerBound, value))
    }

    static func stepped(_ value: Double, by delta: Double) -> Double {
        clamped(((clamped(value) + delta) * 100).rounded() / 100)
    }
}

enum WysiwygMessage: Equatable {
    case ready
    case markdown(String)
    case selection(String)
    case copy(String)
    case error(String)

    static func parse(_ body: Any) -> WysiwygMessage? {
        guard let payload = body as? [String: Any], let type = payload["type"] as? String else { return nil }
        switch type {
        case "ready":
            return .ready
        case "markdown":
            return (payload["markdown"] as? String).map(WysiwygMessage.markdown)
        case "selection":
            return (payload["text"] as? String).map(WysiwygMessage.selection)
        case "copy":
            return (payload["text"] as? String).map(WysiwygMessage.copy)
        case "error":
            return (payload["message"] as? String).map(WysiwygMessage.error)
        default:
            return nil
        }
    }
}

struct WysiwygEditor: NSViewRepresentable {
    struct Bootstrap: Codable {
        let markdown: String
        let editable: Bool

        var script: String {
            let data = (try? JSONEncoder().encode(self)) ?? Data("{}".utf8)
            let json = String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
                .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
            return "window.__WENYE_BOOTSTRAP__ = \(json);"
        }
    }

    let text: String
    let editable: Bool
    let zoom: Double
    let onChange: (String) -> Void
    let onSelection: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeWebView()
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(text: text, editable: editable, zoom: zoom)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Coordinator.messageName)
        webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        static let messageName = "wenyeEditor"

        func makeWebView() -> WKWebView {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.defaultWebpagePreferences.allowsContentJavaScript = true
            configuration.userContentController.add(self, name: Self.messageName)
            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.navigationDelegate = self
            webView.underPageBackgroundColor = .textBackgroundColor
            webView.allowsMagnification = false
            webView.pageZoom = EditorZoom.clamped(parent.zoom)
            webView.setAccessibilityIdentifier("note-body")
            webView.setAccessibilityLabel("文档正文")
            self.webView = webView
            load(in: webView)
            return webView
        }

        var parent: WysiwygEditor
        weak var webView: WKWebView?
        private var ready = false
        private var desiredText: String
        private var desiredEditable: Bool
        private var appliedText: String
        private var appliedEditable: Bool
        private var revision = 0
        private var editorURL: URL?

        init(_ parent: WysiwygEditor) {
            self.parent = parent
            desiredText = parent.text
            desiredEditable = parent.editable
            appliedText = parent.text
            appliedEditable = parent.editable
        }

        func load(in webView: WKWebView) {
            guard let resources = Bundle.main.resourceURL else {
                showFailure("无法找到应用资源。", in: webView)
                return
            }
            let html = resources.appendingPathComponent("EditorAssets/editor.html")
            guard FileManager.default.fileExists(atPath: html.path) else {
                showFailure("无法加载编辑器资源。", in: webView)
                return
            }
            ready = false
            revision = 0
            appliedText = desiredText
            appliedEditable = desiredEditable
            editorURL = html.absoluteURL.standardizedFileURL
            let controller = webView.configuration.userContentController
            controller.removeAllUserScripts()
            controller.addUserScript(WKUserScript(
                source: Bootstrap(markdown: desiredText, editable: desiredEditable).script,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
            webView.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        }

        func update(text: String, editable: Bool, zoom: Double) {
            desiredText = text
            desiredEditable = editable
            let scale = CGFloat(EditorZoom.clamped(zoom))
            if webView?.pageZoom != scale { webView?.pageZoom = scale }
            synchronize()
        }

        private func synchronize() {
            guard ready, let webView else { return }
            if appliedText != desiredText {
                appliedText = desiredText
                revision += 1
                let script = "window.wenye.setMarkdown(\(Self.javascriptString(desiredText)), \(revision));"
                webView.evaluateJavaScript(script) { _, error in
                    if let error { NSLog("文页编辑器更新正文失败：%@", error.localizedDescription) }
                }
            }
            if appliedEditable != desiredEditable {
                appliedEditable = desiredEditable
                webView.evaluateJavaScript("window.wenye && window.wenye.setReadonly(\(desiredEditable ? "false" : "true"));")
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == Self.messageName,
                  message.frameInfo.isMainFrame,
                  let source = message.frameInfo.request.url,
                  isEditorPage(source),
                  let event = WysiwygMessage.parse(message.body) else { return }
            let messageRevision = (message.body as? [String: Any])?["revision"] as? Int
            switch event {
            case .ready:
                ready = true
                synchronize()
            case .markdown(let markdown):
                guard ready, desiredEditable, messageRevision == revision, markdown != desiredText else { return }
                desiredText = markdown
                appliedText = markdown
                parent.onChange(markdown)
            case .selection(let text):
                guard ready, messageRevision == revision else { return }
                parent.onSelection(text)
            case .copy(let text):
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            case .error(let reason):
                NSLog("文页编辑器错误：%@", reason)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.targetFrame?.isMainFrame == true,
               let url = navigationAction.request.url,
               navigationAction.navigationType == .other,
               isEditorPage(url) || (editorURL == nil && url.absoluteString == "about:blank") {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                NSWorkspace.shared.open(url)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            parent.onSelection("")
            load(in: webView)
        }

        private func isEditorPage(_ url: URL) -> Bool {
            url.isFileURL && url.absoluteURL.standardizedFileURL == editorURL
        }

        private func showFailure(_ reason: String, in webView: WKWebView) {
            NSLog("文页编辑器：%@", reason)
            let html = """
            <!doctype html><html lang="zh-CN"><meta charset="utf-8">
            <style>
              body { margin: 0; padding: 48px 26px; color: #b3261e;
                font: 15px/1.6 -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; }
            </style>
            <body>\(reason)请重新打开应用。</body></html>
            """
            webView.loadHTMLString(html, baseURL: nil)
        }

        private static func javascriptString(_ value: String) -> String {
            let data = (try? JSONEncoder().encode(value)) ?? Data("\"\"".utf8)
            return String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
                .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        }
    }
}
