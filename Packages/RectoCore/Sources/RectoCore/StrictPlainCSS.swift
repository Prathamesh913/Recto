import Foundation

public enum StrictPlainCSS {
    /// CSS font stack used inside injected stylesheets for each family option.
    public static func cssFontStack(for family: FontFamilyKey) -> String {
        switch family {
        case .literata: return "\"Literata\", Georgia, serif"
        case .charter: return "\"Charter\", Georgia, serif"
        case .inter: return "\"Inter\", -apple-system, BlinkMacSystemFont, sans-serif"
        case .atkinson: return "\"Atkinson Hyperlegible Next\", \"Atkinson Hyperlegible\", -apple-system, sans-serif"
        case .newYork: return "\"New York\", ui-serif, Georgia, serif"
        case .systemSans: return "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", sans-serif"
        case .publisher: return "\"Literata\", Georgia, serif"
        }
    }

    /// Responsive table + safe media CSS injected for every CSS mode.
    public static func tableCSS() -> String {
        """
        table {
          display: block !important;
          overflow-x: auto !important;
          max-width: 100% !important;
          -webkit-overflow-scrolling: touch;
        }
        figure, img, svg, video, canvas {
          max-width: 100% !important;
        }
        """
    }

    /// Full defensive override for Strict Plain: forces theme ink, transparent
    /// backgrounds and the selected reading family with `!important`, while
    /// deliberately leaving SVG subtrees and media elements untouched so
    /// illustrations are never inverted or flattened.
    public static func strictCSS(for resolved: ResolvedTypography) -> String {
        let theme = RectoThemeSpecs.spec(for: resolved.themeId)
        let ink = theme.bodyInkHex
        let background = theme.backgroundHex
        let link = theme.linkHex
        let muted = theme.mutedInkHex
        let stack = cssFontStack(for: resolved.fontFamily)
        return """
        :root, html:not(#recto-strict-never), html body:not(#recto-strict-never) {
          background-color: \(background) !important;
          color: \(ink) !important;
          font-family: \(stack) !important;
        }
        html body *:not(#recto-strict-never):not(svg):not(svg *):not(img):not(picture):not(video):not(canvas):not(image):not(iframe) {
          color: \(ink) !important;
          background-color: transparent !important;
          font-family: \(stack) !important;
        }
        html body h1:not(#recto-strict-never),
        html body h2:not(#recto-strict-never),
        html body h3:not(#recto-strict-never),
        html body h4:not(#recto-strict-never),
        html body h5:not(#recto-strict-never),
        html body h6:not(#recto-strict-never) {
          color: \(ink) !important;
        }
        em:not(#recto-strict-never), i:not(#recto-strict-never), cite:not(#recto-strict-never), q:not(#recto-strict-never) {
          font-style: italic !important;
        }
        strong:not(#recto-strict-never), b:not(#recto-strict-never) {
          font-weight: 700 !important;
        }
        html body a:not(#recto-strict-never), html body a *:not(#recto-strict-never) {
          color: \(link) !important;
        }
        hr:not(#recto-strict-never), table:not(#recto-strict-never), td:not(#recto-strict-never), th:not(#recto-strict-never), blockquote:not(#recto-strict-never), caption:not(#recto-strict-never) {
          border-color: \(muted) !important;
        }
        blockquote:not(#recto-strict-never) {
          border-left: 2px solid \(muted) !important;
          padding-left: 0.9em !important;
        }
        pre:not(#recto-strict-never), code:not(#recto-strict-never), kbd:not(#recto-strict-never), samp:not(#recto-strict-never), tt:not(#recto-strict-never) {
          font-family: ui-monospace, SFMono-Regular, Menlo, monospace !important;
          color: \(ink) !important;
          background-color: transparent !important;
        }
        img, svg, svg *, picture, video, canvas, image, iframe {
          background-color: transparent !important;
        }
        \(tableCSS())
        """
    }

    public static func css(for mode: CSSMode, resolved: ResolvedTypography) -> String {
        switch mode {
        case .publisher, .balanced:
            return tableCSS()
        case .strict:
            return strictCSS(for: resolved)
        }
    }

    /// WKUserScript source injected at document start so the stylesheet is
    /// present before the first paint (no light flash in OLED dark mode).
    public static func userScript(mode: CSSMode, resolved: ResolvedTypography) -> String {
        let cssText = css(for: mode, resolved: resolved)
        let cssLiteral = jsStringLiteral(cssText)
        return """
        (function () {
          var css = \(cssLiteral);
          function injectRectoCSS() {
            if (!document.documentElement) { return false; }
            var existing = document.getElementById('recto-user-css');
            if (existing) { existing.remove(); }
            var style = document.createElement('style');
            style.id = 'recto-user-css';
            style.type = 'text/css';
            style.appendChild(document.createTextNode(css));
            (document.head || document.documentElement).appendChild(style);
            return true;
          }
          if (!injectRectoCSS()) {
            document.addEventListener('DOMContentLoaded', injectRectoCSS, { once: true });
          }
        })();
        """
    }

    static func jsStringLiteral(_ value: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [value], options: [])) ?? Data("[\"\"]".utf8)
        let array = String(decoding: data, as: UTF8.self)
        // Strip the surrounding array brackets and trailing bracket.
        guard array.hasPrefix("["), array.hasSuffix("]") else { return "\"\"" }
        return String(array.dropFirst().dropLast())
    }
}
