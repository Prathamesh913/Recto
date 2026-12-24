import Foundation
import ReadiumShared
import ReadiumStreamer

/// Owns the Readium retrieval/opening stack. Only the DRM-free modules are
/// linked (ReadiumShared, ReadiumStreamer); ReadiumLCP and OPDS are excluded.
final class ReadiumServices: @unchecked Sendable {
    let httpClient: DefaultHTTPClient
    let assetRetriever: AssetRetriever
    let publicationOpener: PublicationOpener

    init() {
        let client = DefaultHTTPClient()
        httpClient = client
        let retriever = AssetRetriever(httpClient: client)
        assetRetriever = retriever
        publicationOpener = PublicationOpener(
            parser: DefaultPublicationParser(
                httpClient: client,
                assetRetriever: retriever,
                pdfFactory: DefaultPDFDocumentFactory()
            )
        )
    }

    func openPublication(
        at fileURL: URL,
        onCreatePublication: @escaping Publication.Builder.Transform = { _, _, _ in }
    ) async -> Result<Publication, PublicationOpenError> {
        guard let url = FileURL(url: fileURL) else {
            return .failure(.formatNotSupported)
        }
        switch await assetRetriever.retrieve(url: url) {
        case let .failure(error):
            switch error {
            case .formatNotSupported, .schemeNotSupported:
                return .failure(.formatNotSupported)
            case let .reading(readError):
                return .failure(.reading(readError))
            }
        case let .success(asset):
            guard asset.format.conformsTo(.epub) || asset.format.conformsTo(.informalComic) else {
                return .failure(.formatNotSupported)
            }
            return await publicationOpener.open(
                asset: asset,
                allowUserInteraction: false,
                onCreatePublication: onCreatePublication
            )
        }
    }
}

enum LocatorCodec {
    static func encode(_ locator: Locator) -> String {
        (try? locator.jsonString()) ?? "{}"
    }

    static func decode(_ json: String) -> Locator? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? Locator(jsonData: data)
    }
}
