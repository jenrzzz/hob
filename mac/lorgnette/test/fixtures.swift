// Draws the documents test/run reads: fixtures <directory>
import AppKit
import PDFKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
func picture(_ lines: [String], size: NSSize = NSSize(width: 850, height: 1100)) -> CGImage {
  let context = CGContext(
    data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  context.setFillColor(CGColor(gray: 1, alpha: 1))
  context.fill(CGRect(origin: .zero, size: size))
  NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
  for (index, line) in lines.enumerated() {
    (line as NSString).draw(at: NSPoint(x: 60, y: size.height - 120 - CGFloat(index) * 60), withAttributes: [.font: NSFont.systemFont(ofSize: 30), .foregroundColor: NSColor.black])
  }
  return context.makeImage()!
}
func save(_ images: [CGImage], _ name: String, _ type: String, _ properties: [CFString: Any] = [:]) {
  let file = CGImageDestinationCreateWithURL(out.appendingPathComponent(name) as CFURL, type as CFString, images.count, nil)!
  for image in images { CGImageDestinationAddImage(file, image, properties as CFDictionary) }
  guard CGImageDestinationFinalize(file) else { fatalError("could not write \(name)") }
}
func scan(_ images: [CGImage], _ name: String, rotation: Int = 0, options: [PDFDocumentWriteOption: Any] = [:]) {
  let document = PDFDocument()
  for (index, image) in images.enumerated() {
    let page = PDFPage(image: NSImage(cgImage: image, size: NSSize(width: 612, height: 792)))!
    page.rotation = rotation
    document.insert(page, at: index)
  }
  guard document.write(to: out.appendingPathComponent(name), withOptions: options) else { fatalError("could not write \(name)") }
}
func turned(_ image: CGImage) -> CGImage {  // a quarter turn counterclockwise
  let context = CGContext(
    data: nil, width: image.height, height: image.width, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  context.translateBy(x: CGFloat(image.height), y: 0)
  context.rotate(by: .pi / 2)
  context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
  return context.makeImage()!
}

let slip = picture(["PERMISSION SLIP", "Field trip to the science museum", "Return by Friday, January 8"])
let second = picture(["SECOND PAGE", "Bring a packed lunch"])
save([slip], "slip.png", "public.png")
save([slip], "slip.heic", "public.heic")
save([slip, second], "fax.tiff", "public.tiff")
// As a phone saves a photo taken sideways: turned pixels, and a note saying so.
save([turned(slip)], "sideways.jpg", "public.jpeg", [kCGImagePropertyOrientation: 6])
save([picture([])], "blank.png", "public.png")
scan([slip, second], "scan.pdf")
scan([slip], "locked.pdf", options: [.userPasswordOption: "secret", .ownerPasswordOption: "owner"])
scan((1...25).map { picture(["Page number \($0)"]) }, "long.pdf")
// A page stored sideways with /Rotate 90 to set it right.
do {
  let document = PDFDocument()
  let page = PDFPage(image: NSImage(cgImage: turned(slip), size: NSSize(width: 792, height: 612)))!
  page.rotation = 90
  document.insert(page, at: 0)
  document.write(to: out.appendingPathComponent("rotated.pdf"))
}
