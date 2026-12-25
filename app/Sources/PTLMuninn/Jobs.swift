import AppKit
import SwiftUI

/// Bringing a card in for a job (decision 60): the disk, the client, the job and its date,
/// asked on one screen as soon as a card goes in. Every folder shown is the engine's
/// (`job_folder`), and so is every fact about the card's state (decision 61).

extension AppModel {
    /// The settings that come with the app, applied at a first start.
    static let firstProfile = "sd-manager"

    /// A trial can start on settings of its own.
    var seedsProfile: Bool { ProcessInfo.processInfo.environment["MUNINN_NO_PROFILE"] == nil }

    var asksJob: Bool { settings["import"]["ask_job"].bool }

    /// The disk cards are copied to, as the engine sees it now.
    var workingDrive: JSONValue { drives.first { $0["role"].string == "working" } ?? .null }
    var workingHere: Bool { workingDrive["connected"].bool }

    /// The drives of the settings, and those a person can choose: plugged in, not a card.
    func loadDrives(_ client: EngineClient) async throws {
        let cards = Set(try await client.call("sources")["sources"].array.map { $0["root"].string })
        let got = try await client.call("drives")
        let found = got["volumes"].array.filter {
            $0["removable"].bool && !$0["read_only"].bool && !cards.contains($0["mount_point"].string)
                && $0["mount_point"].string != scan["source"]["root"].string
        }
        if drives != got["drives"].array { drives = got["drives"].array }
        if volumes != found { volumes = found }
    }

    /// While a disk can be chosen, one that is plugged in shows up by itself.
    func watchDrives() async {
        while !Task.isCancelled {
            if let client, !working {
                let was = workingHere
                try? await loadDrives(client)
                if screen == .job, !was, workingHere, !working {
                    request("disk") { client in try await self.showCard(client) }
                }
            }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }

    /// The disk for this card ("working"), or the HDD that gets the second copy ("backup").
    /// Kept as the one offered first with the next card.
    func chooseDisk(_ choice: DriveChoice, role: String) {
        request("disk") { client in
            var patch: [String: Any] = [role + "_drive": choice.json]
            // The HDD of the last time chosen as the disk to copy to: it is no longer the HDD.
            let other = DriveChoice(self.settings["backup_drive"])
            if role == "working", !choice.isEmpty, choice == other { patch["backup_drive"] = DriveChoice().json }
            do {
                self.settings = try await client.call("set_settings", ["patch": patch])["settings"]
                _ = try await client.call("bind_drives")
            } catch let error as EngineError where error.code == "config" {
                self.note = Failures.sentence(code: error.code, details: error.details)
                return
            }
            self.note = ""
            if role == "working" {
                try await self.showCard(client)
            } else {
                try await self.loadDrives(client)
                self.safe = try await client.call("safe_to_format", ["scan_id": self.scan["scan_id"].string])
                self.room = (try? await client.call("room", ["scan_id": self.scan["scan_id"].string])) ?? .null
            }
        }
    }

    /// The question for a card: what was typed stays while the same card is in.
    func beginJob() {
        if jobCard != scan["scan_id"].string {
            jobCard = scan["scan_id"].string
            jobClient = ""; jobNew = settings["clients"].array.isEmpty; jobNewName = ""; jobAcronym = ""; jobOnce = false
            jobName = ""; jobDate = ""; jobShown = .null
        }
        if jobDate.isEmpty {
            jobDate = jobNeed["date"].string.isEmpty ? String(scan["from"].string.prefix(10)) : jobNeed["date"].string
        }
        jobChanged()
    }

    var jobNeed: JSONValue { plan["needs"].array.first { $0["type"].string == "job" } ?? .null }

    var jobAnswer: [String: Any] {
        var job: [String: Any] = ["client": jobNew ? jobNewName : jobClient, "name": jobName, "date": jobDate]
        if jobNew { job["acronym"] = jobAcronym }
        return job
    }

    /// Something was typed: ask the engine, a moment later, for the folders.
    func jobChanged() {
        jobTask?.cancel()
        jobTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard let self, !Task.isCancelled, let client = self.client else { return }
            let answer = try? await client.call("job_folder", ["job": self.jobAnswer,
                                                               "days": self.jobNeed["days"].any,
                                                               "undated": self.jobNeed["undated"].any])
            if let answer, !Task.isCancelled { self.jobShown = answer }
        }
    }

    /// The same job as an earlier card: its answers, as they were given.
    func sameJob(_ job: JSONValue) {
        let known = settings["clients"].array.contains { $0["name"].string == job["client"].string }
        jobNew = !known
        jobOnce = !known
        jobClient = known ? job["client"].string : ""
        jobNewName = known ? "" : job["client"].string
        jobAcronym = known ? "" : job["acronym"].string
        jobName = job["name"].string
        jobDate = job["date"].string
        jobChanged()
    }

    /// Copy the card. A client typed here is added to the list first, unless it is for this
    /// job only.
    func importJob() {
        jobTask?.cancel()
        request("job") { client in
            if self.jobNew && !self.jobOnce {
                let shown = try await client.call("job_folder", ["job": self.jobAnswer])["job"]
                var list = self.settings["clients"].array.map(\.any)
                if !shown.isNull, !self.settings["clients"].array.contains(where: {
                    $0["name"].string == shown["client"].string }) {
                    list.append(["name": shown["client"].string, "acronym": shown["acronym"].string])
                    self.settings = try await client.call("set_settings", ["patch": ["clients": list]])["settings"]
                }
            }
            self.mode = "clean_import"
            self.options = ["job": self.jobAnswer]
            try await self.goOn(client)
        }
    }

    func openJob(_ job: JSONValue) { openOnWorking(job["folder"].string) }

    /// The HDD can be chosen, and the card copied to it: once everything is on the SSD.
    var offersHdd: Bool { ["yellow", "green"].contains(safe["state"].string) }
}

// ---- choosing a disk ------------------------------------------------------------------------

/// The disks plugged in, with what is free on each, or any folder.
struct DiskMenu: View {
    @ObservedObject var model: AppModel
    var role: String

    var body: some View {
        let drive = model.drives.first { $0["role"].string == role } ?? .null
        let name = Words.driveName(drive["name"].string)
        PickMenu(label: name.isEmpty ? t(role == "working" ? "job.disk.choose" : "state.hdd.choose") : name,
                 marked: role == "working" && !model.workingHere) {
            ForEach(Array(model.volumes.enumerated()), id: \.offset) { _, volume in
                Button(volume["name"].string + " · "
                       + t("card.room.free", ["size": Words.bytes(volume["free"].double)])) {
                    var choice = DriveChoice()
                    choice.name = volume["name"].string
                    choice.uuid = volume["uuid"].string
                    model.chooseDisk(choice, role: role)
                }
            }
            Divider()
            Button(t("settings.drive.folder")) {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = true
                panel.prompt = t("settings.drive.use_folder")
                if panel.runModal() == .OK, let url = panel.url {
                    model.chooseDisk(DriveChoice(path: url.path), role: role)
                }
            }
        }
        .accessibilityLabel(t(role == "working" ? "job.disk" : "state.hdd"))
    }
}

// ---- the question -----------------------------------------------------------------------------

private struct JobField: View {
    @Binding var text: String
    var prompt: String
    var width: CGFloat? = nil
    var changed: () -> Void

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.borderStrong))
            .textFieldStyle(.plain).font(.dpm(size: 14))
            .padding(.horizontal, 11).padding(.vertical, 8)
            .frame(width: width)
            .background(Theme.panel, in: Rounded(12))
            .overlay(Rounded(12).stroke(Theme.border, lineWidth: 1))
            .onChange(of: text) { _, _ in changed() }
            .accessibilityLabel(prompt)
    }
}

private struct JobRow<Content: View>: View {
    var label: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).font(.dpm(size: 13.5, weight: .semibold)).foregroundStyle(Theme.muted)
                .frame(width: 72, alignment: .leading)
            VStack(alignment: .leading, spacing: 7) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// "What is this card from?": the disk, the client, the job, its date, and the folders.
struct JobScreen: View {
    @ObservedObject var model: AppModel

    private var subtitle: String {
        let kinds = model.plan["summary"]["by_kind"]
        let what = model.plan.isNull
            ? counted(photos: model.scan["photos"].int, videos: model.scan["videos"].int)
            : counted(photos: kinds["photo"]["new"].int, videos: kinds["video"]["new"].int)
        let from = model.scan["from"].string, to = model.scan["to"].string
        return [Words.whole(model.scan["label"].string), what, from.isEmpty ? "" : Words.days(from, to)]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        let ready = model.workingHere && !model.jobShown["job"].isNull
        Page(title: t("job.title"), subtitle: subtitle) {
            Fits {
                VStack(alignment: .leading, spacing: 13) {
                    recent
                    JobRow(label: t("job.disk")) { disk }
                    JobRow(label: t("job.client")) { client }
                    JobRow(label: t("job.name")) {
                        JobField(text: $model.jobName, prompt: t("job.name.prompt")) { model.jobChanged() }
                    }
                    JobRow(label: t("job.date")) { date }
                    if model.workingHere { RoomLine(model: model, importing: true) }
                    if !model.note.isEmpty {
                        SignLine(symbol: "exclamationmark.triangle", text: model.note, tone: Theme.warn)
                    }
                    if model.workingHere { goes }
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .padding(1)
            }
        } actions: {
            EjectButton(model: model)
            ActionButton(model: model, title: t("job.import"), tag: "job", symbol: "square.and.arrow.down") {
                model.importJob()
            }
            .disabled(!ready).opacity(ready ? 1 : 0.45)
            .keyboardShortcut(.defaultAction)
        }
        .disabled(model.working)
        .task { await model.watchDrives() }
    }

    /// The jobs of the last cards: a click fills the answers for another card of the same one.
    @ViewBuilder private var recent: some View {
        let jobs = model.jobNeed["recent"].array.filter { $0["here"].bool }.prefix(3)
        if !jobs.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Caption(symbol: "square.stack", text: t("job.recent"))
                ForEach(Array(jobs.enumerated()), id: \.offset) { _, job in
                    let chosen = model.jobShown["job"]["folder"].string == job["folder"].string
                    Button { model.sameJob(job) } label: {
                        HStack(spacing: 10) {
                            Text(job["client"].string + " · " + job["name"].string)
                                .font(.dpm(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(Words.day(job["date"].string)).font(.dpm(size: 12))
                                .foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ChoiceButton(strong: chosen, padding: 9))
                }
            }
            .padding(.bottom, 3)
        }
    }

    @ViewBuilder private var disk: some View {
        DiskMenu(model: model, role: "working")
        if !model.workingHere {
            let name = Words.driveName(model.workingDrive["name"].string)
            Text(model.workingDrive["problem_code"].string == "not_permitted"
                 ? t("failure.ui.not_permitted", ["folder": model.workingDrive["problem_path"].string])
                 : name.isEmpty ? t("job.disk.none") : t("job.disk.away", ["drive": name]))
                .font(.dpm(size: 12.5)).foregroundStyle(Theme.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var client: some View {
        if model.jobNew {
            HStack(spacing: 8) {
                JobField(text: $model.jobNewName, prompt: t("job.client.name")) { model.jobChanged() }
                JobField(text: $model.jobAcronym, prompt: t("job.client.acronym"), width: 92) { model.jobChanged() }
            }
            Switch(on: $model.jobOnce, label: t("job.client.once"))
            if !model.settings["clients"].array.isEmpty {
                Button(t("job.client.back")) { model.jobNew = false; model.jobChanged() }
                    .buttonStyle(.plain).font(.dpm(size: 12.5, weight: .semibold)).foregroundStyle(Theme.teal)
            }
        } else {
            PickMenu(label: model.jobClient.isEmpty ? t("job.client.choose") : model.jobClient) {
                ForEach(Array(model.settings["clients"].array.enumerated()), id: \.offset) { _, one in
                    Button(one["name"].string + " · " + one["acronym"].string) {
                        model.jobClient = one["name"].string
                        model.jobChanged()
                    }
                }
                Divider()
                Button(t("job.client.new")) { model.jobNew = true; model.jobChanged() }
            }
            .accessibilityLabel(t("job.client"))
        }
    }

    /// The day the job is filed under. The days of the card are one click away.
    @ViewBuilder private var date: some View {
        let days = model.jobNeed["days"].array.map { $0["day"].string }
        HStack(spacing: 10) {
            DatePicker("", selection: Binding(
                get: { JobDay.date(model.jobDate) },
                set: { model.jobDate = JobDay.text($0); model.jobChanged() }), displayedComponents: .date)
                .labelsHidden().datePickerStyle(.compact)
                .environment(\.locale, L10n.shared.locale)
                .environment(\.calendar, JobDay.calendar)
                .environment(\.timeZone, JobDay.calendar.timeZone)
                .accessibilityLabel(t("job.date"))
            if days.count > 1 {
                ForEach(days.prefix(4), id: \.self) { day in
                    Button(Words.day(day)) { model.jobDate = day; model.jobChanged() }
                        .buttonStyle(SmallButton())
                }
            }
        }
        let lost = model.jobNeed["undated"]["photos"].int + model.jobNeed["undated"]["videos"].int
        if lost > 0 {
            Text(t("job.undated", ["n": lost])).font(.dpm(size: 12.5)).foregroundStyle(Theme.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The folders, as the engine names them, or the first answer that is still missing.
    @ViewBuilder private var goes: some View {
        let shown = model.jobShown
        if shown["job"].isNull {
            if !shown["problem"].string.isEmpty {
                Text(t("job.problem." + shown["problem"].string)).font(.dpm(size: 13))
                    .foregroundStyle(Theme.muted).padding(.leading, 84)
            }
        } else {
            let home = shown["job"]["folder"].string
            VStack(alignment: .leading, spacing: 8) {
                Caption(symbol: "tray.and.arrow.down", text: t("job.goes")).padding(.top, 2)
                VStack(alignment: .leading, spacing: 7) {
                    CardTreeLine(name: readable(home), level: 0, strong: true)
                    ForEach(Array(shown["folders"].array.enumerated()), id: \.offset) { _, folder in
                        CardTreeLine(name: String(folder["path"].string.dropFirst(home.count + 1)), level: 1,
                                     new: folder["new"].bool,
                                     count: t(folder["kind"].string == "photo" ? "count.photos" : "count.videos",
                                              ["n": folder["files"].int]))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.panel, in: Rounded(16))
                .overlay(Rounded(16).stroke(Theme.border, lineWidth: 1))
                if shown["exists"].bool { Fact(text: t("job.exists"), size: 12.5) }
            }
        }
    }
}

/// A day as the engine writes it, and as the date box holds it: no time zone moves it.
enum JobDay {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func date(_ iso: String) -> Date {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date() }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? Date()
    }

    static func text(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// ---- the state of the card -----------------------------------------------------------------

/// Red, yellow or green (decision 61), in words too: a color alone says nothing to some
/// eyes. Every file that is missing can be listed by name.
struct CardState: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let state = model.safe["state"].string
        let backup = model.safe["places"].array.first { $0["role"].string == "backup" } ?? .null
        let backupName = Words.driveName(backup["name"].string)
        let notKept = model.safe["counts"]["not_kept"].int
        let missing = model.safe["missing"].array
        let why = model.safe["why"].array
        let reasons = model.safe["reasons"].strings
        let said = zip(why, reasons).map {
            Sentences.why($0, fallback: $1, drive: model.driveName, backup: backupName)
        }
        // With no copy on an HDD at all, "every file" is no list of what is missing.
        let lists = state == "red" || (state == "yellow" && backup["files"].int > 0)
        VStack(alignment: .leading, spacing: 8) {
            Notice(symbol: state == "green" ? "checkmark.shield.fill" : state == "yellow"
                       ? "exclamationmark.shield.fill" : "xmark.shield.fill",
                   tone: state == "green" ? Theme.green : state == "yellow" ? Theme.yellow : Theme.red,
                   title: state == "green" ? t("state.green")
                       : state == "yellow" ? t("state.yellow", ["drive": model.driveName]) : t("state.red"),
                   lines: (state == "green" ? [t("state.green.line", ["drive": model.driveName, "backup": backupName])]
                       : state == "yellow" ? [t("state.yellow.line")] + (lists || backup["files"].int > 0 ? said : [])
                       : said)
                       + (notKept > 0 ? [t("safe.not_kept", ["n": notKept])] : []))
            if lists && !missing.isEmpty {
                DisclosureGroup(isExpanded: $model.missingOpen) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(missing.enumerated()), id: \.offset) { _, file in
                                HStack(spacing: 10) {
                                    Text(file["rel"].string).font(.dpm(size: 12, design: .monospaced))
                                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                                    Spacer(minLength: 8)
                                    Text(t("missing." + file["code"].string)).font(.dpm(size: 11.5))
                                        .foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                                }
                            }
                        }
                        .padding(10)
                    }
                    .frame(height: min(170, CGFloat(missing.count) * 21 + 20))
                    .background(Theme.panel, in: Rounded(14))
                } label: {
                    Text(t(model.missingOpen ? "state.list.hide" : "state.list.show") + " (\(missing.count))")
                }
                .disclosureGroupStyle(QuietDisclosure())
            }
            if !model.note.isEmpty {
                Text(model.note).font(.dpm(size: 13)).foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The second copy, on an HDD: which one, and the copy. Never needed to bring a card in.
struct HddCopy: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if model.offersHdd && !model.safe["safe"].bool {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(t("state.hdd")).font(.dpm(size: 13.5, weight: .semibold))
                    DiskMenu(model: model, role: "backup")
                    Text(t("state.hdd.help")).font(.dpm(size: 12)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !model.backupDrive.isNull && model.lacksCardCopy { CardCopy(model: model, brief: true) }
            }
            .task { await model.watchDrives() }
        }
    }
}

// ---- with no card ---------------------------------------------------------------------------

/// With no card in: the wait for one, and the last jobs, each a click from its folder.
struct JobHome: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let jobs = model.overview["jobs"].array
        Page(title: t("nocard.title"), subtitle: t("nocard.subtitle")) {
            Fits {
                VStack(spacing: 18) {
                    Working(still: true, arrow: 46) { CardGlyph(color: Theme.borderStrong) }
                        .frame(width: 84, height: 113)
                        .ravenPlace(.waiting)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                    ForEach(Array(model.refusedCards.enumerated()), id: \.offset) { _, card in
                        Fact(text: t("failure.ui.not_permitted", ["folder": card["name"].string]), tone: Theme.warn)
                    }
                    if !model.refusedCards.isEmpty { PrivacyLink() }
                    if !jobs.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Caption(symbol: "folder", text: t("job.home.recent")).padding(.bottom, 1)
                            ForEach(Array(jobs.enumerated()), id: \.offset) { _, job in
                                FolderRow(symbol: "folder", path: job["client"].string + "/" + job["name"].string,
                                          count: Words.day(job["date"].string)) { model.openJob(job) }
                                    .disabled(!job["here"].bool).opacity(job["here"].bool ? 1 : 0.5)
                            }
                        }
                    }
                }
                .padding(1)
            }
        } actions: { EmptyView() }
    }
}

// ---- the clients, in the settings ------------------------------------------------------------

struct ClientList: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(t("settings.clients.help")).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            ForEach($model.draft.clients) { $client in
                let i = model.draft.clients.firstIndex { $0.id == client.id } ?? 0
                let issue = model.issue("clients.\(i)")
                HStack(spacing: 8) {
                    JobField(text: $client.name, prompt: t("job.client.name")) {}
                    JobField(text: $client.acronym, prompt: t("job.client.acronym"), width: 92) {}
                    Button { model.draft.clients.removeAll { $0.id == client.id } } label: {
                        Image(systemName: "minus.circle").font(.system(size: 15)).foregroundStyle(Theme.muted)
                    }
                    .buttonStyle(.plain)
                    .help(t("settings.clients.remove")).accessibilityLabel(t("settings.clients.remove"))
                }
                if !issue.isNull {
                    Text(Sentences.issue(issue)).font(.dpm(size: 12)).foregroundStyle(Theme.warn)
                }
            }
            Button(t("settings.clients.add")) { model.draft.clients.append(ClientDraft()) }
                .buttonStyle(SmallButton())
        }
        .frame(maxWidth: 520, alignment: .leading)
    }
}
