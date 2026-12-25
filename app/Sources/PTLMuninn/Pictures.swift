import SwiftUI

/// The pieces that make a screen read as a picture first: a kind of file with its icon
/// and its big number, an answer drawn as what will happen, a row of stars.
/// They show what the engine counted and decide nothing.

/// A sentence whose number stands out: what sits between two pairs of stars is bold.
func rich(_ text: String, strong: Color = Theme.text) -> AttributedString {
    var out = AttributedString()
    for (i, part) in text.components(separatedBy: "**").enumerated() {
        var piece = AttributedString(part)
        if i % 2 == 1 {
            piece.inlinePresentationIntent = .stronglyEmphasized
            piece.foregroundColor = strong
        }
        out += piece
    }
    return out
}

/// One detail under a kind of file: a small sign and a sentence that starts with a number.
struct KindRow: Identifiable {
    let id = UUID()
    var symbol: String
    var text: String
    var tone: Color = Theme.teal
    /// A second, smaller line under it, when there is more to say about those files.
    var note: String = ""
}

/// Photos, or videos: the icon, the big number, and under them only what is about that
/// kind. With no `count` the box is a plain list, for a card that holds nothing new. With
/// nothing more to say, nothing is said under the number: the two boxes keep one height.
struct KindBox: View {
    var symbol: String
    var count: Int?
    var label: String
    var rows: [KindRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let count {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 28, weight: .regular))
                        .foregroundStyle(Theme.accentText).frame(width: 38, alignment: .leading)
                        .accessibilityHidden(true)
                    Text(count.formatted(.number.locale(L10n.shared.locale)))
                        .font(.dpm(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.accentText)
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
                .frame(height: 46)
                Text(label).font(.dpm(size: 14, weight: .semibold)).padding(.top, 2)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(Theme.accentText)
                        .accessibilityHidden(true)
                    Text(label).font(.dpm(size: 14, weight: .semibold))
                }
            }
            if !rows.isEmpty {
                Rectangle().fill(Theme.border).frame(height: 1).padding(.top, 11).padding(.bottom, 9)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rows) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: row.symbol).font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(row.tone).frame(width: 14)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rich(row.text)).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                if !row.note.isEmpty {
                                    Text(row.note).font(.dpm(size: 11.5))
                                        .foregroundStyle(Theme.teal)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 13).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panel, in: Rounded(20))
        .overlay(Rounded(20).stroke(Theme.border, lineWidth: 1))
    }
}

/// An answer as a picture: what happens, the numbers it means, and one line of detail.
/// The numbers are the engine's. While the engine answers, the picture turns a wheel.
struct PictureAnswer<Picture: View>: View {
    @ObservedObject var model: AppModel
    var tag: String
    var title: String
    var numbers: [String] = []
    var detail: String
    var strong = false
    var action: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        let busy = model.working && model.busy == tag
        Button(action: action) {
            VStack(spacing: 0) {
                ZStack {
                    picture.opacity(busy ? 0.2 : 1)
                    if busy { ProgressView().controlSize(.small) }
                }
                .frame(height: 40)
                .accessibilityHidden(true)
                Text(title).font(.dpm(size: 17, weight: .bold)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                VStack(spacing: 1) {
                    // The first line is the count; a line after it adds to it, smaller.
                    ForEach(Array(numbers.enumerated()), id: \.offset) { n, line in
                        Text(line).font(.dpm(size: n == 0 ? 13 : 12, weight: n == 0 ? .bold : .medium))
                            .foregroundStyle(Theme.accentText.opacity(n == 0 ? 1 : 0.8))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 5)
                Text(detail).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChoiceButton(strong: strong, lit: busy, padding: 14, fill: true))
        .opacity(model.working && !busy ? 0.45 : 1)
    }
}

/// What an answer does, drawn left to right: where it starts, a sign, where it ends.
struct Journey: View {
    /// `older` is a file taken before the last import, with the sign of its kind.
    enum Start { case photo, pick, older(String) }
    /// `notFolder`: it does not go to the folder, which is drawn dim.
    enum End { case folder, notFolder }
    var from: Start
    var to: End

    var body: some View {
        HStack(spacing: 9) {
            switch from {
            case .older(let symbol):
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
                Image(systemName: symbol).font(.system(size: 27)).foregroundStyle(Theme.accentText)
            case .photo:
                Image(systemName: "photo").font(.system(size: 27)).foregroundStyle(Theme.accentText)
            case .pick:
                Image(systemName: "star.fill").font(.system(size: 14)).foregroundStyle(Theme.accentText)
                Image(systemName: "photo").font(.system(size: 27)).foregroundStyle(Theme.accentText)
            }
            switch to {
            case .notFolder:
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.teal)
                Image(systemName: "folder").font(.system(size: 27)).foregroundStyle(Theme.borderStrong)
            case .folder:
                Image(systemName: "arrow.right").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.teal)
                Image(systemName: "folder").font(.system(size: 27)).foregroundStyle(Theme.accentText)
            }
        }
    }
}

/// Three stars over the question about photos that were already rated.
struct Stars: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Image(systemName: "star.fill").font(.system(size: 22))
            Image(systemName: "star.fill").font(.system(size: 34))
            Image(systemName: "star.fill").font(.system(size: 22))
        }
        .foregroundStyle(Theme.accentText)
        .accessibilityHidden(true)
    }
}

/// A count of one kind with its icon, as in "486 new photos".
struct KindCount: View {
    var symbol: String
    var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Theme.accentText)
                .accessibilityHidden(true)
            Text(text).font(.dpm(size: 13.5, weight: .bold)).lineLimit(1)
        }
    }
}

/// One line with a small sign in front of it, for what is said beside the main picture.
struct SignLine: View {
    var symbol: String
    var text: String
    var tone: Color = Theme.teal

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tone).frame(width: 16)
                .accessibilityHidden(true)
            Text(text).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A small heading in capitals over a group of answers.
struct Caption: View {
    var symbol: String
    var text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .accessibilityHidden(true)
            Text(text.uppercased(with: L10n.shared.locale))
                .font(.dpm(size: 11, weight: .bold)).kerning(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.teal)
    }
}

/// A sentence whose number is drawn large: what sits between two pairs of stars is the
/// number, the rest is said small beside it.
func big(_ text: String, size: CGFloat, rest: CGFloat) -> AttributedString {
    var out = AttributedString()
    for (i, part) in text.components(separatedBy: "**").enumerated() {
        var piece = AttributedString(part)
        if i % 2 == 1 {
            piece.font = .dpm(size: size, weight: .bold, design: .rounded)
            piece.foregroundColor = Theme.text
        } else {
            piece.font = .dpm(size: rest, weight: .medium)
            piece.foregroundColor = Theme.muted
        }
        out += piece
    }
    return out
}

/// Several counts said as one: "486 photos and 1 video", in the way of the language.
func listed(_ parts: [String]) -> String {
    let joiner = ListFormatter()
    joiner.locale = L10n.shared.locale
    return joiner.string(from: parts) ?? parts.joined(separator: ", ")
}

/// What is done to each file, as round signs joined by a line. The one being done now
/// is lit.
struct StepTrack: View {
    var steps: [(symbol: String, name: String)]
    var current: Int

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                if i > 0 {
                    Rectangle().fill(Theme.borderStrong).frame(height: 2)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 10).padding(.top, 21)
                }
                let now = i == current
                VStack(spacing: 7) {
                    ZStack {
                        Circle().fill(now ? Theme.accent : Theme.panelRaised)
                        Circle().stroke(now ? Theme.accent : Theme.borderStrong, lineWidth: 1.5)
                        Image(systemName: step.symbol).font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(now ? Theme.accentInk : Theme.teal)
                            .accessibilityHidden(true)
                    }
                    .frame(width: 44, height: 44)
                    Text(step.name).font(.dpm(size: 13, weight: now ? .bold : .medium))
                        .foregroundStyle(now ? Theme.text : Theme.muted)
                        .lineLimit(1).fixedSize()
                }
                .frame(width: 44)
            }
        }
        .padding(.horizontal, 44)
    }
}

/// One folder a run filled: what it holds, and a press opens it in Finder.
struct FolderRow: View {
    var symbol: String
    var path: String
    var count: String
    var strong = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(Theme.accentText)
                    .frame(width: 24).accessibilityHidden(true)
                Text(path.replacingOccurrences(of: "/", with: " / "))
                    .font(.dpm(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(count).font(.dpm(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                    .lineLimit(1).layoutPriority(1)
                Image(systemName: "arrow.up.forward.square").font(.system(size: 14))
                    .foregroundStyle(Theme.teal).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ChoiceButton(strong: strong, padding: 11))
    }
}

/// One drive of the safe copies: its drawing with a mark, its name, and how much of
/// the card it holds. Green with a check only when it holds every file. `compact` puts
/// the words beside the drawing, for a screen with little room.
struct PlaceTile: View {
    /// What the drawing says, each with its own color and its own sign, so that no two
    /// look alike: holds everything (green, a check), holds nothing yet (a plus), has
    /// files to receive (amber, an arrow going in), has a backup to resume (amber, a
    /// turning arrow), is not connected (drawn in dashes and struck through).
    enum Sign { case full, none, toReceive, toResume, away }

    var name: String
    var note: String
    var full: Bool
    var here: Bool
    var compact = false
    /// Said by the screen when it knows more than `full` and `here`.
    var sign: Sign? = nil
    /// The drive's part in a safe copy, `working` or `backup`: where a raven may stand.
    var role = ""

    private var state: Sign { sign ?? (full ? .full : here ? .none : .away) }
    private var warns: Bool { state == .toReceive || state == .toResume }

    var body: some View {
        if compact {
            HStack(spacing: 9) {
                drawing(width: 34, height: 22, badge: 14)
                VStack(alignment: .leading, spacing: 1) { words }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 4) {
                drawing(width: 46, height: 30, badge: 17)
                words
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var words: some View {
        Text(name).font(.dpm(size: 12.5, weight: .semibold))
            .foregroundStyle(here ? Theme.text : Theme.muted)
            .lineLimit(1).truncationMode(.middle)
        Text(note).font(.dpm(size: 11.5))
            .foregroundStyle(state == .full ? Theme.green : warns ? Theme.warn : Theme.muted)
            .lineLimit(1).minimumScaleFactor(0.8)
    }

    private func drawing(width: CGFloat, height: CGFloat, badge: CGFloat) -> some View {
        let state = state
        let strong = state == .full || warns
        let tone = state == .full ? Theme.green : warns ? Theme.warn
            : Theme.muted.opacity(state == .away ? 0.6 : 0.9)
        let mark: String = switch state {
        case .full: "checkmark"
        case .toReceive: "arrow.down"
        case .toResume: "arrow.clockwise"
        default: "plus"
        }
        return ZStack(alignment: .topTrailing) {
            DriveGlyph(color: tone, lit: state == .full, dashed: state == .away)
                .overlay { if state == .away { Slash(color: tone, gap: Theme.panel) } }
                .frame(width: width, height: height)
                .ravenPlace(role == "backup" ? .backup : role == "working" ? .working : nil)
                .padding(.top, badge * 0.35).padding(.trailing, badge * 0.45)
            if state != .away {
                ZStack {
                    Circle().fill(strong ? tone : Theme.panel)
                    Circle().stroke(strong ? tone : Theme.borderStrong, lineWidth: 1.5)
                    Image(systemName: mark).font(.system(size: badge * 0.5, weight: .heavy))
                        .foregroundStyle(strong ? Theme.background : Theme.muted)
                }
                .frame(width: badge, height: badge)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One drive of the safe copies as a column: the drive and its part at the top, then
/// what it holds of the card and what it lacks, each on a row of its own. Two of them
/// side by side say what is on one drive and not on the other. Every number is the
/// engine's (`places` of `safe_to_format`).
struct PlaceColumn: View {
    var place: JSONValue
    /// Files that were copied to this drive, which cannot be seen while it is away.
    var unseen = 0
    /// Files this drive already held, known by a quick look and not compared in full.
    var quick = 0
    /// What a click on "Compare with the card" does, when the comparison can be asked.
    var compare: (() -> Void)? = nil
    var compact = false

    var body: some View {
        let have = place["files"].int, of = place["of"].int
        let here = place["connected"].bool
        let backup = place["role"].string == "backup"
        let full = of > 0 && have >= of
        let lacks = max(of - have, 0)
        // Away, a backup drive holds nothing the engine can count: what was copied to it
        // is said apart from what was never copied.
        let waits = here ? 0 : min(unseen, lacks)
        // Already on this drive, and only recognised: not a checked copy, and not missing.
        let known = min(quick, lacks - waits)
        let tone = full ? Theme.green.opacity(0.7) : !here ? Theme.muted.opacity(0.35)
            : Theme.accentText.opacity(0.75)
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            PlaceTile(name: Words.driveName(place["name"].string),
                      note: !here ? t("place.away") : t(backup ? "settings.backup" : "settings.working"),
                      full: full, here: here, compact: true,
                      sign: full ? .full : !here ? .away : backup ? .toReceive : PlaceTile.Sign.none,
                      role: place["role"].string)
            Rectangle().fill(Theme.border).frame(height: 1)
            if have > 0 {
                row("checkmark.circle.fill", full ? Theme.green : Theme.teal, t("place.held"),
                    t("count.files", ["n": have]), full ? Theme.green : Theme.text)
            }
            if waits > 0 {
                row("questionmark.circle.fill", Theme.warn, t("place.unseen"),
                    t("count.files", ["n": waits]), Theme.warn)
            }
            if known > 0 {
                row("questionmark.circle.fill", Theme.warn, t("place.quick"),
                    t("count.files", ["n": known]), Theme.warn)
                // The button is under the row it is about, in the drive it reads.
                if let compare {
                    Button(action: compare) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                            Text(t("compare.button")).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .buttonStyle(SmallButton())
                    .padding(.leading, compact ? 40 : 33)
                    .padding(.top, compact ? 0 : 2)
                }
            }
            if lacks - waits - known > 0 {
                row("exclamationmark.circle.fill", Theme.warn, t("place.missing"),
                    t("count.files", ["n": lacks - waits - known]), Theme.warn)
            }
        }
        .padding(compact ? 8 : 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.panelRaised.opacity(0.55), in: Rounded(16))
        .overlay(Rounded(16).stroke(tone, lineWidth: 1))
    }

    /// One row: a sign, what it is about in small, and the count in strong. On a screen
    /// with little room the two are on one line.
    @ViewBuilder
    private func row(_ symbol: String, _ tint: Color, _ label: String, _ value: String,
                     _ color: Color) -> some View {
        if compact {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint).frame(width: 34).accessibilityHidden(true)
                Text(value).font(.dpm(size: 13, weight: .bold)).foregroundStyle(color)
                    .lineLimit(1).layoutPriority(1)
                Text(label).font(.dpm(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .frame(height: 18)
        } else {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(value).font(.dpm(size: 14.5, weight: .bold)).foregroundStyle(color)
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Text(label).font(.dpm(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 36)
        }
    }
}

/// A line struck through a drawing: the drive or the card is not connected. `gap` is
/// the color behind the drawing, so that the line stands clear of it.
struct Slash: View {
    var color: Color
    var gap: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let line = max(1.6, h * 0.075)
            let path = Path { p in
                p.move(to: CGPoint(x: w * 0.1, y: h * 1.12))
                p.addLine(to: CGPoint(x: w * 0.9, y: -h * 0.12))
            }
            ZStack {
                path.stroke(gap, style: StrokeStyle(lineWidth: line * 3.2, lineCap: .round))
                path.stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A green check in a round: it went well, or there is nothing to do.
struct CheckMark: View {
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            Circle().fill(Theme.green.opacity(0.16))
            Image(systemName: "checkmark").font(.system(size: size * 0.45, weight: .bold))
                .foregroundStyle(Theme.green)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The picture over a question: one sign in a rounded square, as on the Option B board.
/// `badge` adds a small round sign at its corner (a plus on the folder to make).
struct IconTile<Sign: View>: View {
    var size: CGFloat = 76
    var badge: String? = nil
    @ViewBuilder var sign: Sign

    var body: some View {
        ZStack(alignment: .topTrailing) {
            sign.foregroundStyle(Theme.accentText)
                .frame(width: size, height: size)
                .background(Theme.panelRaised, in: Rounded(size * 0.28))
                .overlay(Rounded(size * 0.28).stroke(Theme.borderStrong, lineWidth: 1))
            if let badge {
                ZStack {
                    Circle().fill(Theme.panel)
                    Circle().stroke(Theme.borderStrong, lineWidth: 1.5)
                    Image(systemName: badge).font(.system(size: size * 0.14, weight: .heavy))
                        .foregroundStyle(Theme.accentText)
                }
                .frame(width: size * 0.31, height: size * 0.31)
                .offset(x: size * 0.1, y: -size * 0.1)
            }
        }
        .accessibilityHidden(true)
    }
}

extension IconTile where Sign == AnyView {
    /// A tile with one system sign.
    init(symbol: String, size: CGFloat = 76, badge: String? = nil) {
        self.init(size: size, badge: badge) {
            AnyView(Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)))
        }
    }

    /// A tile with the drive of the other pictures.
    static var drive: IconTile<AnyView> {
        IconTile(size: 76) {
            AnyView(DriveGlyph(color: Theme.accentText).frame(width: 44, height: 28))
        }
    }
}

/// Something the person must see: a sign, one strong line, and what goes with it, in a
/// box of its own color. Amber warns, green says all is well.
struct Notice: View {
    var symbol: String
    var tone: Color
    var title: String
    var lines: [String] = []

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold))
                .foregroundStyle(tone).frame(width: 28).padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.dpm(size: 17, weight: .bold)).foregroundStyle(tone)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.dpm(size: 13)).foregroundStyle(Theme.text.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(tone.opacity(0.13), in: Rounded(16))
        .overlay(Rounded(16).stroke(tone.opacity(0.55), lineWidth: 1))
    }
}

/// Where some photos go: how many, an arrow, the folder. No sentence: it reads the same
/// in every language. `starred` puts a star before the number, for the rated photos.
struct Route: Identifiable {
    var starred = false
    var count: Int
    var folder: String
    var id: String { folder + (starred ? "*" : "") }
}

/// An answer drawn as a row: its picture on the left, its name, and where the photos go.
struct RowAnswer<Picture: View>: View {
    @ObservedObject var model: AppModel
    var tag: String
    var title: String
    var routes: [Route]
    var detail: String
    var action: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        let busy = model.working && model.busy == tag
        Button(action: action) {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    picture.opacity(busy ? 0.2 : 1)
                    if busy { ProgressView().controlSize(.small) }
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.dpm(size: 19, weight: .bold)).foregroundStyle(Theme.text)
                    ForEach(routes) { route in
                        HStack(spacing: 7) {
                            if route.starred {
                                Image(systemName: "star.fill").font(.system(size: 12))
                                    .foregroundStyle(Theme.accentText)
                            }
                            Text(route.count.formatted(.number.locale(L10n.shared.locale)))
                                .font(.dpm(size: 15, weight: .bold)).monospacedDigit()
                            Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.teal)
                            Image(systemName: "folder").font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.accentText)
                            Text(route.folder).font(.dpm(size: 15, weight: .bold))
                        }
                        .foregroundStyle(Theme.text)
                        .accessibilityElement(children: .combine)
                    }
                    Text(detail).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ChoiceButton(lit: busy, padding: 16))
        .opacity(model.working && !busy ? 0.45 : 1)
    }
}

/// A few photos, one over the other, with a star on them when they are the rated ones.
struct PhotoPile: View {
    var starred = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 34, weight: .regular))
                .foregroundStyle(Theme.accentText)
                .frame(width: 62, height: 54)
            if starred {
                Image(systemName: "star.fill").font(.system(size: 15))
                    .foregroundStyle(Theme.accentText)
                    .padding(3)
                    .background(Theme.panel, in: Circle())
                    .offset(x: 4, y: -4)
            }
        }
        .frame(width: 66, height: 58)
    }
}

/// Its content as it is while the window has room for it. When it has not, the same
/// content scrolls.
struct Fits<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Puts a screen in the window: all of the width, and when the screen is shorter than
/// the window, a little above the middle, so that its buttons stay next to what they
/// are about.
struct Lifted: Layout {
    /// The share of the free height that stays above.
    var above = 0.4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Asked how tall it would be (as ViewThatFits asks), it says what its screen needs,
        // so a screen can choose between two ways of drawing itself.
        if proposal.height == nil, let view = subviews.first {
            let size = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            return CGSize(width: proposal.width ?? size.width, height: size.height)
        }
        return proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
                       cache: inout ()) {
        guard let view = subviews.first else { return }
        let offered = ProposedViewSize(width: bounds.width, height: bounds.height)
        let height = min(view.sizeThatFits(offered).height, bounds.height)
        view.place(at: CGPoint(x: bounds.minX, y: bounds.minY + (bounds.height - height) * above),
                   proposal: ProposedViewSize(width: bounds.width, height: height))
    }
}
