// Kucing: tingkah + kerangka (CPU, ringan). Digambar oleh fungsi kucing() di shader.swift.
// Koordinat lokal: (0,0) = lantai di bawah badan, menghadap +x, satuan point.
import Foundation
import simd

// Pose = titik-titik kerangka. Pindah pose selalu dihaluskan, jadi tidak pernah "loncat".
struct Pose {
    static let hip = 0, chest = 1, head = 2, legFB = 3, legNB = 4, legFF = 5, legNF = 6, tailA = 7, tailB = 8, mood = 9, face = 10
    // mood = (rotasi, bulu berdiri, telinga rebah, mulut) ; face = (pipi merah, mata senyum, mata terbuka, -)
    var v: [SIMD4<Float>]

    static let stand = Pose(v: [
        [-6.5, 8.4, 4.1, 0], [4.2, 8.8, 3.8, 0], [9.2, 14.0, 5.9, 0],
        [-5.0, 7, -4.6, 1.2], [-8.0, 7, -8.2, 1.2], [6.2, 7, 6.8, 1.2], [3.4, 7, 3.4, 1.2],
        [-10, 9.5, -15, 9], [-18, 14, -15.5, 20], [0, 0, 0, 0], [0, 0, 1, 0]])
    static let sit = Pose(v: [
        [-3.2, 5.6, 5.3, 0], [1.6, 9.0, 4.2, 0], [4.4, 15.2, 5.9, 0],
        [-2, 3, 2.2, 1.2], [-4, 3, 0.2, 1.2], [4.4, 7.5, 6.4, 1.2], [2.4, 7.5, 3.8, 1.2],
        [-7.5, 3.2, -13, 0.8], [-17, 2.2, -18.5, 7], [0, 0, 0, 0], [0, 0, 1, 0]])
    static let curl = Pose(v: [
        [-4.4, 5.2, 5.3, 0], [2.6, 5.0, 4.8, 0], [7.4, 6.2, 5.8, -0.14],
        [-2, 2.5, 0, 1.6], [-4, 2.5, -2, 1.6], [4, 2.5, 8, 1.4], [3, 2.5, 6, 1.4],
        [-8.5, 3.6, -11, -0.6], [-3, 0.6, 4.5, 1.5], [0, 0, 0.15, 0], [0, 0, 0, 0]])
    static let crouch = Pose(v: [
        [-6.5, 8.2, 4.3, 0], [4.4, 5.2, 3.8, 0], [9.8, 8.0, 5.9, 0],
        [-5, 6, -4, 1.2], [-8, 6, -7.5, 1.2], [6, 4, 10, 1.2], [4, 4, 7.5, 1.2],
        [-10, 10, -14, 14], [-18, 14, -19, 20], [0, 0, 0.25, 0], [0, 0, 1.12, 0]])
    static let leap = Pose(v: [
        [-7.5, 8.2, 4.0, 0], [4.8, 9.8, 3.7, 0], [10.5, 14.0, 5.9, 0.08],
        [-7, 7, -13, 3.6], [-8.5, 7, -15, 4.6], [6.5, 8.5, 14, 7.2], [5, 8, 12.5, 5.6],
        [-11, 9, -16, 9], [-20, 11, -23, 14], [0.1, 0, 0.2, 0], [0, 0, 1.12, 0]])
    static let arch = Pose(v: [
        [-4.2, 11.8, 4.2, 0], [2.8, 11.6, 4.1, 0], [8.4, 13.2, 5.9, 0.05],
        [-3, 9, -2.4, 1.2], [-5.4, 9, -5.2, 1.2], [4.6, 9, 4.8, 1.2], [2, 9, 2.2, 1.2],
        [-7.5, 13, -11, 16], [-12, 21, -9.5, 26], [0, 1, 1, 0.25], [0, 0, 1.3, 0]])
    static let type = Pose(v: [
        [-3.6, 5.6, 5.3, 0], [1.6, 8.6, 4.2, 0], [5.2, 14.4, 5.9, -0.1],
        [-2, 3, 2.2, 1.2], [-4, 3, 0.2, 1.2], [4.4, 7.6, 12.4, 3.1], [3.4, 7.2, 10.6, 3.0],
        [-7.8, 3.2, -13, 0.8], [-17, 2.2, -18.5, 8], [0, 0, 0, 0], [0, 0, 1, 0]])
    static let float = Pose(v: [
        [-5.4, 8.2, 4.3, 0], [3.6, 9.4, 3.9, 0], [8.8, 14.2, 5.9, 0.05],
        [-4, 6, -3, 1.4], [-7, 6, -9, 2], [6, 7.5, 10, 4], [4, 7, 6, 2.4],
        [-9, 8.5, -14, 6], [-17, 11, -20, 8], [0, 0, 0, 0], [0, 0, 1, 0]])
}

struct Icon { var x, y: Float; var type: Float; var age: Float = 0; var life: Float = 1.3 }   // 0 hati, 1 Z, 2 !, 3 not

final class Cat {
    enum State { case sit, stand, walk, run, crouch, leap, play, type, pet, scared, sleep, yawn, groom }
    static let offset = 100, slots = 22         // posisi di buffer shader

    private(set) var state = State.sit
    var x: Float = 274, idle: Float = 0, tired = false, lively = false
    var keyboardHeat: Float = 0
    private var y: Float = 0, vx: Float = 0, vy: Float = 0, dir: Float = 1, face: Float = 1, scale: Float = 0.9
    private var p = Pose.sit
    private var t: Float = rf(0, 50), stateTime: Float = 0, plan: Float = 2, gait: Float = 0, target: Float = 274
    private var blink: Float = 2, look = SIMD2<Float>(0, 0), lookTo = SIMD2<Float>(0, 0), lookTimer: Float = 0
    private var chase: Float = 0, stroking = false, fingerCount = 0, iconTimer: Float = 0
    private var scareWait: Float = 4, tapL: Float = 0, tapR: Float = 0, left = false, spin: Float = 0
    private var laptop: Float = 0, boat: Float = 0, helmet: Float = 0, phones: Float = 0
    private var icons: [Icon] = []

    private func go(_ s: State, _ d: Float = 0) { if s != state { state = s; stateTime = 0 }; if d > 0 { plan = d } }
    private func icon(_ type: Float, _ dx: Float = 0) {
        if icons.count >= 6 { icons.removeFirst() }
        let h = p.v[Pose.head]
        icons.append(Icon(x: x + (h.x * face + dx) * scale, y: y + (h.y + 7) * scale, type: type))
    }
    func force(_ s: State) { state = s; stateTime = 0; plan = 99; target = 520; if s == .leap { vy = 46; vx = 60 }; if s == .scared { vy = 34; icon(2) } }      // untuk render preview

    func update(_ dt: Float, scene: Scene, keys: Int, scripted: Bool = false) {
        t += dt; stateTime += dt; plan -= dt; chase -= dt; scareWait -= dt; iconTimer -= dt
        let kind = scene.kind, w = scene.w, floating = kind == .air || kind == .galaksi
        let wantScale: Float = kind == .air ? 0.66 : (kind == .galaksi ? (state == .play ? 0.66 : 0.78) : 0.92)
        scale += (wantScale - scale) * (1 - exp(-dt * 6))
        keyboardHeat = min(2.4, keyboardHeat * exp(-dt * 0.9) + Float(keys) * 0.22)
        if keys > 0 { left.toggle(); if left { tapL = 1 } else { tapR = 1 } }
        tapL *= exp(-dt * 14); tapR *= exp(-dt * 14)

        if !scripted { decide(dt, scene, floating) }
        move(dt, scene, floating, w)
        pose(dt, scene, floating)

        for i in icons.indices { icons[i].age += dt; icons[i].y += 5 * dt; icons[i].x += sin(icons[i].age * 5) * 4 * dt }
        icons.removeAll { $0.age > $0.life }
    }

    // MARK: Keputusan
    private func decide(_ dt: Float, _ scene: Scene, _ floating: Bool) {
        let touching = scene.fingers.last { $0.down }, count = scene.fingers.filter(\.down).count
        if let f = touching {
            if count > fingerCount { stroking = abs(f.x - x) < 15 * scale }          // jari mendarat di badan = dielus
            if stroking && abs(f.x - x) > 24 { stroking = false }                     // jari menjauh = diajak main
            if !stroking { target = f.x; chase = 1.6 }
        } else { stroking = false }
        fingerCount = count

        if state == .leap && !floating { return }                                     // selesaikan lompatan dulu
        if stroking { go(.pet); return }
        if state == .pet { if stateTime > 0.4 { go(.sit, 2) }; return }
        if chase > 0 {
            let d = target - x - dir * 9 * scale, gap = abs(target - x)
            if floating { if gap > 14 { go(.run) } else { go(.play) } }
            else if state == .crouch { if stateTime > 0.28 { leapTo(target) } }
            else if gap > 34 { go(.run) }
            else if abs(d) > 7 { dir = target > x ? 1 : -1; go(.crouch) }
            else { go(.play) }
            return
        }
        if state == .scared { if stateTime > 1.1 { go(.stand, 1) }; return }
        if scene.kind == .petir, scene.flash > 0.7, scareWait < 0, state != .type, chance(0.4) {
            scareWait = rf(9, 18); vy = 34; icon(2); go(.scared); return
        }
        if keyboardHeat > 0.35 || (state == .type && keyboardHeat > 0.08) { go(.type); return }
        if state == .type { go(.sit, 2) }

        if idle > 45 {
            if state == .yawn { if stateTime > 1.8 { go(.sleep) } } else if state != .sleep { go(.yawn) }
            return
        }
        if state == .sleep { go(.yawn, 1.6); return }
        if state == .walk && abs(target - x) < 3 { go(.sit, rf(2.5, 6)); return }
        if state == .run || state == .play || state == .crouch { go(.sit, rf(1.5, 3)) }
        guard plan <= 0 else { return }
        let r = rf(0, 1), calm: Float = tired ? 0.75 : (scene.kind == .api ? 0.55 : 0.35)
        if r < calm { go(.sit, rf(3, 7)) }
        else if r < calm + 0.14 { go(.groom, 2.8) }
        else if r < calm + 0.20 { go(.stand, rf(1.5, 3)) }
        else {
            target = rf(30, scene.w - 30)
            if abs(target - x) > 170 { target = x + (target > x ? 170 : -170) }
            go(.walk, 30)
        }
    }

    private func leapTo(_ tx: Float) {
        let d = tx - x - (tx > x ? 9 : -9) * scale
        vy = 46; vx = max(-95, min(95, d / 0.5)); go(.leap)
    }

    // MARK: Gerak
    private func move(_ dt: Float, _ scene: Scene, _ floating: Bool, _ w: Float) {
        let pep: Float = tired ? 0.55 : (lively ? 1.25 : 1)
        var want: Float = 0
        let gap = target - x, near = min(1, abs(gap) / 10)
        if state == .walk { want = (gap > 0 ? 1 : -1) * 20 * pep * max(0.3, near) }
        if state == .run { want = (gap > 0 ? 1 : -1) * (floating ? 75 : 125) * pep * near }
        if floating && state == .walk { want *= 0.8 }
        if state != .leap || floating { vx += (want - vx) * (1 - exp(-dt * (floating ? 2.2 : 9))) }
        if abs(want) > 4, abs(gap) > 4 { dir = want > 0 ? 1 : -1 }
        x += vx * dt
        if x < 16 { x = 16; vx = max(0, vx) }; if x > w - 16 { x = w - 16; vx = min(0, vx) }
        face += (dir - face) * (1 - exp(-dt * 13))

        if scene.kind == .air {
            let i = max(1, min(Scene.dataCount - 2, Int(x / 2)))
            let level = (scene.data[max(0, i - 4)] + scene.data[i] + scene.data[min(Scene.dataCount - 1, i + 4)]) / 3
            y += (level + 0.4 - y) * (1 - exp(-dt * 14)); vy = 0
            if abs(vx) > 22 { (scene as? AirScene)?.push(x - dir * 13, -abs(vx) * 1.1 * dt, 3) }
        } else if scene.kind == .galaksi {
            y += ((state == .play ? 8.5 : 4.2 + 1.7 * sin(t * 0.9)) - y) * (1 - exp(-dt * 3)); vy = 0
        } else {
            vy -= 180 * dt; y += vy * dt
            if y <= 0 {
                y = 0; vy = 0
                if state == .leap { vx *= 0.3; go(.play); for _ in 0..<3 { scene.particles.append(Particle(x: x + dir * 9, y: 2, vx: rf(-25, 25), vy: rf(8, 22), size: 0.5, life: 0.5)) } }
            }
        }
    }

    // MARK: Pose
    private func pose(_ dt: Float, _ scene: Scene, _ floating: Bool) {
        var q = Pose.sit, speed: Float = 11
        let boatMode = scene.kind == .air, space = scene.kind == .galaksi
        let tail = sin(t * 1.7), breath = sin(t * 2.1)
        switch state {
        case .sit:
            q.v[Pose.tailB].w += 2.5 * tail; q.v[Pose.tailB].z -= 1.2 * tail
            q.v[Pose.chest].z += 0.12 * breath
            if scene.kind == .api { q.v[Pose.face].y = 0.5 + 0.5 * sin(t * 0.7); q.v[Pose.face].x = 0.5 }       // menghangatkan badan
        case .stand, .walk, .run:
            q = .stand
            if state == .run { speed = 24 }
            let v = abs(vx); gait += dt * (state == .run ? 17 : 2.6 + v * 0.28)
            let k = min(1, v / 14), run = min(1, max(0, (v - 40) / 50))
            let phase: [Float] = run > 0.5 ? [0.4, 0, 3.5, 3.1] : [3.14, 0, 1.57, 4.71]
            for i in 0..<4 {
                let a = gait + phase[i], amp = k * (2.6 + 3.6 * run)
                q.v[3 + i].z += amp * cos(a); q.v[3 + i].w += k * max(0, -sin(a)) * (1.5 + 1.8 * run)
            }
            let bob = sin(gait * (run > 0.5 ? 1 : 2)) * k * (0.35 + 1.0 * run)
            q.v[Pose.hip].y += bob; q.v[Pose.chest].y -= bob * 0.8; q.v[Pose.head].y -= bob * 0.5
            q.v[Pose.hip].y -= 1.2 * run; q.v[Pose.chest].y -= 1.0 * run; q.v[Pose.head] += [1.2 * run, -1.8 * run, 0, 0]
            q.v[Pose.tailB].w += 2 * tail - 7 * run; q.v[Pose.tailB].z += 1.5 * tail - 4 * run
            q.v[Pose.mood].z = 0.35 * run
        case .crouch:
            q = .crouch; speed = 22
            let wig = sin(stateTime * 34); q.v[Pose.hip].x += 0.6 * wig; q.v[Pose.hip].y += 0.35 * wig; q.v[Pose.tailB].z += 2.5 * wig
        case .leap:
            q = .leap; speed = 24; q.v[Pose.mood].x = max(-0.3, min(0.3, vy * 0.006))
        case .play:
            let a = sin(t * 13), b = cos(t * 13)
            q.v[Pose.legNF] = [3.4, 8, 10.5 + a, 6.2 + 3.2 * b]; q.v[Pose.legFF] = [4.6, 8, 10.5 - a, 6.2 - 3.2 * b]
            q.v[Pose.head].x += 0.8; q.v[Pose.face].z = 1.15; q.v[Pose.tailB].z += 2 * a; speed = 22
        case .type:
            q = .type; speed = 30
            let panic = max(0, min(1, keyboardHeat - 1.1))
            q.v[Pose.legNF].w += 2.6 * (1 - tapL) - 1.2; q.v[Pose.legFF].w += 2.6 * (1 - tapR) - 1.2
            q.v[Pose.head].x += panic * 0.35 * sin(t * 43); q.v[Pose.head].y += 0.4 * (tapL - tapR)
            q.v[Pose.face].z = 0.92 + 0.35 * panic; q.v[Pose.mood].z = 0.7 * panic; q.v[Pose.mood].y = 0.45 * panic
            q.v[Pose.tailB].w += (2 + 3 * panic) * sin(t * (2 + 9 * panic))
        case .pet:
            let purr = 0.14 * sin(t * 70), rub = sin(t * 3.2)
            q.v[Pose.head] += [0.5 * rub + purr, 0.7 + 0.4 * rub, 0, 0.14 * rub]
            q.v[Pose.hip].x += purr; q.v[Pose.face] = [1, 1, 1, 0]; q.v[Pose.tailB].w += 4 * sin(t * 2.6)
            if iconTimer <= 0 { icon(0, rf(-5, 5)); iconTimer = 0.55 }
        case .scared:
            q = .arch; speed = 26; q.v[Pose.hip].x += 0.25 * sin(t * 60); q.v[Pose.head].x += 0.25 * sin(t * 57)
        case .sleep:
            q = .curl; speed = 4
            q.v[Pose.hip].z += 0.28 * sin(t * 1.5); q.v[Pose.chest].z += 0.22 * sin(t * 1.5); q.v[Pose.head].y += 0.25 * sin(t * 1.5)
            if iconTimer <= 0 { icon(1, 4); iconTimer = 1.5 }
        case .yawn:
            let k = sin(min(1, stateTime / 1.6) * Float.pi)
            q.v[Pose.head] += [0, 1.0 * k, 0, 0.22 * k]; q.v[Pose.mood].w = k; q.v[Pose.mood].z = 0.5 * k; q.v[Pose.face].z = 1 - 0.95 * k
        case .groom:
            let k = sin(t * 9)
            q.v[Pose.legNF] = [3.2, 8, 7.4, 10.4 + 1.1 * k]; q.v[Pose.head] += [0.3, -1.5 + 0.5 * k, 0, -0.2]; q.v[Pose.face].z = 0.12
        }
        if space {                                             // melayang, kaki mengayuh pelan
            let calm = state == .sleep || state == .pet || state == .type
            if !calm {
                let keep = (q.v[Pose.face], q.v[Pose.mood]); q = .float; q.v[Pose.face] = keep.0; q.v[Pose.mood] = keep.1
                for i in 0..<4 { let a = t * (1.6 + abs(vx) * 0.12) + Float(i) * 1.6; q.v[3 + i].z += 1.6 * sin(a); q.v[3 + i].w += 1.2 * cos(a) }
                q.v[Pose.tailB] += [0, 1.5 * tail, 0, 4 * tail]
                if state == .play { spin += dt * 4.5 }
            }
            q.v[Pose.mood].x += 0.16 * sin(t * 0.6)
            speed = min(speed, 7)
        } else if boatMode, [.stand, .walk, .run, .leap, .crouch].contains(state) { q = .sit; q.v[Pose.tailB].w += 2.5 * tail }
        if state != .play || !space { let turn = 2 * Float.pi; let goal = (spin / turn).rounded() * turn; spin += (goal - spin) * (1 - exp(-dt * 2.5)); if abs(goal - spin) < 0.01 { spin = 0 } }
        if boatMode {                                          // miring mengikuti ombak
            let i = max(4, min(Scene.dataCount - 5, Int(x / 2)))
            q.v[Pose.mood].x += max(-0.3, min(0.3, (scene.data[i + 4] - scene.data[i - 4]) / 16)) * (dir > 0 ? 1 : -1)
        }
        if scene.kind == .musik, scene.beat > 0.02, state != .sleep {      // goyang ikut beat
            let b = min(1, scene.beat * 1.6)
            q.v[Pose.head] += [0, -2.4 * b, 0, 0.16 * sin(t * 5)]; q.v[Pose.chest].y -= 0.9 * b; q.v[Pose.hip].z += 0.35 * b
            if state == .sit { q.v[Pose.face].y = 1 }
            if iconTimer <= 0, b > 0.3 { icon(3, rf(-6, 8)); iconTimer = rf(0.8, 1.6) }
        }
        if tired, state != .scared, state != .play { q.v[Pose.face].z = min(q.v[Pose.face].z, 0.5); q.v[Pose.head].y -= 0.8; q.v[Pose.mood].z = max(q.v[Pose.mood].z, 0.3) }

        blink -= dt; if blink < 0 { blink = chance(0.2) ? 0.25 : rf(1.8, 5) }
        if blink < 0.11 { q.v[Pose.face].z = 0 }
        let e = 1 - exp(-dt * speed), fast = 1 - exp(-dt * 30)
        for i in 0..<p.v.count { p.v[i] += (q.v[i] - p.v[i]) * (i == Pose.face ? fast : e) }

        lookTimer -= dt
        if chase > 0 || stroking { lookTo = [max(-1, min(1, (target - x) / 30 * dir)), 0] }
        else if state == .type { lookTo = [0.8, -0.7] }
        else if lookTimer < 0 { lookTimer = rf(0.8, 3); lookTo = [rf(-0.8, 1), rf(-0.4, 0.5)] }
        look += (lookTo - look) * (1 - exp(-dt * 12))

        func ease(_ a: inout Float, _ on: Bool) { a += ((on ? 1 : 0) - a) * (1 - exp(-dt * 8)) }
        ease(&laptop, state == .type && !boatMode && !space); ease(&boat, boatMode); ease(&helmet, space); ease(&phones, scene.kind == .musik)
    }

    func pack(_ u: inout [SIMD4<Float>]) {
        let o = Cat.offset
        u[o] = [x, y, face, scale]
        for i in 0..<11 { u[o + 1 + i] = p.v[i] }
        u[o + 10].x += spin
        u[o + 12] = [look.x, look.y, laptop, boat]
        u[o + 13] = [helmet, phones, Float(icons.count), 1]
        for (i, c) in icons.enumerated() { u[o + 14 + i] = [c.x, c.y, c.type, min(1, c.age * 6) * min(1, (c.life - c.age) * 2.5)] }
    }
}
