import AppKit
import QuartzCore
import SwiftUI

// ---- the welcome's film --------------------------------------------------------------

/// The picture of the welcome. The raven of the logo leaves the card, flies over to the
/// drive and lands on top of it, turns its head to you and blinks, then flies back into
/// the card, where it is the rune of the logo again, and rests there. Ten seconds, then
/// again; the last three hold the logo still, and its first and last pictures are the same.
///
/// It moves only while the window can be seen and the app is in front, and never with
/// Reduce Motion on: then it is one still picture, the raven half way. Shown again from
/// Settings, it starts from the beginning. `phase` between 0 and 1 draws one moment, for
/// still pictures: 0.35 is 3.5 seconds in, and 1 is the first picture again.
///
/// The drive's green light belongs to the picture only. It says nothing about real files.
struct WelcomeRavenFlight: View {
    var phase: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Held private var clock = FilmClock()
    @Held private var moving = false
    @Held private var active = NSApplication.shared.isActive
    @Held private var visible = true

    private var playing: Bool { phase == nil && !reduceMotion && active && visible }

    var body: some View {
        Group {
            if let phase {
                WelcomeScene(time: WelcomeFilm.length * phase)
            } else if reduceMotion {
                WelcomeScene(time: WelcomeFilm.stillTime, glow: false)
            } else {
                // Drawn again 60 times a second at most while the raven moves, and not at
                // all while it rests in the card.
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !moving)) { _ in
                    WelcomeScene(time: clock.time())
                }
            }
        }
        .background(WindowVisibility { visible = $0 })
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in active = true }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didResignActiveNotification)) { _ in active = false }
        .onChange(of: reduceMotion) { clock = FilmClock() }
        .task(id: playing) { await play() }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// While `playing`: the moving part to its end, one wait through the still part, then
    /// again from the start. Otherwise the film stops where it is, and goes on from there.
    private func play() async {
        guard playing else {
            clock.pause()
            moving = false
            return
        }
        clock.resume()
        while !Task.isCancelled {
            let now = clock.time()
            if now >= WelcomeFilm.length {
                clock.restart()
                continue
            }
            let resting = now >= WelcomeFilm.motionEnds
            moving = !resting
            let wake = (resting ? WelcomeFilm.length : WelcomeFilm.motionEnds) - now
            try? await Task.sleep(nanoseconds: UInt64(max(wake, 0.001) * 1_000_000_000))
        }
    }
}

enum WelcomeFilm {
    static let length = 10.0
    /// From here to the end the picture is the logo, still.
    static let motionEnds = 6.7
    /// With Reduce Motion on: the raven gliding over the top of its way.
    static let stillTime = 1.38
}

/// Seconds of the film shown so far. It counts on the Mac's monotonic clock, and only
/// while the film plays.
struct FilmClock {
    var shown = 0.0
    var since: CFTimeInterval?

    func time() -> Double { shown + (since.map { CACurrentMediaTime() - $0 } ?? 0) }
    mutating func pause() { shown = time(); since = nil }
    mutating func resume() { if since == nil { since = CACurrentMediaTime() } }
    mutating func restart() { shown = 0; since = CACurrentMediaTime() }
}

/// Tells whether the window that holds the picture can be seen: not hidden behind other
/// windows, not in the Dock.
struct WindowVisibility: NSViewRepresentable {
    var changed: (Bool) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ probe: Probe, context: Context) { probe.changed = changed }

    final class Probe: NSView {
        var changed: (Bool) -> Void = { _ in }
        private var watching: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let watching { NotificationCenter.default.removeObserver(watching) }
            watching = nil
            guard let window else { return }
            watching = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in self?.tell() }
            tell()
        }

        private func tell() {
            let seen = window?.occlusionState.contains(.visible) ?? false
            DispatchQueue.main.async { [weak self] in self?.changed(seen) }
        }

        deinit {
            if let watching { NotificationCenter.default.removeObserver(watching) }
        }
    }
}

// ---- one moment ------------------------------------------------------------------------

/// One moment of the film, `time` seconds in. The card and the drive are those of the
/// rest of the app (`CardGlyph`, `DriveGlyph`), where the welcome always had them.
struct WelcomeScene: View {
    var time: Double
    var glow = true

    var body: some View {
        GeometryReader { geo in
            let stage = WelcomeStage(geo.size)
            let pose = RavenPose(time, on: stage)
            let shine = glow ? pose.glow : 0
            let dots = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 7])
            let fade = 1 - 0.82 * pose.dim
            ZStack {
                // The way, dotted; the part already flown is lit.
                stage.way(to: 1).stroke(Theme.border.opacity(fade), style: dots)
                if pose.travel > 0.001 {
                    stage.way(to: pose.travel).stroke(Theme.amber.opacity(0.7 * fade), style: dots)
                }
                CardGlyph()
                    .frame(width: stage.card.width, height: stage.card.height)
                    .position(x: stage.card.midX, y: stage.card.midY)
                    .modifier(Glow(amount: shine))
                DriveGlyph()
                    .frame(width: stage.drive.width, height: stage.drive.height)
                    .position(x: stage.drive.midX, y: stage.drive.midY)
                if pose.warm > 0 {
                    DriveGlyph(color: Theme.amber, lit: true)
                        .frame(width: stage.drive.width, height: stage.drive.height)
                        .position(x: stage.drive.midX, y: stage.drive.midY)
                        .opacity(pose.warm)
                }
                if pose.ripple > 0, pose.ripple < 1 {
                    let radius = stage.lightRadius + 22 * pose.ripple
                    Circle()
                        .stroke(Theme.green.opacity(0.85 * sin(.pi * pose.ripple)), lineWidth: 1.6)
                        .frame(width: radius * 2, height: radius * 2)
                        .position(stage.light)
                }
                Canvas { context, _ in
                    var context = context
                    context.translateBy(x: WelcomeStage.bleed, y: WelcomeStage.bleed)
                    RavenRig.draw(pose, in: &context)
                }
                .frame(width: geo.size.width + 2 * WelcomeStage.bleed,
                       height: geo.size.height + 2 * WelcomeStage.bleed)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .modifier(Glow(amount: shine))
            }
        }
    }
}

/// The amber glow around the card and the rune, only while there is one.
private struct Glow: ViewModifier {
    var amount: Double

    @ViewBuilder func body(content: Content) -> some View {
        if amount > 0.001 {
            content.shadow(color: Theme.amber.opacity(0.8 * min(amount, 1)), radius: 7)
        } else {
            content
        }
    }
}

/// Where things are in the welcome's picture (420 × 128 points): the card and the drive
/// where the welcome always had them, the middle of the rune in the card, and the arc from
/// there to the raven's place on top of the drive.
struct WelcomeStage {
    /// How far outside its frame the raven may be drawn: over the arc, its wings need room.
    static let bleed: CGFloat = 48

    let card: CGRect
    let drive: CGRect
    /// The middle of the rune in the card.
    let seal: CGPoint
    /// The raven's middle when it stands on the drive: its feet on the drive's top edge,
    /// either side of the drive's middle.
    let perch: CGPoint
    /// The control point of the arc.
    let crest: CGPoint
    /// Points per unit of the 1024 drawing of the icon.
    let unit: CGFloat
    /// The drive's light, and its size.
    let light: CGPoint
    let lightRadius: CGFloat

    init(_ size: CGSize) {
        let w = size.width, h = size.height
        let cardH = h * 0.86, cardW = cardH * 580 / 780
        card = CGRect(x: w * 0.06, y: h - cardH - 2, width: cardW, height: cardH)
        let driveW = min(w * 0.3, 132), driveH = driveW * 0.62
        drive = CGRect(x: w * 0.94 - driveW, y: h - driveH - 2, width: driveW, height: driveH)
        seal = CGPoint(x: card.midX, y: card.minY + cardH * 0.626)
        // The raven of the logo is drawn 0.72 of the card's height wide (as RavenShape is).
        unit = cardH * 0.72 / 560
        // The toes rest on the outer edge of the drive's line, a little into it.
        perch = CGPoint(x: drive.midX - RavenRig.feetMiddle * unit,
                        y: drive.minY + 0.4 - RavenRig.feetDepth * unit)
        crest = CGPoint(x: (seal.x + perch.x) / 2, y: -h * 0.42)
        let line = max(1.2, driveH * 0.045)          // as DriveGlyph draws it
        light = CGPoint(x: drive.minX + line / 2 + driveW * 0.82, y: drive.minY + line / 2 + driveH * 0.84)
        lightRadius = driveH * 0.065
    }

    /// The point of the arc `u` of the way from the card (0) to the drive (1).
    func point(_ u: Double) -> CGPoint {
        let v = 1 - u
        return CGPoint(x: v * v * seal.x + 2 * u * v * crest.x + u * u * perch.x,
                       y: v * v * seal.y + 2 * u * v * crest.y + u * u * perch.y)
    }

    /// The direction of the arc at `u`, from the card toward the drive.
    func slope(_ u: Double) -> CGPoint {
        CGPoint(x: 2 * (1 - u) * (crest.x - seal.x) + 2 * u * (perch.x - crest.x),
                y: 2 * (1 - u) * (crest.y - seal.y) + 2 * u * (perch.y - crest.y))
    }

    /// The arc from the card to `u` of the way. Its dots fall on those of the whole arc.
    func way(to u: Double) -> Path {
        Path { path in
            path.move(to: seal)
            path.addQuadCurve(to: point(u), control: CGPoint(x: seal.x + (crest.x - seal.x) * u,
                                                            y: seal.y + (crest.y - seal.y) * u))
        }
    }
}

// ---- the timing ------------------------------------------------------------------------

/// How the raven holds itself at one moment of the film, and where it is. Every value is
/// a function of the time alone, so any moment can be drawn on its own, and from 6.7
/// seconds on every value is that of the first picture.
struct RavenPose {
    /// 0 in the card, 1 on the drive.
    var travel = 0.0
    var center = CGPoint.zero
    /// Points per unit of the drawing: a little larger half way, nearer to you.
    var size: CGFloat = 1
    /// Which way the head points, in radians: 0 up, clockwise.
    var heading = 0.0
    /// Leaning into the curve: the wing on the outside of the turn looks longer.
    var bank = 0.0
    /// The wings, from the pose of the logo (0) to swept back (1), turned at the shoulder as
    /// `Raven.moved` does; `sweepTips` is the same a moment earlier, for the feather tips.
    var sweep = 0.0
    var sweepTips = 0.0
    /// 0 seen from above, the flat rune; 1 seen from the side, standing.
    var profile = 0.0
    /// The wings laid along the back.
    var fold = 0.0
    /// The tail spread, to brake.
    var fan = 0.0
    /// The legs out.
    var legs = 0.0
    /// The feet held on the drive's edge while the body moves.
    var perched = 0.0
    /// How far the body sinks on its legs, in units of the drawing.
    var dip = 0.0
    /// The head turned toward you (0 in profile, 1 turned), tilted (radians), the eyes open
    /// (1) or shut (0), and looking toward the card.
    var look = 0.0
    var tilt = 0.0
    var blink = 1.0
    var gaze = 0.0
    /// The picture around the raven: the amber glow, the drive in amber with its green
    /// light, the light's ripple, and the dotted way dimmed.
    var glow = 0.0
    var warm = 0.0
    var ripple = 0.0
    var dim = 0.0
    /// Asleep: the head, turned to you, sunk into the shoulders and tucked behind the near
    /// wing (0 awake, 1 tucked). The feathers fluffed out, a little rounder (0 to 1).
    var tuck = 0.0
    var fluff = 0.0

    /// The rune of the logo, still in the card.
    var isLogo: Bool {
        travel == 0 && heading == 0 && sweep == 0 && sweepTips == 0 && profile == 0 && fan == 0
            && legs == 0 && dip == 0 && tuck == 0 && fluff == 0
    }
}

/// The welcome's own timing. Kept apart from the pose itself, so any other picture can
/// make a pose of its own (`RavenPose()` is the rune, still).
extension RavenPose {
    init(_ time: Double, on stage: WelcomeStage) {
        self.init()
        // Once the motion is over, the pose is the first one exactly, not a value a hair
        // away from it: the last picture and the first are the same picture.
        let t = time >= WelcomeFilm.motionEnds ? 0 : max(time, 0)
        func e(_ start: Double, _ length: Double) -> Double { Self.ease((t - start) / length) }

        // 0 to 0.5: the rune in the card, one glow. 0.5: the wings open. 0.67 to 2.53: the
        // flight out. 2.53 to 4.33: on the drive. 4.33 to 5.86: the flight back. Then the
        // rune again, and from 6.7 still.
        travel = Self.travel(t)
        heading = Self.heading(t, stage)
        let turning = (Self.heading(t + 1.0 / 60, stage) - Self.heading(t - 1.0 / 60, stage)) * 30
        bank = min(max(0.1 * turning, -0.18), 0.18) * Self.flying(t)
        sweep = Self.sweep(t)
        sweepTips = Self.sweep(t - 0.05)

        profile = e(2.01, 0.49) - e(4.29, 0.40)
        fold = e(2.46, 0.38) - e(4.13, 0.24)
        fan = e(1.95, 0.30) - e(2.55, 0.30) + 0.6 * (e(4.28, 0.18) - e(4.55, 0.30))
        legs = e(2.30, 0.20) - e(4.36, 0.16)
        perched = (t >= 2.53 ? 1 : 0) - e(4.33, 0.08)
        // Landing: a short dip and back, the feet staying put. Leaving: a crouch, then the
        // push.
        dip = 19 * sin(.pi * e(2.52, 0.27)) + 34 * (e(4.05, 0.15) - e(4.21, 0.14))

        look = e(3.04, 0.27) - e(3.94, 0.21)
        tilt = 0.31 * (e(3.37, 0.18) - e(3.82, 0.17)) - 0.12 * sin(.pi * e(2.70, 0.32))
        blink = 1 - 0.92 * sin(.pi * e(3.61, 0.15))
        gaze = e(3.90, 0.16) - e(4.40, 0.20)

        glow = e(0, 0.32) - e(0.35, 0.43) + e(5.56, 0.38) - e(6.0, 0.64)
        warm = e(2.48, 0.24) - e(6.0, 0.70)
        ripple = e(2.49, 0.64)
        dim = e(2.24, 0.34) - e(4.24, 0.38)

        size = stage.unit * (1 + 0.1 * sin(.pi * travel))
        let spot = stage.point(travel)
        center = CGPoint(x: spot.x, y: spot.y + dip * stage.unit)
    }

    static func ease(_ x: Double) -> Double {
        let u = min(max(x, 0), 1)
        return u * u * (3 - 2 * u)
    }

    static func travel(_ t: Double) -> Double {
        ease((t - 0.67) / 1.86) - ease((t - 4.33) / 1.53)
    }

    /// The head follows the arc in flight, and is up at both ends: up before landing, and
    /// up again before it is the rune in the card.
    static func heading(_ t: Double, _ stage: WelcomeStage) -> Double {
        func e(_ start: Double, _ length: Double) -> Double { ease((t - start) / length) }
        let d = stage.slope(travel(t))
        let bend = atan2(d.x, -d.y)
        return bend * e(0.61, 0.35) * (1 - e(1.84, 0.36))
            + (bend - .pi) * e(4.29, 0.45) * (1 - e(5.41, 0.45))
    }

    /// 1 while the wings beat.
    static func flying(_ t: Double) -> Double {
        func e(_ start: Double, _ length: Double) -> Double { ease((t - start) / length) }
        return e(0.50, 0.28) - e(2.08, 0.31) + e(4.25, 0.29) - e(5.47, 0.37)
    }

    /// Short beats, a glide over the top of the arc, then the wings forward to brake.
    static func sweep(_ t: Double) -> Double {
        func e(_ start: Double, _ length: Double) -> Double { ease((t - start) / length) }
        let beat = 0.35 + 0.77 * pow(sin((t - 0.57) * 9.3 + 0.35 * sin(5 * t)), 2)
        let glide = e(1.17, 0.23) - e(1.60, 0.19) + e(4.74, 0.22) - e(5.18, 0.21)
        let held = beat + (0.66 + 0.04 * sin(7 * t) - beat) * glide
        return held * flying(t)
    }
}

// ---- the raven, part by part -----------------------------------------------------------

/// The raven in parts: head, body, tail, two wings, legs, eyes. Units are those of the
/// 1024 drawing of the icon, with (0, 0) at the middle of the rune and y down.
///
/// Seen from above, each part is cut from the outline of the logo (`Raven.outline`): drawn
/// together they are the rune, line for line. Seen from the side, the bird stands facing
/// the card, and each part has the same number of curves as from above, so that one turns
/// into the other point by point, around the joint the part hangs from. The wings are the
/// logo's own wings all the way: raised, then folded along the back.
enum RavenRig {
    /// A closed outline: its first point, then three points (two controls and an end) for
    /// each curve.
    typealias Outline = [CGPoint]

    /// Where the feet stand, seen from the side: this far below the raven's middle, and
    /// this far to its right, between the two feet.
    static let feetDepth: CGFloat = 148
    static let feetMiddle: CGFloat = -12

    // ---- seen from above: the logo, cut along its own landmarks ----

    private static let steps = Raven.outline

    private static func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - 512, y: p.y - 610) }

    /// Where step `i` of the logo's outline ends.
    private static func end(_ i: Int) -> CGPoint {
        switch steps[i] {
        case .move(let p), .line(let p), .curve(_, _, let p): return local(p)
        case .close: return end(0)
        }
    }

    /// Step `i` as one curve (a line too).
    private static func curve(_ i: Int) -> [CGPoint] {
        switch steps[i] {
        case .curve(let a, let b, let p): return [local(a), local(b), local(p)]
        case .line(let p): return straight(end(i - 1), local(p))
        default: return []
        }
    }

    private static func straight(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
        [mix(a, b, 1.0 / 3), mix(a, b, 2.0 / 3), b]
    }

    /// A seam between two parts, bowed by `bow` into the part that covers it.
    private static func seam(_ a: CGPoint, _ b: CGPoint, _ bow: CGVector) -> [CGPoint] {
        [CGPoint(x: a.x + bow.dx, y: a.y + bow.dy), CGPoint(x: b.x + bow.dx, y: b.y + bow.dy), b]
    }

    // The landmarks of the logo, by the step of its outline that ends there. Its left side
    // runs down from the crown (0) to the tail's tip (15); its right side mirrors it back up.
    private static let crown = 0, neckLeft = 3, shoulderLeft = 4, wingLeftEnd = 12,
                       hipLeft = 13, hipRight = 17, wingRightStart = 18, shoulderRight = 26,
                       neckRight = 27

    static let topHead: Outline =
        [end(crown)] + curve(1) + curve(2) + curve(3)
        + seam(end(neckLeft), end(neckRight), CGVector(dx: 0, dy: 30))
        + curve(28) + curve(29) + curve(30)

    static let topBody: Outline =
        [end(neckLeft)] + curve(4) + straight(end(shoulderLeft), end(wingLeftEnd)) + curve(13)
        + seam(end(hipLeft), end(hipRight), CGVector(dx: 0, dy: 25))
        + curve(18) + straight(end(wingRightStart), end(shoulderRight)) + curve(27)
        + seam(end(neckRight), end(neckLeft), CGVector(dx: 0, dy: -25))

    static let topTail: Outline =
        [end(hipLeft)] + curve(14) + curve(15) + curve(16) + curve(17)
        + seam(end(hipRight), end(hipLeft), CGVector(dx: 0, dy: -25))

    /// The wing on the left of the rune: from the side, the far wing, behind the body.
    static let topFarWing: Outline =
        [end(shoulderLeft)] + (5...12).flatMap(curve)
        + seam(end(wingLeftEnd), end(shoulderLeft), CGVector(dx: 20, dy: 0))

    /// The wing on the right: from the side, the near wing, over the body.
    static let topNearWing: Outline =
        [end(wingRightStart)] + (19...26).flatMap(curve)
        + seam(end(shoulderRight), end(wingRightStart), CGVector(dx: -20, dy: 0))

    // ---- seen from the side, standing, facing the card ----

    /// The body: an egg leaning forward, from the throat round the breast and belly to
    /// under the tail, then up the rump, the back and the nape. Same landmarks as above.
    static let sideBody: Outline = ellipse(center: CGPoint(x: 10, y: 10), a: 112, b: 72, tilt: 36,
                                           at: [160, 125, 85, 40, -35, -80, -125, -160, -200])

    /// The head: the long beak, the chin and throat, into the breast; up the nape, over the
    /// crown, down the forehead to the beak again.
    static let sideHead: Outline = [
        CGPoint(x: -242, y: -102),                                                  // beak tip
        CGPoint(x: -220, y: -98), CGPoint(x: -184, y: -104), CGPoint(x: -150, y: -104), // lower mandible
        CGPoint(x: -142, y: -92), CGPoint(x: -134, y: -76), CGPoint(x: -124, y: -64),   // chin
        CGPoint(x: -112, y: -46), CGPoint(x: -98, y: -32), CGPoint(x: -80, y: -24),     // throat
        CGPoint(x: -60, y: -18), CGPoint(x: -30, y: -40), CGPoint(x: -24, y: -70),      // inside the body
        CGPoint(x: -22, y: -96), CGPoint(x: -30, y: -122), CGPoint(x: -46, y: -146),    // thick nape
        CGPoint(x: -62, y: -172), CGPoint(x: -112, y: -184), CGPoint(x: -150, y: -156), // flat crown
        CGPoint(x: -186, y: -152), CGPoint(x: -222, y: -130), CGPoint(x: -242, y: -102), // heavy culmen
    ]

    /// The tail: from under it out to its tip, back along its top to the rump.
    static let sideTail: Outline = [
        CGPoint(x: 60, y: 90),
        CGPoint(x: 120, y: 104), CGPoint(x: 184, y: 118), CGPoint(x: 236, y: 122),
    ] + straight(CGPoint(x: 236, y: 122), CGPoint(x: 256, y: 110))
      + straight(CGPoint(x: 256, y: 110), CGPoint(x: 240, y: 96)) + [
        CGPoint(x: 196, y: 84), CGPoint(x: 140, y: 58), CGPoint(x: 100, y: 30),
        CGPoint(x: 82, y: 46), CGPoint(x: 70, y: 70), CGPoint(x: 60, y: 90),
    ]

    /// The middle of the skull, its size, and the eyes on it (x, y from the middle, and how
    /// far toward you: the near eye +, the far eye −).
    static let skull = CGPoint(x: -96, y: -128)
    static let skullRadius: CGFloat = 54
    static let eyeRadius: CGFloat = 11
    private static let eye = (x: -30.0, y: -8.0, depth: 38.0)
    /// The beak's width at its base, either side of the middle.
    private static let beakWidth = 23.0
    /// How far the beak's tip dips seen from the front, for each unit of its length, so
    /// from the front it hangs a little below its base, as a raven's does.
    private static let beakDip = 0.18
    /// How much darker than the amber the beak is once the head is turned to you: a
    /// little, so it stays part of the face.
    private static let beakShade = 0.6

    /// The beak as a solid, cut across into slices from its base (the face) to its tip:
    /// where each slice is along the head, its top on the culmen and its bottom on the
    /// lower mandible, exactly as the head's outline has them, and its width either side of
    /// the middle, narrowing to the tip.
    private static let beakSlices: [(x: Double, top: Double, bottom: Double, width: Double)] = {
        func sampled(_ q: [CGPoint]) -> [CGPoint] {
            (0...240).map { i in
                let t = Double(i) / 240, u = 1 - t
                let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                return CGPoint(x: a * q[0].x + b * q[1].x + c * q[2].x + d * q[3].x,
                               y: a * q[0].y + b * q[1].y + c * q[2].y + d * q[3].y)
            }
        }
        // Both run along x one way only, so each has one height at each x.
        let culmen = sampled([sideHead[18], sideHead[19], sideHead[20], sideHead[21]])
        let mandible = sampled([sideHead[0], sideHead[1], sideHead[2], sideHead[3]])
        func height(_ curve: [CGPoint], at x: Double) -> Double {
            for (p, q) in zip(curve, curve.dropFirst()) where (p.x - x) * (q.x - x) <= 0 && p.x != q.x {
                return p.y + (q.y - p.y) * (x - p.x) / (q.x - p.x)
            }
            return abs(curve[0].x - x) < abs(curve[curve.count - 1].x - x) ? curve[0].y : curve[curve.count - 1].y
        }
        let base = sideHead[3].x, tip = sideHead[0].x, count = 40
        return (0..<count).map { k in
            let s = Double(k) / Double(count - 1)
            let x = base + (tip - base) * s
            return (x, height(culmen, at: x), height(mandible, at: x), beakWidth * pow(1 - s, 0.7))
        }
    }()

    /// A slice of the beak seen from its tip: points round it, each how far to the side
    /// (its width 1) and how far down it (0 its top, 1 its bottom). Rounded at the top,
    /// broadest a little below it, narrowing to a flat bottom, so from the front the beak
    /// is broad where it meets the face and tapers down to its tip.
    private static let beakSection: [(side: Double, down: Double)] = {
        func width(_ t: Double) -> Double {
            t <= 0.2 ? pow(t / 0.2, 0.4) : 1 - 0.62 * pow((t - 0.2) / 0.8, 1.5)
        }
        let downs = [0.005, 0.02, 0.05, 0.1, 0.2, 0.35, 0.5, 0.65, 0.8, 1]
        return [(0, 0)] + downs.flatMap { t in [(width(t), t), (-width(t), t)] }
    }()
    /// How far the head settles into the shoulders, down and back, once turned to you.
    private static let settle = CGVector(dx: 6, dy: 14)

    /// The neck, so the head stays on the body: the throat from under the head into the
    /// chest, then the nape from the back up to the back of the head. In order: the
    /// throat's top, its two controls, the chest; the back, two controls, the nape's top.
    /// The first two and the last two go with the head, the rest stay with the body.
    ///
    /// `neckPlain` is the head's own throat and nape, as the outline has them.
    /// `neckProfile`, once the raven stands: the same, with the throat running smoothly
    /// into the chest and the nape into the back, where they met at a corner.
    /// `neckFront`, the head turned to you: the throat from the side of the skull, full,
    /// into the chest; the nape from the other side down into the back.
    private static let neckPlain: [CGPoint] = [
        sideHead[6], sideHead[7], sideHead[8], sideHead[9],         // chin, throat
        sideHead[12], sideHead[13], sideHead[14], sideHead[15],     // nape
    ]
    // Where the neck meets the body, on the body's outline, and which way that runs there:
    // the chest down toward the belly, the back toward the tail.
    private static let chestHigh = CGPoint(x: -88.5, y: -10.5), chestHighDown = CGVector(dx: 0.2, dy: 0.98)
    private static let chestLow = CGPoint(x: -80.6, y: 12.3), chestLowDown = CGVector(dx: 0.43, dy: 0.9)
    private static let back = CGPoint(x: 1.4, y: -73.3), backOn = CGVector(dx: 0.96, dy: 0.27)
    private static let neckProfile: [CGPoint] = [
        sideHead[6], sideHead[7],
        CGPoint(x: chestHigh.x - 15 * chestHighDown.dx, y: chestHigh.y - 15 * chestHighDown.dy), chestHigh,
        back, CGPoint(x: back.x - 18 * backOn.dx, y: back.y - 18 * backOn.dy),
        sideHead[14], sideHead[15],
    ]
    private static let neckFront: [CGPoint] = {
        func onSkull(_ degrees: Double) -> CGPoint {
            CGPoint(x: skull.x + Double(skullRadius) * cos(degrees * .pi / 180),
                    y: skull.y + Double(skullRadius) * sin(degrees * .pi / 180))
        }
        // Each side leaves the skull along it, and meets the body along it.
        let throat = onSkull(160), nape = onSkull(-20)
        return [throat, CGPoint(x: throat.x + 11.9, y: throat.y + 32.9),
                CGPoint(x: chestLow.x - 35 * chestLowDown.dx, y: chestLow.y - 35 * chestLowDown.dy), chestLow,
                back, CGPoint(x: back.x - 18 * backOn.dx, y: back.y - 18 * backOn.dy),
                CGPoint(x: nape.x + 6.8, y: nape.y + 18.8), nape]
    }()
    /// The gap of the background around the parts in front of the far wing.
    private static let gapWidth: CGFloat = 16

    // ---- the joints: points of the body that the other parts hang from ----

    private struct Joints {
        var neck, nearShoulder, farShoulder, rump, hipFront, hipBack: CGPoint
        var all: [CGPoint] { [neck, nearShoulder, farShoulder, rump, hipFront, hipBack] }
        init(_ p: [CGPoint]) {
            (neck, nearShoulder, farShoulder, rump, hipFront, hipBack) = (p[0], p[1], p[2], p[3], p[4], p[5])
        }
    }

    private static let bodyMiddle = (top: CGPoint(x: 0, y: 0), side: CGPoint(x: 10, y: 10))
    private static let topJoints = Joints([
        CGPoint(x: 0, y: -90), CGPoint(x: 22, y: 22), CGPoint(x: -22, y: 22),   // the shoulders of `Raven.moved`
        CGPoint(x: 0, y: 100), CGPoint(x: -8, y: 40), CGPoint(x: 8, y: 40),
    ])
    private static let sideJoints = Joints([
        CGPoint(x: -70, y: -50), CGPoint(x: -4, y: -54), CGPoint(x: -16, y: -60),
        CGPoint(x: 98, y: 52), CGPoint(x: -26, y: 62), CGPoint(x: 2, y: 66),
    ])
    /// The feet on the drive, seen from the side.
    private static let feet = [CGPoint(x: -30, y: feetDepth), CGPoint(x: 6, y: feetDepth)]

    // How far each part turns, from above to the side: measured on its own landmarks.
    private static let bodyTurn = turn(topJoints.neck, around: bodyMiddle.top,
                                       to: sideJoints.neck, around: bodyMiddle.side)
    private static let headTurn = turn(end(crown), around: topJoints.neck,
                                       to: sideHead[0], around: sideJoints.neck)
    private static let tailTurn = turn(end(15), around: topJoints.rump,
                                       to: CGPoint(x: 256, y: 110), around: sideJoints.rump)

    /// A wing: which way it points from above (from its shoulder to its middle feather tip),
    /// raised (wings up, as a bird about to land holds them, the far one a little smaller),
    /// and folded (along the back, longer than wide).
    private struct Wing {
        let shoulder: CGPoint
        let along: Double           // which way it points from above
        let raised: Double          // which way it points raised
        let raisedSize: Double
        let folded: Double          // which way it points folded
        let foldedLength: Double
        let foldedWidth: Double
    }

    private static let nearWing = Wing(
        shoulder: topJoints.nearShoulder, along: direction(topJoints.nearShoulder, end(22)),
        raised: -56 * .pi / 180, raisedSize: 1, folded: 30 * .pi / 180, foldedLength: 0.95, foldedWidth: 0.78)
    private static let farWing = Wing(
        shoulder: topJoints.farShoulder, along: direction(topJoints.farShoulder, end(8)),
        raised: -66 * .pi / 180, raisedSize: 0.9, folded: 26 * .pi / 180, foldedLength: 0.88, foldedWidth: 0.6)

    /// The one darker feather, low on the folded near wing. Drawn along the wing seen from
    /// above (distance from the shoulder, and across), so it folds with it.
    static let accent: Outline = {
        let w = nearWing, ux = cos(w.along), uy = sin(w.along)
        func at(_ a: Double, _ c: Double) -> CGPoint {
            CGPoint(x: w.shoulder.x + a * ux - c * uy, y: w.shoulder.y + a * uy + c * ux)
        }
        return [at(20, 40), at(90, 50), at(180, 40), at(236, 22),
                at(180, 52), at(90, 66), at(20, 48)]
    }()
    static let accentColor = Color(hex: 0xC5823E)

    /// The colours of a raven: Muninn has the amber of the logo; Huginn, who shows up when two
    /// checked copies are made, a lighter honey gold.
    struct Tint: Equatable {
        /// The body, and the darker accent of the folded wing and the beak, as 0xRRGGBB.
        var body: UInt32
        var accent: UInt32

        static let muninn = Tint(body: 0xF1B26A, accent: 0xC5823E)
        static let huginn = Tint(body: 0xF8D594, accent: 0xD5A257)

        var bodyColor: Color { Color(hex: body) }
        var accentColor: Color { Color(hex: accent) }

        /// The body's colour, `k` of the way to the darker accent.
        func darker(_ k: Double) -> Color {
            func channel(_ shift: UInt32) -> Double {
                let a = Double((body >> shift) & 0xFF), b = Double((accent >> shift) & 0xFF)
                return (a + (b - a) * k) / 255
            }
            return Color(.sRGB, red: channel(16), green: channel(8), blue: channel(0), opacity: 1)
        }
    }

    // ---- one pose ----

    /// Draws the raven of `pose` in the picture's points.
    static func draw(_ pose: RavenPose, in context: inout GraphicsContext, tint: Tint = .muninn) {
        let amber = GraphicsContext.Shading.color(tint == .muninn ? Theme.amber : tint.bodyColor)
        let place = Placement(pose)
        if pose.isLogo {
            context.fill(logo(place), with: amber)
            return
        }
        let w = pose.profile

        // The body, and the joints that move with it.
        let body = blend(topBody + topJoints.all, around: bodyMiddle.top,
                         sideBody + sideJoints.all, around: bodyMiddle.side,
                         turn: bodyTurn, w, at: mix(bodyMiddle.top, bodyMiddle.side, w))
        let joints = Joints(Array(body.suffix(6)))
        var bodyOutline = Outline(body.prefix(topBody.count))
        // Fluffed out: the body a little rounder round its middle.
        if pose.fluff > 0.001 {
            let middle = mix(bodyMiddle.top, bodyMiddle.side, w), k = 1 + 0.07 * pose.fluff
            bodyOutline = bodyOutline.map { CGPoint(x: middle.x + ($0.x - middle.x) * k,
                                                    y: middle.y + ($0.y - middle.y) * k) }
        }

        // The legs, behind the body: they hang from the hips, and once on the drive the
        // feet stay on its edge while the body sinks and rises.
        if pose.legs > 0.001 {
            let style = StrokeStyle(lineWidth: 12 * place.size, lineCap: .round, lineJoin: .round)
            for (hip, (sideHip, foot)) in zip([joints.hipFront, joints.hipBack],
                                              zip([sideJoints.hipFront, sideJoints.hipBack], feet)) {
                let hanging = CGPoint(x: hip.x + (foot.x - sideHip.x) * pose.legs,
                                      y: hip.y + (foot.y - sideHip.y) * pose.legs)
                let held = CGPoint(x: foot.x, y: foot.y - pose.dip)
                let toe = mix(hanging, held, pose.perched)
                var leg = Path()
                leg.move(to: place[hip])
                leg.addLine(to: place[toe])
                leg.move(to: place[CGPoint(x: toe.x - 24 * pose.legs, y: toe.y)])
                leg.addLine(to: place[CGPoint(x: toe.x + 11 * pose.legs, y: toe.y)])
                context.stroke(leg, with: amber, style: style)
            }
        }

        let tail = blend(fanned(topTail, pose.fan), around: topJoints.rump,
                         lifted(sideTail, pose), around: sideJoints.rump,
                         turn: tailTurn, w, at: joints.rump)
        let side = sideView(pose)
        let topEyes = [CGPoint(x: -6, y: -150), CGPoint(x: 6, y: -150)]
        let head = blend(topHead + topEyes, around: topJoints.neck,
                         side.head + side.eyes.map(\.center), around: sideJoints.neck,
                         turn: headTurn, w, at: joints.neck)
        // Filled one by one: the parts do not all wind the same way.
        var front = [place.path(tail), place.path(bodyOutline), place.path(Outline(head.prefix(topHead.count)))]
        if let skull = side.skull { front.append(place.circle(skull.center, skull.radius)) }
        if let neck = side.neck { front.append(place.path(neck)) }
        // The beak, once it is drawn on its own: filled after the eyes, in its own colour.
        let beak = side.beak.map { (path: place.path($0.outline), shade: $0.shade) }

        // The far wing, behind. Seen from the side, a thin gap of the background parts it
        // from the body and the head in front, so a wing crossing behind the head never
        // swallows it. From above there is no gap: the parts are the rune, one shape.
        let far = wing(topFarWing, farWing, pose, at: joints.farShoulder)
        let gap = gapWidth * place.size * RavenPose.ease(w / 0.3)
        if gap > 0.05 {
            context.drawLayer { layer in
                layer.fill(place.path(far), with: amber)
                layer.blendMode = .destinationOut
                for part in front + (beak.map { [$0.path] } ?? []) {
                    layer.stroke(part, with: .color(.black), lineWidth: gap)
                }
            }
        } else {
            context.fill(place.path(far), with: amber)
        }

        // The tail, the body and the head in front of it.
        for part in front { context.fill(part, with: amber) }

        // Tucked in, the beak goes under the near wing.
        let tucked = pose.tuck > 0.5
        if tucked, let beak { context.fill(beak.path, with: .color(tint.darker(beak.shade))) }

        let near = wing(topNearWing, nearWing, pose, at: joints.nearShoulder)
        context.fill(place.path(near), with: amber)
        if pose.fold > 0.001 {
            let feather = wing(accent, nearWing, pose, at: joints.nearShoulder)
            context.fill(place.path(feather),
                         with: .color((tint == .muninn ? accentColor : tint.accentColor).opacity(pose.fold)))
        }

        // The eyes come with the side of the head; the far one shows once the head turns.
        let appear = RavenPose.ease((w - 0.55) / 0.4)
        if appear > 0.001 {
            let dark = GraphicsContext.Shading.color(Theme.background)
            for (eye, center) in zip(side.eyes, head.suffix(2)) where eye.width > 0.01 {
                context.fill(place.ellipse(center, eyeRadius * eye.width * appear,
                                           eyeRadius * pose.blink * appear, turn: pose.tilt),
                             with: dark)
            }
        }
        // The beak, once the head turns toward you: one shape in front of the face, a
        // little darker, so it can be seen there.
        if !tucked, let beak { context.fill(beak.path, with: .color(tint.darker(beak.shade))) }
    }

    // ---- the side of the head ----

    private struct SideView {
        var head: Outline
        var eyes: [(center: CGPoint, width: Double)]
        var skull: (center: CGPoint, radius: CGFloat)?
        var beak: (outline: Outline, shade: Double)?
        var neck: Outline?
    }

    /// The head seen from the side, turned `look` of the way toward you (all the way: the
    /// face to the front) and tilted: the beak shortens toward you, the near eye moves
    /// across the face and the far eye comes round from behind the beak, both whole once
    /// the face is to the front. It settles a little into the shoulders as it turns; the
    /// neck's base stays with the body, and the neck part fills between them. Once it
    /// turns, the beak is its own shape: the outline of the head closes across its base,
    /// inside it, so only the one beak is ever seen.
    private static func sideView(_ pose: RavenPose) -> SideView {
        let yaw = pose.look * .pi / 2
        let cy = cos(yaw), sy = sin(yaw)
        let ct = cos(pose.tilt), st = sin(pose.tilt)
        let c = skull, r = Double(skullRadius)
        // The head settles into the shoulders as it turns.
        let down = CGVector(dx: settle.dx * pose.look, dy: settle.dy * pose.look)
        // 1 on the head, 0 down the neck.
        func headness(_ y: Double) -> Double { 1 - RavenPose.ease((y - c.y - 0.2 * r) / (0.9 * r)) }
        // The beak shortens a little later than the skull turns, as it would coming
        // toward you, so it still shows well while the far eye comes into view.
        let beakCos = pow(cy, 0.6)
        func turned(_ p: CGPoint, depth: Double = 0, whole: Bool = false) -> CGPoint {
            var x = p.x - c.x
            let y = p.y - c.y
            let k = whole ? 1 : headness(p.y)
            let ahead = RavenPose.ease((-x - 0.8 * r) / (0.8 * r))
            x += (x * (cy + (beakCos - cy) * ahead) + depth * sy - x) * k
            let ck = whole ? ct : cos(pose.tilt * k), sk = whole ? st : sin(pose.tilt * k)
            return CGPoint(x: c.x + x * ck - y * sk + down.dx * k, y: c.y + x * sk + y * ck + down.dy * k)
        }
        // A point of the skull seen from the front, on the skull as large as it is now:
        // tilted with the head, settled with it.
        let grown = RavenPose.ease(pose.look / 0.4)
        func facing(_ p: CGPoint) -> CGPoint {
            let x = (p.x - c.x) * grown, y = (p.y - c.y) * grown
            return CGPoint(x: c.x + x * ct - y * st + down.dx, y: c.y + x * st + y * ct + down.dy)
        }

        // A point of the beak, turned whole with the head: its length shortens as `turned`
        // shortens it, and from the front it dips a little toward you.
        let base = sideHead[3].x, dip = beakDip * sy * sy
        func onBeak(_ p: CGPoint, depth: Double = 0) -> (x: Double, y: Double) {
            let x = p.x - c.x
            let ahead = RavenPose.ease((-x - 0.8 * r) / (0.8 * r))
            return (x * (cy + (beakCos - cy) * ahead) + depth * sy, p.y - c.y + max(base - p.x, 0) * dip)
        }
        func placed(_ p: (x: Double, y: Double)) -> CGPoint {
            CGPoint(x: c.x + p.x * ct - p.y * st + down.dx, y: c.y + p.x * st + p.y * ct + down.dy)
        }

        var view = SideView(head: sideHead.map { turned($0) }, eyes: [])
        for depth in [eye.depth, -eye.depth] {
            let spot = CGPoint(x: c.x + eye.x - 3 * pose.gaze, y: c.y + eye.y)
            // How much of the eye faces you: whole in profile (the near one) and whole for
            // both with the face to the front.
            let toward = -eye.x * sy + depth * cy
            view.eyes.append((turned(spot, depth: depth, whole: true), min(max(toward / -eye.x, 0), 1)))
        }
        // Once the raven stands (its wings folding, the side view all there), the neck runs
        // smoothly into the body; then, as the head turns, it fills out to the front's.
        let standing = RavenPose.ease((pose.fold - 0.3) / 0.7)
        if standing > 0.001 || pose.look > 0.001 {
            // The throat's top reaches the skull as fast as the skull grows. The nape's top
            // stays on the outline of the head until the growing skull reaches further out
            // than it, so the back of the head never shows a step. The ends on the body
            // follow a little later.
            let side = (0..<8).map { mix(neckPlain[$0], neckProfile[$0], standing) }
            let middle = CGPoint(x: c.x + down.dx, y: c.y + down.dy)
            func out(_ p: CGPoint) -> Double { hypot(p.x - middle.x, p.y - middle.y) }
            let napeOut = RavenPose.ease((out(facing(neckFront[7])) - out(turned(side[7]))) / 8 + 0.5)
            let onBody = RavenPose.ease(pose.look / 0.6)
            let neck = (0..<8).map { i -> CGPoint in
                switch i {
                case 0, 1: return mix(turned(side[i]), facing(neckFront[i]), grown)
                case 6, 7: return mix(turned(side[i]), facing(neckFront[i]), napeOut)
                default: return mix(side[i], neckFront[i], onBody)
                }
            }
            // Tucked in, the neck's top goes down with the head; its base stays on the body.
            let reach = [1, 1, 0.5, 0, 0, 0.5, 1, 1]
            let held = pose.tuck > 0.001 ? (0..<8).map { tucked(neck[$0], pose, pose.tuck * reach[$0]) } : neck
            view.neck = Array(held[0...3]) + straight(held[3], held[4]) + Array(held[5...7])
                + straight(held[7], held[0])
        }
        if pose.look > 0.001 {
            view.skull = (CGPoint(x: c.x + down.dx, y: c.y + down.dy), skullRadius * CGFloat(grown))
            // The head closes across the base of the beak, a little inside it, and the beak
            // is drawn on its own over it: its outline, and so the beak, is the same at the
            // turn's first moment as in profile.
            let gape = sideHead[3], brow = sideHead[18]
            let inside = CGPoint(x: base - 10, y: (gape.y + brow.y) / 2)
            let closing = [inside] + straight(inside, gape) + [brow] + straight(brow, inside)
            for (i, p) in zip([0, 1, 2, 3, 18, 19, 20, 21], closing) { view.head[i] = placed(onBeak(p)) }
            // The beak: every slice, turned, and all of them together. The beak is round
            // everywhere (its outline from the side bows outward all round), so what is seen
            // of it is the outline round them all.
            let corners = hull(beakSlices.flatMap { s -> [(x: Double, y: Double)] in
                let top = onBeak(CGPoint(x: s.x, y: s.top)), bottom = onBeak(CGPoint(x: s.x, y: s.bottom))
                return beakSection.map { (top.x + $0.side * s.width * sy, top.y + $0.down * (bottom.y - top.y)) }
            }).map(placed)
            let outline = [corners[0]] + zip(corners, corners.dropFirst()).flatMap { straight($0, $1) }
            view.beak = (outline, beakShade * RavenPose.ease((pose.look - 0.1) / 0.5))
        }
        if pose.tuck > 0.001 {
            let k = pose.tuck
            view.head = view.head.map { tucked($0, pose, k) }
            view.eyes = view.eyes.map { (tucked($0.center, pose, k), $0.width) }
            if let skull = view.skull {
                view.skull = (tucked(skull.center, pose, k), skull.radius * CGFloat(1 - tuckShrink * k))
            }
            if let beak = view.beak { view.beak = (beak.outline.map { tucked($0, pose, k) }, beak.shade) }
        }
        return view
    }

    /// Asleep, the head turned to you sinks into the shoulders, toward the back, and tilts
    /// so the beak goes under the near wing. `k` of the way, round the middle of the skull.
    private static let tuckShift = CGVector(dx: 66, dy: 58), tuckTurn = -0.5, tuckShrink = 0.06
    private static func tucked(_ p: CGPoint, _ pose: RavenPose, _ k: Double) -> CGPoint {
        guard k > 0 else { return p }
        let c = CGPoint(x: skull.x + settle.dx * pose.look, y: skull.y + settle.dy * pose.look)
        let a = tuckTurn * k, size = 1 - tuckShrink * k
        let x = (p.x - c.x) * size, y = (p.y - c.y) * size
        return CGPoint(x: c.x + x * cos(a) - y * sin(a) + tuckShift.dx * k,
                       y: c.y + x * sin(a) + y * cos(a) + tuckShift.dy * k)
    }

    /// The outline round `points`, the smallest that holds them all, in order round it.
    private static func hull(_ points: [(x: Double, y: Double)]) -> [(x: Double, y: Double)] {
        let sorted = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard sorted.count > 2 else { return sorted }
        func cross(_ o: (x: Double, y: Double), _ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [(x: Double, y: Double)] = [], upper: [(x: Double, y: Double)] = []
        for p in sorted {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        for p in sorted.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast()) + Array(upper.dropLast())
    }

    // ---- the wings and the tail ----

    /// A wing of the logo in `pose`: swept at the shoulder in flight (the tips a moment
    /// late), longer on the outside of a turn; raised as the raven turns to the side; then
    /// folded along the back. It turns round its shoulder, which moves with the body.
    private static func wing(_ outline: Outline, _ wing: Wing, _ pose: RavenPose, at shoulder: CGPoint) -> Outline {
        // The wings rise ahead of the turn, so they are up before the head comes round.
        let lift = RavenPose.ease(pose.profile / 0.7)
        let raise = (wing.raised - wing.along) * lift
        let size = 1 + (wing.raisedSize - 1) * lift
        let axis = wing.along + raise
        let ux = cos(axis), uy = sin(axis)
        let along = 1 + (wing.foldedLength - 1) * pose.fold
        let across = 1 + (wing.foldedWidth - 1) * pose.fold
        let lay = (wing.folded - wing.raised) * pose.fold
        let cr = cos(raise), sr = sin(raise), cl = cos(lay), sl = sin(lay)
        return outline.map { p in
            let tip = RavenPose.ease((abs(p.x) - 45) / 140)
            let flap = pose.sweep + (pose.sweepTips - pose.sweep) * tip
            let swept = Raven.moved(CGPoint(x: p.x + 512, y: p.y + 610), flap)
            let x = (swept.x - 512) * (1 + pose.bank * tip * (p.x < 0 ? 1 : -1))
            let y = swept.y - 610
            // Raised: turned and sized round the shoulder.
            var rx = x - wing.shoulder.x, ry = y - wing.shoulder.y
            (rx, ry) = (size * (rx * cr - ry * sr), size * (rx * sr + ry * cr))
            // Folded: narrowed across, then laid back.
            let a = (rx * ux + ry * uy) * along, c = (ry * ux - rx * uy) * across
            rx = a * ux - c * uy
            ry = a * uy + c * ux
            return CGPoint(x: shoulder.x + rx * cl - ry * sl, y: shoulder.y + rx * sl + ry * cl)
        }
    }

    /// The tail from above, spread to brake.
    private static func fanned(_ outline: Outline, _ fan: Double) -> Outline {
        guard fan != 0 else { return outline }
        return outline.map { p in
            let k = 1 + 0.6 * fan * RavenPose.ease((p.y - 100) / 100)
            return CGPoint(x: p.x * k, y: p.y)
        }
    }

    /// The tail from the side: spread a little to brake, and up as the body sinks, so it
    /// never touches the drive.
    private static func lifted(_ outline: Outline, _ pose: RavenPose) -> Outline {
        let r = sideJoints.rump
        let axis = direction(r, CGPoint(x: 256, y: 110))
        let ux = cos(axis), uy = sin(axis)
        let up = -0.006 * pose.dip
        let cu = cos(up), su = sin(up)
        return outline.map { p in
            let x = p.x - r.x, y = p.y - r.y
            let a = x * ux + y * uy
            let c = (y * ux - x * uy) * (1 + 0.45 * pose.fan * min(max(a / 150, 0), 1))
            let px = a * ux - c * uy, py = a * uy + c * ux
            return CGPoint(x: r.x + px * cu - py * su, y: r.y + px * su + py * cu)
        }
    }

    // ---- turning a part from above to the side ----

    /// `top` becomes `side` as `w` goes from 0 to 1, point by point, while the part turns
    /// round its joint by `turn`: a beak keeps its length on the way instead of shrinking
    /// through the middle. The joint itself is at `pivot`.
    private static func blend(_ top: [CGPoint], around a: CGPoint, _ side: [CGPoint], around b: CGPoint,
                              turn: Double, _ w: Double, at pivot: CGPoint) -> [CGPoint] {
        if w <= 0 { return top.map { CGPoint(x: pivot.x + $0.x - a.x, y: pivot.y + $0.y - a.y) } }
        if w >= 1 { return side.map { CGPoint(x: pivot.x + $0.x - b.x, y: pivot.y + $0.y - b.y) } }
        let cb = cos(-turn), sb = sin(-turn), cw = cos(turn * w), sw = sin(turn * w)
        return zip(top, side).map { p, q in
            let tx = p.x - a.x, ty = p.y - a.y
            let qx = q.x - b.x, qy = q.y - b.y
            let sx = qx * cb - qy * sb, sy = qx * sb + qy * cb
            let mx = tx + (sx - tx) * w, my = ty + (sy - ty) * w
            return CGPoint(x: pivot.x + mx * cw - my * sw, y: pivot.y + mx * sw + my * cw)
        }
    }

    private static func turn(_ p: CGPoint, around a: CGPoint, to q: CGPoint, around b: CGPoint) -> Double {
        var d = direction(b, q) - direction(a, p)
        while d > .pi { d -= 2 * .pi }
        while d < -.pi { d += 2 * .pi }
        return d
    }

    private static func direction(_ from: CGPoint, _ to: CGPoint) -> Double {
        atan2(to.y - from.y, to.x - from.x)
    }

    private static func mix(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }

    /// An ellipse as curves between the given angles (degrees), turned by `tilt` degrees.
    private static func ellipse(center: CGPoint, a: Double, b: Double, tilt: Double, at angles: [Double]) -> Outline {
        let ct = cos(tilt * .pi / 180), st = sin(tilt * .pi / 180)
        func place(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: center.x + a * x * ct - b * y * st, y: center.y + a * x * st + b * y * ct)
        }
        var outline: Outline = []
        for (from, to) in zip(angles, angles.dropFirst()) {
            let t0 = from * .pi / 180, t1 = to * .pi / 180
            let k = 4.0 / 3 * tan((t1 - t0) / 4)
            if outline.isEmpty { outline.append(place(cos(t0), sin(t0))) }
            outline += [place(cos(t0) - k * sin(t0), sin(t0) + k * cos(t0)),
                        place(cos(t1) + k * sin(t1), sin(t1) - k * cos(t1)),
                        place(cos(t1), sin(t1))]
        }
        return outline
    }

    /// The logo's own outline, still: the rune in the card.
    private static func logo(_ place: Placement) -> Path {
        var path = Path()
        for step in steps {
            switch step {
            case .move(let p): path.move(to: place[local(p)])
            case .line(let p): path.addLine(to: place[local(p)])
            case .curve(let a, let b, let p):
                path.addCurve(to: place[local(p)], control1: place[local(a)], control2: place[local(b)])
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    /// From the drawing's units to the picture's points: turned by the heading, sized, and
    /// put where the raven is.
    private struct Placement {
        let center: CGPoint
        let size: CGFloat
        let heading: Double
        private let c: Double, s: Double

        init(_ pose: RavenPose) {
            center = pose.center
            size = pose.size
            heading = pose.heading
            c = cos(pose.heading)
            s = sin(pose.heading)
        }

        subscript(_ p: CGPoint) -> CGPoint {
            CGPoint(x: center.x + (p.x * c - p.y * s) * size, y: center.y + (p.x * s + p.y * c) * size)
        }

        func path(_ outline: Outline) -> Path {
            var path = Path()
            guard let first = outline.first else { return path }
            path.move(to: self[first])
            var i = 1
            while i + 2 < outline.count {
                path.addCurve(to: self[outline[i + 2]], control1: self[outline[i]], control2: self[outline[i + 1]])
                i += 3
            }
            path.closeSubpath()
            return path
        }

        func circle(_ p: CGPoint, _ radius: CGFloat) -> Path {
            let q = self[p], r = radius * size
            return Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
        }

        func ellipse(_ p: CGPoint, _ rx: CGFloat, _ ry: CGFloat, turn: Double) -> Path {
            let q = self[p]
            return Path(ellipseIn: CGRect(x: -rx * size, y: -ry * size, width: 2 * rx * size, height: 2 * ry * size))
                .applying(CGAffineTransform(rotationAngle: heading + turn))
                .applying(CGAffineTransform(translationX: q.x, y: q.y))
        }
    }
}
