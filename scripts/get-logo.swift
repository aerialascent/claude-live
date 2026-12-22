// Copies the logo out of the Claude desktop app on this Mac, so nothing is redrawn by hand.
// Without that app it uses a plain sparkle instead, so the build still works.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
// Found by bundle id, since the app is not always in /Applications
let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")
// CLAUDE_LIVE_STAND_IN_LOGO=1 tries the sparkle on a Mac that has the app
let forced = ProcessInfo.processInfo.environment["CLAUDE_LIVE_STAND_IN_LOGO"] == "1"
let found = forced ? nil : claude.flatMap { Bundle(url: $0)?.image(forResource: "ClaudeSpark") }
if found == nil { print("Using a stand-in sparkle, not the logo from the Claude desktop app.") }
let sparkle = NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil)!
let logo = found ?? sparkle.withSymbolConfiguration(.init(pointSize: 28, weight: .semibold))!
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let points = 28
var images: [[String: String]] = []
for scale in 1...3 {
    let px = points * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let fit = CGFloat(px) / max(logo.size.width, logo.size.height)
    let size = NSSize(width: logo.size.width * fit, height: logo.size.height * fit)
    logo.draw(in: NSRect(x: (CGFloat(px) - size.width) / 2, y: (CGFloat(px) - size.height) / 2, width: size.width, height: size.height))
    let name = "logo@\(scale)x.png"
    try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: name))
    images.append(["idiom": "universal", "scale": "\(scale)x", "filename": name])
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1],
                               "properties": ["template-rendering-intent": "template"]]
try JSONSerialization.data(withJSONObject: contents, options: .prettyPrinted).write(to: out.appending(path: "Contents.json"))
