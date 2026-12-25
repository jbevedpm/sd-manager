import AppKit
import SwiftUI

/// The raven and the card of the logo, drawn from the logo's own outlines so they can move.
/// Nothing here is a new drawing: the numbers are those of the icon, in its 1024 square.
enum Raven {
    enum Step {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, CGPoint, CGPoint)
        case close
    }

    /// The raven of the icon. It is the same on both sides of the line x = 512.
    private static let drawing = """
        M 512.0 406.3 C 507.0 417.5, 502.1 432.9, 498.4 451.1 C 487.2 458.1, 479.8 470.7, 479.8 486.1 \
        C 479.8 502.9, 486.0 514.1, 490.9 523.9 C 494.6 542.1, 493.4 567.3, 490.9 588.3 \
        C 461.2 553.3, 425.2 502.9, 399.2 452.5 C 383.8 424.6, 359.9 418.6, 363.0 413.5 \
        C 355.6 425.7, 371.5 455.4, 381.4 473.3 C 360.7 435.9, 335.5 427.4, 338.6 422.4 \
        C 331.3 434.6, 350.4 470.3, 360.3 488.1 C 343.2 457.2, 320.3 453.0, 323.5 448.0 \
        C 316.1 460.1, 326.1 479.2, 335.9 497.0 C 380.6 563.1, 430.2 626.1, 486.0 673.7 \
        C 487.2 689.1, 486.0 703.1, 484.7 717.1 C 478.5 738.1, 471.1 760.5, 464.9 784.3 \
        L 512.0 813.7 L 559.1 784.3 C 552.9 760.5, 545.5 738.1, 539.3 717.1 \
        C 538.0 703.1, 536.8 689.1, 538.0 673.7 C 593.8 626.1, 643.4 563.1, 688.1 497.0 \
        C 697.9 479.2, 707.9 460.1, 700.5 448.0 C 703.7 453.0, 680.8 457.2, 663.7 488.1 \
        C 673.6 470.3, 692.7 434.6, 685.4 422.4 C 688.5 427.4, 663.3 435.9, 642.6 473.3 \
        C 652.5 455.4, 668.4 425.7, 661.0 413.5 C 664.1 418.6, 640.2 424.6, 624.8 452.5 \
        C 598.8 502.9, 562.8 553.3, 533.1 588.3 C 530.6 567.3, 529.4 542.1, 533.1 523.9 \
        C 538.0 514.1, 544.2 502.9, 544.2 486.1 C 544.2 470.7, 536.8 458.1, 525.6 451.1 \
        C 521.9 432.9, 517.0 417.5, 512.0 406.3 Z
        """

    static let outline: [Step] = {
        var steps: [Step] = []
        var numbers: [CGFloat] = []
        var command: Character = " "
        func flush() {
            var points: [CGPoint] = []
            var i = 0
            while i + 1 < numbers.count {
                points.append(CGPoint(x: numbers[i], y: numbers[i + 1]))
                i += 2
            }
            switch command {
            case "M": if let p = points.first { steps.append(.move(p)) }
            case "L": points.forEach { steps.append(.line($0)) }
            case "C":
                var j = 0
                while j + 2 < points.count {
                    steps.append(.curve(points[j], points[j + 1], points[j + 2]))
                    j += 3
                }
            case "Z": steps.append(.close)
            default: break
            }
            numbers = []
        }
        for token in drawing.split(whereSeparator: { " ,\n".contains($0) }) {
            if let first = token.first, first.isLetter {
                flush()
                command = first
            } else if let value = Double(token) {
                numbers.append(CGFloat(value))
            }
        }
        flush()
        return steps
    }()

    /// Where a point of the outline goes when the wings move. The body, the head and the
    /// tail stay; a wing turns around its shoulder, the tip more than the root.
    static func moved(_ p: CGPoint, _ flap: Double) -> CGPoint {
        let reach = abs(p.x - 512)
        guard flap != 0, reach > 40, p.y < 700 else { return p }
        let ramp = min(max((reach - 40) / 35, 0), 1)
        let weight = ramp * ramp * (3 - 2 * ramp)
        let side: CGFloat = p.x < 512 ? -1 : 1
        let pivot = CGPoint(x: 512 + side * 22, y: 632)
        let angle = side * CGFloat(flap) * weight * 1.15            // about 66 degrees at the tip
        let dx = p.x - pivot.x, dy = p.y - pivot.y
        return CGPoint(x: pivot.x + dx * cos(angle) - dy * sin(angle),
                       y: pivot.y + dx * sin(angle) + dy * cos(angle))
    }
}

/// The raven. `flap` 0 is the pose of the logo, wings up; 1 is wings down, and a little
/// more sweeps them back, as a bird seen from above when it flies.
/// It is drawn head up, in the middle of its frame, with room for the wings to move.
struct RavenShape: Shape {
    var flap: Double = 0

    var animatableData: Double {
        get { flap }
        set { flap = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 560
        func place(_ p: CGPoint) -> CGPoint {
            let q = Raven.moved(p, flap)
            return CGPoint(x: rect.midX + (q.x - 512) * scale, y: rect.midY + (q.y - 610) * scale)
        }
        var path = Path()
        for step in Raven.outline {
            switch step {
            case .move(let p): path.move(to: place(p))
            case .line(let p): path.addLine(to: place(p))
            case .curve(let a, let b, let p): path.addCurve(to: place(p), control1: place(a), control2: place(b))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

/// The memory card of the logo: its outline with the cut corner, and its eight contacts.
struct CardGlyph: View {
    var color: Color = Theme.amber

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / 580, geo.size.height / 780)
            let left = (geo.size.width - 580 * scale) / 2, top = (geo.size.height - 780 * scale) / 2
            let at = { (x: CGFloat, y: CGFloat) in
                CGPoint(x: left + (x - 222) * scale, y: top + (y - 122) * scale)
            }
            ZStack {
                Path { p in
                    p.move(to: at(272, 122))
                    p.addLine(to: at(668, 122))
                    p.addLine(to: at(802, 256))
                    p.addLine(to: at(802, 852))
                    p.addQuadCurve(to: at(752, 902), control: at(802, 902))
                    p.addLine(to: at(272, 902))
                    p.addQuadCurve(to: at(222, 852), control: at(222, 902))
                    p.addLine(to: at(222, 172))
                    p.addQuadCurve(to: at(272, 122), control: at(222, 122))
                    p.closeSubpath()
                }
                .stroke(color, style: StrokeStyle(lineWidth: max(1.2, 22 * scale), lineJoin: .round))
                Path { p in
                    for x in [264.0, 322.2, 380.5, 438.8, 497.0, 555.2, 613.5, 671.8] {
                        let origin = at(x, 180)
                        p.addRoundedRect(in: CGRect(x: origin.x, y: origin.y,
                                                    width: 30 * scale, height: 86 * scale),
                                         cornerSize: CGSize(width: 15 * scale, height: 15 * scale))
                    }
                }
                .fill(color)
            }
        }
    }
}

/// A drive, drawn with the same line as the card. Its light turns green when `lit`.
struct DriveGlyph: View {
    var color: Color = Theme.teal
    var lit = false
    /// A drive that is not connected: its outline is drawn in dashes.
    var dashed = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let line = max(1.2, h * 0.045)
            ZStack {
                RoundedRectangle(cornerRadius: h * 0.2)
                    .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round,
                                                      dash: dashed ? [h * 0.16, h * 0.13] : []))
                Path { p in
                    p.move(to: CGPoint(x: w * 0.1, y: h * 0.68))
                    p.addLine(to: CGPoint(x: w * 0.9, y: h * 0.68))
                }
                .stroke(color.opacity(0.6), lineWidth: line * 0.7)
                Circle().fill(lit ? Theme.green : color)
                    .frame(width: h * 0.13, height: h * 0.13)
                    .position(x: w * 0.82, y: h * 0.84)
            }
            .padding(line / 2)
        }
    }
}

/// The picture of what Muninn does: the raven leaves the card, flies to the drive and
/// lands in it. `phase` between 0 and 1 draws one moment, for still pictures.
struct RavenFlight: View {
    var phase: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let period = 3.8

    var body: some View {
        if let phase {
            scene(phase)
        } else if reduceMotion {
            scene(0.44)
        } else {
            TimelineView(.animation) { timeline in
                scene((timeline.date.timeIntervalSinceReferenceDate / period)
                    .truncatingRemainder(dividingBy: 1))
            }
        }
    }

    private func scene(_ p: Double) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let cardH = h * 0.86, cardW = cardH * 580 / 780
            let card = CGRect(x: w * 0.06, y: h - cardH - 2, width: cardW, height: cardH)
            let driveW = min(w * 0.3, 132), driveH = driveW * 0.62
            let drive = CGRect(x: w * 0.94 - driveW, y: h - driveH - 2, width: driveW, height: driveH)
            let from = CGPoint(x: card.midX, y: card.minY + cardH * 0.626)
            let to = CGPoint(x: drive.midX, y: drive.minY + driveH * 0.36)
            let top = CGPoint(x: (from.x + to.x) / 2, y: -h * 0.42)
            let size = cardH * 0.72

            // The moments of one loop.
            let leave = 0.14, land = 0.72, rest = 0.86
            let flying = p >= leave && p < land
            let u = p < leave ? 0 : p >= land ? 1 : Self.ease((p - leave) / (land - leave))
            let spot = Self.curve(from, top, to, u)
            let slope = Self.slope(from, top, to, u)
            let heading = atan2(slope.x, -slope.y)
            let turned = min(u / 0.14, 1) * min((1 - u) / 0.1, 1)       // head up at both ends
            // In the air the wings beat from a little forward to swept back; at both ends
            // they come to the pose of the logo.
            let beat = 0.5 - 0.5 * cos((p - leave) / (land - leave) * 2 * .pi * 6)
            let wings = flying ? (0.3 + 0.95 * beat) * min(u / 0.08, 1) * min((1 - u) / 0.08, 1) : 0
            let small = 1 - 0.42 * max((u - 0.55) / 0.45, 0)
            let fade = p < rest ? 1 : max(1 - (p - rest) / 0.08, 0)
            let back = p < rest + 0.06 ? 0 : min((p - rest - 0.06) / 0.08, 1)
            let arrived = p >= land && p < rest + 0.06

            ZStack {
                // The way, dotted; the part already flown is lit.
                Path { path in
                    path.move(to: from)
                    path.addQuadCurve(to: to, control: top)
                }
                .stroke(Theme.border, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 7]))
                Path { path in
                    path.move(to: from)
                    path.addQuadCurve(to: spot, control: CGPoint(x: from.x + (top.x - from.x) * u,
                                                                 y: from.y + (top.y - from.y) * u))
                }
                .stroke(Theme.amber.opacity(0.7 * fade),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 7]))

                CardGlyph().frame(width: card.width, height: card.height)
                    .position(x: card.midX, y: card.midY)
                DriveGlyph(color: arrived ? Theme.amber : Theme.teal, lit: arrived)
                    .frame(width: drive.width, height: drive.height)
                    .position(x: drive.midX, y: drive.midY)

                RavenShape(flap: wings).fill(Theme.amber)
                    .frame(width: size, height: size)
                    .scaleEffect(small)
                    .rotationEffect(.radians(heading * turned))
                    .position(spot)
                    .opacity(fade)
                // The raven is back in its card for the next flight.
                RavenShape().fill(Theme.amber)
                    .frame(width: size, height: size)
                    .position(from)
                    .opacity(back)
            }
        }
    }

    private static func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    private static func curve(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ u: Double) -> CGPoint {
        let v = 1 - u
        return CGPoint(x: v * v * a.x + 2 * u * v * b.x + u * u * c.x,
                       y: v * v * a.y + 2 * u * v * b.y + u * u * c.y)
    }

    private static func slope(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ u: Double) -> CGPoint {
        CGPoint(x: 2 * (1 - u) * (b.x - a.x) + 2 * u * (c.x - b.x),
                y: 2 * (1 - u) * (b.y - a.y) + 2 * u * (c.y - b.y))
    }
}

/// What a copy's bar shows, between two words from the engine. The engine says how far
/// the copy is about twelve times a second; drawn as it comes, the bar would go forward in
/// steps. `shown` follows what was said the way a weight follows a spring that never
/// bounces: it catches up smoothly, about a tenth of a second behind a steady copy, and it
/// never passes what the engine said. Nothing is guessed ahead: when the copy waits, the
/// bar comes to rest on the last word and stays there.
///
/// One of these belongs to one copy. It also keeps the raven's loop, half way.
final class BarFlight {
    /// How closely the bar follows: it is 2 / `follow` seconds behind a steady copy.
    /// 20 while the engine speaks every 80 ms; less when its words come further apart (a
    /// slow card, files counted one by one), so the bar glides from one to the next and
    /// does not stop between them.
    static let closest = 20.0, loosest = 5.0
    /// The loop takes this many seconds.
    static let loopTime = 1.8
    /// The loop is a little wider than it is tall, and stays clear of the words above.
    static let loopWide = 16.0, loopTall = 14.0

    struct Frame: Equatable {
        /// How much of the bar is filled, 0 to 1: never more than the engine said.
        var shown: Double
        /// How far through its loop the raven is, 0 to 1.
        var turn: Double
    }

    private(set) var shown = 0.0
    private var speed = 0.0
    /// The clock at the last picture, what the engine had said then, and when it last
    /// said more.
    private var seen: Double?
    private var said = 0.0
    private var saidAt: Double?
    /// The usual time between two words of the engine, in seconds.
    private var between = 0.08
    private var loopStart: Double?
    private var looped = false

    /// The next picture: the engine said `target`, and the clock says `now` seconds.
    /// Asked twice for the same moment, it answers the same.
    func frame(target: Double, now: Double) -> Frame {
        let target = min(max(target, 0), 1)
        guard let before = seen else { return rest(at: target, now: now) }
        // A picture asked for an earlier moment changes nothing.
        guard now >= before else { return Frame(shown: min(shown, target), turn: turn(now)) }
        seen = now
        if target != said {
            // How often the engine speaks. A long silence is a wait, not a pace.
            if target > said, let last = saidAt {
                between += (min(max(now - last, 0.02), 0.45) - between) * 0.25
            }
            said = target
            saidAt = now
        }
        let was = shown
        let step = min(max(now - before, 0), 0.25)
        if target <= shown {
            // A file copied again takes the copy back: the bar is never ahead of it.
            shown = target
            speed = 0
        } else if step > 0 {
            let follow = min(max(1.7 / between, Self.loosest), Self.closest)
            let gap = shown - target
            let pull = speed + follow * gap
            let fade = exp(-follow * step)
            shown = target + (gap + pull * step) * fade
            speed = max((speed - follow * pull * step) * fade, 0)
            if shown >= target - 1e-6 {
                shown = target
                speed = 0
            }
        }
        // Once, when the bar passes the middle with some way still to go.
        if !looped, was < 0.5, shown >= 0.5 {
            looped = true
            if target < 1 { loopStart = now }
        }
        return Frame(shown: shown, turn: turn(now))
    }

    /// The bar when it does not move (the window hidden, the app behind another): exactly
    /// what the engine said, and no loop for a middle passed unseen.
    func rest(at target: Double, now: Double) -> Frame {
        let target = min(max(target, 0), 1)
        shown = target
        speed = 0
        said = target
        saidAt = nil
        seen = now
        if target >= 0.5 { looped = true }
        return Frame(shown: shown, turn: turn(now))
    }

    private func turn(_ now: Double) -> Double {
        guard let start = loopStart else { return 0 }
        let turn = (now - start) / Self.loopTime
        if turn >= 1 {
            loopStart = nil
            return 0
        }
        return max(turn, 0)
    }

    /// How far round the loop the raven is, in radians, `turn` of the way through it: it
    /// leaves the bar slowly, goes round, and comes back to it slowly.
    static func angle(_ turn: Double) -> Double {
        let u = min(max(turn, 0), 1), ramp = 0.3
        func gathered(_ x: Double) -> Double { x * x * x - x * x * x * x / 2 }
        let done: Double
        if u < ramp {
            done = ramp * gathered(u / ramp)
        } else if u > 1 - ramp {
            done = 1 - ramp - ramp * gathered((1 - u) / ramp)
        } else {
            done = ramp / 2 + u - ramp
        }
        return done / (1 - ramp) * 2 * .pi
    }
}

/// The bar of a film: the films draw it with the same follow and the same loop as the
/// window does, on the film's own clock.
private struct BarFlightKey: EnvironmentKey {
    static let defaultValue: BarFlight? = nil
}

/// Where the bar's raven is, written by the bar at each picture for the screen that comes
/// next. Nothing is drawn again for it.
private struct RavenSpotKey: EnvironmentKey {
    static let defaultValue = RavenSpot()
}

extension EnvironmentValues {
    var barFlight: BarFlight? {
        get { self[BarFlightKey.self] }
        set { self[BarFlightKey.self] = newValue }
    }

    var ravenSpot: RavenSpot {
        get { self[RavenSpotKey.self] }
        set { self[RavenSpotKey.self] = newValue }
    }
}

/// The progress of a copy: the raven flies from the card to the drive, and the line it
/// leaves behind is what is done. Half way, it makes one loop: a path is not always a
/// straight line. The bar is the truth: it shows what the engine said, never more
/// (`BarFlight`), and nothing the raven does moves it or waits for it. Only its wings, its
/// roll and a small lift on each downstroke are its own (`RavenWings`): beats, then a
/// glide, the feather tips a moment late. `time` fixes that moment and `loop` how far
/// through its loop it is, for still pictures and films. Without `ends` the card and the
/// drive are left out.
///
/// It is drawn again sixty times a second, the line and the raven only, on a clock that
/// counts while it can be seen: the window in sight, the app in front. Otherwise, and
/// with Reduce Motion on, it is a still picture that follows the engine word by word.
struct RavenBar: View {
    var fraction: Double
    var time: Double? = nil
    /// How far through its loop the raven is, 0 to 1, when a still picture shows it.
    var loop: Double? = nil
    var ends = true
    @Held private var flight = BarFlight()
    @Held private var clock = FilmClock()
    @Held private var active = Pacing.inFront
    @Held private var visible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ravenSpot) private var spot
    @Environment(\.barFlight) private var filmed

    /// The loop goes over the bar: the room it needs, and no more.
    static let height: CGFloat = 78

    private var playing: Bool { time == nil && !reduceMotion && active && visible }

    var body: some View {
        let done = min(max(fraction, 0), 1)
        HStack(alignment: .bottom, spacing: 8) {
            // Twice the size they had: the card and the drive are what the bar joins.
            if ends {
                CardGlyph().frame(width: 34, height: 46)
            }
            GeometryReader { geo in
                let origin = geo.frame(in: .named(RootView.space)).origin
                if let time {
                    // A still picture; a film brings its own bar.
                    picture(filmed?.frame(target: done, now: time)
                                ?? BarFlight.Frame(shown: done, turn: loop ?? 0),
                            time: time, size: geo.size, origin: origin)
                } else if reduceMotion {
                    picture(BarFlight.Frame(shown: done, turn: 0), time: nil, size: geo.size, origin: origin)
                } else if playing {
                    TimelineView(.animation(minimumInterval: Pacing.interval)) { timeline in
                        let now = clock.time()
                        let _ = Pacing.mark(timeline.date)
                        picture(flight.frame(target: done, now: now), time: now, size: geo.size, origin: origin)
                    }
                } else {
                    // Not looked at: the wings stay as they were, the bar says what the
                    // engine says.
                    let now = clock.time()
                    picture(flight.rest(at: done, now: now), time: now, size: geo.size, origin: origin)
                }
            }
            .frame(height: Self.height)
            if ends {
                DriveGlyph(color: done >= 1 ? Theme.amber : Theme.teal, lit: done >= 1)
                    .frame(width: 60, height: 38).padding(.bottom, 3)
            }
        }
        .onAppear { if playing { clock.resume() } }
        .onChange(of: playing) { _, now in
            if now { clock.resume() } else { clock.pause() }
        }
        .background(WindowVisibility { visible = $0 })
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in active = true }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didResignActiveNotification)) { _ in active = Pacing.trial }
        .accessibilityElement()
        .accessibilityValue(Text("\(Int(done * 100)) %"))
    }

    /// One picture of the bar, and where its raven is in the window for the screen that
    /// comes next.
    private func picture(_ frame: BarFlight.Frame, time: Double?, size: CGSize, origin: CGPoint) -> BarPicture {
        let bar = BarPicture(shown: frame.shown, turn: frame.turn, time: time)
        let center = bar.pose(in: size).center
        let point = CGPoint(x: origin.x + center.x, y: origin.y + center.y)
        spot.point = point
        RavenSpot.lastSeen = point
        return bar
    }
}

/// One picture of a copy's bar: its line, the part that is done, and the raven at the end
/// of it, or `turn` of the way round a loop that stands on it: up and over, nose first,
/// and back on the bar where it left it. With no `time` the raven is still, its wings
/// straight out. The line and the raven are one drawing, so they move as one.
struct BarPicture: View {
    var shown: Double
    var turn: Double
    var time: Double?

    private static let unit: CGFloat = 52.0 / 560
    /// How far past its edges the picture may draw: a wing at the top of the loop.
    private static let bleed: CGFloat = 48

    var body: some View {
        Canvas { context, whole in
            var context = context
            context.translateBy(x: Self.bleed, y: Self.bleed)
            let size = CGSize(width: whole.width - 2 * Self.bleed, height: whole.height - 2 * Self.bleed)
            let y = size.height - 22            // the bar sits low: the loop goes over it
            let filled = max(6, size.width * min(max(shown, 0), 1))
            context.fill(Path(roundedRect: CGRect(x: 0, y: y - 3, width: size.width, height: 6),
                              cornerRadius: 3),
                         with: .color(Theme.panelRaised))
            context.fill(Path(roundedRect: CGRect(x: 0, y: y - 3, width: filled, height: 6),
                              cornerRadius: 3),
                         with: .color(Theme.amber))
            RavenRig.draw(pose(in: size), in: &context)
        }
        .padding(-Self.bleed)
        .allowsHitTesting(false)
    }

    /// The raven of this picture, in a bar of `size`.
    func pose(in size: CGSize) -> RavenPose {
        let x = size.width * min(max(shown, 0), 1)
        let spot = CGPoint(x: min(max(x + 12, 12), size.width), y: size.height - 22)
        let angle = BarFlight.angle(turn)
        let center = CGPoint(x: spot.x + BarFlight.loopWide * sin(angle),
                             y: spot.y - BarFlight.loopTall * (1 - cos(angle)))
        // Its head goes where it goes: to the right on the bar, all the way round in a loop.
        var round = atan2(BarFlight.loopTall * sin(angle), BarFlight.loopWide * cos(angle))
        if round < 0 { round += 2 * .pi }
        let heading = .pi / 2 - round
        // How much of a loop this is: nothing on the bar, all of it over the top. It comes
        // and goes slowly, so the roll and the lift of straight flight fade into it.
        let looping = pow(sin(.pi * min(max(turn, 0), 1)), 2)
        guard let time else {
            var still = RavenPose.flying(center, unit: Self.unit, heading: heading, time: 0)
            still.sweep = 1
            still.sweepTips = 1
            return still
        }
        // Leaning back into the loop; a slow roll from side to side otherwise.
        return .flying(CGPoint(x: center.x, y: center.y - 1.2 * RavenWings.lift(time) * (1 - looping)),
                       unit: Self.unit, heading: heading, time: time,
                       bank: RavenWings.roll(time) * (1 - looping) - 0.16 * looping)
    }
}

/// What is being read, drawn large, and the raven flying round it: nothing goes
/// anywhere yet, Muninn is looking. It flies a little faster on the way down and slower
/// on the way up, leans into the turns at both ends, beats and glides. `phase` between 0
/// and 1 draws one moment, for still pictures. Only the raven is drawn again, sixty times
/// a second, on a clock that counts while it can be seen: the window in sight, the app in
/// front. Never with Reduce Motion on.
struct RavenOrbit<Glyph: View>: View {
    var phase: Double? = nil
    var width: CGFloat
    var height: CGFloat
    @ViewBuilder var glyph: Glyph
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ravenStage) private var stage
    @Held private var clock = FilmClock()
    @Held private var active = Pacing.inFront
    @Held private var visible = true
    static var period: Double { OrbitPath.period }

    private var still: Bool { reduceMotion || stage?.reduceMotion == true }
    private var playing: Bool { phase == nil && !still && active && visible }
    private var size: CGSize { CGSize(width: width + 150, height: height + 84) }
    private var ellipse: OrbitPath.Ellipse {
        OrbitPath.ellipse(frame: CGRect(origin: .zero, size: size), glyph: CGSize(width: width, height: height))
    }

    var body: some View {
        let e = ellipse
        ZStack {
            // What does not move is drawn once.
            Ellipse().stroke(Theme.border, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 7]))
                .frame(width: e.rx * 2, height: e.ry * 2)
                .position(e.center)
            glyph.frame(width: width, height: height).position(e.center)
            if still {
                RavenFigure(pose: OrbitPath.pose(0.88, time: nil, e))
            } else if let phase {
                // A raven flying here from where it stood is drawn by the stage until it
                // arrives: then it is this one.
                if !(stage.map { $0.hidesOrbitRaven(at: $0.now()) } ?? false) {
                    RavenFigure(pose: OrbitPath.pose(phase, time: phase * Self.period, e))
                }
            } else if playing {
                TimelineView(.animation(minimumInterval: Pacing.interval)) { timeline in
                    let time = clock.time()
                    let _ = Pacing.mark(timeline.date)
                    if !(stage?.hidesOrbitRaven(at: CACurrentMediaTime()) ?? false) {
                        RavenFigure(pose: OrbitPath.pose((time / Self.period).truncatingRemainder(dividingBy: 1),
                                                         time: time, e))
                    }
                }
            } else {
                // Not looked at: it stays where it was.
                let time = clock.time()
                RavenFigure(pose: OrbitPath.pose((time / Self.period).truncatingRemainder(dividingBy: 1), time: time, e))
            }
        }
        .frame(width: size.width, height: size.height)
        .ravenOrbit(glyph: CGSize(width: width, height: height))
        .onAppear {
            if playing { clock.resume() }
            stage?.orbitClock = clock
        }
        .onChange(of: playing) { _, now in
            if now { clock.resume() } else { clock.pause() }
            stage?.orbitClock = clock
        }
        .background(WindowVisibility { visible = $0 })
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in active = true }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didResignActiveNotification)) { _ in active = Pacing.trial }
        .accessibilityHidden(true)
    }
}
