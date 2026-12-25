import Foundation

/// Brings a card in for a job as the window does it, with no window (decision 60). For
/// scratch folders and disk images only:
///
///     MUNINN_DATA_DIR=/tmp/data PTLMuninn --job-trial --card /tmp/card --disk VOLUME --hdd VOLUME
///         --client NAME [--acronym ABC [--once]] --job TEXT [--date YYYY-MM-DD]
///
/// `--disk` and `--hdd` name disk images made for the trial, by volume name, or plain
/// folders by path. A client given with `--acronym` is typed on the screen as a new one.
/// Without `--hdd` it stops at the yellow state.
@MainActor
enum JobTrial {
    static func run(_ args: [String]) async -> Int32 {
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        guard ProcessInfo.processInfo.environment["MUNINN_DATA_DIR"] != nil, let card = value("--card"),
              let disk = value("--disk"), !card.hasPrefix("/Volumes/") else {
            print("--job-trial needs MUNINN_DATA_DIR, --card with a scratch folder, and --disk")
            return 1
        }
        let model = AppModel()
        model.remember = false
        model.cardFolder = card
        func choice(_ text: String) -> DriveChoice {
            if text.hasPrefix("/") { return DriveChoice(path: text) }
            var drive = DriveChoice()
            drive.name = text
            return drive
        }
        func settled() async {
            try? await Task.sleep(nanoseconds: 150_000_000)
            let deadline = Date().addingTimeInterval(120)
            while Date() < deadline, model.working || model.screen == .starting || model.screen == .reading
                    || model.screen == .running {
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
        }
        func fail(_ why: String) -> Int32 {
            print("FAILED: \(why) (screen \(model.screen), \(model.failureCode) \(model.message) \(model.note))")
            model.quit()
            return 1
        }
        func state(_ when: String) {
            print("\(when): \(model.safe["state"].string), missing "
                  + "\(model.safe["missing"].array.map { $0["rel"].string + " " + $0["code"].string })")
        }
        model.start(skipWelcome: true)
        await settled()
        print("screen: \(model.screen), clients \(model.settings["clients"].array.map { $0["acronym"].string }), "
              + "disk here: \(model.workingHere), offered: \(model.volumes.map { $0["name"].string })")
        guard model.screen == .job else { return fail("the job was not asked for") }
        model.chooseDisk(choice(disk), role: "working")
        await settled()
        guard model.workingHere, model.screen == .job else { return fail("the disk was not taken") }
        let client = value("--client") ?? ""
        if let acronym = value("--acronym") {
            model.jobNew = true
            model.jobNewName = client
            model.jobAcronym = acronym
            model.jobOnce = args.contains("--once")
        } else {
            model.jobClient = client
        }
        if let date = value("--date") { model.jobDate = date }
        model.jobChanged()
        try? await Task.sleep(nanoseconds: 500_000_000)
        print("without a name: \(model.jobShown["problem"].string)")
        model.jobName = value("--job") ?? ""
        model.jobChanged()
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard !model.jobShown["job"].isNull else { return fail(model.jobShown["problem"].string) }
        for f in model.jobShown["folders"].array { print("folder: \(f["path"].string) (\(f["files"].int))") }
        model.importJob()
        await settled()
        guard model.screen == .done else { return fail("the card was not copied") }
        print("copied \(model.result["done"].int) of \(model.result["files"].int), "
              + "clients now \(model.settings["clients"].array.map { $0["acronym"].string })")
        state("after the disk")
        if let hdd = value("--hdd") {
            model.chooseDisk(choice(hdd), role: "backup")
            await settled()
            guard model.lacksCardCopy, model.backupDrive["connected"].bool else { return fail("the HDD was not taken") }
            model.copyCard()
            await settled()
            guard model.screen == .done else { return fail("the card was not copied to the HDD") }
            state("after the HDD")
        }
        model.quit()
        return 0
    }
}
