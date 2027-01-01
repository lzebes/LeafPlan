import AppKit
import SwiftUI

/// Website logos, fetched once from the site itself and kept on disk.
/// They have to be saved ahead of time: a locked site cannot be reached.
@MainActor
final class SiteIcons: ObservableObject {
    static let shared = SiteIcons()
    @Published private var images: [String: NSImage] = [:]
    private var attempted: [String: Date] = [:]

    private static var folder: URL { Store.folder.appendingPathComponent("icons") }
    private static func file(_ site: String) -> URL { folder.appendingPathComponent(site + ".png") }

    func image(for site: String) -> NSImage? { images[site] }

    func load(_ site: String) {
        guard images[site] == nil else { return }
        if let saved = NSImage(contentsOf: Self.file(site)) {
            images[site] = saved
            return
        }
        if let last = attempted[site], Date().timeIntervalSince(last) < 300 { return }
        attempted[site] = Date()
        Task {
            guard let png = await Self.fetch(site) else { return }
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? png.write(to: Self.file(site))
            images[site] = NSImage(data: png)
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()

    private nonisolated static func fetch(_ site: String) async -> Data? {
        for host in [site, "www." + site] {
            guard let home = URL(string: "https://\(host)/") else { continue }
            var candidates: [URL] = []
            if let (data, response) = try? await session.data(from: home), data.count < 8 << 20 {
                candidates = links(in: String(decoding: data, as: UTF8.self), base: response.url ?? home)
            }
            candidates += ["apple-touch-icon.png", "favicon.ico"].compactMap { URL(string: $0, relativeTo: home)?.absoluteURL }
            for url in candidates {
                guard let (data, response) = try? await session.data(from: url), data.count < 4 << 20,
                      (response as? HTTPURLResponse)?.statusCode == 200, let png = normalize(data) else { continue }
                return png
            }
        }
        return nil
    }

    /// Icon links declared by the page, best first: touch icons, then the largest declared size.
    private nonisolated static func links(in html: String, base: URL) -> [URL] {
        guard let tags = try? NSRegularExpression(pattern: "<link\\b[^>]*>", options: .caseInsensitive) else { return [] }
        func attribute(_ name: String, _ tag: String) -> String? {
            let pattern = "\\b\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"
            guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let m = r.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
            return (1...3).lazy.compactMap { Range(m.range(at: $0), in: tag).map { String(tag[$0]) } }.first
        }
        var found: [(score: Int, url: URL)] = []
        for m in tags.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let r = Range(m.range, in: html) else { continue }
            let tag = String(html[r])
            let rel = (attribute("rel", tag) ?? "").lowercased().split(separator: " ").map(String.init)
            let touch = rel.contains { $0.hasPrefix("apple-touch-icon") }
            guard touch || rel.contains("icon"),
                  let href = attribute("href", tag)?.replacingOccurrences(of: "&amp;", with: "&"),
                  let url = URL(string: href, relativeTo: base)?.absoluteURL, url.scheme == "https" else { continue }
            let size = attribute("sizes", tag).flatMap { Int($0.lowercased().prefix { $0.isNumber }) } ?? 0
            found.append(((touch ? 1000 : 0) + size, url))
        }
        return found.sorted { $0.score > $1.score }.prefix(6).map(\.url)
    }

    /// Re-encodes whatever the site sent as a 64 px PNG, or nil if it is not a usable picture.
    private nonisolated static func normalize(_ data: Data) -> Data? {
        guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let scale = 64 / max(image.size.width, image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let frame = NSRect(x: (64 - size.width) / 2, y: (64 - size.height) / 2, width: size.width, height: size.height)
        image.draw(in: frame)
        if isDarkCutout(rep) {
            // A black mark on nothing would vanish in dark mode, so give it a white tile.
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 64, height: 64).fill()
            image.draw(in: frame.insetBy(dx: 7, dy: 7))
        }
        return rep.representation(using: .png, properties: [:])
    }
}

private func isDarkCutout(_ rep: NSBitmapImageRep) -> Bool {
    var clear = 0, solid = 0, light: CGFloat = 0
    for x in stride(from: 0, to: 64, by: 4) {
        for y in stride(from: 0, to: 64, by: 4) {
            guard let c = rep.colorAt(x: x, y: y) else { continue }
            if c.alphaComponent < 0.5 { clear += 1; continue }
            solid += 1
            light += max(c.redComponent, c.greenComponent, c.blueComponent)
        }
    }
    return solid > 0 && clear > 25 && light / CGFloat(solid) < 0.3
}

/// A site's logo, or its first letter while there is none.
struct SiteIcon: View {
    var site: String
    var size: CGFloat = 22
    @ObservedObject private var icons = SiteIcons.shared

    var body: some View {
        Group {
            if let image = icons.image(for: site) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Text(site.prefix(1).uppercased())
                    .font(.system(size: size * 0.55, weight: .semibold))
                    .foregroundStyle(Theme.leaf)
                    .frame(width: size, height: size)
                    .background(Theme.soft)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
        .onAppear { icons.load(site) }
        .accessibilityHidden(true)
    }
}
