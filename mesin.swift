// Renderer Metal + sumber data: suara sistem dan baterai.
import AppKit
import Metal
import Accelerate
import CoreAudio
import IOKit.ps

final class Renderer {
    static let shared = Renderer()
    let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState
    private var u = [SIMD4<Float>](repeating: .zero, count: Cat.offset + Cat.slots)

    private init() {
        device = MTLCreateSystemDefaultDevice()!
        queue = device.makeCommandQueue(maxCommandBufferCount: 3)!
        let lib: MTLLibrary
        do { lib = try device.makeLibrary(source: shaderSource, options: nil) } catch { fatalError("shader: \(error)") }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "vmain"); d.fragmentFunction = lib.makeFunction(name: "fmain")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try! device.makeRenderPipelineState(descriptor: d)
    }

    func draw(_ scene: Scene, to tex: MTLTexture, present: MTLDrawable? = nil, wait: Bool = false) {
        scene.pack(&u)
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = tex
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        guard let cb = queue.makeCommandBufferWithUnretainedReferences(), let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        e.setRenderPipelineState(pipeline)
        e.setFragmentBytes(u, length: u.count * 16, index: 0)
        e.setFragmentBytes(scene.data, length: scene.data.count * 4, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        if let present { cb.present(present) }
        cb.commit()
        if wait { cb.waitUntilCompleted() }
    }
}

// MARK: - Suara sistem → 32 pita frekuensi. Hanya aktif saat efek Musik tampil. Tidak ada yang direkam ke file.
final class AudioAnalyzer {
    private static let n = 2048
    private var ring = [Float](repeating: 0, count: AudioAnalyzer.n), pos = 0, fresh = false
    private var lock = os_unfair_lock_s()
    private var tap = AudioObjectID(0), agg = AudioObjectID(0), proc: AudioDeviceIOProcID?
    private var rate: Float = 48000, peak: Float = -20
    private let q = DispatchQueue(label: "petirbar.audio", qos: .userInteractive)
    private let fft = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: AudioAnalyzer.n, isHalfWindow: false)
    private var re = [Float](repeating: 0, count: 1024), im = [Float](repeating: 0, count: 1024), mag = [Float](repeating: 0, count: 1024)
    private var out = [Float](repeating: 0, count: 32), silent: Float = 0
    private(set) var status = "belum mulai"

    // macOS menahan panggilan ini selama menunggu jawaban izin, jadi jangan di main thread
    private let control = DispatchQueue(label: "petirbar.audio.kontrol")
    private var watch: DispatchSourceTimer?, idleTicks = 0

    // Penangkap suara hanya hidup saat speaker/headphone memang dipakai,
    // supaya Mac tetap bisa tidur sendiri ketika lagu berhenti.
    func start() {
        control.async {
            let t = DispatchSource.makeTimerSource(queue: self.control)
            t.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
            t.setEventHandler { [weak self] in
                guard let self else { return }
                if AudioAnalyzer.outputRunning() { self.idleTicks = 0; self.open() }
                else { self.idleTicks += 1; if self.idleTicks == 3 { self.close() } }
            }
            t.resume(); self.watch = t
        }
    }
    func stop() { control.async { self.watch?.cancel(); self.watch = nil; self.close() } }

    private static func outputRunning() -> Bool {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var dev = AudioObjectID(0), on = UInt32(0), n = UInt32(4)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &dev) == noErr else { return false }
        a.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere; n = 4
        return AudioObjectGetPropertyData(dev, &a, 0, nil, &n, &on) == noErr && on != 0
    }

    private func open() {
        guard agg == 0 else { return }
        let d = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        d.isPrivate = true; d.muteBehavior = .unmuted; d.name = "PetirBar"
        var e = AudioHardwareCreateProcessTap(d, &tap)
        guard e == noErr else { status = "tap gagal \(e)"; return }
        var fmt = AudioStreamBasicDescription(), sz = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        if AudioObjectGetPropertyData(tap, &addr, 0, nil, &sz, &fmt) == noErr, fmt.mSampleRate > 0 { rate = Float(fmt.mSampleRate) }
        let desc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "PetirBar", kAudioAggregateDeviceUIDKey: "com.petirbar." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]]
        e = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg)
        guard e == noErr else { status = "aggregate gagal \(e)"; close(); return }
        e = AudioDeviceCreateIOProcIDWithBlock(&proc, agg, q) { [weak self] _, input, _, _, _ in
            let b = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let self, let f = b.first, let p = f.mData?.assumingMemoryBound(to: Float.self) else { return }
            let ch = max(1, Int(f.mNumberChannels)), count = Int(f.mDataByteSize) / 4 / ch
            self.feed(p, count: count, stride: ch)
        }
        guard e == noErr, let proc else { status = "ioproc gagal \(e)"; close(); return }
        e = AudioDeviceStart(agg, proc)
        status = e == noErr ? "jalan \(Int(rate)) Hz" : "start gagal \(e)"
        if e != noErr { close() }
    }
    private func close() {
        if let proc { AudioDeviceStop(agg, proc); AudioDeviceDestroyIOProcID(agg, proc) }
        if agg != 0 { AudioHardwareDestroyAggregateDevice(agg) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        proc = nil; agg = 0; tap = 0
    }

    func feed(_ p: UnsafePointer<Float>, count: Int, stride s: Int) {
        os_unfair_lock_lock(&lock)
        for i in 0..<count { ring[pos] = p[i * s]; pos = (pos + 1) & (AudioAnalyzer.n - 1) }
        fresh = true
        os_unfair_lock_unlock(&lock)
    }

    func bands(_ dt: Float) -> [Float] {
        os_unfair_lock_lock(&lock)
        let got = fresh; fresh = false
        var x = got ? Array(ring[pos...] + ring[..<pos]) : []
        os_unfair_lock_unlock(&lock)
        guard got else {
            silent += dt
            if silent > 0.3 { for i in out.indices { out[i] = 0 } }
            return out
        }
        silent = 0
        guard vDSP.maximumMagnitude(x) > 0.0005 else { for i in out.indices { out[i] = 0 }; return out }
        vDSP.multiply(x, window, result: &x)
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var sc = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            x.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &sc, 1, 1024) }
            fft.forward(input: sc, output: &sc)
            vDSP.absolute(sc, result: &mag)
        } }
        let hz = rate / Float(AudioAnalyzer.n)
        var top: Float = -120
        for b in 0..<32 {
            let f0 = 45 * pow(310, Float(b) / 32), f1 = 45 * pow(310, Float(b + 1) / 32)
            let lo = max(1, min(1022, Int(f0 / hz))), hi = max(lo, min(1023, Int(f1 / hz)))
            let m = mag[lo...hi].max()! / Float(AudioAnalyzer.n)
            let db = 20 * log10(m + 1e-7) + Float(b) * 0.75          // treble diangkat supaya seimbang
            out[b] = db; top = max(top, db)
        }
        peak = max(top, peak - 4 * dt, -55)                         // volume kecil pun tetap hidup
        for b in 0..<32 { let v = max(0, min(1, (out[b] - peak + 34) / 34)); out[b] = v * v * (1.5 - 0.5 * v) }
        return out
    }
}

// MARK: - Baterai (dikabari sistem saat berubah, tanpa polling)
final class Battery {
    private(set) var level: Float = 1, charging = false
    var onChange: (() -> Void)?
    init() {
        read()
        let me = Unmanaged.passUnretained(self).toOpaque()
        if let s = IOPSNotificationCreateRunLoopSource({ c in
            let b = Unmanaged<Battery>.fromOpaque(c!).takeUnretainedValue(); b.read(); b.onChange?()
        }, me)?.takeRetainedValue() { CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes) }
    }
    func read() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any],
                  let c = d[kIOPSCurrentCapacityKey] as? Int, let m = d[kIOPSMaxCapacityKey] as? Int, m > 0 else { continue }
            level = Float(c) / Float(m); charging = d[kIOPSIsChargingKey] as? Bool ?? false
        }
    }
}
