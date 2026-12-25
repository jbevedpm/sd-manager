import AppKit
import SwiftUI

/// The screens with no card in: the inbox on the working drive and "Clear the rest".
/// Every number is the engine's (`overview`); the window counts nothing.

/// What the engine counted, said as "6 photos and 14 videos". With neither, as files.
func counted(photos: Int, videos: Int, files: Int = 0) -> String {
    var parts: [String] = []
    if photos > 0 { parts.append(t("count.photos", ["n": photos])) }
    if videos > 0 { parts.append(t("count.videos", ["n": videos])) }
    return parts.isEmpty ? t("count.files", ["n": files]) : listed(parts)
}

/// The name of a folder, from the path the engine gave: its last part, in one piece.
private func folderName(_ folder: JSONValue) -> String {
    Words.whole(URL(fileURLWithPath: folder["path"].string).lastPathComponent)
}

extension JSONValue {
    /// The overview says photos were kept or put aside: an empty inbox is work done.
    var inboxSorted: Bool {
        let bin = inboxFolder("to_delete")
        return self["sorted"]["kept"].int + self["sorted"]["cleared"].int
            + bin["photos"].int + bin["videos"].int + bin["others"].int > 0
    }

    /// Nothing waits in the inbox, in its clips or in a project, and photos were sorted
    /// there: what the inbox's title calls all caught up.
    var inboxCaughtUp: Bool { homeClear && inboxSorted }

    /// Nothing waits in the inbox, in its clips or in a project, sorted there or not.
    var homeClear: Bool {
        guard self["working"]["connected"].bool else { return false }
        return inboxFolder("to_cull")["photos"].int == 0 && inboxFolder("to_import")["photos"].int == 0
            && self["videos_inbox"]["videos"].int == 0 && self["projects"].array.isEmpty
    }

    /// What waits, as the raven on the inbox sees it: photos or clips first, then projects.
    var inboxMood: InboxMood {
        if inboxFolder("to_cull")["photos"].int + inboxFolder("to_import")["photos"].int
            + self["videos_inbox"]["videos"].int > 0 { return .photos }
        return self["projects"].array.isEmpty ? .clear : .projects
    }

    /// One folder of the inbox, as the overview lists it: `to_cull`, `to_import`, `to_delete`.
    func inboxFolder(_ key: String) -> JSONValue {
        self["inbox"]["folders"].array.first { $0["key"].string == key } ?? .null
    }
}

/// With no card in. A drive Muninn never imported to shows the plain wait for a card.
struct HomeScreen: View {
    @ObservedObject var model: AppModel

    private var o: JSONValue { model.overview }

    /// Nothing was imported yet, or the working drive is away: there is nothing to
    /// show but the wait for a card.
    private var bare: Bool {
        guard o["working"]["connected"].bool else { return true }
        let held = o["inbox"]["folders"].array.reduce(0) {
            $0 + $1["photos"].int + $1["videos"].int + $1["others"].int
        }
        return held == 0 && o["videos_inbox"]["videos"].int == 0 && o["sorted"]["imports"].int == 0
            && o["projects"].array.isEmpty && model.doneProject.isNull
    }

    var body: some View {
        if model.asksJob { JobHome(model: model) }
        else if bare { NoCardScreen(model: model) } else { inbox }
    }

    private func row(_ folder: JSONValue, symbol: String, strong: Bool = false) -> some View {
        let photos = folder["photos"].int, videos = folder["videos"].int, others = folder["others"].int
        // With the folder it is in, as the Videos Inbox row: "Photos Inbox / To Cull".
        return FolderRow(symbol: symbol, path: folder["path"].string,
                         count: photos + videos + others == 0 ? t("home.folder.empty")
                             : counted(photos: photos, videos: videos, files: others),
                         strong: strong) {
            model.openOnWorking(folder["path"].string)
        }
    }

    /// A folder of the inbox that holds nothing at all: no photo, no clip, no sidecar, no
    /// other file. Its row waits behind "Show empty folders".
    private func empty(_ folder: JSONValue) -> Bool {
        folder["photos"].int + folder["videos"].int + folder["others"].int == 0
    }

    /// The four folders of the inbox, in their order, each with its sign: To Cull, To
    /// Import, To delete, then the clips' To Organize when there is one.
    private func folders(strongCull: Bool, strongClips: Bool) -> [(folder: JSONValue, symbol: String, strong: Bool)] {
        var out: [(folder: JSONValue, symbol: String, strong: Bool)] = [
            (o.inboxFolder("to_cull"), "photo.stack", strongCull),
            (o.inboxFolder("to_import"), "star", false),
            (o.inboxFolder("to_delete"), "trash", false)]
        if !o["videos_inbox"].isNull { out.append((o["videos_inbox"], "film.stack", strongClips)) }
        return out
    }

    private var inbox: some View {
        let cull = o.inboxFolder("to_cull"), pick = o.inboxFolder("to_import")
        let bin = o.inboxFolder("to_delete")
        let clips = o["videos_inbox"]
        let toCull = cull["photos"].int, toImport = pick["photos"].int
        let toOrganize = clips["videos"].int
        let waits = toCull + toImport + toOrganize > 0
        let drive = model.driveName
        let photosInbox = Words.whole(URL(fileURLWithPath: o["inbox"]["path"].string).lastPathComponent)
        let videosInbox = Words.whole(clips["path"].string.split(separator: "/").first.map(String.init) ?? "")
        // The two things that wait for you, each with its number: photos to cull, videos
        // to organize.
        var titles: [String] = []
        if toCull > 0 { titles.append(t("home.title.cull", ["n": toCull])) }
        else if toImport > 0 {
            titles.append(t("home.title.import", ["n": toImport, "folder": folderName(pick)]))
        }
        if toOrganize > 0 { titles.append(t("home.title.organize", ["n": toOrganize])) }
        // The projects an import brought files into, below the main inbox.
        let projects = o["projects"].array
        if !projects.isEmpty { titles.append(t("home.title.projects", ["n": projects.count])) }
        let photosOnly = toOrganize == 0
        let dates = cull["from"].string.isEmpty || !photosOnly || toCull == 0 ? ""
            : " · " + Words.days(cull["from"].string, cull["to"].string)
        let homes = o["sorted"]["folders"].array
        let rows = folders(strongCull: toCull > 0, strongClips: toOrganize > 0 && toCull == 0)
        let shown = rows.filter { !empty($0.folder) }, hidden = rows.filter { empty($0.folder) }
        // Nothing left to sort, here or in a project, after photos were kept or put aside:
        // the work is done, not missing.
        let caughtUp = titles.isEmpty && o.inboxSorted
        return Page(title: caughtUp ? t("home.title.caught_up")
                        : titles.isEmpty ? t("home.title.empty") : titles.joined(separator: "\n"),
                    subtitle: caughtUp ? t("home.subtitle.caught_up", ["drive": drive])
                        : !waits ? t("home.subtitle.empty", ["inbox": photosInbox, "drive": drive])
                        : toOrganize > 0 && toCull + toImport > 0
                            ? t("home.subtitle.both", ["inbox": photosInbox, "videos": videosInbox, "drive": drive])
                        : t("home.subtitle", ["inbox": photosOnly ? photosInbox : videosInbox,
                                              "drive": drive]) + dates,
                    // The raven's perch, whatever waits: it looks at what does.
                    mark: AnyView(IconTile(symbol: waits ? "tray.full" : "tray", size: 64,
                                           badge: waits ? nil : "checkmark")
                        .ravenInbox(o.inboxMood, badge: !waits))) {
            Fits {
                VStack(alignment: .leading, spacing: 12) {
                    if !projects.isEmpty {
                        Caption(symbol: "tray", text: t("home.main_inbox")).padding(.bottom, -3)
                    }
                    // The folders that hold something, then the empty ones behind a disclosure.
                    if !shown.isEmpty {
                        VStack(spacing: 7) {
                            ForEach(Array(shown.enumerated()), id: \.offset) { _, one in
                                row(one.folder, symbol: one.symbol, strong: one.strong)
                            }
                        }
                    }
                    if !hidden.isEmpty {
                        DisclosureGroup(isExpanded: $model.emptyFoldersOpen) {
                            VStack(spacing: 7) {
                                ForEach(Array(hidden.enumerated()), id: \.offset) { _, one in
                                    row(one.folder, symbol: one.symbol)
                                }
                            }
                        } label: {
                            Text(model.emptyFoldersOpen ? t("home.empty_folders.hide")
                                 : t("home.empty_folders.show"))
                        }
                        .disclosureGroupStyle(QuietDisclosure())
                        .padding(.top, shown.isEmpty ? 0 : -4)
                    }
                    // What already left the inbox, and where it is now.
                    if !homes.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Caption(symbol: "checkmark.circle", text: t("home.kept"))
                                .padding(.top, 2).padding(.bottom, 1)
                            ForEach(Array(homes.prefix(2).enumerated()), id: \.offset) { _, home in
                                FolderRow(symbol: "photo", path: home["path"].string,
                                          count: t("count.photos", ["n": home["photos"].int])) {
                                    model.openOnWorking(home["path"].string)
                                }
                            }
                            if homes.count > 2 {
                                Text(t("home.more_folders", ["n": homes.count - 2]))
                                    .font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    // Each project an import brought files into, until it is hidden for now.
                    if !projects.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Caption(symbol: "folder", text: t("home.projects"))
                                .padding(.top, 2).padding(.bottom, 1)
                            ForEach(Array(projects.enumerated()), id: \.offset) { _, project in
                                ProjectRow(model: model, row: project)
                            }
                        }
                    }
                }
                .padding(1)
            }
        } actions: {
            actions(cull: cull, bin: bin, culled: o["sorted"]["kept"].int + toImport > 0)
        }
    }

    /// `culled`: some photos already left To Cull. Before that, "Clear the rest" would
    /// clear the whole import, so it is not offered.
    private func actions(cull: JSONValue, bin: JSONValue, culled: Bool) -> some View {
        let left = culled ? cull["photos"].int + cull["videos"].int + cull["others"].int : 0
        return VStack(spacing: 14) {
            if left > 0 || model.hasProjectFolders {
                HStack(spacing: 10) {
                    if left > 0 {
                        ActionButton(model: model, title: t("home.clear"), tag: "clear",
                                     symbol: "trash", quiet: true) {
                            model.askClear()
                        }
                        .help(t("home.clear.help", ["from": folderName(cull), "to": folderName(bin)]))
                    }
                    if model.hasProjectFolders { NewProjectButton(model: model) }
                }
            }
            HomeNote(model: model)
            DoneToast(model: model)
            HStack(spacing: 8) {
                CardGlyph(color: Theme.teal).frame(width: 12, height: 16).accessibilityHidden(true)
                Text(t("home.card")).font(.dpm(size: 13)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .disabled(model.working)
    }
}

/// A small disclosure, as the rest of the screen draws its lines: a chevron and its words,
/// which a press, or the space bar once it has the focus, opens and closes. What it holds
/// comes under it, not indented.
struct QuietDisclosure: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) { configuration.isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                    configuration.label
                }
                .font(.dpm(size: 12.5, weight: .semibold)).foregroundStyle(Theme.teal)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if configuration.isExpanded {
                configuration.content
            }
        }
    }
}

/// "New project folder": a person asks for one. An import never makes one.
struct NewProjectButton: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ActionButton(model: model, title: t("home.new_project"), tag: "project",
                     symbol: "folder.badge.plus", quiet: true) {
            model.askProject()
        }
        .help(t("home.new_project.help"))
    }
}

/// Under a card at rest: a project folder can be made before or after an import, and
/// the card ejected when nothing is left to choose. Then the line about the folder
/// that was just made.
struct CardFoot: View {
    @ObservedObject var model: AppModel
    var eject = true

    var body: some View {
        if eject || model.offersProject || !model.homeNote.isEmpty {
            VStack(spacing: 12) {
                if eject || model.offersProject {
                    HStack(spacing: 10) {
                        if model.offersProject { NewProjectButton(model: model) }
                        if eject { EjectButton(model: model) }
                    }
                }
                HomeNote(model: model)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// What was just done from this screen, in one line. A folder that was made can be
/// opened from it.
struct HomeNote: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if !model.homeNote.isEmpty {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 13))
                    .foregroundStyle(Theme.green).accessibilityHidden(true)
                Text(model.homeNote).font(.dpm(size: 13)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.homeNoteFolder.isEmpty {
                    Button { model.openOnWorking(model.homeNoteFolder) } label: {
                        HStack(spacing: 4) {
                            Text(t("common.open_finder"))
                            Image(systemName: "arrow.up.forward.square").accessibilityHidden(true)
                        }
                        .font(.dpm(size: 13, weight: .semibold)).foregroundStyle(Theme.teal)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// "New project folder": the word of the project, the month, and the folder the engine
/// would make of them, with its two folders. The name is the engine's, as it is typed.
/// When a name of the settings holds a day, the engine says how many days the month
/// has and the day is chosen too.
struct ProjectScreen: View {
    @ObservedObject var model: AppModel
    @FocusState private var focused: Bool

    /// The days of the month, in a menu that shows the one that is chosen.
    private func dayMenu(_ days: Int) -> some View {
        let month = model.projectMonth
        let chosen = model.projectDay > 0 ? model.projectDay : model.projectShown["day"].int
        return PickMenu(label: Words.dayOfMonth(chosen, in: month)) {
            ForEach(Array(1...max(days, 1)), id: \.self) { day in
                Button(Words.dayOfMonth(day, in: month)) {
                    model.projectDay = day
                    model.projectChanged()
                }
            }
        }
        .accessibilityLabel(t("project.day"))
    }

    var body: some View {
        let shown = model.projectShown
        let name = shown["name"].string
        // The engine gives a path inside the drive: with a "/" in the name of the
        // settings, the project folder lies inside other folders.
        let above = name.split(separator: "/").map(String.init)
        let taken = shown["exists"].bool
        let others = shown["existing"].strings.filter { $0 != name }
            .map { String($0.split(separator: "/").last ?? "") }
        let days = shown["days"].int
        let words = shown["words"].array.map {
            ProjectWord(name: $0["name"].string, example: $0["example"].string)
        }
        let dayFirst = Words.dayFirst
        // "New project" on "Where should this card go?": the folder is made, then the card
        // goes into it. The box shows where the photos go, with how many: a Photos Inbox of
        // its own, or its photo folder when the settings say so (decision 46).
        let forImport = model.projectForImport
        let photos = model.plan["summary"]["by_kind"]["photo"]["new"].int
        let straight = model.settings["import"]["project_photos"].string == "photo_folder"
        let photoCount = forImport && photos > 0 ? t("count.photos", ["n": photos]) : ""
        // Its own folders, each once, with the folders inside a folder under it:
        // "Project Files/Edit" and "Project Files/Music" make one Project Files.
        let inside = shown["subfolders"].strings.map { String($0.dropFirst(name.count + 1)) }
        let inbox = model.settings["folders"]["inbox"].string
        // The photos go to the first of its folders, the photo folder, or to a Photos
        // Inbox of its own, which the box adds.
        let photosGo = straight ? (inside.first ?? "") : inbox
        let lines = folderTree(inside + (!straight && !photoCount.isEmpty ? [inbox] : []))
        Page(title: t(forImport ? "project.title.import" : "project.title"),
             subtitle: t(forImport ? "project.subtitle.import" : "project.subtitle",
                         ["drive": model.driveName]),
             mark: AnyView(IconTile(symbol: "folder", badge: "plus"))) {
            Fits {
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        TextField("", text: $model.projectWord,
                                  prompt: Text(t("project.prompt")).foregroundStyle(Theme.borderStrong))
                            .textFieldStyle(.plain)
                            .font(.dpm(size: 20, weight: .medium))
                            .focused($focused)
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .background(Theme.panel, in: Rounded(14))
                            .overlay(Rounded(14).stroke(Theme.accent, lineWidth: 1.5))
                            .onSubmit { if !taken { model.createProject() } }
                            .onChange(of: model.projectWord) { _, _ in model.projectChanged() }
                            .accessibilityLabel(t("project.prompt"))
                        // The date reads as the language writes it: "9 December 2026",
                        // or the month first.
                        if days > 0 && dayFirst { dayMenu(days) }
                        PickMenu(label: Words.month(model.projectMonth)) {
                            ForEach(shown["months"].strings.reversed(), id: \.self) { month in
                                Button(Words.month(month)) {
                                    model.projectMonth = month
                                    model.projectChanged()
                                }
                            }
                        }
                        if days > 0 && !dayFirst { dayMenu(days) }
                    }
                    // The words of your own that the names use: a box each, filled with
                    // what was typed the last time, the example showing in an empty one.
                    if !words.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(words, id: \.name) { word in
                                HStack(spacing: 10) {
                                    Text(word.name)
                                        .font(.dpm(size: 12.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(Theme.muted)
                                        .lineLimit(1)
                                        .frame(width: 130, alignment: .trailing)
                                    TextField("", text: model.projectValue(word.name),
                                              prompt: Text(word.example.isEmpty ? word.name : word.example)
                                                .foregroundStyle(Theme.borderStrong))
                                        .textFieldStyle(.plain)
                                        .font(.dpm(size: 15, weight: .medium))
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Theme.panel, in: Rounded(9))
                                        .overlay(Rounded(9).stroke(Theme.border, lineWidth: 1))
                                        .onSubmit { if !taken { model.createProject() } }
                                        .accessibilityLabel(word.name)
                                }
                            }
                        }
                    }
                    // The folder as it will be on the drive: its name, and what is in it,
                    // as a tree. Closer lines when there are many, so that it stays whole.
                    VStack(alignment: .leading, spacing: lines.count > 6 ? 5 : 9) {
                        Caption(symbol: "externaldrive", text: t("project.caption", ["drive": model.driveName]))
                        // The folders it lies in, then the folder, then its own folders.
                        ForEach(Array(above.enumerated()), id: \.offset) { i, part in
                            folder(part, level: i, strong: i == above.count - 1)
                        }
                        ForEach(lines, id: \.path) { line in
                            folder(line.name, level: max(above.count, 1) + line.depth,
                                   count: line.path == photosGo ? photoCount : "")
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.panel, in: Rounded(16))
                    .overlay(Rounded(16)
                        .stroke(taken ? Theme.warn : Theme.border, lineWidth: taken ? 1.5 : 1))
                    VStack(alignment: .leading, spacing: 9) {
                        if taken {
                            Fact(text: t("project.taken"), tone: Theme.warn)
                        }
                        if !others.isEmpty {
                            Fact(text: t("project.others", [
                                "month": Words.month(shown["month"].string),
                                "folders": listed(others.map(Words.whole))]))
                        }
                        Fact(text: t(words.isEmpty ? "project.fact.empty" : "project.fact.words"))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .padding(1)
            }
            .onAppear { focused = true }
        } actions: {
            // The one that goes on is at the right.
            ActionButton(model: model, title: t("common.back"), tag: "back", quiet: true) {
                model.backFromProject()
            }
            ActionButton(model: model, title: t(forImport ? "project.create.import" : "project.create"),
                         tag: "create", symbol: forImport ? "square.and.arrow.down" : "folder.badge.plus") {
                model.createProject()
            }
            .disabled(taken || name.isEmpty)
            .opacity(taken ? 0.45 : 1)
        }
        .disabled(model.working)
    }

    private func folder(_ name: String, level: Int, strong: Bool = false, count: String = "") -> some View {
        HStack(spacing: 9) {
            Image(systemName: "folder").font(.system(size: strong ? 16 : 14))
                .foregroundStyle(strong ? Theme.accentText : Theme.teal).frame(width: 22)
                .accessibilityHidden(true)
            Text(name)
                .font(.dpm(size: strong ? 15 : 13.5, weight: strong ? .bold : .medium,
                              design: .monospaced))
                .foregroundStyle(strong ? Theme.text : Theme.muted)
                .lineLimit(1).truncationMode(.middle)
            if !count.isEmpty {
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left").font(.system(size: 10, weight: .bold))
                        .accessibilityHidden(true)
                    Text(count).font(.dpm(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(Theme.accentText).lineLimit(1).fixedSize()
            }
        }
        .padding(.leading, Double(level) * 26)
    }
}

/// One line of a folder tree: a folder's own name, how deep it lies, and its whole path.
struct FolderLine: Equatable {
    var name: String
    var depth: Int
    var path: String
}

/// Folder paths as a tree, the way Finder shows them: each folder once, the folders
/// inside it just under it and further in, at any depth, in the order they first come.
/// ["Exports", "Project Files/Edit", "Project Files/Music"] gives Exports, Project
/// Files, then Edit and Music one step in.
func folderTree(_ paths: [String]) -> [FolderLine] {
    final class Node {
        let name: String, path: String
        var inside: [Node] = []
        init(_ name: String, _ path: String) { self.name = name; self.path = path }
    }
    let top = Node("", "")
    for path in paths {
        var node = top
        for part in path.split(separator: "/").map(String.init) {
            if let known = node.inside.first(where: { $0.name == part }) {
                node = known
            } else {
                let made = Node(part, node.path.isEmpty ? part : node.path + "/" + part)
                node.inside.append(made)
                node = made
            }
        }
    }
    var lines: [FolderLine] = []
    func add(_ node: Node, _ depth: Int) {
        for one in node.inside {
            lines.append(FolderLine(name: one.name, depth: depth, path: one.path))
            add(one, depth + 1)
        }
    }
    add(top, 0)
    return lines
}

/// "Clear the rest", asked once more before anything moves: what leaves To Cull, where
/// it goes, and that nothing is erased.
struct ClearScreen: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let o = model.overview
        let cull = o.inboxFolder("to_cull"), pick = o.inboxFolder("to_import")
        let bin = o.inboxFolder("to_delete")
        let what = counted(photos: cull["photos"].int, videos: cull["videos"].int,
                           files: cull["others"].int)
        let kept = o["sorted"]["kept"].int, picks = pick["photos"].int
        Page(title: t("clear.title", ["what": what, "folder": folderName(bin)]),
             subtitle: t("clear.subtitle", ["from": folderName(cull), "folder": folderName(bin)]),
             // The move, drawn above the question: the folder it leaves, an arrow, the
             // folder it goes to.
             mark: AnyView(HStack(alignment: .top, spacing: 22) {
                 end("photo.stack", folderName(cull), what)
                 Image(systemName: "arrow.right").font(.system(size: 22, weight: .bold))
                     .foregroundStyle(Theme.teal).frame(height: 64).accessibilityHidden(true)
                 end("trash", folderName(bin), t("clear.kept_there"))
             })) {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 9) {
                    if kept > 0 {
                        Fact(text: t("clear.fact.kept", ["n": kept]), tone: Theme.green)
                    } else if picks == 0 {
                        Fact(text: t("clear.fact.none"), tone: Theme.warn)
                    }
                    if picks > 0 {
                        Fact(text: t("clear.fact.to_import", ["n": picks, "folder": folderName(pick)]))
                    }
                    Fact(text: t("clear.fact.card"))
                }
            }
            .frame(maxWidth: .infinity)
        } actions: {
            // The one that goes on is at the right.
            ActionButton(model: model, title: t("common.back"), tag: "back", quiet: true) {
                model.backHome()
            }
            ActionButton(model: model, title: t("clear.confirm", ["what": what]), tag: "clear",
                         symbol: "trash") {
                model.clearRest()
            }
        }
        .disabled(model.working)
    }

    /// One end of the move: the folder's sign in a tile, its name, and one line.
    private func end(_ symbol: String, _ name: String, _ note: String) -> some View {
        VStack(spacing: 7) {
            IconTile(symbol: symbol, size: 64)
            VStack(spacing: 2) {
                Text(name).font(.dpm(size: 15, weight: .bold))
                Text(note).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
            }
        }
        .frame(minWidth: 150)
        .accessibilityElement(children: .combine)
    }
}
