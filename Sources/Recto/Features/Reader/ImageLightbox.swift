import RectoCore
import SwiftUI
import UIKit
import WebKit

struct ImageLightboxView: View {
    let payload: LightboxPayload
    let onClose: () -> Void

    @State private var shareItem: ShareItem?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let data = payload.imageData, let image = UIImage(data: data) {
                ZoomableImageView(image: image)
                    .ignoresSafeArea()
            } else if let svg = payload.svg {
                SVGWebView(svg: svg)
                    .ignoresSafeArea()
            } else {
                Text("Image could not be displayed.")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.8))
            }

            VStack(spacing: 0) {
                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(width: 44, height: 44)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close image")

                    Spacer()

                    Button {
                        shareImage()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(Color.white)
                            .frame(width: 44, height: 44)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share or save image")
                }
                .padding(.horizontal, RectoSpacing.md)
                .padding(.top, RectoSpacing.xs)

                Spacer()

                if let caption = payload.caption?.trimmingCharacters(in: .whitespacesAndNewlines), !caption.isEmpty {
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, RectoSpacing.md)
                        .padding(.vertical, RectoSpacing.xs)
                        .background(Color.black.opacity(0.62))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(.horizontal, RectoSpacing.lg)
                        .padding(.bottom, RectoSpacing.md)
                }
            }
        }
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
                .rectoAppGrayscale()
        }
    }

    @MainActor
    private func shareImage() {
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RectoExports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url: URL
            if let data = payload.imageData, let image = UIImage(data: data), let png = image.pngData() {
                url = directory.appendingPathComponent("Recto Image \(UUID().uuidString.prefix(8)).png")
                try png.write(to: url, options: [.atomic])
            } else if let svg = payload.svg {
                url = directory.appendingPathComponent("Recto Image \(UUID().uuidString.prefix(8)).svg")
                try Data(svg.utf8).write(to: url, options: [.atomic])
            } else {
                return
            }
            shareItem = ShareItem(url: url)
        } catch {
            // Sharing is best-effort; the image remains on screen.
        }
    }
}

struct ZoomableImageView: View {
    let image: UIImage

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(scale)
                .offset(offset)
                .contentShape(Rectangle())
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            scale = min(max(lastScale * value.magnification, 1), 6)
                        }
                        .onEnded { _ in
                            lastScale = scale
                            if scale <= 1.01 {
                                reset()
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in
                            guard scale > 1 else { return }
                            let maxX = proxy.size.width * (scale - 1) / 2 + 24
                            let maxY = proxy.size.height * (scale - 1) / 2 + 24
                            offset = CGSize(
                                width: min(max(lastOffset.width + value.translation.width, -maxX), maxX),
                                height: min(max(lastOffset.height + value.translation.height, -maxY), maxY)
                            )
                        }
                        .onEnded { _ in
                            lastOffset = offset
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        if scale > 1 {
                            reset()
                        } else {
                            scale = 2
                            lastScale = 2
                            offset = .zero
                            lastOffset = .zero
                        }
                    }
                }
                .accessibilityLabel("Zoomable image")
                .accessibilityHint("Pinch or double-tap to zoom")
        }
    }

    private func reset() {
        scale = 1
        lastScale = 1
        offset = .zero
        lastOffset = .zero
    }
}

struct SVGWebView: UIViewRepresentable {
    let svg: String

    private var cleanedSVG: String {
        svg
            .replacingOccurrences(of: #"<\?xml[^>]*\?>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"<!DOCTYPE[^>]*>"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bouncesZoom = true
        webView.scrollView.minimumZoomScale = 1
        webView.scrollView.maximumZoomScale = 6
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.showsVerticalScrollIndicator = false
        let html = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=6.0, minimum-scale=1.0, user-scalable=yes">
        <style>
          html, body { margin: 0; padding: 0; background: #000; width: 100%; height: 100%; overflow: hidden; }
          body { display: flex; align-items: center; justify-content: center; box-sizing: border-box; padding: 56px 16px; }
          svg { max-width: 100%; max-height: 100%; width: auto; height: auto; }
        </style>
        </head>
        <body>\(cleanedSVG)</body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateUIView(_ uiViewController: WKWebView, context: Context) {}
}
