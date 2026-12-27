import ChhokBoardKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

extension Attachment {
    var isImage: Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }
}

struct CardImage: View {
    let url: URL

    @State private var image: CGImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            if !isMissing {
                Color.field
                    .overlay {
                        if let image {
                            Image(decorative: image, scale: 1)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                        }
                    }
                    .frame(height: 128)
                    .clipShape(.rect(cornerRadius: 6))
                    .padding(.bottom, Space.md)
            }
        }
        .task(id: url) {
            let loaded = await Thumbnails.image(at: url)
            guard !Task.isCancelled else { return }
            image = loaded
            isMissing = loaded == nil
        }
    }
}

enum Thumbnails {
    private static var running = 0

    static var isLoading: Bool { running > 0 }

    static func image(at url: URL) async -> CGImage? {
        running += 1
        defer { running -= 1 }
        return await ThumbnailStore.shared.image(at: url)
    }

    static func largeImage(at url: URL, longestSide: Double = 4096) async -> CGImage? {
        running += 1
        defer { running -= 1 }
        return await ThumbnailStore.largeImage(at: url, longestSide: longestSide)
    }

    static func largeImage(in data: Data, longestSide: Double = 4096) async -> CGImage? {
        running += 1
        defer { running -= 1 }
        return await ThumbnailStore.largeImage(in: data, longestSide: longestSide)
    }
}

private actor ThumbnailStore {
    static let shared = ThumbnailStore()

    private static let shortSide = 640.0
    private static let longestSide = 2048.0

    private let cache: NSCache<NSString, CGImage>

    private init() {
        cache = NSCache()
        cache.totalCostLimit = 64 << 20
    }

    func image(at url: URL) -> CGImage? {
        guard let date = try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        else { return nil }
        let key = "\(date.timeIntervalSinceReferenceDate) \(url.path)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard !Task.isCancelled, let image = Self.smallImage(at: url) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    @concurrent
    static func largeImage(at url: URL, longestSide: Double) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return image(from: source, longestSide: longestSide)
    }

    @concurrent
    static func largeImage(in data: Data, longestSide: Double) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return image(from: source, longestSide: longestSide)
    }

    private static func smallImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double,
              let height = facts[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0
        else { return nil }
        let side = min(shortSide * max(width, height) / min(width, height), longestSide)
        return image(from: source, longestSide: side)
    }

    private static func image(from source: CGImageSource, longestSide: Double) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ] as CFDictionary)
    }
}
