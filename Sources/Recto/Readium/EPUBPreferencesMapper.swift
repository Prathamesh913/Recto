import Foundation
import ReadiumNavigator
import ReadiumShared
import RectoCore

/// Maps Recto's resolved typography to Readium's EPUBPreferences.
enum EPUBPreferencesMapper {
    static func preferences(
        for resolved: ResolvedTypography,
        twoPageSpreadEnabled: Bool = false,
        highContrastText: Bool = false,
        imageFilter: ReaderImageFilter = .none
    ) -> EPUBPreferences {
        let theme = RectoThemeSpecs.spec(for: resolved.themeId)
        let backgroundColor = ReadiumNavigator.Color(hex: theme.backgroundHex)
        let textColor = ReadiumNavigator.Color(hex: theme.bodyInkHex)
        let readiumTheme: Theme
        if resolved.themeId.isDark {
            readiumTheme = .dark
        } else if resolved.themeId == .sepia {
            readiumTheme = .sepia
        } else {
            readiumTheme = .light
        }

        return EPUBPreferences(
            backgroundColor: backgroundColor,
            columnCount: nil,
            fontFamily: fontFamily(for: resolved.fontFamily),
            fontSize: resolved.fontSizeScale,
            fontWeight: highContrastText ? 1.35 : nil,
            hyphens: resolved.hyphenation,
            imageFilter: readiumImageFilter(for: imageFilter),
            lineHeight: resolved.lineHeight,
            pageMargins: resolved.marginPreset.factor,
            publisherStyles: resolved.cssMode == .publisher,
            scroll: resolved.flowMode == .scroll,
            spread: twoPageSpreadEnabled ? .auto : .never,
            textAlign: resolved.textAlignment == .justified ? .justify : .left,
            textColor: textColor,
            theme: readiumTheme
        )
    }

    private static func readiumImageFilter(for filter: ReaderImageFilter) -> ImageFilter? {
        switch filter {
        case .none: return nil
        case .darken: return .darken
        case .invert: return .invert
        }
    }

    static func fontFamily(for key: FontFamilyKey) -> FontFamily? {
        switch key {
        case .publisher:
            return nil
        case .literata:
            return FontFamily(rawValue: "Literata")
        case .charter:
            return FontFamily(rawValue: "Charter")
        case .inter:
            return FontFamily(rawValue: "Inter")
        case .atkinson:
            return FontFamily(rawValue: "Atkinson Hyperlegible Next")
        case .newYork:
            return FontFamily(rawValue: "ui-serif")
        case .systemSans:
            return FontFamily(rawValue: "-apple-system")
        }
    }
}

/// Registers the bundled custom reading families with Readium's EPUB
/// navigator. Files are copied to the app bundle root by xtool (see
/// xtool.yml) and listed in UIAppFonts in Info.plist.
enum RectoFontDeclarations {
    static func make() -> [AnyHTMLFontFamilyDeclaration] {
        guard let resourceURL = Bundle.main.resourceURL else { return [] }
        func file(_ name: String) -> FileURL? {
            FileURL(url: resourceURL.appendingPathComponent(name, isDirectory: false))
        }

        var declarations: [AnyHTMLFontFamilyDeclaration] = []

        if let regular = file("Literata.ttf") {
            var faces: [CSSFontFace] = [
                CSSFontFace(file: regular, preload: true, style: .normal, weight: .variable(200...900)),
            ]
            if let italic = file("Literata-Italic.ttf") {
                faces.append(CSSFontFace(file: italic, preload: true, style: .italic, weight: .variable(200...900)))
            }
            declarations.append(
                CSSFontFamilyDeclaration(fontFamily: .literata, alternates: [.serif], fontFaces: faces)
                    .eraseToAnyHTMLFontFamilyDeclaration()
            )
        }

        if let regular = file("Inter.ttf") {
            var faces: [CSSFontFace] = [
                CSSFontFace(file: regular, preload: true, style: .normal, weight: .variable(100...900)),
            ]
            if let italic = file("Inter-Italic.ttf") {
                faces.append(CSSFontFace(file: italic, preload: true, style: .italic, weight: .variable(100...900)))
            }
            declarations.append(
                CSSFontFamilyDeclaration(fontFamily: .inter, alternates: [.sansSerif], fontFaces: faces)
                    .eraseToAnyHTMLFontFamilyDeclaration()
            )
        }

        if let regular = file("AtkinsonHyperlegibleNext.ttf") {
            var faces: [CSSFontFace] = [
                CSSFontFace(file: regular, preload: true, style: .normal, weight: .variable(100...800)),
            ]
            if let italic = file("AtkinsonHyperlegibleNext-Italic.ttf") {
                faces.append(CSSFontFace(file: italic, preload: true, style: .italic, weight: .variable(100...800)))
            }
            declarations.append(
                CSSFontFamilyDeclaration(
                    fontFamily: FontFamily(rawValue: "Atkinson Hyperlegible Next"),
                    alternates: [.sansSerif],
                    fontFaces: faces
                )
                .eraseToAnyHTMLFontFamilyDeclaration()
            )
        }

        return declarations
    }
}

extension FontFamily {
    static let literata: FontFamily = "Literata"
    static let inter: FontFamily = "Inter"
}
