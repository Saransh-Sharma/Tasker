// swift proofs.swift <destination> [locale ...]
// Half-size JPEGs for review only. The production PNGs stay in art/.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct Markets: Decodable { let locales: [String: String] }
struct Scene: Decodable { let id: String }
struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

func export(_ input: URL, to output: URL, width: Int, height: Int, quality: Double) throws -> Int {
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: max(width, height)
    ]
    guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          image.width == width, image.height == height else {
        throw Failure("Missing, unreadable or incorrectly sized PNG at \(input.path)")
    }
    let bytes = NSMutableData()
    guard let writer = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw Failure("Cannot create JPEG for \(input.path)") }
    let properties: [CFString: Any] = [
        kCGImageDestinationLossyCompressionQuality: quality,
        kCGImagePropertyJFIFDictionary: [kCGImagePropertyJFIFIsProgressive: true]
    ]
    CGImageDestinationAddImage(writer, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(writer) else { throw Failure("Cannot encode \(output.path)") }
    try (bytes as Data).write(to: output, options: .atomic)
    return bytes.length
}

func run() throws {
    let args = CommandLine.arguments.dropFirst()
    guard let folder = args.first, !folder.isEmpty else {
        throw Failure("Usage: swift proofs.swift <destination> [locale ...]")
    }
    let destination = URL(fileURLWithPath: folder, isDirectory: true)
    let decoder = JSONDecoder()
    let markets = try decoder.decode(Markets.self, from: Data(contentsOf: root.appendingPathComponent("markets.json")))
    let scenes = try decoder.decode([Scene].self, from: Data(contentsOf: root.appendingPathComponent("../screenshots.json")))
    let codes = args.count == 1 ? markets.locales.keys.sorted() : Set(args.dropFirst()).sorted()
    let unknown = codes.filter { markets.locales[$0] == nil }
    guard unknown.isEmpty else { throw Failure("Unknown locales: \(unknown.joined(separator: ", "))") }
    // Keep small in-app text sharp. A lighter setting on the 800 large-type
    // headers keeps the combined review payload below 35 MB on macOS 26.
    var count = 0, bytes = 0
    for (device, width, top, bottom) in [("iPhone", 660, 372, 1062), ("iPad", 1032, 332, 1044)] {
        for part in ["bodies"] + codes.map({ "headers/\($0)" }) {
            let path = "\(part)/\(device)"
            let folder = destination.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, scene) in scenes.enumerated() {
                let name = String(format: "%02d-", index + 1) + scene.id
                let input = root.appendingPathComponent("art/\(path)/\(name).png")
                bytes += try autoreleasepool {
                    try export(input, to: folder.appendingPathComponent(name + ".jpg"),
                               width: width, height: part == "bodies" ? bottom : top,
                               quality: part == "bodies" ? 0.86 : 0.69)
                }
                count += 1
            }
        }
    }
    print("\(codes.count) locales, \(count) JPEGs, \(bytes) bytes")
}

do { try run() } catch {
    FileHandle.standardError.write(Data("proofs.swift: \(error)\n".utf8))
    exit(1)
}
