import SwiftUI

/// Importing into a project ("Ask where to import" in the settings). Every fact comes
/// from the engine: which project folders there are, where the photos and the clips
/// would go in each, and what was brought into each since it was marked as done.

/// A folder path of the engine, as a person reads it: "Photos / Lisbon RAW".
func readable(_ path: String) -> String {
    Words.whole(path).replacingOccurrences(of: "/", with: " / ")
}

/// A small word in a box beside a name: LAST USED, OTHER LAYOUT, NEW.
struct Tag: View {
    var text: String
    var tone: Color = Theme.warn

    var body: some View {
        Text(text.uppercased(with: L10n.shared.locale))
            .font(.dpm(size: 9.5, weight: .bold)).kerning(0.6)
            .foregroundStyle(tone)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 5).padding(.vertical, 2)
            .overlay(Rounded(4).stroke(tone.opacity(0.7), lineWidth: 1))
    }
}

/// One answer of "Where should this card go?": its sign, its name, one line, and on the
/// right when it was last used, or an arrow when it opens a screen of its own.
struct WhereRow: View {
    var symbol: String
    var title: String
    var tag = ""
    var detail: String
    var meta = ""
    var lit = false
    var next = false
    var busy = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: symbol).font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Theme.accentText).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title).font(.dpm(size: 16, weight: .bold)).foregroundStyle(Theme.text)
                            .lineLimit(1).truncationMode(.middle)
                        if !tag.isEmpty { Tag(text: tag) }
                    }
                    Text(detail).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    if !meta.isEmpty {
                        Text(meta).font(.dpm(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
                            .lineLimit(1).fixedSize()
                    }
                    if next {
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.teal).accessibilityHidden(true)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ChoiceButton(strong: lit, padding: 13))
    }
}

/// "Where should this card go?", asked by the engine when "Ask where to import" is on.
/// The answer of the last time is chosen already, so the usual import stays two clicks.
struct WhereQuestion: View {
    @ObservedObject var model: AppModel
    var need: JSONValue

    var body: some View {
        let project = need["project"]
        let kinds = model.plan["summary"]["by_kind"]
        let what = counted(photos: kinds["photo"]["new"].int, videos: kinds["video"]["new"].int)
        let label = model.scan["label"].string
        let folders = model.settings["folders"]
        let chosen = model.whereChoice
        let last = need["choice"].string
        let intoProject = !project.isNull && chosen == project["folder"].string
        Page(title: t("where.title"),
             subtitle: label.isEmpty ? what : what + " · " + Words.whole(label),
             mark: AnyView(IconTile(symbol: "signpost.right"))) {
            Fits {
                VStack(spacing: 9) {
                    if !project.isNull {
                        WhereRow(symbol: "folder", title: readable(project["folder"].string),
                                 tag: last == project["folder"].string ? t("where.last_used") : "",
                                 detail: t("where.project.detail", [
                                    "photos": readable(project["photos"].string),
                                    "videos": readable(project["videos"].string)]),
                                 meta: Words.recent(project["last_import"].string),
                                 lit: intoProject) {
                            model.whereChoice = project["folder"].string
                        }
                    }
                    WhereRow(symbol: "tray", title: t("where.inbox"),
                             tag: last.isEmpty && !project.isNull ? t("where.last_used") : "",
                             detail: t("where.inbox.detail", [
                                "inbox": Words.whole(folders["inbox"].string),
                                "videos": Words.whole(folders["videos_inbox"].string)]),
                             lit: chosen.isEmpty) {
                        model.whereChoice = ""
                    }
                    WhereRow(symbol: "folder.badge.questionmark", title: t("where.another"),
                             detail: t("where.another.detail", ["drive": model.driveName]),
                             next: true, busy: model.working && model.busy == "another") {
                        model.askPick()
                    }
                    WhereRow(symbol: "folder.badge.plus", title: t("where.new"),
                             detail: t("where.new.detail"),
                             next: true, busy: model.working && model.busy == "new") {
                        model.askProject(forImport: true)
                    }
                }
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .padding(1)
            }
        } actions: {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    ActionButton(model: model, title: t("common.back"), tag: "back", quiet: true) {
                        model.backToCard()
                    }
                    ActionButton(model: model,
                                 title: intoProject
                                    ? t("where.import_into", ["name": Words.whole(project["name"].string)])
                                    : t("where.import_inbox"),
                                 tag: "import", symbol: "square.and.arrow.down") {
                        model.answerWhere(chosen)
                    }
                }
                Text(t("where.footer")).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// "Which project?": the project folders of the working drive, a search, any other folder
/// from Finder, and where the card goes in the one chosen.
struct PickScreen: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let words = model.projectSearch.trimmingCharacters(in: .whitespaces)
        let shown = model.projects.filter {
            words.isEmpty || $0["folder"].string.localizedCaseInsensitiveContains(words)
        }
        let picked = model.picked
        Page(title: t("pick.title"), subtitle: t("pick.subtitle", ["drive": model.driveName])) {
            Fits {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13))
                            .foregroundStyle(Theme.muted).accessibilityHidden(true)
                        TextField("", text: $model.projectSearch,
                                  prompt: Text(t("pick.search")).foregroundStyle(Theme.borderStrong))
                            .textFieldStyle(.plain).font(.dpm(size: 14))
                            .accessibilityLabel(t("pick.search"))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Theme.panel, in: Rounded(14))
                    .overlay(Rounded(14).stroke(Theme.border, lineWidth: 1))
                    if shown.isEmpty {
                        Text(model.projects.isEmpty ? t("pick.none", ["drive": model.driveName])
                                                    : t("pick.no_match"))
                            .font(.dpm(size: 13)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 4)
                    } else {
                        // Five rows show; more scroll, half of the sixth showing that they do.
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(Array(shown.enumerated()), id: \.offset) { _, project in
                                    row(project, chosen: project["folder"] == picked["folder"])
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(height: shown.count > 5 ? 5.5 * 44 : CGFloat(shown.count) * 44 - 6)
                    }
                    Button { model.pickInFinder() } label: {
                        HStack(spacing: 6) {
                            if model.working && model.busy == "finder" {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "folder.badge.gearshape").accessibilityHidden(true)
                            }
                            Text(t("pick.finder"))
                        }
                        .font(.dpm(size: 13, weight: .semibold)).foregroundStyle(Theme.accentText)
                    }
                    .buttonStyle(.plain)
                    if !model.note.isEmpty {
                        Fact(text: model.note, tone: Theme.warn, size: 13)
                    }
                    if !picked.isNull {
                        goesTo(picked)
                    }
                }
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .padding(1)
            }
        } actions: {
            ActionButton(model: model, title: t("common.back"), tag: "back", quiet: true) {
                model.backFromPick()
            }
            ActionButton(model: model,
                         title: t("where.import_into", ["name": Words.whole(picked["name"].string)]),
                         tag: "import", symbol: "square.and.arrow.down") {
                model.answerWhere(picked["folder"].string)
            }
            .disabled(picked.isNull)
            .opacity(picked.isNull ? 0.45 : 1)
        }
        .disabled(model.working)
    }

    private func row(_ project: JSONValue, chosen: Bool) -> some View {
        Button {
            model.picked = project
            model.note = ""
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "folder").font(.system(size: 15))
                    .foregroundStyle(chosen ? Theme.accentText : Theme.teal).frame(width: 22)
                    .accessibilityHidden(true)
                Text(readable(project["folder"].string))
                    .font(.dpm(size: 14, weight: chosen ? .bold : .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.middle)
                if project["layout"].string == "other" {
                    Tag(text: t("pick.other_layout"), tone: Theme.teal)
                }
                Spacer(minLength: 8)
                Text(lastImport(project["last_import"].string))
                    .font(.dpm(size: 12)).foregroundStyle(Theme.muted)
                    .lineLimit(1).fixedSize()
            }
            .frame(height: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChoiceButton(strong: chosen, padding: 10))
    }

    private func lastImport(_ iso: String) -> String {
        if iso.isEmpty { return t("pick.never") }
        if let day = Words.pastDay(iso) { return t("pick.last.day", ["day": day]) }
        return t("pick.last.today")
    }

    /// The box under the list: the folder, and in it where the photos and the clips go,
    /// with NEW on a folder the import makes.
    private func goesTo(_ project: JSONValue) -> some View {
        let kinds = model.plan["summary"]["by_kind"]
        let photos = kinds["photo"]["new"].int, videos = kinds["video"]["new"].int
        let new = Set(project["new"].strings)
        return VStack(alignment: .leading, spacing: 8) {
            Caption(symbol: "tray.and.arrow.down", text: t("pick.caption")).padding(.top, 4)
            VStack(alignment: .leading, spacing: 7) {
                CardTreeLine(name: readable(project["folder"].string), level: 0, strong: true)
                if photos > 0 {
                    CardTreeLine(name: readable(project["photos"].string), level: 1,
                             new: new.contains(project["photos"].string),
                             count: t("count.photos", ["n": photos]))
                }
                if videos > 0 {
                    CardTreeLine(name: readable(project["videos"].string), level: 1,
                             new: new.contains(project["videos"].string),
                             count: t("count.videos", ["n": videos]))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: Rounded(16))
            .overlay(Rounded(16).stroke(Theme.border, lineWidth: 1))
            if project["layout"].string == "other" {
                Fact(text: t("pick.other_note"), size: 12.5)
            }
        }
    }
}

/// One folder in a box that draws a folder and what is in it: its name, NEW when the
/// import makes it, and on the right how many photos or videos go into it.
struct CardTreeLine: View {
    var name: String
    var level: Int
    var strong = false
    var new = false
    var count = ""

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "folder").font(.system(size: strong ? 15 : 13.5))
                .foregroundStyle(strong ? Theme.accentText : Theme.teal).frame(width: 22)
                .accessibilityHidden(true)
            Text(name)
                .font(.dpm(size: strong ? 14.5 : 13, weight: strong ? .bold : .medium,
                              design: .monospaced))
                .foregroundStyle(strong ? Theme.text : Theme.muted)
                .lineLimit(1).truncationMode(.middle)
            if new { Tag(text: t("pick.new"), tone: Theme.green) }
            Spacer(minLength: 8)
            if !count.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left").font(.system(size: 10, weight: .bold))
                        .accessibilityHidden(true)
                    Text(count).font(.dpm(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(Theme.accentText).lineLimit(1).fixedSize()
            }
        }
        .padding(.leading, Double(level) * 24)
    }
}

/// A project that got new files, on the home screen: what came in, when, "Hide for now"
/// and the folder in Finder. The row stays until it is hidden, and comes back with the
/// next import into the project (the engine's `project_done`).
struct ProjectRow: View {
    @ObservedObject var model: AppModel
    var row: JSONValue

    var body: some View {
        let folder = row["folder"].string
        let day = Words.pastDay(row["last"].string)
        let when = day.map { t("home.project.day", ["day": $0]) } ?? t("home.project.today")
        let marking = model.working && model.busy == "done:" + folder
        HStack(spacing: 10) {
            Button { model.openOnWorking(folder) } label: {
                HStack(spacing: 11) {
                    Image(systemName: "folder").font(.system(size: 17)).foregroundStyle(Theme.accentText)
                        .frame(width: 24).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(readable(folder)).font(.dpm(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                        Text(counted(photos: row["photos"].int, videos: row["videos"].int) + " · " + when)
                            .font(.dpm(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { model.markProjectDone(row) } label: {
                HStack(spacing: 5) {
                    if marking {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "eye.slash").font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.teal).accessibilityHidden(true)
                    }
                    Text(t("home.mark_done"))
                }
                .font(.dpm(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Theme.panelRaised, in: Rounded(10))
                .overlay(Rounded(10).stroke(Theme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(t("home.mark_done.help"))
            Button { model.openOnWorking(folder) } label: {
                Image(systemName: "arrow.up.forward.square").font(.system(size: 14))
                    .foregroundStyle(Theme.teal)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t("common.open_finder"))
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(Theme.panel, in: Rounded(20))
        .overlay(Rounded(20).stroke(Theme.border, lineWidth: 1))
    }
}

/// After "Hide for now": which project, that it comes back with its next import, and Undo.
struct DoneToast: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if !model.doneProject.isNull {
            HStack(spacing: 9) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 13))
                    .foregroundStyle(Theme.green).accessibilityHidden(true)
                Text(t("home.project_done", ["folder": Words.whole(model.doneProject["name"].string)]))
                    .font(.dpm(size: 13)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Rectangle().fill(Theme.border).frame(width: 1, height: 16)
                Button { model.undoProjectDone() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward").accessibilityHidden(true)
                        Text(t("common.undo"))
                    }
                    .font(.dpm(size: 13, weight: .semibold)).foregroundStyle(Theme.accentText)
                    .fixedSize()
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Theme.panelRaised, in: Rounded(16))
            .overlay(Rounded(16).stroke(Theme.borderStrong, lineWidth: 1))
        }
    }
}
