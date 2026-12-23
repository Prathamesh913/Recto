import Foundation
import ReadiumShared
import RectoCore
import RectoData

enum FooterMode: Int, CaseIterable {
    case chapterAndBook
    case bookLocation
    case hidden

    var next: FooterMode {
        switch self {
        case .chapterAndBook: return .bookLocation
        case .bookLocation: return .hidden
        case .hidden: return .chapterAndBook
        }
    }
}

struct SelectionDraft: Identifiable {
    let id = UUID()
    let locator: Locator
    let frame: CGRect
    let text: String
    let prefix: String?
    let suffix: String?
    let totalProgression: Double
    let chapterTitle: String?
}

struct JumpPoint: Identifiable, Hashable {
    let id = UUID()
    let locator: Locator
    let chapterTitle: String
    let progression: Double
}

struct LightboxPayload: Identifiable {
    let id = UUID()
    let imageData: Data?
    let svg: String?
    let caption: String?
    let title: String?
}

struct FootnotePayload: Identifiable {
    let id = UUID()
    let content: String
    let referrer: String?
    let link: Link
    let chapterTitle: String
}

struct TOCEntry: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let link: Link?
    let children: [TOCEntry]

    static func == (lhs: TOCEntry, rhs: TOCEntry) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

enum ReaderSheet: Identifiable {
    case search
    case inBook
    case typography
    case note(Annotation)
    case footnote(FootnotePayload)

    var id: String {
        switch self {
        case .search: return "search"
        case .inBook: return "in-book"
        case .typography: return "typography"
        case let .note(annotation): return "note-\(annotation.id)"
        case let .footnote(payload): return "footnote-\(payload.id.uuidString)"
        }
    }
}
