import Cocoa
import QuartzCore

// Snow, whatever Claude is doing: flakes fall over the whole bar and a drift slowly builds up along
// the bottom. While Claude is ready, some also settles on the mascot's head until it hops.
// It runs on its own clock, not the mood's, so the drift carries over when the status changes.

enum Snow {
    private static var start = CACurrentMediaTime()

    /// Seconds it has been snowing, or nil when it's switched off.
    static var time: Double? { enabled ? CACurrentMediaTime() - start : nil }

    /// Menu bar icon → "Snow". Switching it on starts with bare ground.
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "snow") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "snow")
            if newValue { start = CACurrentMediaTime() }
        }
    }

    private static let white = CGColor(srgbRed: 0.93, green: 0.96, blue: 1, alpha: 1)
    private static let shade = CGColor(srgbRed: 0.70, green: 0.80, blue: 0.93, alpha: 1)

    /// Stable pseudo-random value in 0..<1 for a flake / column.
    private static func rand(_ a: Int, _ b: Int = 0) -> Double {
        var h = UInt64(bitPattern: Int64(a &* 73_856_093 ^ b &* 19_349_663)) &+ 0x9E37_79B9_7F4A_7C15
        h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((h ^ (h >> 31)) >> 40) / Double(1 << 24)
    }

    // MARK: Drift (measured for a 30 pt high bar, scaled by `k` for other heights)

    private static let column: CGFloat = 1.5

    /// The drift builds up, melts away and starts over, so there's always some piling up to see.
    private static let driftCycle = 600.0, meltDuration = 30.0

    /// Height of the drift: a dusting after a few seconds, nearly full after two minutes.
    private static func driftHeight(_ col: Int, _ t: Double) -> CGFloat {
        let x = Double(col) * Double(column)
        let full = 3.4 + 1.1 * sin(x / 21) + 0.6 * sin(x / 8.3 + 1) + 0.6 * (rand(col, 7) - 0.5)
        let u = t.truncatingRemainder(dividingBy: driftCycle)
        let melt = min(1, (driftCycle - u) / meltDuration)
        let h = full * (1 - exp(-max(0, u - 2) / 40)) * melt
        return CGFloat((h * 2).rounded() / 2)      // half points: whole pixels on the Touch Bar
    }

    /// Drawn in front of the mascot, so its feet sink in.
    static func drawDrift(_ c: CGContext, bounds: CGRect, t: Double) {
        let k = bounds.height / 30
        var top: [CGRect] = [], base: [CGRect] = []
        for i in 0..<Int((bounds.width / (column * k)).rounded(.up)) {
            let h = driftHeight(i, t) * k
            guard h > 0 else { continue }
            let x = bounds.minX + CGFloat(i) * column * k
            let cap = min(h, 1.5 * k)
            top.append(CGRect(x: x, y: bounds.maxY - h, width: column * k, height: cap))
            if h > cap { base.append(CGRect(x: x, y: bounds.maxY - h + cap, width: column * k, height: h - cap)) }
        }
        c.saveGState()
        c.clip(to: bounds)
        c.setShouldAntialias(false)
        c.setFillColor(shade); c.fill(base)
        c.setFillColor(white); c.fill(top)
        c.restoreGState()
    }

    // MARK: Flakes

    /// Drawn behind the mascot and the text.
    static func drawFlakes(_ c: CGContext, bounds: CGRect, t: Double) {
        let k = bounds.height / 30
        c.saveGState()
        c.clip(to: bounds)
        c.setFillColor(white)
        for i in 0..<max(6, Int(bounds.width / k / 8)) {
            let near = rand(i, 1)                              // near flakes are bigger, brighter and faster
            let fall = 5.5 - 2.5 * near                        // seconds from top to bottom
            let time = t - rand(i, 2) * fall                   // staggered, so it starts gently
            guard time >= 0 else { continue }
            let round = Int(time / fall)
            let prog = time / fall - Double(round)
            let sway = 2.5 * sin(t * 1.3 + rand(i, 3) * 2 * .pi)
            let x = CGFloat(rand(i, 100 + round)) * bounds.width + CGFloat(sway) * k
            let y = CGFloat(-2 + 33 * prog) * k
            let size = (near > 0.6 ? 1.5 : 1) * k
            let col = max(0, Int(x / (column * k)))
            guard y < bounds.height - driftHeight(col, t) * k else { continue }     // landed
            c.setAlpha(CGFloat(0.3 + 0.45 * near))
            c.fill(CGRect(x: bounds.minX + x, y: bounds.minY + y, width: size, height: size))
        }
        c.restoreGState()
    }

    // MARK: On the mascot (its unit grid: head top at y = 0, x 11...96)

    private static let cell: CGFloat = 8.5                     // ten columns across the head

    /// Snow on the head, `age` seconds after it last came off.
    static func drawHeadSnow(_ c: CGContext, age: Double) {
        c.setFillColor(white)
        for i in 0..<10 {
            let edge = i == 0 || i == 9
            let full = edge ? 4.0 : 8 + 4 * rand(i, 11)
            let h = CGFloat((full * min(1, age / 6) / 2).rounded() * 2)
            if h > 0 { c.fill(CGRect(x: 11 + CGFloat(i) * cell, y: -h, width: cell + 0.2, height: h + 0.3)) }
        }
    }

    /// Clumps thrown off by the hop, `age` seconds after it. `x` is where the mascot stands.
    static func drawShakeOff(_ c: CGContext, x: CGFloat, age: Double) {
        guard age < 0.8 else { return }
        c.setFillColor(white)
        for i in 0..<10 {
            let side = (Double(i) - 4.5) / 4.5
            let px = 11 + (Double(i) + 0.5) * Double(cell) + (side * 75 + 20 * (rand(i, 21) - 0.5)) * age
            let py = -20 - (30 + 30 * rand(i, 22)) * age + 200 * age * age
            let size = 4 + 3 * rand(i, 23)
            c.fill(CGRect(x: x + CGFloat(px - size / 2), y: CGFloat(py), width: CGFloat(size), height: CGFloat(size)))
        }
    }
}
