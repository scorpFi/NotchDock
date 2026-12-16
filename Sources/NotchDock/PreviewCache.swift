import AppKit
import ImageIO

/// Keep small previews in memory. Finder and drag operations still use the original file.
@MainActor
final class PreviewCache {
    private let cache = NSCache<NSURL, NSImage>()
    private let maxPixels: Int

    init(maxPixels: Int) {
        self.maxPixels = maxPixels
        cache.countLimit = 64
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    func image(at url: URL) -> NSImage? {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: thumb, size: .zero)
        cache.setObject(image, forKey: url as NSURL, cost: thumb.bytesPerRow * thumb.height)
        return image
    }

    func invalidate(_ url: URL) { cache.removeObject(forKey: url as NSURL) }
}
