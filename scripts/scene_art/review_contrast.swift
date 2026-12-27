// Local triage for synthetic 393 × 852 point captures at 3x.
// Outputs file, top in points and approximate luminance range. Never print OCR text.
// Highlight low ratios for visual inspection. This cannot certify glyph contrast.
import Vision
import Foundation
import ImageIO
import CoreGraphics

enum CaptureError: Error { case invalidPortraitCapture, noInputs }

func inspect(_ path: String) throws {
    let url = URL(fileURLWithPath: path)
    guard let asset = CGImageSourceCreateWithURL(url as CFURL, nil),
          let frame = CGImageSourceCreateImageAtIndex(asset, 0, nil),
          frame.width == 1179, frame.height == 2556,
          let srgb = CGColorSpace(name: CGColorSpace.sRGB),
          let dest = CGContext(data: nil, width: frame.width, height: frame.height, bitsPerComponent: 8,
                               bytesPerRow: frame.width * 4, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let bytes = dest.data?.assumingMemoryBound(to: UInt8.self) else { throw CaptureError.invalidPortraitCapture }
    dest.draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .fast
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    request.minimumTextHeight = 0.006
    let handler = VNImageRequestHandler(cgImage: frame, options: [:])
    try handler.perform([request])
    let table = (0...255).map { (i: Int) -> Double in
        let c = Double(i) / 255.0
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    for result in request.results ?? [] {
        guard let text = result.topCandidates(1).first, text.string.count > 2 else { continue }
        let box = VNImageRectForNormalizedRect(result.boundingBox, frame.width, frame.height)
        let top = max(0, frame.height - Int(box.maxY))
        let bottom = min(frame.height, frame.height - Int(box.minY))
        if top < 140 || bottom > frame.height - 65 { continue }
        var values = [Double]()
        for y in top..<bottom {
            for x in max(0, Int(box.minX))..<min(frame.width, Int(box.maxX)) {
                let p = bytes.advanced(by: (frame.width * y + x) * 4)
                values.append(0.2126 * table[Int(p[0])] + 0.7152 * table[Int(p[1])] + 0.0722 * table[Int(p[2])])
            }
        }
        guard values.count > 12 else { continue }
        values.sort()
        let ratio = (values[values.count * 99 / 100] + 0.05) / (values[values.count / 100] + 0.05)
        print(url.lastPathComponent, top / 3, String(format: "%.2f", ratio), separator: "\t")
    }
}
guard CommandLine.arguments.count > 1 else { throw CaptureError.noInputs }
for path in CommandLine.arguments.dropFirst() {
    try autoreleasepool { try inspect(path) }
}
