import AppKit
import CoreText
import SwiftUI

/// The look of the window: one family, Inter, from Light to ExtraBold, and the colors of
/// decision 62. The mark is an SD card (`SDMark`, decision 66).
enum Brand {
    /// The ravens of PTL Muninn are not drawn. Its trials (`--raven-check` and the like)
    /// turn them on again: the code stays, so that its changes can still be merged.
    nonisolated(unsafe) static var ravens = false

    /// Inter, read from the app: nothing to install on the Mac.
    private static let inter: CTFontDescriptor? = Assets.url("Inter-V.ttf").flatMap {
        (CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor])?.first
    }
    private static let weightAxis = 0x7767_6874      // "wght"

    static func font(size: CGFloat, weight: Font.Weight) -> Font {
        guard let inter else { return .system(size: size, weight: weight) }
        let value: Double = switch weight {
        case .ultraLight, .thin, .light: 300
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy, .black: 800
        default: 400
        }
        let set = CTFontDescriptorCreateCopyWithAttributes(
            inter, [kCTFontVariationAttribute: [weightAxis: value]] as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(set, size, nil))
    }
}

extension Font {
    /// The type of the window. `design` is taken and left out: the brand has one family.
    static func dpm(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        Brand.font(size: size, weight: weight)
    }
}

/// The mark as a view, in one color.
struct Mark: View {
    var color: Color = Theme.text

    var body: some View {
        MarkShape().fill(color, style: FillStyle(eoFill: true))
            .aspectRatio(SDMark.ratio, contentMode: .fit)
            .accessibilityHidden(true)
    }

    private struct MarkShape: Shape {
        func path(in rect: CGRect) -> Path { Path(SDMark.path(in: rect)) }
    }
}

/// The mark and the name of the program.
struct AppName: View {
    var width: CGFloat = 86

    var body: some View {
        HStack(spacing: width * 0.12) {
            Mark().frame(height: width * 0.36)
            HStack(spacing: width * 0.075) {
                Text("SD").font(.dpm(size: width * 0.27, weight: .heavy))
                Text("Manager").font(.dpm(size: width * 0.27, weight: .light))
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("SD Manager")
    }
}

/// A card or a drive being read: its drawing with an arrow inside, that breathes while the
/// work goes on. Still with Reduce Motion, and in pictures.
struct Working<Picture: View>: View {
    var still = false
    var arrow: CGFloat
    @ViewBuilder var picture: Picture
    @Held private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            picture
            Image(systemName: "arrow.down").font(.system(size: arrow * 0.72, weight: .bold))
                .foregroundStyle(Theme.accent).offset(y: arrow * 0.24)
                .opacity(dim ? 0.35 : 1)
        }
        .onAppear {
            guard !still, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
        }
    }
}

/// Black, with the blue light of the brand's gradients at its edges.
struct Backdrop: View {
    /// The first screens have little to read: there the light is stronger.
    var strong = false

    var body: some View {
        GeometryReader { geo in
            let side = max(geo.size.width, geo.size.height)
            ZStack {
                Theme.background
                RadialGradient(colors: [Theme.accent.opacity(strong ? 0.55 : 0.22), .clear],
                               center: .topLeading, startRadius: 0, endRadius: side * (strong ? 0.75 : 0.5))
                RadialGradient(colors: [Theme.navy.opacity(strong ? 0.9 : 0.45), .clear],
                               center: .bottomTrailing, startRadius: 0, endRadius: side * (strong ? 0.8 : 0.55))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A rounded box, a pill when the radius is large. Its corners never take more than half
/// of the height: past that, a system shape draws a stray line at each end.
struct Rounded: Shape {
    var radius: CGFloat
    init(_ radius: CGFloat) { self.radius = radius }

    func path(in rect: CGRect) -> Path {
        let most = max(0, min(rect.width, rect.height) / 2 - 0.05)
        return Path(roundedRect: rect, cornerRadius: min(radius, most), style: .circular)
    }
}
