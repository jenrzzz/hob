import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Vision

/// What goes wrong, as the HTTP face says it.
struct Refusal: Error {
  let status: Int
  let code: String
  let message: String
}

struct Reading {
  let kind: String  // "pdf" or "image"
  let pages: Int  // in the whole document
  let first: Int  // the pages read, 1-based and inclusive
  let last: Int
  let text: String
}

/// Reads one document at a time, off its pixels: a PDF's own text layer is
/// never used, because the caller has already looked for one.
actor Reader {
  static let maxPages = 20
  static let maxWaiting = 4
  static let longEdge = 4000
  static let maxPixels = 120_000_000
  static let deadline: TimeInterval = 50

  private(set) var ready = false
  // An actor lets others in at every await; this is what makes it one at a time.
  private var busy = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  /// Vision compiles its models the first time a process asks (about 25
  /// seconds on an M4), so that is paid before the first caller arrives.
  func warm() async throws {
    let context = try Self.canvas(width: 400, height: 200)
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.fill(CGRect(x: 40, y: 90, width: 300, height: 12))
    guard let image = context.makeImage() else { throw Refusal(status: 500, code: "internal", message: "could not draw") }
    _ = try await Self.recognize(image)
    _ = try await RecognizeTextRequest().perform(on: image)
    ready = true
  }

  func read(_ data: Data, pages wanted: ClosedRange<Int>?) async throws -> Reading {
    guard ready else { throw Refusal(status: 503, code: "starting", message: "still loading its models; try again in half a minute") }
    try await enter()
    defer { leave() }

    // A page that never finishes drawing cannot be interrupted, only
    // abandoned: launchd starts a fresh process.
    let watchdog = DispatchWorkItem {
      FileHandle.standardError.write(Data("lorgnette: a document took over \(Int(Self.deadline)) seconds; restarting\n".utf8))
      exit(70)
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + Self.deadline, execute: watchdog)
    defer { watchdog.cancel() }

    return data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
      ? try await readPDF(data, wanted) : try await readImage(data, wanted)
  }

  private func enter() async throws {
    if !busy {
      busy = true
      return
    }
    guard waiters.count < Self.maxWaiting else {
      throw Refusal(status: 503, code: "busy", message: "too many documents waiting; try again shortly")
    }
    await withCheckedContinuation { waiters.append($0) }
  }

  // Hands the turn straight to the next in line, so `busy` stays true.
  private func leave() {
    if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
  }

  private func readPDF(_ data: Data, _ wanted: ClosedRange<Int>?) async throws -> Reading {
    guard let document = PDFDocument(data: data) else {
      throw Refusal(status: 422, code: "unreadable", message: "not a PDF that can be opened")
    }
    guard !document.isLocked else { throw Refusal(status: 422, code: "locked", message: "the PDF needs a password") }
    let total = document.pageCount
    let range = try Self.range(wanted, total: total)

    var texts: [String] = []
    for number in range {
      guard let page = document.page(at: number - 1) else { continue }
      texts.append(try await Self.recognize(try Self.draw(page)))
    }
    return Reading(kind: "pdf", pages: total, first: range.lowerBound, last: range.upperBound, text: Self.joined(texts))
  }

  private func readImage(_ data: Data, _ wanted: ClosedRange<Int>?) async throws -> Reading {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
      throw Refusal(status: 415, code: "unsupported", message: "not a PDF or an image this Mac can open")
    }
    // A TIFF can be a whole fax; any other image of several is an animation
    // (or a HEIC's extras), and its first is the picture.
    let paged = (CGImageSourceGetType(source) as String?) == "public.tiff"
    let total = paged ? CGImageSourceGetCount(source) : 1
    let range = try Self.range(wanted, total: total)

    var texts: [String] = []
    for number in range { texts.append(try await Self.recognize(try Self.picture(source, at: number - 1))) }
    return Reading(kind: "image", pages: total, first: range.lowerBound, last: range.upperBound, text: Self.joined(texts))
  }

  static func range(_ wanted: ClosedRange<Int>?, total: Int) throws -> ClosedRange<Int> {
    guard total > 0 else { throw Refusal(status: 422, code: "unreadable", message: "the document has no pages") }
    let first = wanted?.lowerBound ?? 1
    guard first <= total else {
      throw Refusal(status: 422, code: "no_such_page", message: "the document has \(total) page\(total == 1 ? "" : "s")")
    }
    return first...min(wanted?.upperBound ?? total, total, first + maxPages - 1)
  }

  static func joined(_ texts: [String]) -> String {
    texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
  }

  /// The size is checked from the header, before a pixel is decoded, and
  /// ImageIO shrinks as it decodes and turns a sideways photo upright.
  private static func picture(_ source: CGImageSource, at index: Int) throws -> CGImage {
    let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
    guard let width = properties?[kCGImagePropertyPixelWidth] as? Int, let height = properties?[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0
    else { throw Refusal(status: 422, code: "unreadable", message: "the image is damaged") }
    guard width <= maxPixels / height else {
      throw Refusal(status: 422, code: "too_large", message: "the image is \(width) by \(height) pixels, too many to open")
    }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: min(longEdge, max(width, height))
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
      throw Refusal(status: 422, code: "unreadable", message: "the image is damaged")
    }
    return image
  }

  /// 200 dots to the inch, on white, no side over `longEdge`.
  private static func draw(_ page: PDFPage) throws -> CGImage {
    let bounds = page.bounds(for: .cropBox)
    let sideways = page.rotation % 180 != 0
    let size = sideways ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
    guard size.width >= 1, size.height >= 1, size.width.isFinite, size.height.isFinite else {
      throw Refusal(status: 422, code: "unreadable", message: "a page has no size")
    }
    let scale = min(200.0 / 72.0, CGFloat(longEdge) / max(size.width, size.height))
    let context = try canvas(width: max(1, Int(size.width * scale)), height: max(1, Int(size.height * scale)))
    context.scaleBy(x: scale, y: scale)
    page.draw(with: .cropBox, to: context)
    guard let image = context.makeImage() else { throw Refusal(status: 500, code: "internal", message: "could not draw a page") }
    return image
  }

  private static func canvas(width: Int, height: Int) throws -> CGContext {
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw Refusal(status: 500, code: "internal", message: "no memory to draw a page") }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context
  }

  /// The document request keeps a receipt's label beside its amount; plain
  /// text recognition catches what it does not see as a document (a sign).
  private static func recognize(_ image: CGImage) async throws -> String {
    // Vision refuses an image under three pixels a side.
    guard image.width > 2, image.height > 2 else { return "" }
    if let text = try await RecognizeDocumentsRequest().perform(on: image).first?.document.text.transcript,
      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      return text
    }
    return try await RecognizeTextRequest().perform(on: image).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
  }
}
