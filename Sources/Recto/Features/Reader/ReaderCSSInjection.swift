import Foundation
import ReadiumShared
import RectoCore

/// Thread-safe holder for the active reader CSS. A `TransformingContainer`
/// reads this while serving each EPUB XHTML resource, so Strict Plain rules are
/// present in the document before WebKit's first paint (no light flash).
final class ReaderCSSProvider: @unchecked Sendable {
    private let lock = NSLock()
    private var mode: CSSMode
    private var resolved: ResolvedTypography

    init(mode: CSSMode, resolved: ResolvedTypography) {
        self.mode = mode
        self.resolved = resolved
    }

    func update(mode: CSSMode, resolved: ResolvedTypography) {
        lock.lock()
        self.mode = mode
        self.resolved = resolved
        lock.unlock()
    }

    func css() -> String {
        lock.lock()
        defer { lock.unlock() }
        return StrictPlainCSS.css(for: mode, resolved: resolved)
    }
}

enum ReaderCSSInjector {
    static func isHTML(_ href: AnyURL) -> Bool {
        let lower = href.string.lowercased()
        let path = lower.split(separator: "?", maxSplits: 1).first.map(String.init) ?? lower
        return path.hasSuffix(".xhtml") || path.hasSuffix(".html") || path.hasSuffix(".htm")
    }

    static func inject(into html: String, css: String) -> String {
        let style = "<style id=\"recto-user-css\" type=\"text/css\">\(css)</style>"
        if let range = html.range(of: "</head>", options: [.caseInsensitive]) {
            return html.replacingCharacters(in: range, with: style + "</head>")
        }
        if let range = html.range(of: "<body", options: [.caseInsensitive]) {
            return html.replacingCharacters(in: range, with: style + "<body")
        }
        return style + html
    }

    /// Wraps the publication container so every XHTML resource carries the
    /// current Recto stylesheet.
    static func transformedContainer(_ container: Container, provider: ReaderCSSProvider) -> Container {
        TransformingContainer(container: container) { href, resource in
            guard isHTML(href) else { return resource }
            return resource.mapAsString { html in
                inject(into: html, css: provider.css())
            }
        }
    }
}
