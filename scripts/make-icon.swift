// Renders the app icon (1024×1024 PNG) used by scripts/bundle.sh:
//   swift scripts/make-icon.swift assets/icon.png
import AppKit

let size = 1024
let output = CommandLine.arguments.dropFirst().first ?? "assets/icon.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("cannot create bitmap") }

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

// Rounded-square body inset like a standard macOS icon.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
context.addPath(CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil))
context.clip()
context.drawLinearGradient(
    CGGradient(colorsSpace: space, colors: [color(0x2b3140), color(0x12151c)] as CFArray, locations: [0, 1])!,
    start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: []
)

// Three pane outlines: one tall pane on the left, two stacked on the right.
context.setStrokeColor(color(0x5b6578))
context.setLineWidth(14)
for pane in [CGRect(x: 190, y: 190, width: 300, height: 644),
             CGRect(x: 534, y: 534, width: 300, height: 300),
             CGRect(x: 534, y: 190, width: 300, height: 300)] {
    context.addPath(CGPath(roundedRect: pane, cornerWidth: 28, cornerHeight: 28, transform: nil))
}
context.strokePath()

// A prompt chevron and cursor in the tall pane.
context.setStrokeColor(color(0x7fd6a4))
context.setLineWidth(34)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: 250, y: 600))
context.addLine(to: CGPoint(x: 330, y: 540))
context.addLine(to: CGPoint(x: 250, y: 480))
context.strokePath()
context.setFillColor(color(0x7fd6a4))
context.fill(CGRect(x: 360, y: 465, width: 90, height: 30))

// A small status dot in each right-hand pane.
context.setFillColor(color(0xf2c14e))
context.fillEllipse(in: CGRect(x: 654, y: 654, width: 60, height: 60))
context.setFillColor(color(0x7fd6a4))
context.fillEllipse(in: CGRect(x: 654, y: 310, width: 60, height: 60))

let image = context.makeImage()!
let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
try data.write(to: URL(fileURLWithPath: output))
print("Wrote \(output)")
