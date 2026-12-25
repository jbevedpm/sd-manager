import AppKit
import QuartzCore
import SwiftUI

// ---- the raven as a character --------------------------------------------------------

/// The welcome's raven (`RavenRig` drawing a `RavenPose`) for every other screen: from
/// above while it flies, from the side when it stands, its head turned, tilted, its eyes
/// shut for a blink. Its middle, size and heading are those of `pose`, in this view's
/// points; `bleed` lets it be drawn that far past the view's edges (a wing in a loop).
/// It only decorates: it takes no click and says nothing to VoiceOver.
struct RavenFigure: View {
    var pose: RavenPose
    var bleed: CGFloat = 0
    var tint: RavenRig.Tint = .muninn
    var mirrored = false

    var body: some View {
        Canvas { context, _ in
            var context = context
            context.translateBy(x: bleed, y: bleed)
            RavenSprite(pose: pose, tint: tint, mirrored: mirrored).draw(in: context)
        }
        .padding(-bleed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One raven to draw: its pose, its colours, which way it faces, how much it shows.
/// Mirrored, it faces right when it stands; in flight a mirrored raven is drawn as the same
/// pose would be (`facing` turns its heading and its lean the other way first).
struct RavenSprite {
    var pose: RavenPose
    var tint: RavenRig.Tint = .muninn
    var mirrored = false
    var opacity = 1.0
    /// Turning round where it stands: drawn this much as wide (to -1, the other way round),
    /// round the window's `pivot` across.
    var squash = 1.0
    var pivot: CGFloat = 0

    /// `pose` as the window sees it, drawn facing right when `mirrored`.
    static func facing(_ pose: RavenPose, mirrored: Bool, tint: RavenRig.Tint = .muninn,
                       opacity: Double = 1) -> RavenSprite {
        var drawn = pose
        if mirrored {
            drawn.heading = -pose.heading
            drawn.bank = -pose.bank
        }
        return RavenSprite(pose: drawn, tint: tint, mirrored: mirrored, opacity: opacity)
    }

    func draw(in context: GraphicsContext) {
        guard opacity > 0.001 else { return }
        var context = context
        if opacity < 1 { context.opacity = opacity }
        if squash != 1 {
            context.translateBy(x: pivot, y: 0)
            context.scaleBy(x: squash, y: 1)
            context.translateBy(x: -pivot, y: 0)
        }
        if mirrored {
            context.translateBy(x: 2 * pose.center.x, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        RavenRig.draw(pose, in: &context, tint: tint)
    }
}

extension RavenPose {
    /// In flight, seen from above: its middle at `center`, `unit` points to a unit of the
    /// drawing, its head toward `heading` (0 up, clockwise), the wings as they are `time`
    /// seconds into the flight (`RavenWings`), leaning by `bank` into a turn.
    static func flying(_ center: CGPoint, unit: CGFloat, heading: Double, time: Double,
                       bank: Double = 0) -> RavenPose {
        var pose = RavenPose()
        pose.center = center
        pose.size = unit
        pose.heading = heading
        pose.sweep = RavenWings.sweep(time)
        pose.sweepTips = RavenWings.sweep(time - RavenWings.lag)
        pose.bank = min(max(bank, -0.18), 0.18)
        return pose
    }

    /// Standing on an edge, seen from the side, the wings folded along the back: the middle
    /// of its feet at `feet`, its face turned `look` of the way to you, its head tilted by
    /// `tilt`, its eyes open (`blink` 1) or shut (0).
    static func perched(feet: CGPoint, unit: CGFloat, look: Double = 1, tilt: Double = 0,
                        blink: Double = 1) -> RavenPose {
        var pose = RavenPose()
        pose.size = unit
        pose.profile = 1
        pose.fold = 1
        pose.legs = 1
        pose.perched = 1
        pose.look = look
        pose.tilt = tilt
        pose.blink = blink
        pose.center = CGPoint(x: feet.x - RavenRig.feetMiddle * unit, y: feet.y - RavenRig.feetDepth * unit)
        return pose
    }
}

/// How the wings move in flight, for every raven of the app but the welcome's, which has
/// its own: a few beats, each a little longer or shorter than the last, then a glide with
/// the wings held out, then beats again, never twice the same count in a row. The feather
/// tips follow a moment late.
///
/// Beating and gliding are one movement, not two mixed together: the beat slows down as it
/// comes to the pose of the glide and stops there, and leaves it by a first slow stroke
/// down. Nothing is cross-faded, so the wings never change speed at once.
enum RavenWings {
    /// How much later the feather tips move than the rest of the wing, in seconds.
    static let lag = 0.06
    /// How fast a beat goes once it is under way: about 2.4 beats a second.
    static let pace = 7.4
    /// The wings held out in a glide (0 is the pose of the logo, 1 is down and swept back).
    static let held = 0.62
    /// A beat goes from `high` (wings up and forward) down by `deep` and back.
    private static let high = 0.35, deep = 0.8
    /// Where in a beat the wings pass the pose of the glide on their way down.
    private static let start = asin(((held - high) / deep).squareRoot())
    /// Seconds for the beat to pick up after a glide, and to die down into the next.
    private static let rise = 0.34, fall = 0.5
    /// One round after the other, then again from the first: so many beats, then so many
    /// seconds of gliding.
    private static let rounds: [(beats: Double, glide: Double)] = [(6, 0.85), (4, 0.6), (7, 1.0)]

    private static func beating(_ round: (beats: Double, glide: Double)) -> Double {
        round.beats * .pi / pace + (rise + fall) / 2
    }

    /// One time round all of them, in seconds.
    static let cycle = rounds.reduce(0) { $0 + beating($1) + $1.glide }

    /// One moment of a flight.
    struct Moment {
        /// Where in a beat the wings are, in radians: a whole beat is π.
        var stroke = start
        /// How fast the beat goes, from 0 (held) to 1 (under way).
        var rate = 0.0
        /// How deep this beat goes, about `deep`.
        var depth = deep
        /// How far through a glide, 0 to 1; 0 while the wings beat.
        var glide = 0.0
    }

    /// The integral of a smooth step from 0 to 1: how far a beat got while it picked up.
    private static func gathered(_ x: Double) -> Double {
        let c = min(max(x, 0), 1)
        return c * c * c - c * c * c * c / 2
    }

    static func moment(_ t: Double) -> Moment {
        var at = t.truncatingRemainder(dividingBy: cycle)
        if at < 0 { at += cycle }
        for (index, round) in rounds.enumerated() {
            let beats = beating(round)
            if at < beats {
                let whole = round.beats * .pi
                var stroke: Double, rate: Double
                if at < rise {
                    stroke = pace * rise * gathered(at / rise)
                    rate = RavenPose.ease(at / rise)
                } else if at > beats - fall {
                    stroke = whole - pace * fall * gathered((beats - at) / fall)
                    rate = RavenPose.ease((beats - at) / fall)
                } else {
                    stroke = pace * (rise / 2 + at - rise)
                    rate = 1
                }
                // No two beats the same: some take a little longer, some go a little deeper.
                // Both come back to nothing where the beating starts and ends.
                let through = stroke / whole
                let uneven = [0.3, -0.24, 0.27][index % 3] * sin(Double(2 + index % 2) * .pi * through)
                return Moment(stroke: start + stroke + uneven,
                              rate: rate,
                              depth: deep * (1 + 0.07 * sin(5 * .pi * through + 2 * Double(index))))
            }
            at -= beats
            if at < round.glide { return Moment(glide: at / round.glide) }
            at -= round.glide
        }
        return Moment()
    }

    /// The wings `t` seconds into a flight: 0 is the pose of the logo, wings up; 1 is down
    /// and swept back (as `Raven.moved` turns them).
    static func sweep(_ t: Double) -> Double {
        let m = moment(t)
        let down = pow(sin(m.stroke), 2) - pow(sin(start), 2)
        // Held out, the wings open a little wider, then come back.
        return held + m.depth * down - 0.04 * pow(sin(.pi * m.glide), 2)
    }

    /// A short flight that only beats, with no glide: the way to the done screen's card.
    static func steady(_ t: Double) -> Double {
        high + deep * pow(sin(t * pace + 0.35 * sin(2.3 * t)), 2)
    }

    /// A slow roll from side to side in straight flight: one wing, then the other, looks a
    /// little longer.
    static func roll(_ t: Double) -> Double { 0.05 * sin(1.3 * t) + 0.02 * sin(3.1 * t + 1) }

    /// How far the body is lifted, about -1 to 1: up a moment after each stroke down, and
    /// sinking a little through a glide, until the next stroke takes it up again.
    static func lift(_ t: Double) -> Double {
        let m = moment(t)
        return sin(2 * m.stroke - 0.6) * m.rate - 0.45 * pow(sin(.pi * m.glide), 2)
    }
}

// ---- what became of the card ---------------------------------------------------------------

/// What the done screen has to say about the card, as its picture says it: the badge on
/// the card and how the raven lands. Read from what the engine answered, never guessed
/// from the run having ended: only the engine's "safe to format" makes it `.verified`.
enum DoneOutcome: Equatable {
    /// Two checked copies: the engine says the card can be formatted.
    case verified
    /// One checked copy; the copy on the backup drive is still to make (or no backup
    /// drive is set).
    case backupPending
    /// Files the working drive already had are known by a quick look only: they still have
    /// to be compared.
    case verifying
    /// Some files of the import, or of the copy that followed it, could not be copied.
    case failed

    /// The sign on the card's corner, and its color. Green only when the card is safe.
    var badge: (symbol: String, tone: Color) {
        switch self {
        case .verified: return ("checkmark.shield.fill", Theme.green)
        case .backupPending: return ("shield.lefthalf.filled", Theme.yellow)
        case .verifying: return ("hourglass", Theme.yellow)
        case .failed: return ("exclamationmark.triangle.fill", Theme.red)
        }
    }

    /// The raven flies a circle before landing: only for a card that is safe.
    var celebrates: Bool { self == .verified }

    /// How deep the body sinks on its legs as it lands, and how far the head tilts once it
    /// looks at you: calm when a copy is still to make, restrained while something waits to
    /// be checked, and no play at all when files failed.
    var dip: Double {
        switch self {
        case .verified: return 22
        case .backupPending: return 18
        case .verifying: return 11
        case .failed: return 8
        }
    }

    var tilt: Double {
        switch self {
        case .verified: return 0.31
        case .backupPending: return 0.22
        case .verifying: return 0.1
        case .failed: return 0
        }
    }

    /// How a raven lands on this card.
    func mood(card: CGRect) -> RavenLanding.Mood {
        RavenLanding.Mood(dip: dip, tilt: tilt, circle: celebrates ? min(38, card.height * 0.9) : 0,
                          nod: self == .failed ? 0 : 1)
    }
}

extension AppModel {
    /// What became of the card, for the done screen's picture. Failures are looked for in
    /// the whole sequence: the import, and the copy of the card that followed it.
    var doneOutcome: DoneOutcome {
        let runs = [before, result].filter { !$0.isNull }
        if runs.contains(where: { $0["failed"].int > 0 }) { return .failed }
        if asksJob && safe["state"].string == "red" { return .failed }
        if safe["safe"].bool { return .verified }
        if safe.isNull || quickLook > 0 { return .verifying }
        return .backupPending
    }
}

// ---- the card of the done screen ------------------------------------------------------------

/// The card of the done screen: the amber card of the logo with what became of it as a
/// badge in its corner, and room above it for the raven that stands on it (drawn over
/// the whole window by `RavenLayer`, which finds the card by `ravenPlace`). `beside`: next
/// to the title, on a screen with much to say; the raven then stands over the title's line
/// and no room is kept for it.
struct DoneMark: View {
    var outcome: DoneOutcome
    /// The card's height, in points.
    var height: CGFloat
    var beside = false

    /// The room kept above the card for the raven, as a share of the card's height.
    static let above = 0.5

    var body: some View {
        VStack(spacing: 0) {
            if !beside { Color.clear.frame(width: 1, height: height * Self.above) }
            DoneCard(outcome: outcome, height: height)
                .ravenPlace(.done)
        }
        .padding(.trailing, beside ? DoneCard.round(height) * 0.3 : 0)
        .accessibilityHidden(true)      // the title and the safe copies say it in words
    }
}

/// The amber card with what became of it as a badge in its corner.
struct DoneCard: View {
    var outcome: DoneOutcome
    var height: CGFloat

    static func round(_ height: CGFloat) -> CGFloat { max(14, height * 0.42) }

    var body: some View {
        let badge = outcome.badge
        let round = Self.round(height)
        CardGlyph(color: Theme.text)
            .frame(width: height * 580 / 780, height: height)
            .overlay(alignment: .bottomTrailing) {
                ZStack {
                    Circle().fill(Theme.background)
                    Circle().fill(badge.tone.opacity(0.16))
                    Circle().stroke(badge.tone.opacity(0.7), lineWidth: 1.2)
                    Image(systemName: badge.symbol).font(.system(size: round * 0.5, weight: .bold))
                        .foregroundStyle(badge.tone)
                }
                .frame(width: round, height: round)
                .offset(x: round * 0.42, y: round * 0.22)
            }
    }
}

/// The card of the done screen and its raven alone, larger, for a closer look in films:
/// the raven comes from the lower right, as from the end of the copy's bar.
struct LandingScene: View {
    var time: Double
    var outcome: DoneOutcome
    var size = CGSize(width: 240, height: 200)
    var cardHeight: CGFloat = 84

    var body: some View {
        let card = CGRect(x: size.width * 0.36, y: size.height - cardHeight - 14,
                          width: cardHeight * 580 / 780, height: cardHeight)
        let flight = RavenLanding(from: CGPoint(x: size.width - 10, y: size.height - 8), card: card,
                                  outcome: outcome)
        ZStack(alignment: .topLeading) {
            DoneCard(outcome: outcome, height: cardHeight)
                .position(x: card.midX, y: card.midY)
            RavenFigure(pose: flight.pose(time))
        }
        .frame(width: size.width, height: size.height)
        .background(Theme.background)
    }
}

/// The last place of the bar's raven, in the window's points (`RootView.space`): the done
/// screen's raven takes off from there. The bar writes it at each picture (it finds this
/// through the environment, `ravenSpot`), and nothing is drawn again when it changes.
final class RavenSpot {
    var point: CGPoint?
    /// The last place seen in any window: the films take off from there.
    static var lastSeen: CGPoint?
}

// ---- from the copy to the done screen ---------------------------------------------------------

/// The raven's way from the copy's bar to the card of the done screen, about two seconds:
/// it takes off from the end of the bar, flies up toward the middle of the screen in a
/// banking arc (with a circle when the card is safe), spreads its wings and tail to brake,
/// puts its feet out and lands on the card's top edge, sinks on its legs, folds its wings,
/// turns its head to you, tilts it and blinks once, then stands still.
struct RavenLanding {
    /// How it lands: how deep the body sinks on its legs, how far the head tilts once it
    /// looks at you, the radius of the circle flown first (0: none), and the small nod as it
    /// settles (0: none, after a failure).
    struct Mood {
        var dip: Double
        var tilt: Double
        var circle: CGFloat = 0
        var nod: Double = 1
    }

    /// Where the raven was, flying.
    var from: CGPoint
    /// The middle of its feet once it stands, and its size then (points to a unit).
    var feet: CGPoint
    var unit: CGFloat
    var mood: Mood
    /// Its size at `from`: the bar's raven, unless said otherwise.
    var startUnit: CGFloat = RavenLanding.barUnit
    /// The way: it leaves `from` toward `from + launch`, and comes down on its feet from
    /// `feet + approach`.
    var launch = CGVector(dx: 24, dy: -110)
    var approach = CGVector(dx: 150, dy: -64)
    /// When its feet touch, in seconds.
    var arrive: Double
    /// Where in their beat the wings are as it starts (`RavenWings.steady`).
    var wingTime = 0.4

    /// The raven from the copy's bar to the card of the done screen.
    init(from: CGPoint, card: CGRect, outcome: DoneOutcome) {
        self.init(from: from, feet: Self.feet(on: card), unit: Self.unit(on: card),
                  mood: outcome.mood(card: card), arrive: outcome.celebrates ? 1.3 : 1.0)
    }

    init(from: CGPoint, feet: CGPoint, unit: CGFloat, mood: Mood, arrive: Double,
         startUnit: CGFloat = RavenLanding.barUnit, launch: CGVector = CGVector(dx: 24, dy: -110),
         approach: CGVector = CGVector(dx: 150, dy: -64), wingTime: Double = 0.4) {
        self.from = from
        self.feet = feet
        self.unit = unit
        self.mood = mood
        self.arrive = arrive
        self.startUnit = startUnit
        self.launch = launch
        self.approach = approach
        self.wingTime = wingTime
    }

    /// The size of the bar's raven: `RavenShape` 52 points wide.
    static let barUnit: CGFloat = 52.0 / 560

    /// Points to a unit of the drawing once it stands on `card`.
    static func unit(on card: CGRect) -> CGFloat { card.height * 0.85 / 560 }

    /// The middle of its feet on `card`: on the card's top edge, on the outer side of its
    /// line, a little left of the middle (the corner is cut on the right).
    static func feet(on card: CGRect) -> CGPoint {
        let scale = card.height / 780
        return CGPoint(x: card.minX + (455 - 222) * scale, y: card.minY - 11 * scale + 0.4)
    }

    /// When it stands still.
    var length: Double { arrive + 1.15 }

    /// The raven at rest.
    var rest: RavenPose { .perched(feet: feet, unit: unit) }

    private var perch: CGPoint { rest.center }

    /// The way, `u` from 0 (where it was) to 1 (standing): a curve that climbs, turns, and
    /// comes down on its feet from above and to the side. The circle, when there is one, is
    /// flown in its middle.
    func point(_ u: Double) -> CGPoint {
        let p0 = from
        let p1 = CGPoint(x: from.x + launch.dx, y: from.y + launch.dy)
        let p2 = CGPoint(x: perch.x + approach.dx, y: perch.y + approach.dy)
        let p3 = perch
        let v = 1 - u
        var p = CGPoint(x: v * v * v * p0.x + 3 * v * v * u * p1.x + 3 * v * u * u * p2.x + u * u * u * p3.x,
                        y: v * v * v * p0.y + 3 * v * v * u * p1.y + 3 * v * u * u * p2.y + u * u * u * p3.y)
        if mood.circle > 0 {
            // Once round a circle that stands on the way, up and over, nose first.
            let s = RavenPose.ease((u - 0.36) / 0.36)
            let a = s * 2 * .pi
            p.x -= mood.circle * sin(a)
            p.y -= mood.circle * (1 - cos(a))
        }
        return p
    }

    func pose(_ t: Double) -> RavenPose {
        if t >= length { return rest }
        let a = arrive
        func e(_ start: Double, _ span: Double) -> Double { RavenPose.ease((t - start) / span) }
        let u = RavenPose.ease(max(t, 0) / a)

        var pose = RavenPose()
        // Flying, its head along the way; up again before it lands.
        let d = CGPoint(x: point(min(u + 0.002, 1)).x - point(max(u - 0.002, 0)).x,
                        y: point(min(u + 0.002, 1)).y - point(max(u - 0.002, 0)).y)
        let along = atan2(d.x, -d.y)
        let upright = e(0.68 * a, 0.26 * a)
        pose.heading = along * (1 - upright)
        // Leaning into the turns: how fast the heading turns.
        let ahead = point(min(u + 0.02, 1)), back = point(max(u - 0.02, 0))
        let turning = atan2(ahead.x - point(u).x, -(ahead.y - point(u).y))
            - atan2(point(u).x - back.x, -(point(u).y - back.y))
        let wrapped = atan2(sin(turning), cos(turning))
        let flying = 1 - e(0.7 * a, 0.22 * a)
        pose.bank = min(max(2.2 * wrapped, -0.18), 0.18) * flying
        // The wings beat, glide, then come forward to brake as it slows.
        pose.sweep = RavenWings.steady(t + wingTime) * flying
        pose.sweepTips = RavenWings.steady(t + wingTime - RavenWings.lag) * flying
        // Seen from the side as it comes down, the tail spread, the feet out.
        pose.profile = e(0.72 * a, 0.26 * a)
        pose.fan = e(0.66 * a, 0.2 * a) - e(a + 0.02, 0.3)
        pose.legs = e(0.8 * a, 0.16 * a)
        pose.perched = t >= a ? 1 : 0
        pose.fold = e(a - 0.06, 0.38)
        // On the card: the body sinks on its legs and rises, the feet stay put.
        pose.dip = mood.dip * sin(.pi * e(a - 0.01, 0.27))
        // Then the head turns to you, tilts, and the eyes blink once.
        pose.look = e(a + 0.4, 0.27)
        pose.tilt = mood.tilt * (e(a + 0.7, 0.18) - e(a + 0.98, 0.16))
            - 0.08 * sin(.pi * e(a + 0.17, 0.3)) * mood.nod
        pose.blink = 1 - 0.92 * sin(.pi * e(a + 0.88, 0.15))

        // A little larger half way: nearer to you.
        let unitNow = startUnit + (unit - startUnit) * u
        pose.size = unitNow * (1 + 0.1 * sin(.pi * u))
        let spot = point(u)
        pose.center = CGPoint(x: spot.x, y: spot.y + pose.dip * unit)
        return pose
    }
}

