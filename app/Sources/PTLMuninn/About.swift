import AppKit
import SwiftUI

/// About SD Manager: the version, and the legal notice the license asks an app to show
/// (GPL-3.0, sections 4 and 5): whose code it is, that it was changed, that there is no
/// warranty, the license and the source. No other screen says it (decision 68), so this
/// panel and NOTICE.md have to stay.
enum About {
    static let source = "https://github.com/jbevedpm/sd-manager"
    static let original = "https://github.com/commandantp/PTL-Muninn"
    static let license = "https://www.gnu.org/licenses/gpl-3.0.html"

    @MainActor static func open() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: notice()])
    }

    @MainActor static func notice() -> NSAttributedString {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.paragraphSpacing = 6
        let plain: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor,
            .paragraphStyle: center]
        let text = NSMutableAttributedString(string: t("about.notice") + "\n", attributes: plain)
        for (n, link) in [("about.license", license), ("about.source", source),
                          ("about.original", original)].enumerated() {
            if n > 0 { text.append(NSAttributedString(string: "  ·  ", attributes: plain)) }
            var linked = plain
            linked[.link] = URL(string: link.1)
            text.append(NSAttributedString(string: t(link.0), attributes: linked))
        }
        return text
    }
}

struct AboutItem: View {
    @ObservedObject private var words = L10n.shared

    var body: some View {
        Button(t("about.menu")) { About.open() }
    }
}
