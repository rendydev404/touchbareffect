// Gerakan & interaksi tiap efek (CPU, sangat ringan). Gambarnya dibuat shader.swift di GPU.
import AppKit

enum EffectKind: String, CaseIterable {
    case petir, api, air, galaksi, musik

    var title: String { rawValue.capitalized }
    var index: Int { EffectKind.allCases.firstIndex(of: self)! }
    var symbol: String { ["bolt.fill", "flame.fill", "drop.fill", "sparkles", "waveform"][index] }
    var buttonColor: NSColor {
        let c: [(CGFloat, CGFloat, CGFloat)] = [(0.18, 0.04, 0.42), (0.62, 0.17, 0.02), (0.02, 0.30, 0.55), (0.28, 0.08, 0.45), (0.60, 0.08, 0.40)]
        return NSColor(srgbRed: c[index].0, green: c[index].1, blue: c[index].2, alpha: 1)
    }
    func make(size: CGSize) -> Scene {
        let s: Scene
        switch self {
        case .petir: s = PetirScene()
        case .api: s = ApiScene()
        case .air: s = AirScene()
        case .galaksi: s = GalaksiScene()
        case .musik: s = MusikScene()
        }
        s.kind = self
        s.w = Float(size.width); s.h = Float(size.height)
        return s
    }
    func icon() -> NSImage? { NSImage(systemSymbolName: symbol, accessibilityDescription: title) }

    static var saved: EffectKind {
        get { EffectKind(rawValue: UserDefaults.standard.string(forKey: "efek") ?? "") ?? .petir }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "efek") }
    }
}

func rf(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b) }
func chance(_ p: Float) -> Bool { Float.random(in: 0..<1) < p }

struct Finger { var id: NSObjectProtocol?; var x, y: Float; var k: Float = 0; var down = true; var vx: Float = 0; var timer: Float = 0 }
struct Particle { var x, y, vx, vy, size, life: Float; var age: Float = 0 }
struct Streak { var a, b: SIMD2<Float>; var seed: Int32 = 0; var life, power: Float; var width: Float = 1; var hue: Float = 0; var age: Float = 0; var vel = SIMD2<Float>(0, 0) }

class Scene {
    static let maxFingers = 8, maxStreaks = 20, maxParticles = 48, dataCount = 275
    var kind = EffectKind.petir
    var w: Float = 548, h: Float = 30
    var time: Float = rf(0, 500), flow: Float = rf(0, 500)
    var energy: Float = 0, flash: Float = 0, wind: Float = 0, drift: Float = 0, beat: Float = 0
    var fingers: [Finger] = [], particles: [Particle] = [], streaks: [Streak] = []
    var data = [Float](repeating: 0, count: Scene.dataCount)
    // baterai
    var level: Float = 1, charge: Float = 0, dim: Float = 1
    var cat: Cat?

    var catScripted = false

    func step(_ dt: Float) {}
    func keyPressed() {}
    func fingerDown(_ f: Finger) {}

    func update(_ dt: Float, keys: Int) {
        if keys > 0 {
            energy = min(1, energy + 0.11 * Float(keys))
            for _ in 0..<min(keys, 3) { keyPressed() }
        }
        energy *= exp(-dt * 0.75)               // pelan-pelan tenang lagi
        time += dt; if time > 10000 { time -= 10000 }
        flow += dt * (1 + 1.1 * energy); if flow > 10000 { flow -= 10000 }
        flash *= exp(-dt * 4)
        for i in fingers.indices {
            fingers[i].k += ((fingers[i].down ? 1 : 0) - fingers[i].k) * (1 - exp(-dt * (fingers[i].down ? 7 : 3.2)))
            fingers[i].vx *= exp(-dt * 6)
        }
        fingers.removeAll { !$0.down && $0.k < 0.01 }
        step(dt)
        for i in particles.indices { particles[i].age += dt; particles[i].x += particles[i].vx * dt; particles[i].y += particles[i].vy * dt }
        particles.removeAll { $0.age >= $0.life || $0.y > h + 3 || $0.y < -3 }
        if particles.count > Scene.maxParticles { particles.removeFirst(particles.count - Scene.maxParticles) }
        for i in streaks.indices { streaks[i].age += dt; streaks[i].a += streaks[i].vel * dt; streaks[i].b += streaks[i].vel * dt }
        streaks.removeAll { $0.age >= $0.life }
        if streaks.count > Scene.maxStreaks { streaks.removeFirst(streaks.count - Scene.maxStreaks) }
        cat?.update(dt, scene: self, keys: keys, scripted: catScripted)
    }

    func streakAlpha(_ s: Streak) -> Float { let k = s.age / s.life; return s.power * (1 - k * k) }

    func pack(_ u: inout [SIMD4<Float>]) {
        u[0] = [w, h, time, flow]
        u[1] = [energy, flash, wind, drift]
        u[2] = [level, charge, dim, Float(kind.index)]
        u[3] = [Float(min(fingers.count, Scene.maxFingers)), Float(streaks.count), Float(min(particles.count, Scene.maxParticles)), beat]
        for (i, f) in fingers.prefix(Scene.maxFingers).enumerated() { u[4 + i] = [f.x, f.y, f.k, 0] }
        for (i, s) in streaks.enumerated() {
            u[12 + i * 2] = [s.a.x, s.a.y, s.b.x, s.b.y]
            u[13 + i * 2] = [Float(s.seed), streakAlpha(s), s.width, s.hue]
        }
        for (i, p) in particles.prefix(Scene.maxParticles).enumerated() { u[52 + i] = [p.x, p.y, p.size, 1 - p.age / p.life] }
        if let cat { cat.pack(&u) } else { u[Cat.offset + 13] = .zero }
    }
}

// MARK: Petir
final class PetirScene: Scene {
    private var next: Float = 0.3

    private static func ih(_ x: Int32, _ y: Int32) -> Float {
        var n = UInt32(bitPattern: x) &* 374761393 &+ UInt32(bitPattern: y) &* 668265263
        n = (n ^ (n >> 13)) &* 1274126177; n ^= n >> 16
        return Float(n & 0xffff) / 65535
    }
    private static func jag(_ s: Float, _ seed: Int32) -> Float {
        var v: Float = 0, l: Float = 34, a: Float = 1
        for o in 0..<5 {
            let x = s / l, f = x.rounded(.down), sd = seed + Int32(o) * 57
            let p = ih(Int32(f), sd), q = ih(Int32(f) + 1, sd)
            v += (p + (q - p) * (x - f) - 0.5) * 2 * a; l *= 0.5; a *= 0.6
        }
        return v
    }
    private static func point(_ b: Streak, at s: Float) -> SIMD2<Float> {
        let d = b.b - b.a, L = max(0.01, (d * d).sum().squareRoot()), dir = d / L, e = min(14, L * 0.3)
        func ss(_ x: Float) -> Float { let k = max(0, min(1, x / e)); return k * k * (3 - 2 * k) }
        let off = jag(s, b.seed) * ss(s) * ss(L - s) * min(L * 0.14, 9)
        return b.a + dir * s + SIMD2(-dir.y, dir.x) * off
    }

    func strike(from a: SIMD2<Float>, to b: SIMD2<Float>, power: Float, life: Float = rf(0.18, 0.5), branches: Int = Int.random(in: 1...3)) {
        let m = Streak(a: a, b: b, seed: Int32.random(in: 0...30000), life: life, power: power, width: rf(0.9, 1.5), hue: Float(Int.random(in: 0...2)))
        streaks.append(m)
        let d = b - a, L = (d * d).sum().squareRoot()
        for _ in 0..<branches where L > 30 {
            let s = PetirScene.point(m, at: rf(L * 0.15, L * 0.8))
            let e = SIMD2(s.x + (d.x >= 0 ? 1 : -1) * rf(16, 75), rf(2, h - 2))
            streaks.append(Streak(a: s, b: e, seed: Int32.random(in: 0...30000), life: life * 0.85, power: power * 0.65, width: m.width * 0.55, hue: m.hue))
        }
        flash = max(flash, power * 0.9)
        for _ in 0..<Int.random(in: 4...9) {
            particles.append(Particle(x: b.x, y: b.y, vx: rf(-60, 60), vy: rf(-20, 45), size: rf(0.5, 1.1), life: rf(0.3, 0.8)))
        }
    }
    private func randomStrike(_ power: Float) {
        if Int.random(in: 0..<4) == 0 {
            let x = rf(20, w - 20); strike(from: [x + rf(-18, 18), h], to: [x + rf(-28, 28), 0], power: power)
        } else {
            let span = rf(w * 0.2, w * 0.8), x = rf(0, w - span)
            var a = SIMD2(x, rf(6, h - 6)), b = SIMD2(x + span, rf(6, h - 6))
            if Bool.random() { swap(&a, &b) }
            strike(from: a, to: b, power: power)
        }
    }
    private func strikeTo(_ f: Finger, life: Float, power: Float) {
        let dir: Float = f.x < 60 ? 1 : (f.x > w - 60 ? -1 : (Bool.random() ? 1 : -1))
        strike(from: [max(0, min(w, f.x + dir * rf(60, 190))), rf(3, h - 3)], to: [f.x, f.y], power: power, life: life, branches: 1)
    }
    override func keyPressed() { if chance(0.45 + 0.4 * energy) { randomStrike(0.45 + 0.5 * energy) } }
    override func fingerDown(_ f: Finger) { strikeTo(f, life: 0.4, power: 1); strikeTo(f, life: 0.3, power: 0.9) }
    override func step(_ dt: Float) {
        next -= dt
        if next <= 0 {
            randomStrike(rf(0.55, 1))
            next = Int.random(in: 0..<3) == 0 ? rf(0.05, 0.15) : rf(0.5, 2.2) / (1 + 2 * energy)
        }
        for i in fingers.indices where fingers[i].down {      // jari ditahan: petir terus menyambar ke jari
            fingers[i].timer += dt
            if fingers[i].timer > 0.11 { fingers[i].timer = 0; strikeTo(fingers[i], life: rf(0.14, 0.24), power: rf(0.6, 0.95)) }
        }
        for i in particles.indices { particles[i].vy -= 40 * dt; particles[i].vx *= exp(-dt * 1.2) }
        if chance(dt * 8) { particles.append(Particle(x: rf(0, w), y: rf(0, h), vx: rf(-8, 8), vy: rf(20, 40), size: rf(0.35, 0.7), life: rf(0.6, 1.3))) }
    }
    override func streakAlpha(_ s: Streak) -> Float { super.streakAlpha(s) * (Int(s.age * 24) % 3 == 1 ? 0.45 : 1) }
}

// MARK: Api
final class ApiScene: Scene {
    private var gust: Float = 0
    private func ember(_ x: Float, _ vx: Float, _ vy: Float) {
        particles.append(Particle(x: x, y: rf(5, 15), vx: vx, vy: vy, size: rf(0.4, 0.85), life: rf(0.7, 1.5)))
    }
    override func keyPressed() { ember(rf(0, w), rf(0, 14), rf(16, 30)) }
    override func fingerDown(_ f: Finger) { for _ in 0..<6 { ember(f.x + rf(-9, 9), rf(-18, 18), rf(16, 36)) } }
    override func step(_ dt: Float) {
        // geser jari = meniup api ke arah itu
        let push = fingers.reduce(Float(0)) { $0 + $1.vx } / 160
        gust += (max(-2.2, min(2.2, push)) - gust) * (1 - exp(-dt * 3))
        wind = 0.55 + 0.35 * sin(time * 0.37) + 0.2 * sin(time * 0.91 + 1.3) + gust
        drift += wind * 13 * dt; if abs(drift) > 20000 { drift = 0 }
        if chance(dt * (8 + 22 * energy)) { ember(rf(0, w), rf(0, 10), rf(9, 20)) }
        for i in particles.indices { particles[i].x += (wind * 24 + 7 * sin(particles[i].age * 6 + particles[i].size * 20)) * dt }
    }
}

// MARK: Air — permukaan air disimulasikan sungguhan (persamaan gelombang 1 dimensi)
final class AirScene: Scene {
    private var y = [Float](repeating: 0, count: Scene.dataCount), v = [Float](repeating: 0, count: Scene.dataCount)

    private var water: Float = 17

    func push(_ x: Float, _ force: Float, _ radius: Float) {
        let c = Int(x / 2), r = Int(radius)
        for i in max(0, c - r * 2)...max(0, min(y.count - 1, c + r * 2)) where i < y.count {
            let d = Float(i - c) / radius * 1.4; v[i] += force * exp(-d * d)
        }
    }
    private func bubble(_ x: Float) {
        particles.append(Particle(x: x, y: rf(1, 5), vx: rf(-3, 3), vy: rf(6, 13), size: rf(0.5, 1.1), life: rf(0.8, 1.6)))
    }
    override func keyPressed() { push(rf(10, w - 10), -rf(40, 70), 3) }      // tiap ketikan = tetes hujan
    override func fingerDown(_ f: Finger) { push(f.x, -75, 5); for _ in 0..<5 { bubble(f.x + rf(-8, 8)) } }
    override func step(_ dt: Float) {
        for f in fingers where f.down {
            push(f.x, -190 * dt, 4)
            if abs(f.vx) > 4 {                                                // geseran jari mendorong ombak
                let s: Float = f.vx > 0 ? 1 : -1, p = min(abs(f.vx), 260)
                push(f.x + s * 9, p * 3.2 * dt, 4); push(f.x - s * 7, -p * 2.2 * dt, 4)
            }
        }
        if chance(dt * 0.5) { push(rf(0, w), -rf(18, 34), 4) }
        if chance(dt * 2.5) { bubble(rf(0, w)) }
        let n = y.count, sub = 4, h2 = dt / Float(sub)
        y.withUnsafeMutableBufferPointer { y in v.withUnsafeMutableBufferPointer { v in
            for _ in 0..<sub {
                for i in 0..<n {
                    let l = y[max(0, i - 1)], r = y[min(n - 1, i + 1)]
                    v[i] += ((l + r - 2 * y[i]) * 1500 - y[i] * 5) * h2
                }
                let damp = exp(-h2 * 0.9)
                for i in 0..<n { v[i] *= damp; y[i] = max(-13, min(11, y[i] + v[i] * h2)) }
            }
        } }
        water += ((cat == nil ? 17 : 11) - water) * (1 - exp(-dt * 2))          // air surut sedikit supaya perahu kucing muat
        for i in 0..<n {
            let x = Float(i) * 2
            let swell = 1.5 * sin(x * 0.026 + time * 0.9) + 0.9 * sin(x * 0.061 - time * 1.3) + 0.45 * sin(x * 0.13 + time * 2.1)
            data[i] = max(2, water + swell * (1 + energy) + y[i])
        }
        particles.removeAll { $0.y > data[max(0, min(n - 1, Int($0.x / 2)))] - 1 }
    }
}

// MARK: Galaksi
final class GalaksiScene: Scene {
    private func shoot() {
        let x = rf(0, w), s: Float = Bool.random() ? 1 : -1, len = rf(22, 50)
        streaks.append(Streak(a: [x, rf(20, 29)], b: [x + s * len, rf(6, 18)], life: rf(0.35, 0.7), power: rf(0.7, 1.1), vel: [s * rf(160, 300), -rf(8, 20)]))
    }
    override func keyPressed() { if chance(0.6) { shoot() } }
    override func step(_ dt: Float) {
        flow += dt * 5 * energy
        if chance(dt * 0.22) { shoot() }
        for f in fingers where f.down && chance(dt * 22) {
            let a = rf(0, 6.28), r = rf(28, 60)
            particles.append(Particle(x: f.x + cos(a) * r, y: f.y + sin(a) * r * 0.3, vx: 0, vy: 0, size: rf(0.4, 0.8), life: 1.2))
        }
        for i in particles.indices {                                          // bintang tersedot sambil berputar
            guard let f = fingers.first else { continue }
            let dx = f.x - particles[i].x, dy = f.y - particles[i].y, r = max(4, (dx * dx + dy * dy).squareRoot()), g = 1500 / r * f.k
            particles[i].vx += (dx / r * g - dy / r * g * 0.4) * dt * 2; particles[i].vy += (dy / r * g + dx / r * g * 0.1) * dt * 2
            if r < 6 { particles[i].age = 99 }
        }
    }
}

// MARK: Musik
final class MusikScene: Scene {
    var analyzer: AudioAnalyzer?
    private var quiet: Float = 1
    override func step(_ dt: Float) {
        let bands = analyzer?.bands(dt) ?? []
        let loud = bands.max() ?? 0
        quiet += ((loud > 0.03 ? 0 : 1) - quiet) * (1 - exp(-dt * (loud > 0.03 ? 8 : 1.2)))
        var bass: Float = 0
        for i in 0..<32 {
            let idle = 0.10 + 0.09 * sin(time * 1.6 - Float(i) * 0.42) + 0.05 * sin(time * 2.7 + Float(i) * 0.9)
            var t = max(bands.isEmpty ? 0 : bands[i], idle * quiet) + energy * 0.18 * rf(0.4, 1)
            for f in fingers { let d = (abs(f.x - w / 2) / (w / 64) - Float(i)) / 3; t += f.k * 0.6 * exp(-d * d) }
            t = min(1, t)
            data[i] += (t - data[i]) * (1 - exp(-dt * (t > data[i] ? 32 : 8)))     // naik cepat, turun lembut
            if i < 5 { bass += bands.isEmpty ? 0 : bands[i] / 5 }
        }
        beat += (bass * bass - beat) * (1 - exp(-dt * (bass * bass > beat ? 30 : 6)))
    }
}
