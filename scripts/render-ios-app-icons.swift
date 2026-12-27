
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum IconError: Error { case invalidArguments, invalidManifest, unreadableImage, renderFailed }
func loadImage(_ path: String) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw IconError.unreadableImage }
    return image
}
do {
    guard CommandLine.arguments.count == 4 else { throw IconError.invalidArguments }
    let foreground = try loadImage(CommandLine.arguments[1])
    let background = try loadImage(CommandLine.arguments[2])
    let root = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true).standardizedFileURL
    let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Contents.json"))) as? [String: Any]
    guard let entries = manifest?["images"] as? [[String: Any]], !entries.isEmpty else { throw IconError.invalidManifest }
    for entry in entries {
        try autoreleasepool {
            guard let filename = entry["filename"] as? String, filename == (filename as NSString).lastPathComponent,
                  filename.hasSuffix(".png"), let size = entry["size"] as? String,
                  let scale = entry["scale"] as? String,
                  let multiplier = Double(scale.replacingOccurrences(of: "x", with: "")) else { throw IconError.invalidManifest }
            let parts = size.split(separator: "x").compactMap { Double($0) }
            guard parts.count == 2, parts[0] == parts[1] else { throw IconError.invalidManifest }
            let pixels = Int((parts[0] * multiplier).rounded())
            guard pixels > 0, pixels <= 2048 else { throw IconError.invalidManifest }

            guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                bytesPerRow: pixels * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { throw IconError.renderFailed }
            let rect = CGRect(x: 0, y: 0, width: CGFloat(pixels), height: CGFloat(pixels))
            context.setFillColor(CGColor(red: 246.0/255, green: 245.0/255, blue: 239.0/255, alpha: 1))
            context.fill(rect); context.interpolationQuality = .high
            context.draw(background, in: rect); context.draw(foreground, in: rect)
            guard let image = context.makeImage() else { throw IconError.renderFailed }
            let data = NSMutableData()
            guard let output = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
            else { throw IconError.renderFailed }
            CGImageDestinationAddImage(output, image, nil)
            guard CGImageDestinationFinalize(output) else { throw IconError.renderFailed }
            let destination = root.appendingPathComponent(filename)
            let bytes = data as Data

            if (try? Data(contentsOf: destination)) != bytes { try bytes.write(to: destination, options: .atomic) }
        }
    }
} catch {
    fputs("无法生成 StudyHelper iOS 图标，请检查共享图层与 AppIcon 配置：\(error)\n", stderr)
    exit(1)
}
