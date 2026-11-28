import Foundation
import ImageIO
import UniformTypeIdentifiers

/// HEIC (and RAW, TIFF…) to JPEG with ImageIO. Orientation and other
/// metadata are kept, so browsers rotate the photo correctly.
enum ImageConverter {
    /// Types every common browser can show as they are.
    static let browserSafe: Set<String> = [
        UTType.jpeg.identifier,
        UTType.png.identifier,
        UTType.gif.identifier,
        "org.webmproject.webp",
    ]

    static func jpeg(from data: Data, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImageFromSource(dest, source, 0, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
