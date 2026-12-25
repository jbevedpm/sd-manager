import AppKit
import QuartzCore
import SwiftUI

/// What the engine says while it copies, made up for the films and the trials: the same
/// words in the same rhythm as a real copy (`engine.py`, `_run_items`). The bytes go up
/// after each piece of 4 MB read from the card, and are said no more often than every
/// 80 ms (`PROGRESS_EVERY` in `server.py`); they do not move while a copy is read back
/// and checked; a slow card says less at a time, and a card that hangs says nothing.
struct EngineFeed {
    struct Word {
        /// Seconds after the first word.
        var at: Double
        var phase: String
        var file: String
        var filesDone: Int
        var bytesDone: Double
    }

    var words: [Word] = []
    var filesTotal = 0
    var bytesTotal = 0.0

    /// When the engine says its last word.
    var length: Double { words.last?.at ?? 0 }

    /// A stretch of the card read at `megabytes` a second, from `from` of the way through.
    /// `uneven` is how much the time of one piece differs from the next (0: none).
    struct Stretch {
        var from: Double
        var megabytes: Double
        var uneven = 0.12
    }

    /// A copy of `files` files, `megabytes` each, picked up `start` of the way through.
    /// `stretches` say how fast the card is read, `check` how fast a copy is read back, in
    /// megabytes a second. `waits`: at so far through the copy, nothing happens for so many
    /// seconds. The same `seed` makes the same copy.
    static func copy(seed: UInt64 = 7, files: Int, megabytes: ClosedRange<Double>, start: Double = 0,
                     stretches: [Stretch], check: Double = 900,
                     waits: [(at: Double, seconds: Double)] = []) -> EngineFeed {
        var random = Dice(state: seed)
        let mb = 1_048_576.0, piece = 4 * mb, every = 0.08
        let sizes = (0..<files).map { _ in (megabytes.lowerBound
            + (megabytes.upperBound - megabytes.lowerBound) * random.next()).rounded() * mb }
        var feed = EngineFeed()
        feed.filesTotal = files
        feed.bytesTotal = sizes.reduce(0, +)
        var done = 0.0, filesDone = 0, now = 0.0, said = -1.0
        var pending = waits.sorted { $0.at < $1.at }
        var began = false
        func name(_ i: Int) -> String { String(format: "DCIM/100PHOTO/IMG_%04d.DNG", 4200 + i) }
        func say(_ phase: String, _ i: Int, _ extra: Double) {
            guard began, now - said >= every else { return }
            said = now
            feed.words.append(Word(at: now, phase: phase, file: name(i), filesDone: filesDone,
                                   bytesDone: done + extra))
        }
        for (i, size) in sizes.enumerated() {
            // Files copied before the film begins are only counted.
            if (done + size) / feed.bytesTotal <= start {
                done += size
                filesDone += 1
                continue
            }
            if !began {
                began = true
                feed.words.append(Word(at: 0, phase: "copy", file: name(i), filesDone: filesDone,
                                       bytesDone: done))
                said = 0
            }
            var copied = 0.0
            while copied < size {
                let part = min(piece, size - copied)
                let through = (done + copied) / feed.bytesTotal
                let stretch = stretches.last { $0.from <= through } ?? stretches[0]
                now += part / (stretch.megabytes * mb) * (1 + stretch.uneven * (2 * random.next() - 1))
                if let wait = pending.first, through >= wait.at {
                    now += wait.seconds
                    pending.removeFirst()
                }
                copied += part
                say("copy", i, copied)
            }
            var checked = 0.0
            while checked < size {
                let part = min(piece, size - checked)
                now += part / (check * mb)
                checked += part
                say("check", i, copied)
            }
            done += size
            filesDone += 1
            say("name", i, 0)
        }
        return feed
    }

    /// The last word said `time` seconds in.
    func word(at time: Double) -> Word? {
        var low = 0, high = words.count
        while low < high {
            let middle = (low + high) / 2
            if words[middle].at <= time { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? words[low - 1] : nil
    }

    /// A word as the engine writes it.
    func progress(_ word: Word) -> JSONValue {
        JSONValue.parse("""
            {"phase": "\(word.phase)", "file": "\(word.file)",
             "files_done": \(word.filesDone), "files_total": \(filesTotal),
             "bytes_done": \(Int(word.bytesDone)), "bytes_total": \(Int(bytesTotal))}
            """)
    }

    /// The copy of the films: picked up a third of the way through on a fast card, a loop
    /// half way, then a stretch where the card is slow, its words come unevenly and it
    /// hangs three times, then fast again to the end.
    static let film = copy(files: 517, megabytes: 6...12, start: 0.3,
                           stretches: [Stretch(from: 0, megabytes: 300),
                                       Stretch(from: 0.62, megabytes: 58, uneven: 0.75),
                                       Stretch(from: 0.71, megabytes: 300)],
                           waits: [(0.64, 0.9), (0.668, 0.45), (0.695, 1.2)])

    /// Not random: the same numbers each time, so a film is the same film each time.
    private struct Dice {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
    }
}

/// How evenly the moving ravens are drawn, measured in a real window:
///
///     PTLMuninn --pacing [seconds]
///
/// It opens a window on the copying screen, feeds it the words of a made-up copy as the
/// engine would (`EngineFeed`), and notes when each picture is drawn: sixty times a second
/// as the app does now, then at the pace it had before (no more than fifty), then with the
/// window hidden, where nothing may be drawn. It also checks what the bar shows against
/// what the engine said, picture by picture. It reads no card and writes to no drive.
enum Pacing {
    /// The least time between two pictures of a moving raven: sixty a second, as the
    /// welcome. Only the trial changes it (nil: as often as the screen is drawn).
    static var interval: Double? = 1.0 / 60
    /// The trial's window counts as in front without taking the keyboard from anyone.
    static var trial = false

    private static var recording = false
    private static var drawn: [(clock: Double, date: Double)] = []

    /// The app in front, as far as a moving raven is concerned.
    static var inFront: Bool { trial || NSApplication.shared.isActive }

    /// A moving raven was drawn for `date`.
    static func mark(_ date: Date) {
        guard recording else { return }
        // A picture asked for twice (the engine spoke meanwhile) is one picture.
        let at = date.timeIntervalSinceReferenceDate
        if drawn.last?.date != at { drawn.append((CACurrentMediaTime(), at)) }
    }

    // ---- what the bar shows against what the engine said -------------------------------

    struct Follow {
        var pictures = 0
        /// The bar was ahead of the engine in so many pictures: must be none.
        var ahead = 0
        /// The bar went back although the engine had not: must be none.
        var back = 0
        /// The largest move between two pictures, in a bar 430 points wide: as said by
        /// the engine, and as shown.
        var stepSaid = 0.0, stepShown = 0.0
        /// The longest the bar still moved after the engine's last word.
        var settle = 0.0
    }

    /// The copy of `feed` drawn `fps` times a second, without a window.
    static func follow(_ feed: EngineFeed, fps: Double = 60, width: Double = 430) -> Follow {
        let flight = BarFlight()
        var out = Follow()
        var before: (said: Double, shown: Double)?
        var saidAt = 0.0
        let frames = Int((feed.length + 1) * fps)
        for i in 0...frames {
            let time = Double(i) / fps
            guard let word = feed.word(at: time) else { continue }
            let said = word.bytesDone / feed.bytesTotal
            let shown = flight.frame(target: said, now: time).shown
            out.pictures += 1
            if shown > said + 1e-9 { out.ahead += 1 }
            if let before {
                if shown < before.shown - 1e-9, said >= before.said { out.back += 1 }
                out.stepSaid = max(out.stepSaid, (said - before.said) * width)
                out.stepShown = max(out.stepShown, (shown - before.shown) * width)
                if said != before.said { saidAt = time }
                // A move the eye could see: a fiftieth of a point.
                if (shown - before.shown) * width > 0.02 { out.settle = max(out.settle, time - saidAt) }
            }
            before = (said, shown)
        }
        return out
    }

    // ---- the trial -----------------------------------------------------------------------

    @MainActor static func run(seconds: Double) async -> Int32 {
        L10n.shared.remember = false
        trial = true
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)

        // First without a window: the bar against the engine's words.
        var failed = false
        for (name, feed) in [("the films' copy", EngineFeed.film),
                             ("a steady copy", EngineFeed.copy(files: 200, megabytes: 20...40,
                                                               stretches: [.init(from: 0, megabytes: 250)])),
                             ("a slow card", EngineFeed.copy(files: 40, megabytes: 20...40,
                                                             stretches: [.init(from: 0, megabytes: 22, uneven: 0.5)],
                                                             waits: [(0.3, 2), (0.6, 0.7)]))] {
            let f = follow(feed)
            let good = f.ahead == 0 && f.back == 0
            failed = failed || !good
            print(String(format: "follow, %@: %d pictures, ahead of the engine in %d, back in %d, "
                         + "largest move %.2f pt (the engine's own steps: %.2f pt), "
                         + "still moving %.2f s after the last word: %@",
                         name, f.pictures, f.ahead, f.back, f.stepShown, f.stepSaid, f.settle,
                         good ? "ok" : "FAILED"))
        }

        let model = Snapshots.model(.running) { $0.runIsOfPlan = true }
        // The smallest window the app allows, kept over the others while the trial runs: a
        // window behind another is not drawn, and that is what is measured last.
        let size = RootView.least
        let window = NSWindow(contentRect: NSRect(x: 24, y: 60, width: size.width, height: size.height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "SD Manager, frame pacing trial"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.level = .floating

        func measure(_ name: String, least: Double?, hidden: Bool = false) async {
            interval = least
            model.transfer += 1
            model.progress = .null
            window.contentView = NSHostingView(rootView: RootView(model: model, fixed: size))
            if hidden { window.orderOut(nil) } else { window.orderFrontRegardless() }
            // Until the window is on the screen, three seconds at most.
            let asked = CACurrentMediaTime()
            while !hidden, !window.occlusionState.contains(.visible), CACurrentMediaTime() - asked < 3 {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
            let feed = EngineFeed.film
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let cpuBefore = secs(usage.ru_utime) + secs(usage.ru_stime)
            drawn = []
            recording = true
            let start = CACurrentMediaTime()
            var lost = 0
            // The engine's words arrive as they would, each at its time.
            for word in feed.words {
                let wait = start + word.at - CACurrentMediaTime()
                if start + word.at - start > seconds { break }
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                model.progress = feed.progress(word)
                if !hidden, !window.occlusionState.contains(.visible) { lost += 1 }
            }
            recording = false
            let took = CACurrentMediaTime() - start
            getrusage(RUSAGE_SELF, &usage)
            let cpu = (secs(usage.ru_utime) + secs(usage.ru_stime) - cpuBefore) / took * 100
            print(report(name, cpu: cpu, over: took)
                  + (lost > 0 ? " (The window was covered for part of it.)" : ""))
        }
        func secs(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }

        await measure("sixty a second (now)", least: 1.0 / 60)
        await measure("fifty at most (before)", least: 1.0 / 50)
        await measure("as fast as the screen", least: nil)
        await measure("window hidden", least: 1.0 / 60, hidden: true)
        window.close()
        return failed ? 1 : 0
    }

    private static func report(_ name: String, cpu: Double, over: Double) -> String {
        let clocks = zip(drawn.dropFirst(), drawn).map { ($0.clock - $1.clock) * 1000 }.sorted()
        let dates = zip(drawn.dropFirst(), drawn).map { ($0.date - $1.date) * 1000 }.sorted()
        guard clocks.count > 4 else {
            return String(format: "%@: %d pictures drawn in %.1f s, %.1f %% of one processor.",
                          name, drawn.count, over, cpu)
        }
        func at(_ list: [Double], _ share: Double) -> Double { list[min(Int(Double(list.count) * share), list.count - 1)] }
        func spread(_ list: [Double]) -> Double {
            let mean = list.reduce(0, +) / Double(list.count)
            return (list.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(list.count)).squareRoot()
        }
        let usual = at(clocks, 0.5)
        let late = clocks.filter { $0 > usual * 1.5 }.count
        return String(format: "%@: %.1f pictures a second. Between two pictures, on the clock: "
                      + "usually %.1f ms, shortest %.1f, 95 %% within %.1f, longest %.1f, spread %.2f ms, "
                      + "%d of %d late by half or more. By the times the pictures are drawn for: "
                      + "usually %.1f ms, spread %.2f ms. %.1f %% of one processor.",
                      name, Double(drawn.count) / over,
                      usual, clocks.first ?? 0, at(clocks, 0.95), clocks.last ?? 0, spread(clocks),
                      late, clocks.count, at(dates, 0.5), spread(dates), cpu)
    }
}
