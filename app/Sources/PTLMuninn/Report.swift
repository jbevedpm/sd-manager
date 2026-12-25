import AppKit
import SwiftUI

/// "Copy report" (after decision 58): what the app knows, put on the clipboard: its version,
/// macOS, the Mac, and on the failure screen what went wrong with its technical details. The
/// original program opens a form on its own GitHub; the troubles of this one are not theirs.
@MainActor
enum Report {
    /// The characters of the message that are kept.
    static let limit = 1_500

    /// What went wrong, as the failure screen shows it.
    typealias Failure = (sentence: String, code: String, message: String, details: JSONValue)

    /// What the report says, by name.
    static func fields(failure: Failure?) -> [String: String] {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        var fields = [
            "version": "\(short) (build \(build))",
            "macos": "macOS " + ProcessInfo.processInfo.operatingSystemVersionString,
            "mac": "\(sysctl("hw.model") ?? "Mac"), \(appleSilicon ? "arm64" : "x86_64")",
        ]
        if let failure { fields["message"] = message(failure) }
        return fields
    }

    /// The sentence on screen, then "Technical details" as the fold shows them. Too long, the
    /// first lines of the technical details give way: the end of what Python wrote says most.
    static func message(_ failure: Failure) -> String {
        let technical = Failures.technical(code: failure.code, message: failure.message, details: failure.details)
        let head = failure.sentence + "\n\n" + t("failure.ui.details") + ":\n"
        let extra = Failures.extra(code: failure.code, details: failure.details)
        let whole = head + technical
        guard whole.count > limit else { return whole }
        let first = String(technical.dropLast(extra.count)).trimmingCharacters(in: .newlines)
        let room = limit - head.count - first.count - 2
        guard !extra.isEmpty, room > 40 else { return String(whole.prefix(limit - 1)) + "…" }
        return head + first + "\n…" + extra.suffix(room)
    }

    /// The report as text, one line per field, then the message.
    static func text(fields: [String: String]) -> String {
        (["SD Manager"] + ["version", "macos", "mac"].compactMap { fields[$0] }
            + [fields["message"]].compactMap { $0 }).joined(separator: "\n")
    }

    /// Copied for the person to paste where they want. Nothing is sent.
    static func open(failure: Failure? = nil) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text(fields: fields(failure: failure)), forType: .string)
    }

    /// An Apple Silicon Mac, even when this copy runs as Intel code.
    private static var appleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(cString: bytes)
    }
}

/// "Report a Problem…" in the Help menu, with nothing about a failure.
struct ReportProblemItem: View {
    @ObservedObject private var words = L10n.shared

    var body: some View {
        Button(t("report.menu")) { Report.open() }
    }
}
