import AppKit
// The app's icon: the mark in white on an electric blue tile. Run by make-icon.sh, which
// compiles it with the drawing of the window (SDMark.swift).
let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let px = points * scale, k = CGFloat(px) / 1024
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(px))
    c.scaleBy(x: k, y: -k)                       // y goes down, as in the window
    c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                     cornerWidth: 186, cornerHeight: 186, transform: nil))
    c.setFillColor(CGColor(srgbRed: 0, green: 87 / 255, blue: 1, alpha: 1))
    c.fillPath()
    let h: CGFloat = 520, w = h * SDMark.ratio
    c.addPath(SDMark.path(in: CGRect(x: 512 - w / 2, y: 512 - h / 2, width: w, height: h)))
    c.setFillColor(CGColor(gray: 1, alpha: 1))
    c.fillPath(using: .evenOdd)
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: out + "/" + name))
}
