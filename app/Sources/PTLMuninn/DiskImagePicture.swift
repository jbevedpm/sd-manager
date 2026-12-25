import AppKit
import SwiftUI

/// The picture behind the window of the disk image that people download: the app on the
/// left, Applications on the right, an arrow between them. `PTLMuninn --dmg-background
/// <folder>` draws it at both sizes; app/package.sh puts them in the disk image.
///
/// It is light on purpose: Finder writes the names under the icons in black over a picture,
/// even in dark mode. The sentence is in English only: the disk image has one picture.
@MainActor
enum DiskImagePicture {
    /// The window of the disk image, and where Finder puts the two icons (their centres).
    /// The Finder script of app/package.sh uses the same numbers.
    static let size = CGSize(width: 660, height: 400)
    static let appIcon = CGPoint(x: 170, y: 215)
    static let applications = CGPoint(x: 490, y: 215)

    static func render(into folder: String) {
        _ = NSApplication.shared
        let out = URL(fileURLWithPath: folder)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for (scale, name) in [(1.0, "dmg-background.png"), (2.0, "dmg-background@2x.png")] {
            let renderer = ImageRenderer(content: Picture().frame(width: size.width, height: size.height))
            renderer.scale = scale
            guard let image = renderer.cgImage,
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { continue }
            try? data.write(to: out.appendingPathComponent(name))
            print(name)
        }
    }

    /// The brand on white, for this picture only.
    private static let ink = Color(hex: 0x000000)
    private static let blue = Color(hex: 0x0057FF)
    private static let indigo = Color(hex: 0x1A2150)

    private struct Picture: View {
        var body: some View {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [.white, Color(hex: 0xDCE7FF)], startPoint: .top, endPoint: .bottom)

                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        Mark(color: blue).frame(height: 36)
                        Text("Arrastrá SD Manager a Aplicaciones")
                            .font(.dpm(size: 21, weight: .heavy))
                            .foregroundStyle(ink)
                    }
                    Text("Después abrila desde la carpeta Aplicaciones.")
                        .font(.dpm(size: 13))
                        .foregroundStyle(indigo)
                }
                .frame(width: size.width)
                .padding(.top, 34)

                // A box under each icon and its name, so they sit on something.
                ForEach([appIcon, applications], id: \.x) { centre in
                    RoundedRectangle(cornerRadius: 22)
                        .fill(Color.white.opacity(0.8))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(indigo.opacity(0.2), lineWidth: 1))
                        .frame(width: 176, height: 206)
                        .position(x: centre.x, y: centre.y + 14)
                }

                Arrow()
                    .stroke(blue, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .frame(width: 76, height: 30)
                    .position(x: (appIcon.x + applications.x) / 2, y: appIcon.y)
            }
            .frame(width: size.width, height: size.height)
        }
    }

    /// A straight arrow pointing right, drawn in its frame.
    private struct Arrow: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            let y = rect.midY
            p.move(to: CGPoint(x: rect.minX, y: y))
            p.addLine(to: CGPoint(x: rect.maxX, y: y))
            p.move(to: CGPoint(x: rect.maxX - rect.height / 2, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: y))
            p.addLine(to: CGPoint(x: rect.maxX - rect.height / 2, y: rect.maxY))
            return p
        }
    }
}
