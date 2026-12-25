import CoreGraphics

/// The mark of SD Manager: the silhouette of an SD card, its corner cut and its contacts
/// open. One drawing for the window, the disk image and the icon (branding/sd/make-icon.sh).
enum SDMark {
    /// Its proportions: 580 by 780, those of `CardGlyph`.
    static let ratio: CGFloat = 580.0 / 780.0

    /// The silhouette filling `rect`, y going down. Fill it with the even-odd rule.
    static func path(in rect: CGRect) -> CGPath {
        let k = min(rect.width / 580, rect.height / 780)
        let left = rect.midX - 290 * k, top = rect.midY - 390 * k
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: left + x * k, y: top + y * k) }
        let p = CGMutablePath()
        p.move(to: at(290, 0))
        p.addArc(tangent1End: at(420, 0), tangent2End: at(580, 160), radius: 40 * k)
        p.addArc(tangent1End: at(580, 160), tangent2End: at(580, 780), radius: 40 * k)
        p.addArc(tangent1End: at(580, 780), tangent2End: at(0, 780), radius: 64 * k)
        p.addArc(tangent1End: at(0, 780), tangent2End: at(0, 0), radius: 64 * k)
        p.addArc(tangent1End: at(0, 0), tangent2End: at(290, 0), radius: 64 * k)
        p.closeSubpath()
        for x in [82.0, 184.0, 286.0, 388.0] {
            let slot = CGRect(origin: at(x, 96), size: CGSize(width: 58 * k, height: 172 * k))
            p.addRoundedRect(in: slot, cornerWidth: 20 * k, cornerHeight: 20 * k)
        }
        return p
    }
}
