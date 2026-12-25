import AppKit

// SD Manager's card watcher, `Contents/MacOS/muninn-cards` in the app.
//
// When "Open Muninn when a memory card goes in" is on (Settings, More), macOS starts it at
// login as a background item of SD Manager, from
// `Contents/Library/LaunchAgents/com.dpm.sdmanager.cards.plist`. It waits for a
// drive to be mounted and opens SD Manager when that drive is laid out by a camera, or
// brings it to the front when it is already open. It reads the names at the top of the
// drive and nothing else: the window then asks the engine about the card, as always.
//
//   muninn-cards                  wait for drives (what macOS starts)
//   muninn-cards --check FOLDER   say whether FOLDER would open Muninn, and stop
//   muninn-cards --app APP        open APP instead of the app this file is in (trials)
//   muninn-cards --dry-run        say what would be opened, and open nothing (trials)
//
// A MUNINN_DATA_DIR it is given goes on to the window it opens, so that a trial never
// opens the window on a real ledger.

/// The engine's own rule (`cards.looks_like_card`): a DCIM folder at the top, or Sony's
/// PRIVATE/M4ROOT. A card of any size; a drive of your own has neither.
func looksLikeCard(_ root: URL) -> Bool {
    let files = FileManager.default
    guard let names = try? files.contentsOfDirectory(atPath: root.path) else { return false }
    if names.contains(where: { $0.uppercased() == "DCIM" }) { return true }
    guard let inner = names.first(where: { $0.uppercased() == "PRIVATE" }),
          let deeper = try? files.contentsOfDirectory(atPath: root.appendingPathComponent(inner).path)
    else { return false }
    return deeper.contains { $0.uppercased() == "M4ROOT" }
}

/// A drive that was just mounted opens Muninn when it is on this Mac (not a network
/// share), is not the Mac's own startup disk, and is laid out by a camera. A card in the
/// Mac's own card slot counts: macOS sees that slot as inside the Mac.
func opensMuninn(_ volume: URL) -> Bool {
    let about = try? volume.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsRootFileSystemKey])
    if about?.volumeIsLocal == false || about?.volumeIsRootFileSystem == true { return false }
    return looksLikeCard(volume)
}

let args = CommandLine.arguments
func value(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func say(_ line: String) { print(line); fflush(stdout) }

if let folder = value("--check") {
    say(looksLikeCard(URL(fileURLWithPath: folder)) ? "opens Muninn" : "does not open Muninn")
    exit(0)
}

/// The app this file is in: …/SD Manager.app/Contents/MacOS/muninn-cards.
let app: URL = value("--app").map { URL(fileURLWithPath: $0) } ?? {
    let me = (Bundle.main.executableURL ?? URL(fileURLWithPath: args[0])).resolvingSymlinksInPath()
    return me.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}()
guard app.pathExtension == "app" else {
    say("muninn-cards: not inside SD Manager.app; give --app")
    exit(0)         // a clean end: macOS does not start it again
}
let dryRun = args.contains("--dry-run")

func open(for volume: URL) {
    if dryRun {
        say("would open \(app.path) for \(volume.path)")
        return
    }
    let how = NSWorkspace.OpenConfiguration()
    how.activates = true
    if let data = ProcessInfo.processInfo.environment["MUNINN_DATA_DIR"] {
        how.environment = ["MUNINN_DATA_DIR": data]
    }
    NSWorkspace.shared.openApplication(at: app, configuration: how) { _, error in
        if let error { say("could not open \(app.path): \(error.localizedDescription)") }
    }
    say("opened \(app.path) for \(volume.path)")
}

NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didMountNotification, object: nil, queue: .main
) { note in
    guard let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
    if opensMuninn(volume) { open(for: volume) }
}
say("muninn-cards: waiting for a card, for \(app.path)")
RunLoop.main.run()
