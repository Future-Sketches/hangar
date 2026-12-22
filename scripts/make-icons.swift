// Renders Resources/Icon/AppIcon.svg into Resources/AppIcon.icns, and MenuBarIcon.svg into
// Resources/MenuBarIcon.png (+@2x). Run: swift scripts/make-icons.swift (needs macOS 13+ for SVG in NSImage).
import AppKit
let root = FileManager.default.currentDirectoryPath
func png(_ svg: String, _ px: Int, _ out: String) {
    guard let im = NSImage(contentsOfFile: "\(root)/\(svg)") else { fatalError("cannot read \(svg)") }
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    im.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
}
let set = NSTemporaryDirectory() + "AppIcon.iconset"
try? FileManager.default.removeItem(atPath: set)
try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    png("Resources/Icon/AppIcon.svg", s, "\(set)/icon_\(s)x\(s).png")
    png("Resources/Icon/AppIcon.svg", s * 2, "\(set)/icon_\(s)x\(s)@2x.png")
}
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set, "-o", "\(root)/Resources/AppIcon.icns"]; try! p.run(); p.waitUntilExit()
png("Resources/Icon/MenuBarIcon.svg", 18, "\(root)/Resources/MenuBarIcon.png")
png("Resources/Icon/MenuBarIcon.svg", 36, "\(root)/Resources/MenuBarIcon@2x.png")
print("ok")
