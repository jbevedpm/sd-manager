import AppKit
import Darwin
import SwiftUI

/// "Move Muninn to your Applications folder?" (decision 48). Opened from its disk image or
/// from Downloads, the app offers to move itself, as many Mac apps do: it copies itself into
/// /Applications (an older PTL Muninn there goes to the Trash first), opens the copy, and
/// ejects the disk image, or puts the copy left in Downloads in the Trash. In Applications
/// it can update itself and open when a card goes in.
///
/// Only an app made by app/package.sh asks (`MuninnOffersMove` in its Info.plist). "Leave it
/// here" is remembered for that place. Trials: MUNINN_MOVE_TO is another folder to move into,
/// MUNINN_MOVE_ANSWER=move or leave answers at once, and MUNINN_DATA_DIR is passed on to the
/// copy that opens.
enum Install {
    static let declinedKey = "moveDeclinedAt"

    /// The folder the app belongs in.
    static var applications: URL {
        if let other = ProcessInfo.processInfo.environment["MUNINN_MOVE_TO"], !other.isEmpty {
            return URL(fileURLWithPath: other, isDirectory: true)
        }
        return URL(fileURLWithPath: "/Applications", isDirectory: true)
    }

    /// Where the app really is. A quarantined app that was not moved by Finder runs from a
    /// hidden copy that macOS makes ("App Translocation"); this finds the original.
    static var here: URL {
        let running = Bundle.main.bundleURL
        guard running.path.contains("/AppTranslocation/") else { return running }
        typealias Original = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?)
            -> Unmanaged<CFURL>?
        guard let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let symbol = dlsym(security, "SecTranslocateCreateOriginalPathForURL") else { return running }
        let original = unsafeBitCast(symbol, to: Original.self)
        return original(running as CFURL, nil)?.takeRetainedValue() as URL? ?? running
    }

    /// In /Applications or ~/Applications, or the folder of a trial. Both sides are resolved
    /// the same way: macOS writes /private/tmp as /tmp once resolved.
    static func isInApplications(_ url: URL) -> Bool {
        func resolved(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }
        let path = resolved(url)
        let homes = [applications, URL(fileURLWithPath: "/Applications"),
                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        return homes.contains { path.hasPrefix(resolved($0) + "/") }
    }

    static var offers: Bool {
        guard Bundle.main.object(forInfoDictionaryKey: "MuninnOffersMove") as? Bool == true else { return false }
        let place = here
        if isInApplications(place) { return false }
        return UserDefaults.standard.string(forKey: declinedKey) != place.path
    }

    static func leaveHere() {
        UserDefaults.standard.set(here.path, forKey: declinedKey)
    }

    /// The disk image the app is opened from, by the folder it is mounted at, or nil.
    static func diskImage(holding url: URL) -> String? {
        guard url.path.hasPrefix("/Volumes/") else { return nil }
        let hdiutil = Process()
        hdiutil.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        hdiutil.arguments = ["info", "-plist"]
        let out = Pipe()
        hdiutil.standardOutput = out
        hdiutil.standardError = FileHandle.nullDevice
        guard (try? hdiutil.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        hdiutil.waitUntilExit()
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return nil }
        for image in images {
            for entity in image["system-entities"] as? [[String: Any]] ?? [] {
                if let mount = entity["mount-point"] as? String, url.path.hasPrefix(mount + "/") {
                    return mount
                }
            }
        }
        return nil
    }

    /// The folder the app is in, as a person names it: "Downloads".
    static var folderName: String {
        FileManager.default.displayName(atPath: here.deletingLastPathComponent().path)
    }

    static var replacesOlder: Bool {
        FileManager.default.fileExists(atPath: applications.appendingPathComponent(here.lastPathComponent).path)
    }

    enum Problem: Error {
        case openThere, cannotWrite, other(String)

        var sentence: String {
            switch self {
            case .openThere: return t("move.failed.open")
            case .cannotWrite: return t("move.failed.write")
            // macOS says why in its own language: the window says it in the chosen one.
            case .other: return t("failure.ui.move")
            }
        }
    }

    /// Copies the app into Applications and returns the copy. Nothing is erased: what is
    /// replaced goes to the Trash, and a copy that did not finish is taken away.
    static func move() throws -> URL {
        let files = FileManager.default
        let source = here
        let folder = applications
        let target = folder.appendingPathComponent(source.lastPathComponent)
        if NSWorkspace.shared.runningApplications.contains(where: {
            $0.bundleURL?.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path
        }) {
            throw Problem.openThere
        }
        if !files.fileExists(atPath: folder.path) {
            do { try files.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
                throw Problem.cannotWrite
            }
        }
        guard files.isWritableFile(atPath: folder.path) else { throw Problem.cannotWrite }
        // Copied beside it first, under a hidden name, so a copy cut short is never taken
        // for the app.
        let part = folder.appendingPathComponent(".\(source.lastPathComponent).moving")
        try? files.removeItem(at: part)
        do {
            try files.copyItem(at: source, to: part)
        } catch {
            try? files.removeItem(at: part)
            throw Problem.other(error.localizedDescription)
        }
        clearQuarantine(part)
        if files.fileExists(atPath: target.path) {
            do { try files.trashItem(at: target, resultingItemURL: nil) } catch {
                try? files.removeItem(at: part)
                throw Problem.other(error.localizedDescription)
            }
        }
        do {
            try files.moveItem(at: part, to: target)
        } catch {
            try? files.removeItem(at: part)
            throw Problem.other(error.localizedDescription)
        }
        return target
    }

    /// The copy was made by Muninn, not by Finder, so macOS would run it from a hidden copy
    /// again, and ask again. This app already passed Gatekeeper when it was opened: its copy
    /// in Applications loses the mark of a download, as Finder would do.
    private static func clearQuarantine(_ app: URL) {
        let name = "com.apple.quarantine"
        removexattr(app.path, name, XATTR_NOFOLLOW)
        let walk = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)
        while let item = walk?.nextObject() as? URL {
            removexattr(item.path, name, XATTR_NOFOLLOW)
        }
    }

    /// Quits, then opens the copy once this app has ended, and ejects the disk image it came
    /// from, or puts the old copy in the Trash.
    static func relaunch(_ copy: URL, ejecting mount: String?, trashing old: URL?) -> Never {
        if let old, mount == nil { try? FileManager.default.trashItem(at: old, resultingItemURL: nil) }
        var opener = ["/usr/bin/open"]
        for name in ["MUNINN_DATA_DIR", "MUNINN_MOVE_TO"] {
            if let value = ProcessInfo.processInfo.environment[name] { opener += ["--env", "\(name)=\(value)"] }
        }
        let script = """
            pid=$1; app=$2; disk=$3; shift 3
            while /bin/kill -0 "$pid" 2>/dev/null; do /bin/sleep 0.2; done
            "$@" "$app"
            if [ -n "$disk" ]; then
                /bin/sleep 1
                /usr/bin/hdiutil detach "$disk" -quiet || /usr/bin/hdiutil detach "$disk" -force -quiet
            fi
            """
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The answer of a trial is for this copy only: the one that opens must not move again.
        var environment = ProcessInfo.processInfo.environment
        environment["MUNINN_MOVE_ANSWER"] = nil
        shell.environment = environment
        shell.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier),
                           copy.path, mount ?? ""] + opener
        try? shell.run()
        exit(0)
    }
}

/// The question, before anything else, when the app is outside Applications.
struct MoveScreen: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let mount = model.moveDisk
        Page(title: t("move.title"),
             subtitle: mount != nil ? t("move.subtitle.disk_image")
                                    : t("move.subtitle.folder", ["folder": model.moveFolder]),
             mark: AnyView(IconTile(symbol: "arrow.down.app"))) {
            Panel {
              VStack(alignment: .leading, spacing: 11) {
                SignLine(symbol: "arrow.triangle.2.circlepath", text: t("move.point.why"))
                SignLine(symbol: "arrow.uturn.right",
                         text: mount != nil ? t("move.point.reopen") : t("move.point.reopen_folder",
                                                                        ["folder": model.moveFolder]))
                if model.moveReplaces {
                    SignLine(symbol: "trash", text: t("move.point.replace"))
                }
              }
              .font(.dpm(size: 13.5))
            }
            .frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
            if !model.moveProblem.isEmpty {
                Notice(symbol: "exclamationmark.triangle.fill", tone: Theme.warn, title: model.moveProblem)
                    .frame(maxWidth: 500)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
        } actions: {
            HStack(spacing: 12) {
                ActionButton(model: model, title: t("move.leave"), tag: "leave", quiet: true) {
                    model.leaveAppHere()
                }
                ActionButton(model: model, title: t("move.move"), tag: "move", symbol: "arrow.down.app") {
                    model.moveApp()
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}
