// 超球の窓の音へのつなぎ：極の通過・層・場所の音
import SwiftUI
import MetalKit
import CoreVideo

extension HyperLabRenderer {
    /// w の高さが何番目の層の間か（球層を横切ったかを見る）
    static func layerIndex(_ w: Double, _ layers: Int) -> Int { w.isFinite ? Int(((w + 1) / 2 * Double(max(1, layers))).rounded(.down)) : 0 }
    /// 音のズーム：ダイブの出入りでぱっと変わらないよう、0.7 秒ほどかけて追いかける（音のリゾルブ）
    static func soundFollow(_ z: Double, to: Double, _ dt: Double) -> Double { z + (to - z) * (1 - exp(-dt / 0.2)) }
    /// 確かめ用（S3_SND_LOG）：1 秒ごとに、コマごとの速さ（ならす前）のゆれを書く。コマ数が少ない時に音が切れ切れになる原因さがし
    static var sjN = 0, sjZero = 0, sjSum = 0.0, sjSq = 0.0, sjMin = 1e9, sjMax = 0.0, sjT = 0.0, sjDt = 0.0, sjSm = 0.0, sjSmSq = 0.0
    static let sjPath = ProcessInfo.processInfo.environment["S3_SND_LOG"]
    static func sndJitterLog(_ sp: Double, _ sm: Double, _ dt: Double) {
        guard let p = sjPath else { return }
        sjN += 1; if sp == 0 { sjZero += 1 }; sjSum += sp; sjSq += sp * sp; sjMin = min(sjMin, sp); sjMax = max(sjMax, sp); sjDt += dt; sjSm += sm; sjSmSq += sm * sm
        let now = CACurrentMediaTime(); if now - sjT < 1 { return }; sjT = now
        let n = Double(max(1, sjN)), m = sjSum / n, sd = max(0, sjSq / n - m * m).squareRoot()
        let mm = sjSm / n, sds = max(0, sjSmSq / n - mm * mm).squareRoot()
        let line = String(format: "速さのゆれ コマ %d・間隔 %.0f ms・コマごと 平均 %.3f ゆれ %.0f%%（最小 %.3f 最大 %.3f・止まり %d）・ならした後 ゆれ %.0f%%\n", sjN, sjDt / n * 1000, m, m > 1e-6 ? sd / m * 100 : 0, sjN > 0 ? sjMin : 0, sjMax, sjZero, mm > 1e-6 ? sds / mm * 100 : 0)
        if let d = line.data(using: .utf8), let h = FileHandle(forWritingAtPath: p) { h.seekToEndOfFile(); h.write(d); h.closeFile() }
        sjN = 0; sjZero = 0; sjSum = 0; sjSq = 0; sjMin = 1e9; sjMax = 0; sjDt = 0; sjSm = 0; sjSmSq = 0
    }
    /// 音の速さ：最近の進みの合計 ÷ その時間（コマごとの 進み ÷ 時間 だと、さんぽの窓とコマがずれる分だけガタガタする。
    ///   コマ数が少ない時に 0 のコマ・2 倍のコマがまざって、風の音が切れ切れになった）。窓は 0.12 秒（60 fps）〜 0.3 秒（20 fps 以下）
    static var sndWin: [(dt: Double, d: Double)] = []
    static func windowSpeed(_ d: Double, _ dt: Double) -> Double {
        sndWin.append((dt, d))
        let span = max(0.12, min(0.3, dt * 6))
        var t = 0.0, s = 0.0, keep = 0
        for e in sndWin.reversed() { if t >= span { break }; t += e.dt; s += e.d; keep += 1 }
        if sndWin.count > keep { sndWin.removeFirst(sndWin.count - keep) }
        return t > 0 ? s / t : 0
    }
    func tickSound(_ dt: Double) {
        let snd = HyperSound.shared
        guard st.soundOn && !HyperLabState.pauseNow && !st.stopHide else { if snd.running { snd.stop() }; return }   // 一時停止・停止の間は鳴らさない
        if !snd.running { snd.start(); sndPulseT = ProcessInfo.processInfo.systemUptime }
        var sp = 0.0
        if let w = (wsrc)?() {
            if let p0 = sndPos, dt > 0 { let d = simd_length(w.pos - p0); sp = Self.windowSpeed(d > 0.5 ? 0 : d, dt) }   // 飛んだ時（初めに戻した時など）は数えない
            sndPos = w.pos
            let ly = Self.layerIndex(w.pos.w, st.layers)
            if let l0 = sndLayer, l0 != ly, sndSpeed > 0.02, st.soundLayer { snd.layerPass() }
            sndLayer = ly
            // 曲がる速さ：進む向きが、右の向き（景色の右）へ毎秒どれだけ変わったか（＋で右へ曲がる）
            var tr = 0.0
            let hd = w.head ?? w.fwd
            var sw = 0.0                                                  // 上下も含めて、向きが変わる速さ
            if let f0 = sndFwd, dt > 0, simd_length(w.vR) > 0.5 { let df0 = hd - f0, df = df0 - w.pos * simd_dot(df0, w.pos); tr = simd_length(df) > 0.5 ? 0 : simd_dot(df, w.vR) / dt; sw = simd_length(df) > 0.5 ? 0 : simd_length(df) / dt }   // 球面をまっすぐ進むだけでも向きの 4 次元の値は変わるので、その分（今いる所の向き）は数えない
            sndFwd = hd
            sndTurn += (tr - sndTurn) * (1 - exp(-dt * 4)); sndSwing += (sw - sndSwing) * (1 - exp(-dt * 6))
        }
        sndSpeed += (sp - sndSpeed) * (1 - exp(-dt * 6))
        Self.sndJitterLog(sp, sndSpeed, dt)
        let trn = max(-1, min(1, sndTurn / 1.2))
        // 低音のゆらぎ：きついカーブの時と、走っている間にときどき（不定期に。続けて起きないよう 1.2 秒あける）
        let nowS = ProcessInfo.processInfo.systemUptime, feel = (sndSpeed / 1.4).squareRoot() * st.feelK, spd01 = min(1, feel)
        if nowS - sndWobT > 1.2 && spd01 > 0.25 && (abs(trn) > 0.55 || Double.random(in: 0..<1) < dt * 0.12 * spd01) { snd.shellPass(); sndWobT = nowS }
        // シュパッ：ダイブ中、曲がっている時にときどき（カメラが揺れる時と同じころ。続けて鳴らないよう 1.8 秒あける）
        if Self.diveEase(st.diveT).1 > 0.5 && nowS - sndIceT > 1.8 && spd01 > 0.3 && abs(trn) > 0.25 && Double.random(in: 0..<1) < dt * 0.9 * abs(trn) { snd.icePop(); sndIceT = nowS }
        var aim = 0.0
        if let w = (wsrc)?() { aim = HyperSound.poleAim(w.pos, w.head ?? w.fwd) }
        sndAim += (aim - sndAim) * (1 - exp(-dt * 3))
        sndRush = HyperSound.rushStep(sndRush, swing: sndSwing / 1.2, speed: spd01, aim: sndAim, dt: dt)
        sndZ = Self.soundFollow(sndZ, to: Self.diveEase(st.diveT).1, dt)
        let sndZoom = sndZ
        snd.update(speed: feel, zoom: st.soundFar ? 1 : sndZoom, turn: trn, swing: sndSwing / 1.2, near: st.cometNear, volume: st.soundVol, fade: st.soundFar ? st.soundFarK + (1 - st.soundFarK) * sndZoom : 1)
        snd.tune(height: (wsrc)?().pos.w ?? 0, place: st.soundPlace, bass: st.soundBass, rough: st.soundRough, phones: st.soundPhones, rush: sndRush * (0.75 + 0.5 * sndAim) * st.soundRush, song: st.soundSong, wind: st.soundWind, rail: st.soundRail)
        // 空間オーディオ：彗星の方向から。一人称で寄り切った時は自分＝彗星なので、前から。曲がる時は外側の耳へ寄せる
        if snd.spatial != st.soundSpatial { snd.spatial = st.soundSpatial }
        let first = Self.diveEase(st.diveT).1 * (1 - st.thirdK)
        var d = st.cometDir * (1 - first) + SIMD3<Double>(0, 0, -1) * first; d.x -= 0.7 * trn
        let dl = simd_length(d); if dl > 1e-6 { d /= dl }
        snd.setPosition(SIMD3<Float>(d * 1.5))
        if st.dopplerOn, let w = (wsrc)?(), simd_length(w.vR) > 0.5 {      // 極のドップラー
            let f = HyperSound.flyPass(w.pos, head: w.head ?? w.fwd, right: w.vR, up: w.vU, feel: spd01)
            snd.setFly(hz: f.hz, amp: f.amp * st.dopK, at: f.at); st.flyA = f.amp; st.flySide = Double(f.at.x)
        } else { snd.setFly(hz: 200, amp: 0, at: SIMD3(0, 0, -1.5)); st.flyA = 0 }
        for h in Journey.hitPulse where h.t > sndPulseT && h.pole < 0 { snd.chime(pole: h.pole) }   // 目印のチリン
        if let w = (wsrc)?(), let k = sndPass.update(w.pos) { snd.chime(pole: k) }   // 極のチリン：テロップと同じ瞬間に、何度通っても
        if let last = Journey.hitPulse.last?.t, last > sndPulseT { sndPulseT = last }
    }
    func resolvePass(_ cb: MTLCommandBuffer, _ view: MTKView, _ dst: MTLTexture) {
        guard !overview && !diveWipe else { return }
        // 断面（カット）のフェード：ダイブ中は切らないので、そのままだと断面がパッと消える・パッと出る。右の超球の画面だけ
        //   入り：ダイブが動き出すまで毎コマ切った絵を覚えておき、動き出したらそれを重ねて 0.45 秒でフェードして消す
        //   戻り：戻りきる少し前から毎コマ切っていない絵を覚えておき、戻りきって断面が出たら、それを重ねて 0.45 秒で消す（断面がスッと出る）
        let armIn = side == .right && st.cutOn && st.diveOn && dvT == 0
        let armOut = side == .right && st.cutOn && !st.diveOn && dvT > 0 && dvT < 0.15
        let cutArm = armIn || armOut
        let wantRead = st.resolveArmed || (side == .right && st.cutOn)
        if view.framebufferOnly == wantRead { view.framebufferOnly = !wantRead }   // 絵を読むのは、この時だけ
        if (cutSnapDir == 1 && dvT > 0) || (cutSnapDir == -1 && dvT == 0) { cutSnapDir = 0; st.resolveT = CACurrentMediaTime(); st.resolveDur = 0.45 }
        if (cutSnapDir == 1 && !st.diveOn) || (cutSnapDir == -1 && st.diveOn) { cutSnapDir = 0 }   // 動き出す前・戻りきる前に向きを変えた
        let dur = st.resolveDur
        guard st.resolveArmed || cutArm || CACurrentMediaTime() - st.resolveT < dur else { snapTex = nil; return }
        let u = (CACurrentMediaTime() - st.resolveT) / dur
        if u >= 0 && u < 1 {
            if exGlass == nil { exGlass = InsetGlass(device) }
            if let s = snapTex { exGlass?.blend(cb, s, into: dst, x: 0, y: 0, w: dst.width, h: dst.height, a: Float(1 - u * u * (3 - 2 * u))) }
            return
        }
        guard !dst.isFramebufferOnly else { return }
        if snapTex?.width != dst.width || snapTex?.height != dst.height {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: dst.width, height: dst.height, mipmapped: false)
            d.usage = .shaderRead; d.storageMode = .private; snapTex = device.makeTexture(descriptor: d)
        }
        if let s = snapTex, let b = cb.makeBlitCommandEncoder() {
            b.copy(from: dst, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: dst.width, height: dst.height, depth: 1),
                   to: s, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
            b.endEncoding()
            if cutArm { cutSnapDir = armIn ? 1 : -1 }
        }
    }
}
