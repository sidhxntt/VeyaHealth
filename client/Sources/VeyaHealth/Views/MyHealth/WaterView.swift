import QuartzCore
import SwiftUI

// Construct Design · pocket, rebuilt in SwiftUI as Veya Health's Water screen. Its motion is tuned by hand:
// leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=pocket
//
// The day's water is a liquid in one big glass, and the millilitres drunk float inside it, riding the
// surface. Under it, five small glasses of the same liquid: Water, Tea, Coffee, Juice and Milk. Nothing is a
// chart: the level is the amount, the dotted line on the glass is where an even day would be by now, and
// the surface never quite stops moving.
//
//   1. Pick up a small glass and hold it over another: it snaps to the rim, tips as far as its fill needs
//      and pours, moving that much from one drink to the other (to fix a log). The amount counts while it
//      glugs, the pitch rising as the other glass fills. Let go and it swings home; Undo puts it back.
//   2. Tap a small glass: the big glass becomes that drink. The level springs to it with a slosh, the
//      scale changes, the number rolls.
//   3. Drag sideways on the big glass to go back through the day, an hour per 20pt, with a tick per hour;
//      the line under it shows that hour's biggest drink.
//   4. + logs a drink of the amount picked beside it: the small glass and the big one both rise.
//
// Veya Health's version: water, not money (it fills as you drink rather than draining), water blue as the
// liquid (`#367BC6`), Veya Health's type, the blue sky. The self-playing demo is off (it would change your log).
// Reduced motion: no waves, bubbles or drifting light; levels still move.

// MARK: - The drinks and the log

enum Drink: String, CaseIterable, Identifiable, Codable, Sendable {
    case water, tea, coffee, juice, milk

    var id: Self { self }

    var title: String {
        switch self {
        case .water: "Water"
        case .tea: "Tea"
        case .coffee: "Coffee"
        case .juice: "Juice"
        case .milk: "Milk"
        }
    }

    /// What a small glass holds, in ml: a fair day's share of that drink. Set in Profile › Daily goals › Glass
    /// sizes (`DrinkLimits`); water 1.6 L, tea 600 ml, the others 400 ml unless changed.
    var cap: Double { DrinkLimits.cap(self) }
}

/// One drink logged (or moved, as a minus and a plus): its day, its minute, which drink and how much.
struct WaterEntry: Codable, Equatable, Sendable {
    var day: String
    var minute: Int
    var drink: Drink
    var ml: Double
}

/// Today's water, kept per day on this device.
enum WaterLog {
    static let key = "water.days"

    /// One log is at most a big bottle; anything larger is a slip, so it's cut to this.
    static let maxEntry: Double = 2000
    /// Past this in a day, a gentle word: very large amounts of fluid can be harmful.
    static let dailyCaution: Double = 5000

    /// A logged amount, kept between nothing and `maxEntry`.
    static func clamped(_ ml: Double) -> Double { min(max(ml, 0), maxEntry) }

    static func isPastCaution(total: Double) -> Bool { total > dailyCaution }

    /// The day's aim, 2.4 L unless changed in Features › Daily goals (the Water screen's pace line and My Health's Water card).
    static var goal: Double { DailyGoals.waterMl } // Features › Daily goals (7 Dec); 2.4 L by default

    static let cautionText = " · that's a lot; unless your doctor advised it, there's no need for more"

    static func dayKey(_ date: Date = .now) -> String {
        let c = Day.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func decode(_ json: String) -> [String: Int] {
        (try? JSONDecoder().decode([String: Int].self, from: Data(json.utf8))) ?? [:]
    }

    static func encode(_ days: [String: Int]) -> String {
        // Keep the last 60 days.
        let kept = days.keys.sorted().suffix(60)
        let trimmed = Dictionary(uniqueKeysWithValues: kept.map { ($0, days[$0] ?? 0) })
        return (try? String(data: JSONEncoder().encode(trimmed), encoding: .utf8)) ?? "{}"
    }
}

extension WaterLog {
    static let entriesKey = "water.entries"

    static func decodeEntries(_ json: String) -> [WaterEntry] {
        (try? JSONDecoder().decode([WaterEntry].self, from: Data(json.utf8))) ?? []
    }

    /// Keeps the last 14 days of entries.
    static func encodeEntries(_ entries: [WaterEntry]) -> String {
        let cutoff = dayKey(Day.calendar.date(byAdding: .day, value: -14, to: .now) ?? .now)
        let kept = entries.filter { $0.day >= cutoff }
        return (try? String(data: JSONEncoder().encode(kept), encoding: .utf8)) ?? "[]"
    }

    static func minuteNow() -> Int {
        let c = Day.calendar.dateComponents([.hour, .minute], from: .now)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// Adds a drink to the log, and to the day's total the water card reads.
    static func log(_ drink: Drink, ml: Double, entries: inout String, days: inout String) {
        let ml = clamped(ml)
        var list = decodeEntries(entries)
        list.append(WaterEntry(day: dayKey(), minute: minuteNow(), drink: drink, ml: ml))
        entries = encodeEntries(list)
        var totals = decode(days)
        totals[dayKey(), default: 0] += Int(ml.rounded())
        days = encode(totals)
    }

    /// Today's amount of each drink, from today's entries up to `minute` (all of them when nil).
    static func today(_ list: [WaterEntry], upTo minute: Int? = nil) -> [Drink: Double] {
        let key = dayKey()
        var out: [Drink: Double] = [:]
        for entry in list where entry.day == key && (minute == nil || entry.minute <= minute!) {
            out[entry.drink, default: 0] += entry.ml
        }
        for drink in Drink.allCases { out[drink] = max(0, out[drink] ?? 0) }
        return out
    }
}

// MARK: - Geometry

/// Where things sit, in the design's 393 × 852 points.
private enum Pocket {
    static let width: CGFloat = 393
    static let height: CGFloat = 852
    static let cx: Double = 196.5
    /// The big glass: the floor of its cavity, and how far up "full" is.
    static let floor: Double = 464
    static let full: Double = 288
    static let vialY: Double = 594
    static let homes: [CGPoint] = (0..<5).map { i in
        let x: Double = 20 + 353.0 / 5.0 * (Double(i) + 0.5)
        return CGPoint(x: x, y: vialY)
    }
    /// The waking day the even-pace line spreads the goal over: 7 AM to 10 PM.
    static let wake: Int = 7 * 60
    static let sleep: Int = 22 * 60
    static var goal: Double { WaterLog.goal }

    /// A small glass's cavity, in its own coordinates (0,0 at its middle), as a polygon, so the liquid in a
    /// tilted glass can be cut to its true volume.
    static let cavity: [CGPoint] = [
        CGPoint(x: -21, y: -52), CGPoint(x: -21, y: 29), CGPoint(x: -19.4, y: 37.5), CGPoint(x: -14.2, y: 44.5),
        CGPoint(x: -6, y: 48), CGPoint(x: 6, y: 48), CGPoint(x: 14.2, y: 44.5), CGPoint(x: 19.4, y: 37.5),
        CGPoint(x: 21, y: 29), CGPoint(x: 21, y: -52),
    ]

    /// The polygon on the far side of the line n·p = d.
    static func cut(_ poly: [CGPoint], nx: Double, ny: Double, d: Double) -> [CGPoint] {
        var out: [CGPoint] = []
        for i in poly.indices {
            let a = poly[i]
            let b = poly[(i + 1) % poly.count]
            let da: Double = Double(a.x) * nx + Double(a.y) * ny - d
            let db: Double = Double(b.x) * nx + Double(b.y) * ny - d
            if da >= 0 { out.append(a) }
            if (da >= 0) != (db >= 0) {
                let k: Double = da / (da - db)
                out.append(CGPoint(x: Double(a.x) + Double(b.x - a.x) * k, y: Double(a.y) + Double(b.y - a.y) * k))
            }
        }
        return out
    }

    static func area(_ p: [CGPoint]) -> Double {
        var s: Double = 0
        for i in p.indices {
            let q = p[(i + 1) % p.count]
            s += Double(p[i].x) * Double(q.y) - Double(q.x) * Double(p[i].y)
        }
        return abs(s) / 2
    }

    static let capacity: Double = area(cut(cavity, nx: 0, ny: 1, d: -40))

    struct Liquid {
        let poly: [CGPoint]
        let nx: Double
        let ny: Double
        let d: Double
    }

    /// The liquid for a fill (0–1) when the surface makes the angle phi with the glass.
    static func settle(_ frac: Double, _ phi: Double) -> Liquid {
        let nx: Double = -sin(phi)
        let ny: Double = cos(phi)
        let want: Double = min(max(frac, 0), 1) * capacity
        var lo: Double = -75
        var hi: Double = 75
        for _ in 0..<15 {
            let mid: Double = (lo + hi) / 2
            if area(cut(cavity, nx: nx, ny: ny, d: mid)) > want { lo = mid } else { hi = mid }
        }
        let d: Double = (lo + hi) / 2
        return Liquid(poly: cut(cavity, nx: nx, ny: ny, d: d), nx: nx, ny: ny, d: d)
    }

    /// How far a glass must tip before its liquid reaches the lip.
    static func tip(for frac: Double, dir: Double) -> Double {
        var lo: Double = 0
        var hi: Double = 1.9
        for _ in 0..<12 {
            let mid: Double = (lo + hi) / 2
            let s = settle(frac, -dir * mid)
            if dir * 21 * s.nx - 52 * s.ny - s.d > 0 { hi = mid } else { lo = mid }
        }
        return hi
    }
}

// MARK: - The simulation

private struct Vial {
    var x: Double
    var y: Double
    var vx: Double = 0
    var vy: Double = 0
    var rot: Double = 0
    var rv: Double = 0
    var th: Double = 0
    var tv: Double = 0
    var f: Double
    var lift: Double = 0
}

private struct Carry {
    var i: Int
    var px: Double
    var py: Double
    var gx: Double
    var gy: Double
    var target: Int = -1
    var to: Int = -1
    var rate: Double = 36
    var moved: Double = 0
    var glug: Double = 0
}

private struct Bubble {
    var x: Double
    var y: Double
    var r: Double
    var v: Double
    var ph: Double
}

enum WaterNote: Equatable {
    case idle
    case pour(from: Int, to: Int, ml: Double)
    case moved(from: Int, to: Int, ml: Double)
    case logged(drink: Int, ml: Double)
}

/// Springs, slosh, the pour and the day's rewind, stepped at the screen's rate. Everything the screen draws
/// is read from here; `frame` counts the steps so the drawing follows.
@MainActor @Observable
final class PourSim {
    var frame: Int = 0
    /// The amounts as shown (live while pouring).
    var bank: [Double] = Array(repeating: 0, count: 5)
    /// The drink shown in the big glass, or nil for the day's total.
    var selected: Int?
    /// The hour you've rewound to (hours since the day's start), or nil for now.
    var shownHour: Int?
    var carrying: Int?
    var note: WaterNote = .idle
    /// Bumped when the log changes, so the screen saves it.
    var revision: Int = 0

    @ObservationIgnored var entries: [WaterEntry] = []
    @ObservationIgnored var reduced: Bool = false
    @ObservationIgnored fileprivate var vials: [Vial] = Pocket.homes.map { p in
        Vial(x: Double(p.x), y: Double(p.y), f: 0)
    }
    @ObservationIgnored fileprivate var drag: Carry?
    @ObservationIgnored fileprivate var bubbles: [Bubble] = (0..<9).map { i in
        let x: Double = 104 + Double((i * 53) % 186)
        let y: Double = 300 + Double((i * 71) % 150)
        let r: Double = 1.2 + Double((i * 7) % 5) * 0.45
        let v: Double = 14 + Double((i * 13) % 9) * 2.2
        return Bubble(x: x, y: y, r: r, v: v, ph: Double(i) * 1.7)
    }
    @ObservationIgnored var t: Double = 0
    // The big glass: its level and slosh, its sideways push, the surface's energy, the number's ride.
    @ObservationIgnored var f: Double = 0
    @ObservationIgnored var fv: Double = 0
    @ObservationIgnored var th: Double = 0
    @ObservationIgnored var tv: Double = 0
    @ObservationIgnored var x: Double = 0
    @ObservationIgnored var xv: Double = 0
    @ObservationIgnored var energy: Double = 0.4
    @ObservationIgnored var numY: Double = 0
    @ObservationIgnored var numV: Double = 0
    @ObservationIgnored var pace: Double = 0
    @ObservationIgnored var scrub: Double?
    @ObservationIgnored var heroPush: Double?
    @ObservationIgnored var heroFrom: Double = 0
    @ObservationIgnored var heroLastX: Double = 0
    @ObservationIgnored var heroStartX: Double = 0
    // The stream from the lip: how far it has fallen, and its last drop.
    @ObservationIgnored var streamHead: Double = 0
    @ObservationIgnored var streamTail: Double = 0
    @ObservationIgnored var streamA: CGPoint = .zero
    @ObservationIgnored var streamB: CGPoint = .zero
    @ObservationIgnored var streamDir: Double = 1
    @ObservationIgnored private var press: (i: Int, x: Double, y: Double)?
    @ObservationIgnored private var noteUntil: CFTimeInterval = 0
    @ObservationIgnored private var backAt: CFTimeInterval = 0
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var started: Bool = false
    private let ticker = FrameTicker()

    // MARK: Time

    /// The day's start for the rewind: 7 AM, or midnight if it's earlier than that.
    var dayStart: Int { min(Pocket.wake, WaterLog.minuteNow()) }
    /// Hours since the day's start, now.
    var nowHours: Double { Double(WaterLog.minuteNow() - dayStart) / 60 }

    func minute(at hours: Double) -> Int { dayStart + Int((hours * 60).rounded()) }

    // MARK: Loading and saving

    func load(_ list: [WaterEntry]) {
        entries = list
        refresh()
        if !started {
            for i in vials.indices { vials[i].f = bank[i] / Drink.allCases[i].cap }
            let h = holds(nil)
            f = h.now / h.cap
            pace = paceFraction(WaterLog.minuteNow())
        }
    }

    private func refresh() {
        let amounts = WaterLog.today(entries)
        bank = Drink.allCases.map { amounts[$0] ?? 0 }
    }

    private func commit(_ added: [WaterEntry]) {
        entries.append(contentsOf: added)
        refresh()
        revision += 1
    }

    // MARK: Running

    func start() {
        started = true
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    /// What the big glass holds: everything, or one drink; now, or the hour you rewound to.
    func holds(_ hours: Double?) -> (cap: Double, now: Double) {
        let cap: Double = selected.map { Drink.allCases[$0].cap } ?? Pocket.goal
        guard let hours else {
            let now: Double = selected.map { bank[$0] } ?? bank.reduce(0, +)
            return (cap, now)
        }
        let amounts = WaterLog.today(entries, upTo: minute(at: hours))
        let now: Double = selected.map { amounts[Drink.allCases[$0]] ?? 0 } ?? amounts.values.reduce(0, +)
        return (cap, now)
    }

    /// Where an even day would be by a minute: the share of the waking day gone.
    func paceFraction(_ minute: Int) -> Double {
        min(1, max(0, Double(minute - Pocket.wake) / Double(Pocket.sleep - Pocket.wake)))
    }

    // MARK: Hands

    func choose(_ i: Int?) {
        selected = i
        energy = min(3, energy + 2)
        tv += i == nil ? -1.1 : 1.1
    }

    /// Called on every move of a finger on a small glass: only the first one counts.
    func vialDown(_ i: Int, at p: CGPoint) {
        guard press == nil else { return }
        press = (i, Double(p.x), Double(p.y))
    }

    func vialMove(_ p: CGPoint) {
        guard let pr = press else { return }
        if drag == nil {
            if hypot(Double(p.x) - pr.x, Double(p.y) - pr.y) < 7 { return }
            let g = vials[pr.i]
            drag = Carry(i: pr.i, px: Double(p.x), py: Double(p.y),
                         gx: min(20, max(-20, Double(p.x) - g.x)), gy: min(40, max(-40, Double(p.y) - g.y)))
            carrying = pr.i
            BoardSound.pour(.pickUp)
        }
        drag?.px = Double(p.x)
        drag?.py = Double(p.y)
    }

    func vialUp() {
        guard let pr = press else { return }
        press = nil
        if drag != nil {
            release()
            BoardSound.pour(.land)
        } else {
            let off = selected == pr.i
            choose(off ? nil : pr.i)
            BoardSound.pour(off ? .hide : .show)
        }
    }

    private func release() {
        guard let d = drag else { return }
        drag = nil
        carrying = nil
        if d.moved > 0.5, d.to >= 0 {
            // The last drop: settle on a whole 10 ml when there's room for it.
            var moved = d.moved
            let whole: Double = (d.moved / 10).rounded() * 10
            let fix: Double = whole - d.moved
            if whole > 0, bank[d.i] - fix >= 0, bank[d.to] + fix <= Drink.allCases[d.to].cap {
                moved = whole
            }
            let minute = WaterLog.minuteNow()
            let key = WaterLog.dayKey()
            commit([
                WaterEntry(day: key, minute: minute, drink: Drink.allCases[d.i], ml: -moved),
                WaterEntry(day: key, minute: minute, drink: Drink.allCases[d.to], ml: moved),
            ])
            say(.moved(from: d.i, to: d.to, ml: moved), for: 5.2)
        } else {
            refresh()
            say(.idle)
        }
    }

    func undo() {
        guard case let .moved(from, to, ml) = note else { return }
        let minute = WaterLog.minuteNow()
        let key = WaterLog.dayKey()
        commit([
            WaterEntry(day: key, minute: minute, drink: Drink.allCases[to], ml: -ml),
            WaterEntry(day: key, minute: minute, drink: Drink.allCases[from], ml: ml),
        ])
        say(.idle)
        BoardSound.pour(.undo)
    }

    /// + : a drink of `ml` into the drink shown (or water).
    func log(ml: Double) {
        let ml = WaterLog.clamped(ml)
        let i = selected ?? 0
        commit([WaterEntry(day: WaterLog.dayKey(), minute: WaterLog.minuteNow(), drink: Drink.allCases[i], ml: ml)])
        energy = min(3, energy + 1.4)
        vials[i].tv += 2.4
        say(.logged(drink: i, ml: ml), for: 4.2)
        BoardSound.pour(.log)
    }

    private func say(_ n: WaterNote, for seconds: Double = 0) {
        note = n
        noteUntil = seconds > 0 ? CACurrentMediaTime() + seconds : 0
    }

    // The big glass: sideways is time.
    func heroDown(at x: Double) {
        backAt = 0
        heroPush = 0
        heroFrom = scrub ?? nowHours
        heroStartX = x
        heroLastX = x
    }

    func heroMove(to x: Double) {
        guard let push = heroPush else { return }
        scrub = min(nowHours, max(0, heroFrom + (x - heroStartX) / 20))
        heroPush = min(18, max(-18, push * 0.6 + (x - heroLastX) * 1.5))
        heroLastX = x
    }

    func heroUp() {
        guard heroPush != nil else { return }
        heroPush = nil
        if let s = scrub { scrub = s.rounded() }
        backAt = CACurrentMediaTime() + 1.5
    }

    // MARK: Step

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt: Double = min(0.04, max(0.001, now - last))
        last = now
        t += dt
        if noteUntil > 0, now > noteUntil, drag == nil {
            noteUntil = 0
            note = .idle
        }
        if backAt > 0, now > backAt {
            backAt = 0
            scrub = nil
        }

        // The small glasses.
        var pouring = false
        for i in vials.indices {
            var g = vials[i]
            let home = Pocket.homes[i]
            let carried = drag?.i == i
            var tx = Double(home.x)
            var ty = Double(home.y)
            var trot: Double = 0
            let sol = Pocket.settle(g.f, g.th - g.rot)
            if carried, var d = drag {
                tx = d.px - d.gx
                ty = d.py - d.gy
                var j = -1
                var best: Double = 44
                for k in vials.indices where k != i {
                    let dx = abs(tx - Double(Pocket.homes[k].x))
                    let dy = ty - Double(Pocket.homes[k].y)
                    if dx < best, dy > -170, dy < 30 {
                        best = dx
                        j = k
                    }
                }
                d.target = j
                if j >= 0 {
                    let dir: Double = Pocket.homes[j].x >= home.x ? 1 : -1
                    let room = bank[i] > 0.5 && bank[j] < Drink.allCases[j].cap - 0.5
                    trot = dir * (room ? min(1.75, Pocket.tip(for: g.f, dir: dir) + 0.16) : 0.5)
                    let c = cos(g.rot)
                    let sn = sin(g.rot)
                    tx = Double(Pocket.homes[j].x) - dir * 4 - (dir * 21 * c + 52 * sn)
                    ty = Double(Pocket.homes[j].y) - 52 - 17 - (dir * 21 * sn - 52 * c)
                    let depth: Double = dir * 21 * sol.nx - 52 * sol.ny - sol.d
                    if depth > 0.5, room {
                        // The flow starts gently and climbs (the design's €12–70 a second, in ml).
                        d.rate = min(210, d.rate + 132 * dt)
                        let amt = min(d.rate * dt, bank[i], Drink.allCases[j].cap - bank[j])
                        bank[i] -= amt
                        bank[j] += amt
                        d.moved += amt
                        d.to = j
                        pouring = true
                        vials[j].tv += sin(t * 31) * 2.2 * dt * 9
                        let lx: Double = dir * 21 * 1.05
                        streamA = CGPoint(x: g.x + lx * c + 52 * sn, y: g.y + lx * sn - 52 * c)
                        streamB = CGPoint(x: Double(Pocket.homes[j].x), y: Double(Pocket.homes[j].y) + 48 - vials[j].f * 88)
                        streamDir = dir
                        d.glug += dt
                        if d.glug > 0.09 {
                            d.glug = 0
                            BoardSound.pour(.glug(Int((vials[j].f * 9).rounded())))
                        }
                        note = .pour(from: i, to: j, ml: d.moved)
                    } else {
                        d.rate = 36
                    }
                } else {
                    trot = min(0.45, max(-0.45, g.vx * 0.0015))
                }
                drag = d
            }
            let ax: Double = (tx - g.x) * (carried ? 520 : 300) - g.vx * (carried ? 38 : 24)
            let ay: Double = (ty - g.y) * (carried ? 520 : 300) - g.vy * (carried ? 38 : 24)
            g.vx += ax * dt
            g.vy += ay * dt
            g.x += g.vx * dt
            g.y += g.vy * dt
            g.rv += ((trot - g.rot) * 120 - g.rv * 16) * dt
            g.rot += g.rv * dt
            g.tv += (-g.th * 85 - g.tv * 4.6 - ax * 0.00042) * dt
            g.th = min(0.6, max(-0.6, g.th + g.tv * dt))
            g.lift += ((carried ? 1 : 0) - g.lift) * min(1, dt * 12)
            g.f += (bank[i] / Drink.allCases[i].cap - g.f) * min(1, dt * 11)
            vials[i] = g
        }

        // The stream falls, and its last drop falls after it.
        if pouring {
            streamHead = min(1, streamHead + dt * 8)
            streamTail = 0
        } else if streamHead > 0 {
            streamTail += dt * 8
            if streamTail >= streamHead {
                streamHead = 0
                streamTail = 0
            }
        }

        // The big glass.
        let h = holds(scrub)
        let target: Double = h.now / h.cap
        let before = xv
        if let push = heroPush { heroPush = push * exp(-5 * dt) }
        let want: Double = heroPush ?? 0
        xv += ((want - x) * 260 - xv * 22) * dt
        x += xv * dt
        fv += ((target - f) * 52 - fv * 8) * dt
        f += fv * dt
        energy = max(reduced ? 0 : 0.42, energy * exp(-1.1 * dt) + abs(fv) * dt * 6)
        tv += (-th * 62 - tv * 3.6 - ((xv - before) / dt) * 0.00042) * dt
        th = min(0.3, max(-0.3, th + tv * dt))
        let minuteShown = scrub.map { minute(at: $0) } ?? WaterLog.minuteNow()
        pace += (paceFraction(minuteShown) - pace) * min(1, dt * 9)

        // The number rides just under the surface; when the glass is nearly empty it floats above it.
        let level: Double = Pocket.floor - min(max(f, 0), 1.03) * Pocket.full
        let sunk = min(max(f, 0), 1) * Pocket.full >= 138
        let paceY: Double = Pocket.floor - pace * Pocket.full
        var ny: Double = sunk ? level + 32 : level - 112
        if sunk, paceY > ny - 8, paceY < ny + 90, paceY + 110 < Pocket.floor { ny = paceY + 14 }
        if !sunk, paceY > ny - 22, paceY < ny + 96 { ny = paceY - 124 }
        numV += ((ny - numY) * 150 - numV * 17) * dt
        numY = numY == 0 ? ny : numY + numV * dt

        for k in bubbles.indices {
            var q = bubbles[k]
            if !reduced { q.y -= q.v * dt * (1 + energy * 0.5) }
            if q.y < level + 12 {
                q.y = 452 - Double.random(in: 0..<12)
                q.x = 104 + Double.random(in: 0..<186)
                q.v = 13 + Double.random(in: 0..<22)
            }
            bubbles[k] = q
        }

        // The hour under your finger, with a tick as each one goes by.
        let hour = scrub.map { Int($0.rounded()) }
        if hour != shownHour {
            if let hour, shownHour != nil, heroPush != nil { BoardSound.pour(.tick(hour)) }
            shownHour = hour
        }
        frame &+= 1
    }

    /// The number's resting place, and whether it's sunk in the liquid (white) or floating above (ink).
    var numberSunk: Bool { min(max(f, 0), 1) * Pocket.full >= 138 }
}

// MARK: - The screen

struct WaterView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(WaterLog.entriesKey) private var entriesJSON = "[]"
    @AppStorage(WaterLog.key) private var daysJSON = "{}"
    @State private var sim = PourSim()
    @State private var amount = 250

    /// Water is blue: the app's water blue (Daily Metrics' `#367BC6`, as the "Log water" pebble).
    private let tone = Theme.Card.metrics
    private static let amounts = [150, 250, 500]

    var body: some View {
        GeometryReader { geo in
            // Every frame of the simulation redraws the scene and moves the words with it.
            let _ = sim.frame
            // The design's 393 × 852, scaled to fit the screen and centred across it.
            let k = min(geo.size.width / Pocket.width, geo.size.height / Pocket.height)
            ZStack(alignment: .topLeading) {
                scene
                    .frame(width: Pocket.width, height: Pocket.height)
                overlays
                    .frame(width: Pocket.width, height: Pocket.height, alignment: .topLeading)
            }
            .frame(width: Pocket.width, height: Pocket.height, alignment: .topLeading)
            .coordinateSpace(.named("pocket"))
            .scaleEffect(k, anchor: .topLeading)
            .offset(x: (geo.size.width - Pocket.width * k) / 2)
        }
        .ignoresSafeArea()
        .skyBackground(.metrics, entrance: .none)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .onAppear {
            sim.reduced = reduced
            sim.load(migrated())
            sim.start()
        }
        .onDisappear { sim.stop() }
        .onChange(of: sim.revision) {
            entriesJSON = WaterLog.encodeEntries(sim.entries)
            var totals = WaterLog.decode(daysJSON)
            totals[WaterLog.dayKey()] = Int(sim.bank.reduce(0, +).rounded())
            daysJSON = WaterLog.encode(totals)
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: sim.carrying == nil)
    }

    /// Today's entries; water the card logged before entries existed comes in as one water entry.
    private func migrated() -> [WaterEntry] {
        var list = WaterLog.decodeEntries(entriesJSON)
        let logged = WaterLog.today(list).values.reduce(0, +)
        let card = Double(WaterLog.decode(daysJSON)[WaterLog.dayKey()] ?? 0)
        if card > logged + 0.5 {
            list.append(WaterEntry(day: WaterLog.dayKey(), minute: sim.dayStart, drink: .water, ml: card - logged))
        }
        return list
    }

    // MARK: Words and hands

    private var overlays: some View {
        let h = sim.holds(sim.scrub)
        let total = sim.bank.reduce(0, +)
        return ZStack(alignment: .topLeading) {
            top
            title(h: h)
            number(h: h)
            heroPad
            noteLine(total: total)
                .frame(width: Pocket.width - 32, height: 40)
                .offset(x: 16, y: 494)
            ForEach(Drink.allCases.indices, id: \.self) { i in vialLabel(i) }
            Text("Hold one over another to move a drink")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.8))
                .frame(width: Pocket.width)
                .offset(y: 716)
            bar
                .offset(x: 14, y: Pocket.height - 28 - 60)
        }
    }

    private var top: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Text("Water")
                .font(Typography.cardTitle)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            // How much of the waking day is left, with a small ring of the day gone.
            let gone = sim.paceFraction(WaterLog.minuteNow())
            let hoursLeft = max(0, (Pocket.sleep - WaterLog.minuteNow()) / 60)
            HStack(spacing: 7) {
                ZStack {
                    Circle().stroke((photoTheme?.cream ?? Theme.ink).opacity(0.12), lineWidth: 3)
                    Circle().trim(from: 0, to: gone).stroke((photoTheme?.cream ?? Theme.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: 15, height: 15)
                Text(hoursLeft > 0 ? "\(hoursLeft) h to go" : "Day's done")
                    .font(Typography.subtext)
                    .monospacedDigit()
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.leading, 9)
            .padding(.trailing, 14)
            .frame(height: 36)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Capsule())
            .overlay(Capsule().strokeBorder(.white, lineWidth: 0.5))
            .accessibilityElement(children: .combine)
        }
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .frame(width: Pocket.width, height: 44)
        .offset(y: 60)
    }

    private func title(h: (cap: Double, now: Double)) -> some View {
        let text: String
        if let hour = sim.shownHour, sim.scrub != nil {
            text = Self.clock(sim.minute(at: Double(hour)))
        } else if let i = sim.selected {
            text = Drink.allCases[i].title
        } else {
            text = "Drunk today"
        }
        return Text(text)
            .font(Typography.subtext)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .id(text)
            .transition(.opacity.combined(with: .offset(y: 7)).combined(with: .scale(scale: 0.96)))
            .animation(.timingCurve(0.3, 1.35, 0.5, 1, duration: 0.45), value: text)
            .frame(width: Pocket.width, height: 20)
            .offset(y: 112)
            .allowsHitTesting(false)
    }

    private func number(h: (cap: Double, now: Double)) -> some View {
        let sunk = sim.numberSunk
        let share = h.cap > 0 ? Int((h.now / h.cap * 100).rounded()) : 0
        return VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Self.ml(h.now))
                    .font(Typography.numeral(56))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: h.now))
                Text("ml")
                    .font(Typography.numeral(28))
                    .opacity(0.85)
            }
            .animation(.timingCurve(0.2, 1.15, 0.35, 1, duration: 0.55), value: Int(h.now.rounded()))
            Text("of \(Self.ml(h.cap)) · \(share)%")
                .font(Typography.subtext)
                .monospacedDigit()
                .opacity(0.82)
        }
        .foregroundStyle(sunk ? Color.white : (photoTheme?.cream ?? Theme.ink))
        .animation(.easeInOut(duration: 0.35), value: sunk)
        .frame(width: 201)
        .rotationEffect(.degrees(sim.th * 26))
        .offset(x: 96 + sim.x * 1.1, y: sim.numY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The big glass: drag sideways to go back through the day.
    private var heroPad: some View {
        let h = sim.holds(sim.scrub)
        return Color.clear
            .frame(width: 253, height: 346)
            .contentShape(Rectangle())
            .offset(x: 70, y: 140)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("pocket"))
                    .onChanged { value in
                        if sim.heroPush == nil { sim.heroDown(at: Double(value.startLocation.x)) }
                        sim.heroMove(to: Double(value.location.x))
                    }
                    .onEnded { _ in sim.heroUp() }
            )
            .accessibilityElement()
            .accessibilityLabel("The day, hour by hour")
            .accessibilityValue("\(Self.ml(h.now)) millilitres of \(Self.ml(h.cap))")
            .accessibilityAdjustableAction { direction in
                let current = (sim.scrub ?? sim.nowHours).rounded()
                switch direction {
                case .increment: sim.scrub = min(sim.nowHours, current + 1)
                case .decrement: sim.scrub = max(0, current - 1)
                @unknown default: break
                }
            }
    }

    @ViewBuilder
    private func noteLine(total: Double) -> some View {
        let hidden = sim.carrying != nil && !isPourNote
        Group {
            if let hour = sim.shownHour, sim.scrub != nil {
                let biggest = biggestDrink(endingAt: sim.minute(at: Double(hour)))
                if let biggest {
                    lineText(bold: "\(biggest.drink.title) \(Self.ml(biggest.ml)) ml", rest: " · that hour's biggest")
                } else {
                    lineText(bold: "Nothing", rest: " that hour")
                }
            } else {
                switch sim.note {
                case let .pour(from, to, ml):
                    lineText(bold: "\(Self.ml(ml)) ml", rest: " \(Drink.allCases[from].title) → \(Drink.allCases[to].title)")
                case let .moved(_, to, ml):
                    HStack(spacing: 10) {
                        lineText(bold: "\(Self.ml(ml)) ml", rest: " moved to \(Drink.allCases[to].title)")
                        AsyncButton(label: "Undo", tone: (photoTheme?.cream ?? Theme.ink), ink: .white, instant: true, showsLine: false, compact: true) {
                            sim.undo()
                        }
                        .fixedSize()
                    }
                case let .logged(drink, ml):
                    lineText(bold: Drink.allCases[drink].title, rest: " +\(Self.ml(ml)) ml" + (WaterLog.isPastCaution(total: total) ? WaterLog.cautionText : ""))
                case .idle:
                    idleLine(total: total)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .opacity(hidden ? 0 : 1)
        .offset(y: hidden ? -4 : 0)
        .animation(.timingCurve(0.3, 1.35, 0.5, 1, duration: 0.3), value: hidden)
    }

    private var isPourNote: Bool {
        if case .pour = sim.note { return true }
        return false
    }

    /// "180 ml an hour to reach 2.4 L by 10 PM · 120 ml ahead", or the goal reached.
    @ViewBuilder
    private func idleLine(total: Double) -> some View {
        let minute = WaterLog.minuteNow()
        let hoursLeft: Double = max(0.5, Double(Pocket.sleep - minute) / 60)
        let ahead: Double = total - Pocket.goal * sim.paceFraction(minute)
        if WaterLog.isPastCaution(total: total) {
            lineText(bold: "Over 5 L today", rest: WaterLog.cautionText)
        } else if total >= Pocket.goal {
            lineText(bold: "Goal reached", rest: total > Pocket.goal + 1 ? " · \(Self.ml(total - Pocket.goal)) ml over" : " · \(ProfileView.litres(Pocket.goal)) today")
        } else if minute >= Pocket.sleep - 30 || (Pocket.goal - total) / hoursLeft > 1000 {
            // Past the day's end, or more left than is sensible to drink by then: never an hourly figure
            // (at 11 PM it read "4,800 ml an hour to reach 2.4 L by 10 PM", 18 Dec).
            lineText(bold: "\(Self.ml(Pocket.goal - total)) ml short", rest: " of \(ProfileView.litres(Pocket.goal)) today · sip, there's no need to catch it all up")
        } else {
            let perHour = (Pocket.goal - total) / hoursLeft
            lineText(bold: "\(Self.ml(perHour)) ml", rest: " an hour to reach \(ProfileView.litres(Pocket.goal)) by 10 PM · \(Self.ml(abs(ahead))) ml \(ahead >= 0 ? "ahead" : "behind")")
        }
    }

    private func lineText(bold: String, rest: String) -> some View {
        (Text(bold).foregroundStyle((photoTheme?.cream ?? Theme.ink)) + Text(rest).foregroundStyle((photoTheme?.soft ?? Theme.subtle)))
            .font(Typography.caption)
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity.combined(with: .offset(y: 7)))
    }

    private func biggestDrink(endingAt minute: Int) -> (drink: Drink, ml: Double)? {
        let key = WaterLog.dayKey()
        let inHour = sim.entries.filter { $0.day == key && $0.minute > minute - 60 && $0.minute <= minute && $0.ml > 0 }
        return inHour.max { $0.ml < $1.ml }.map { ($0.drink, $0.ml) }
    }

    /// Under each small glass, its name and amount; the glass itself is picked up, held over another to
    /// pour, or tapped to show it in the big glass.
    private func vialLabel(_ i: Int) -> some View {
        let drink = Drink.allCases[i]
        let on = sim.selected == i
        return VStack(spacing: 1) {
            Spacer(minLength: 0)
            Text(drink.title)
                .font(Typography.caption)
                .foregroundStyle(on ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                .lineLimit(1)
                .fixedSize()
            Text("\(Self.ml(sim.bank[i])) ml")
                .font(Typography.subtext)
                .monospacedDigit()
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .lineLimit(1)
                .fixedSize()
            Circle()
                .fill(tone)
                .frame(width: 5, height: 5)
                .scaleEffect(on ? 1 : 0)
                .animation(.timingCurve(0.3, 1.35, 0.5, 1, duration: 0.4), value: on)
                .padding(.top, 3)
        }
        .frame(width: 70, height: 164)
        .contentShape(Rectangle())
        .offset(x: Double(Pocket.homes[i].x) - 35, y: 536)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("pocket"))
                .onChanged { value in
                    sim.vialDown(i, at: value.startLocation)
                    sim.vialMove(value.location)
                }
                .onEnded { _ in sim.vialUp() }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(drink.title): \(Self.ml(sim.bank[i])) millilitres")
        .accessibilityHint("Shows it in the big glass")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction { sim.choose(on ? nil : i) }
    }

    /// The bottom: how much a log adds (the ink-drop chips) in a glass capsule, and a round glass +.
    private var bar: some View {
        HStack(spacing: 8) {
            GlidePicker(Self.amounts, selected: amount, margin: 0) { value in
                if let value { amount = value }
            } chip: { value in
                .plain("\(value) ml", color: tone)
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.66)), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.9), lineWidth: 0.5))
            .shadow(color: Color(red: 20 / 255, green: 30 / 255, blue: 50 / 255).opacity(0.18), radius: 15, y: 14)

            Button { sim.log(ml: Double(amount)) } label: {
                Image(systemName: "plus")
                    .font(Typography.button)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(width: 60, height: 60)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.66)), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 0.5))
                    .shadow(color: Color(red: 20 / 255, green: 30 / 255, blue: 50 / 255).opacity(0.18), radius: 15, y: 14)
            }
            .buttonStyle(CardButtonStyle())
            .accessibilityLabel("Log \(amount) ml of \(sim.selected.map { Drink.allCases[$0].title.lowercased() } ?? "water")")
        }
        .frame(width: Pocket.width - 28)
    }

    // MARK: The scene

    private var scene: some View {
        Canvas { g, _ in
            let _ = sim.frame
            drawBigGlass(&g)
            drawStream(&g)
            drawVials(&g)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var liquidStops: [Gradient.Stop] {
        [
            .init(color: tone.mix(with: .white, by: 0.26), location: 0),
            .init(color: tone, location: 0.55),
            .init(color: tone.mix(with: Color(hex: 0x0A1A30), by: 0.3), location: 1),
        ]
    }

    private static let glassStops: [Gradient.Stop] = [
        .init(color: Color(hex: 0x8F9DB3).opacity(0.34), location: 0),
        .init(color: .white.opacity(0.75), location: 0.06),
        .init(color: .white.opacity(0.16), location: 0.2),
        .init(color: .white.opacity(0.1), location: 0.78),
        .init(color: .white.opacity(0.6), location: 0.94),
        .init(color: Color(hex: 0x8F9DB3).opacity(0.38), location: 1),
    ]

    private static let roundStops: [Gradient.Stop] = [
        .init(color: .black.opacity(0.26), location: 0),
        .init(color: .black.opacity(0), location: 0.16),
        .init(color: .white.opacity(0.16), location: 0.3),
        .init(color: .white.opacity(0), location: 0.46),
        .init(color: .black.opacity(0), location: 0.84),
        .init(color: .black.opacity(0.3), location: 1),
    ]

    private static let edge = Color(red: 108 / 255, green: 122 / 255, blue: 145 / 255).opacity(0.5)
    private static let shade = Color(hex: 0x1B2434)

    private func horizontal(_ stops: [Gradient.Stop], _ x0: Double, _ x1: Double) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
    }

    private func streak(_ g: inout GraphicsContext, _ rect: CGRect, opacity: Double) {
        var c = g
        c.opacity = opacity
        c.fill(Path(roundedRect: rect, cornerRadius: rect.width / 2), with: .linearGradient(
            Gradient(colors: [.white.opacity(0.85), .white.opacity(0)]),
            startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
    }

    private func drawBigGlass(_ g: inout GraphicsContext) {
        let cx = Pocket.cx
        let level: Double = Pocket.floor - min(max(sim.f, 0), 1.03) * Pocket.full
        let tanTh: Double = tan(sim.th)
        var front: [CGPoint] = []
        var back: [CGPoint] = []
        for k in 0...30 {
            let x: Double = 82 + 229 * Double(k) / 30
            let rip: Double = sim.energy * (1.5 * sin(x * 0.043 + sim.t * 2.2) + 0.9 * sin(x * 0.085 - sim.t * 1.7 + 1))
            let base: Double = level + tanTh * (x - cx) + rip
            let r: Double = (x - cx) / 114.6
            let e: Double = 9 * sqrt(max(0, 1 - r * r))
            front.append(CGPoint(x: x, y: base + e))
            back.append(CGPoint(x: x, y: base - e))
        }
        var body = Path()
        body.addLines(front)
        body.addLine(to: CGPoint(x: 311, y: 482))
        body.addLine(to: CGPoint(x: 82, y: 482))
        body.closeSubpath()
        var topFace = Path()
        topFace.addLines(back)
        topFace.addLines(front.reversed())
        topFace.closeSubpath()
        var meniscus = Path()
        meniscus.addLines(front)

        // The light through the liquid, and the glass's shadow.
        g.fill(Path(ellipseIn: CGRect(x: 204 - 168, y: 486 - 26, width: 336, height: 52)), with: .radialGradient(
            Gradient(colors: [tone.opacity(0.34), tone.opacity(0)]), center: CGPoint(x: 204, y: 486), startRadius: 0, endRadius: 168))
        g.fill(Path(ellipseIn: CGRect(x: cx - 124, y: 479 - 11, width: 248, height: 22)), with: .radialGradient(
            Gradient(stops: [.init(color: Self.shade.opacity(0.34), location: 0), .init(color: Self.shade.opacity(0.1), location: 0.6), .init(color: Self.shade.opacity(0), location: 1)]),
            center: CGPoint(x: cx, y: 479), startRadius: 0, endRadius: 124))

        g.drawLayer { c in
            c.translateBy(x: cx + sim.x, y: 478)
            c.rotate(by: .degrees(sim.x * 0.16))
            c.translateBy(x: -cx, y: -478)

            var outer = Path()
            outer.move(to: CGPoint(x: 78, y: 148))
            outer.addLine(to: CGPoint(x: 84, y: 430))
            outer.addQuadCurve(to: CGPoint(x: 134, y: 478), control: CGPoint(x: 86, y: 478))
            outer.addLine(to: CGPoint(x: 259, y: 478))
            outer.addQuadCurve(to: CGPoint(x: 309, y: 430), control: CGPoint(x: 307, y: 478))
            outer.addLine(to: CGPoint(x: 315, y: 148))
            c.fill(Path { p in p.addPath(outer); p.closeSubpath() }, with: horizontal(Self.glassStops, 78, 315))
            marks(&c, inside: false)

            var cavity = Path()
            cavity.move(to: CGPoint(x: 85, y: 140))
            cavity.addLine(to: CGPoint(x: 91, y: 428))
            cavity.addQuadCurve(to: CGPoint(x: 132, y: 464), control: CGPoint(x: 93, y: 464))
            cavity.addLine(to: CGPoint(x: 261, y: 464))
            cavity.addQuadCurve(to: CGPoint(x: 302, y: 428), control: CGPoint(x: 300, y: 464))
            cavity.addLine(to: CGPoint(x: 308, y: 140))
            cavity.closeSubpath()

            c.drawLayer { inCav in
                inCav.clip(to: cavity)
                inCav.drawLayer { liq in
                    liq.clip(to: body)
                    liq.fill(Path(CGRect(x: 78, y: 130, width: 240, height: 360)), with: .linearGradient(
                        Gradient(stops: liquidStops), startPoint: CGPoint(x: 0, y: 170), endPoint: CGPoint(x: 0, y: 470)))
                    // Two soft lights drifting in the liquid (9s and 12s, back and forth).
                    let a: Double = reduced ? 0.5 : (sin(sim.t * .pi / 9) + 1) / 2
                    let b: Double = reduced ? 0.5 : (cos(sim.t * .pi / 12) + 1) / 2
                    for (centre, r, k) in [(CGPoint(x: 150, y: 330), CGSize(width: 70, height: 110), a), (CGPoint(x: 262, y: 400), CGSize(width: 54, height: 80), 1 - b)] {
                        let dx: Double = -14 + 36 * k
                        let dy: Double = 10 - 26 * k
                        let rect = CGRect(x: centre.x - r.width + dx, y: centre.y - r.height + dy, width: r.width * 2, height: r.height * 2)
                        liq.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [.white.opacity(0.3), .white.opacity(0)]),
                                                                              center: CGPoint(x: rect.midX, y: rect.midY), startRadius: 0, endRadius: r.height))
                    }
                    if !reduced {
                        for q in sim.bubbles where q.y >= level + 26 {
                            let bx: Double = q.x + sin(sim.t * 2.3 + q.ph) * 3
                            let bubble = Path(ellipseIn: CGRect(x: bx - q.r, y: q.y - q.r, width: q.r * 2, height: q.r * 2))
                            liq.fill(bubble, with: .color(.white.opacity(0.22)))
                            liq.stroke(bubble, with: .color(.white.opacity(0.6)), lineWidth: 0.7)
                        }
                    }
                    liq.fill(Path(CGRect(x: 78, y: 130, width: 240, height: 360)), with: horizontal(Self.roundStops, 78, 318))
                }
                inCav.fill(topFace, with: .color(tone.mix(with: .white, by: 0.42)))
                inCav.stroke(meniscus, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                inCav.drawLayer { inside in
                    inside.clip(to: body)
                    marks(&inside, inside: true)
                }
            }

            var base = Path()
            base.move(to: CGPoint(x: 91, y: 428))
            base.addQuadCurve(to: CGPoint(x: 132, y: 464), control: CGPoint(x: 93, y: 464))
            base.addLine(to: CGPoint(x: 261, y: 464))
            base.addQuadCurve(to: CGPoint(x: 302, y: 428), control: CGPoint(x: 300, y: 464))
            base.addLine(to: CGPoint(x: 303, y: 440))
            base.addQuadCurve(to: CGPoint(x: 261, y: 473), control: CGPoint(x: 300, y: 473))
            base.addLine(to: CGPoint(x: 132, y: 473))
            base.addQuadCurve(to: CGPoint(x: 90, y: 440), control: CGPoint(x: 93, y: 473))
            base.closeSubpath()
            c.fill(base, with: .color(.white.opacity(0.5)))
            c.stroke(base, with: .color(.white.opacity(0.9)), lineWidth: 0.8)
            streak(&c, CGRect(x: 97, y: 170, width: 7, height: 262), opacity: 0.8)
            streak(&c, CGRect(x: 109, y: 186, width: 2.5, height: 150), opacity: 0.5)
            streak(&c, CGRect(x: 291, y: 176, width: 3, height: 200), opacity: 0.42)
            c.stroke(outer, with: .color(Self.edge), lineWidth: 1)
            let rim = Path(ellipseIn: CGRect(x: cx - 118.5, y: 148 - 9.5, width: 237, height: 19))
            c.fill(rim, with: .color(.white.opacity(0.26)))
            c.stroke(rim.offsetBy(dx: 0, dy: 0.6), with: .color(Self.edge), lineWidth: 1.6)
            c.stroke(rim, with: .color(.white), lineWidth: 1.6)
            c.stroke(Path(ellipseIn: CGRect(x: cx - 111.5, y: 148.6 - 7.2, width: 223, height: 14.4)),
                     with: .color(Color(red: 108 / 255, green: 122 / 255, blue: 145 / 255).opacity(0.3)), lineWidth: 1)
        }
    }

    /// The scale etched on the right wall at 25, 50, 75 and 100%, and the dotted even-pace line. Inside the
    /// liquid the same marks show in white.
    private func marks(_ c: inout GraphicsContext, inside: Bool) {
        let h = sim.holds(sim.scrub)
        let ink: Color = inside ? .white : (photoTheme?.cream ?? Theme.ink)
        for k in [0.25, 0.5, 0.75, 1.0] {
            let y: Double = Pocket.floor - k * Pocket.full
            c.stroke(Path { p in
                p.move(to: CGPoint(x: 291, y: y))
                p.addLine(to: CGPoint(x: 302, y: y))
            }, with: .color(ink.opacity(inside ? 0.75 : 0.3)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            // A label hides while the number passes over it.
            if !(y > sim.numY - 8 && y < sim.numY + 94) {
                c.draw(Text(Self.ml(h.cap * k)).font(Typography.caption).monospacedDigit()
                    .foregroundStyle(ink.opacity(inside ? 0.85 : 0.42)), at: CGPoint(x: 286, y: y), anchor: .trailing)
            }
        }
        let py: Double = Pocket.floor - sim.pace * Pocket.full
        c.stroke(Path { p in
            p.move(to: CGPoint(x: 95, y: py))
            p.addLine(to: CGPoint(x: 282, y: py))
        }, with: .color(ink.opacity(inside ? 0.75 : 0.3)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [1, 6]))
        c.draw(Text("even pace").font(Typography.caption).foregroundStyle(ink.opacity(inside ? 0.85 : 0.42)),
               // In from the glass's rounded side, which cut its first letter (18 Dec).
               at: CGPoint(x: 112, y: py + 9), anchor: .leading)
    }

    private func drawStream(_ g: inout GraphicsContext) {
        guard sim.streamHead > 0 else { return }
        let a = sim.streamA
        let b = sim.streamB
        let wob: Double = sin(sim.t * 26) * 1.2
        var path = Path()
        path.move(to: a)
        path.addCurve(to: b, control1: CGPoint(x: Double(a.x) + sim.streamDir * 7, y: Double(a.y) + 3),
                      control2: CGPoint(x: Double(b.x) + wob, y: Double(a.y) + 14))
        let piece = path.trimmedPath(from: sim.streamTail, to: sim.streamHead)
        g.stroke(piece, with: .color(tone), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        g.stroke(piece.offsetBy(dx: -1, dy: 0), with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
    }

    private func drawVials(_ g: inout GraphicsContext) {
        // Their shadows stay home; a lifted glass's shadow spreads and fades.
        for (i, home) in Pocket.homes.enumerated() {
            let v = sim.vials[i]
            let rx: Double = 24 + v.lift * 8
            var c = g
            c.opacity = 1 - v.lift * 0.55
            c.fill(Path(ellipseIn: CGRect(x: Double(home.x) - rx, y: Double(home.y) + 51 - 4.6, width: rx * 2, height: 9.2)),
                   with: .radialGradient(Gradient(stops: [.init(color: Self.shade.opacity(0.34), location: 0), .init(color: Self.shade.opacity(0.1), location: 0.6), .init(color: Self.shade.opacity(0), location: 1)]),
                                         center: CGPoint(x: home.x, y: Double(home.y) + 51), startRadius: 0, endRadius: rx))
        }
        // The one in your hand is drawn last, over the rest.
        let order = sim.vials.indices.sorted { a, b in (a == sim.carrying ? 1 : 0) < (b == sim.carrying ? 1 : 0) }
        for i in order {
            let v = sim.vials[i]
            g.drawLayer { c in
                c.translateBy(x: v.x, y: v.y)
                c.rotate(by: .radians(v.rot))
                c.scaleBy(x: 1 + v.lift * 0.06, y: 1 + v.lift * 0.06)
                var shell = Path()
                shell.move(to: CGPoint(x: -25, y: -52))
                shell.addLine(to: CGPoint(x: -25, y: 30))
                shell.addQuadCurve(to: CGPoint(x: -3, y: 52), control: CGPoint(x: -25, y: 52))
                shell.addLine(to: CGPoint(x: 3, y: 52))
                shell.addQuadCurve(to: CGPoint(x: 25, y: 30), control: CGPoint(x: 25, y: 52))
                shell.addLine(to: CGPoint(x: 25, y: -52))
                c.fill(Path { p in p.addPath(shell); p.closeSubpath() }, with: horizontal(Self.glassStops, -25, 25))

                let sol = Pocket.settle(v.f, v.th - v.rot)
                if sol.poly.count > 2 {
                    var liquid = Path()
                    liquid.addLines(sol.poly)
                    liquid.closeSubpath()
                    c.fill(liquid, with: .linearGradient(Gradient(stops: [
                        .init(color: tone.mix(with: .white, by: 0.26), location: 0),
                        .init(color: tone, location: 0.6),
                        .init(color: tone.mix(with: Color(hex: 0x0A1A30), by: 0.3), location: 1),
                    ]), startPoint: CGPoint(x: 0, y: -44), endPoint: CGPoint(x: 0, y: 50)))
                    c.drawLayer { r in
                        r.clip(to: liquid)
                        r.fill(Path(CGRect(x: -21, y: -52, width: 42, height: 100)), with: horizontal(Self.roundStops, -21, 21))
                    }
                    // The surface, seen from a little above.
                    let on = sol.poly.filter { abs(Double($0.x) * sol.nx + Double($0.y) * sol.ny - sol.d) < 0.01 }
                    if on.count >= 2, v.f > 0.015, let p = on.first, let q = on.last {
                        let mid = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
                        let rx: Double = hypot(Double(p.x - q.x), Double(p.y - q.y)) / 2
                        c.drawLayer { s in
                            s.translateBy(x: mid.x, y: mid.y)
                            s.rotate(by: .radians(v.th - v.rot))
                            s.fill(Path(ellipseIn: CGRect(x: -rx, y: -2.6, width: rx * 2, height: 5.2)), with: .color(tone.mix(with: .white, by: 0.42)))
                        }
                    }
                }
                streak(&c, CGRect(x: -17.5, y: -42, width: 3.4, height: 74), opacity: 0.8)
                c.stroke(shell, with: .color(Self.edge), lineWidth: 1)
                let rim = Path(ellipseIn: CGRect(x: -25, y: -55.4, width: 50, height: 6.8))
                c.fill(rim, with: .color(.white.opacity(0.26)))
                c.stroke(rim, with: .color(.white), lineWidth: 1.6)
            }
        }
    }

    // MARK: Words

    static func ml(_ value: Double) -> String {
        Int(max(0, value).rounded()).formatted(.number.grouping(.automatic))
    }

    static func clock(_ minute: Int) -> String {
        let date = Day.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }
}
