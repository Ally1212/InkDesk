import AppKit
import SwiftUI
import WebKit
import cmark_gfm
import cmark_gfm_extensions

enum MarkdownHTML {
    private static let extensions: Void = cmark_gfm_core_extensions_ensure_registered()

    static func render(_ text: String) -> String {
        _ = extensions
        let options = CMARK_OPT_VALIDATE_UTF8 | CMARK_OPT_STRIKETHROUGH_DOUBLE_TILDE | CMARK_OPT_FOOTNOTES
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink", "tasklist"] {
            if let syntax = cmark_find_syntax_extension(name) {
                _ = cmark_parser_attach_syntax_extension(parser, syntax)
            }
        }
        let bytes = text.utf8CString
        bytes.withUnsafeBufferPointer { buffer in
            cmark_parser_feed(parser, buffer.baseAddress, buffer.count - 1)
        }
        guard let node = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(node) }
        guard let fragment = cmark_render_html(node, options, cmark_parser_get_syntax_extensions(parser)) else { return "" }
        defer { free(fragment) }
        return String(cString: fragment)
    }

    static func page(_ text: String) -> String {
        """
        <!doctype html>
        <html lang="zh-CN">
          <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
            <style>
              :root { color-scheme: light dark; }
              body { font: 16px/1.65 -apple-system, BlinkMacSystemFont, sans-serif; color: CanvasText; padding: 10px 0 28px; overflow-wrap: anywhere; }
              h1, h2, h3, h4, h5, h6 { line-height: 1.28; margin: 1.2em 0 .45em; }
              p { margin: .5em 0 1em; }
              a { color: LinkText; }
              blockquote { margin: 1em 0; padding-left: 1em; border-left: 3px solid GrayText; color: GrayText; }
              pre { padding: .85em 1em; overflow: auto; border-radius: 8px; background: color-mix(in srgb, CanvasText 7%, transparent); }
              code { font: .92em ui-monospace, monospace; }
              table { display: block; max-width: 100%; overflow-x: auto; border-collapse: collapse; margin: 1em 0; }
              td, th { border: 1px solid color-mix(in srgb, CanvasText 22%, transparent); padding: .45em .7em; }
              th { background: color-mix(in srgb, CanvasText 7%, transparent); }
              hr { border: 0; border-top: 1px solid GrayText; }
              input[type=checkbox] { margin: 0 .35em 0 0; }
              img { max-width: 100%; }
            </style>
          </head>
          <body>\(render(text))</body>
        </html>
        """
    }
}

struct MarkdownPreview: NSViewRepresentable {
    let text: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.underPageBackgroundColor = .textBackgroundColor
        web.setAccessibilityIdentifier("markdown-preview")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard text != context.coordinator.text else { return }
        context.coordinator.text = text
        web.loadHTMLString(MarkdownHTML.page(text), baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var text: String?

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = navigationAction.request.url
            let isLocalDocument = url?.absoluteString.isEmpty != false || url?.absoluteString == "about:blank"
            if navigationAction.navigationType == .other,
               navigationAction.targetFrame?.isMainFrame == true,
               isLocalDocument {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if navigationAction.navigationType == .linkActivated,
               let url,
               ["https", "http"].contains(url.scheme ?? "") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
