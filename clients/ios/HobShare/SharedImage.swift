import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// A shared image made fit for hob: downsampled by ImageIO straight from
/// the file (a share extension has little memory, and a full-size photo
/// decoded whole would spend most of it), turned upright, and re-encoded
/// as a JPEG under hob's blob limit. Writing only the pixels drops the
/// photo's metadata, its location included.
struct SharedImage: Identifiable {
    static let maxPixels = 2048
    static let maxBytes = 4_500_000 // Blob::MAX_BYTES is 5 MiB

    let id = UUID()
    let jpeg: Data
    let thumbnail: UIImage

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func load(from provider: NSItemProvider) async throws -> SharedImage {
        let jpeg = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            // The file is only there for the length of this callback.
            _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
                if let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil), let data = encode(source) {
                    continuation.resume(returning: data)
                    return
                }
                // Some apps share an image in memory (a screenshot's markup) rather than a file.
                provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, error in
                    var source: CGImageSource?
                    if let url = item as? URL {
                        source = CGImageSourceCreateWithURL(url as CFURL, nil)
                    } else if let data = item as? Data {
                        source = CGImageSourceCreateWithData(data as CFData, nil)
                    } else if let image = item as? UIImage, let data = image.jpegData(compressionQuality: 0.95) {
                        source = CGImageSourceCreateWithData(data as CFData, nil)
                    }
                    if let source, let data = encode(source) {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: error ?? Failure(message: "not an image hob can read"))
                    }
                }
            }
        }
        let thumbnail = UIImage(data: jpeg)?.preparingThumbnail(of: CGSize(width: 240, height: 240)) ?? UIImage()
        return SharedImage(jpeg: jpeg, thumbnail: thumbnail)
    }

    private static func encode(_ source: CGImageSource) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        for quality in [0.8, 0.6, 0.4] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            if data.length <= maxBytes { return data as Data }
        }
        return nil
    }
}
