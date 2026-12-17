// 超球の窓の画面の外での描き方：シースルー・書き出し・記録・小窓の絵・GPU の時間・確かめの絵
import SwiftUI
import MetalKit
import CoreVideo
#if os(macOS)
import MetalFX
#endif

extension HyperLabRenderer {
    func exAlloc(_ w: Int, _ h: Int) {
        guard exMS?.width != w || exMS?.height != h else { return }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private; exOut = device.makeTexture(descriptor: d)
        d.textureType = .type2DMultisample; d.sampleCount = 4; exMS = device.makeTexture(descriptor: d)
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        dd.usage = [.renderTarget]; dd.storageMode = .private; dd.textureType = .type2DMultisample; dd.sampleCount = 4; exDep = device.makeTexture(descriptor: dd)
    }
    /// 右の窓の絵は最後に左右反転する（ダイブの鏡）。反転した後の左の続きは、反転する前の右の続きなので、そちらを描いて反転する
    /// dst へ描く。rw・rh：右の窓の大きさ、lw：左の窓の幅、gap：仕切りの太さ（同じ単位）、b：明るさ
    func seeRender(_ cb: MTLCommandBuffer, _ dst: MTLTexture, _ w: Int, _ h: Int, rw: Double, rh: Double, lw: Double, gap: Double, b: Double) -> Bool {
        if seeMS?.width != w || seeMS?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private; seeOut = device.makeTexture(descriptor: d)
            d.textureType = .type2DMultisample; d.sampleCount = 4; seeMS = device.makeTexture(descriptor: d)
            let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
            dd.usage = [.renderTarget]; dd.storageMode = .private; dd.textureType = .type2DMultisample; dd.sampleCount = 4; seeDep = device.makeTexture(descriptor: dd)
        }
        guard let ms = seeMS, let dep = seeDep, let out = seeOut else { return false }
        let km = diveMirror, flip = km >= 0.5, c = Self.seeClipX(rw: rw, lw: lw, gap: gap, flip: flip)
        seeAsp = Float(rw / rh); seeClip = simd_float4x4(rows: [SIMD4(Float(c.a), 0, 0, Float(c.b)), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)])
        defer { seeAsp = nil; seeClip = matrix_identity_float4x4 }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = ms; rp.colorAttachments[0].resolveTexture = out
        rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .multisampleResolve
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 3 / 255, green: 7 / 255, blue: 18 / 255, alpha: 1)
        rp.depthAttachment.texture = dep; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare; rp.depthAttachment.clearDepth = 1
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return false }
        encodeWith(cb, e, CGSize(width: w, height: h)); e.endEncoding()
        let fp = MTLRenderPassDescriptor()
        fp.colorAttachments[0].texture = dst; fp.colorAttachments[0].loadAction = .dontCare; fp.colorAttachments[0].storeAction = .store
        guard let f = cb.makeRenderCommandEncoder(descriptor: fp) else { return false }
        // 鏡が右の窓の端を通る間だけ、いったん暗くして、描く側を入れかえる
        let dip = Float(smoothstep(0.03, 0.12, abs(km - 0.5)))
        var k = SIMD4<Float>(flip ? 2 : -1, 0, 1, Float(b) * dip)
        f.setRenderPipelineState(mirPipe); f.setFragmentTexture(out, index: 0); f.setFragmentBytes(&k, length: 16, index: 0)
        f.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 3); f.endEncoding()
        return true
    }
    /// 右の窓の x（−1〜1）→ 左の窓の絵の x（a x ＋ b）。反転する時は右の続きを、左端が仕切りのそばになるように
    static func seeClipX(rw: Double, lw: Double, gap: Double, flip: Bool) -> (a: Double, b: Double) {
        let a = rw / lw, e = 1 + 2 * gap / rw
        return flip ? (a, -1 - a * e) : (a, 1 + a * e)
    }
    /// 書き出し：シースルーの絵（画面と同じ）
    func seeTexture(_ cb: MTLCommandBuffer, w: Int, h: Int, rw: Double, rh: Double, lw: Double, gap: Double, b: Double) -> MTLTexture? {
        if seeDst?.width != w || seeDst?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private; seeDst = device.makeTexture(descriptor: d)
        }
        guard let t = seeDst, seeRender(cb, t, w, h, rw: rw, rh: rh, lw: lw, gap: gap, b: b) else { return nil }
        return t
    }
    func exPass(_ cb: MTLCommandBuffer, _ resolve: MTLTexture, _ w: Int, _ h: Int) -> Bool {
        guard let ms = exMS, let dep = exDep else { return false }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = ms; rp.colorAttachments[0].resolveTexture = resolve
        rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .multisampleResolve
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 3 / 255, green: 7 / 255, blue: 18 / 255, alpha: 1)
        rp.depthAttachment.texture = dep; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare; rp.depthAttachment.clearDepth = 1
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return false }
        encodeWith(cb, e, CGSize(width: w, height: h)); e.endEncoding(); return true
    }
    /// 書き出しの 1 コマ：dst（w×h）へ描く（ダイブ中は鏡を広げ、左上に小さくガラスの窓の地図）。いつも最高の細かさ
    func renderExport(_ cb: MTLCommandBuffer, into dst: MTLTexture, w: Int, h: Int, withMap: Bool) -> Bool {
        renderKOverride = 1
        exAlloc(w, h)
        guard let mid = exOut, exPass(cb, dvT > 0 ? mid : dst, w, h) else { return false }
        if dvT > 0 { mirrorPass(cb, mid, dst) }                             // ダイブ：鏡を広げて（画面と同じ）
        if dvT > 0.3 && withMap {
            if exOverview == nil { exOverview = HyperLabRenderer(side: .right, state: st, view: nil); exOverview?.overview = true }
            if exGlass == nil { exGlass = InsetGlass(device) }
            if let ov = exOverview {
                ov.walkOverride = walkOverride; ov.clockOverride = clockOverride; ov.domOverride = domOverride; ov.renderKOverride = 1
                let iw = w / 4, ih = h / 4
                if let img = ov.renderInsetTexture(cb, iw, ih) { exGlass?.draw(cb, img, into: dst, x: w / 60, y: w / 60, w: iw, h: ih) }
            }
        }
        return true
    }
    /// 記録の 1 コマ：その時の動き（カメラ・ダイブ・彗星の場所・道・跡・拍）
    func recordFrame() -> VideoExport.RecFrame? {
        guard side == .right, let w = (wsrc)?() else { return nil }
        let now = CACurrentMediaTime(), raw = HyperLabState.walkSource?()
        var rec = VideoExport.RecFrame(t: now, dom: Self.domClock(now), walk: w, rawTrail: raw?.trail ?? w.trail,
            f: [st.diveT, st.diveFade, st.thirdK, st.chaseDistS, st.chasePitchS, st.chaseYawS, st.autoYaw, st.autoPitch, st.autoT, st.autoDyn,
                st.showDist, st.showRoll, st.diveYawOff, st.divePitchOff, st.cometSpd, st.cometNear, st.zw, st.pitch, st.roll, st.yaw,
                st.viewYaw, st.viewPitch, st.viewDist, st.camW, st.cutPos, st.cutPhi, st.airLift, st.coastG, st.meterM, st.paneCover, st.paneSeeB, st.paneSeeA, st.demoGlass, st.fillOn ? st.fillA : -1,
                Double(st.fillCount), st.fillAuto ? -1 : Double(st.fillLayers), st.chaosOn ? 1 : 0, st.worldR, st.drillK, st.drillS, st.drillR0],   // 詰める数・内側の球層（自動は −1）・内核の演出・R の世界・ドリル
            cometDir: st.cometDir, showFrame: st.showFrame, layers: st.layers, lzw: st.lzw, version: st.version,
            diveOn: st.diveOn, dragging: st.diveDragging || st.freeCam, padHolding: st.padHolding, walkCam: HyperLabState.walkRendererGet?()?.cam, both: st.paneBoth, swap: st.lowSwap, first: st.paneFirst, pane: st.paneDive, ball: st.show3D && !st.paneBoth && !(st.diveOverview && st.paneDive))
        rec.cut = st.cutLook                                               // 切り口の見え方（途中で切りかえても・引きはがしても、その時のまま書き出す）
        if st.tunnelNow, let b = st.tunBase, let x = st.tunnelPos() {       // トンネル：断面の向きの座標で（右 c・上 a・前 b）
            func loc(_ v: SIMD4<Double>) -> [Double] { [simd_dot(v, b.c), simd_dot(v, b.a), simd_dot(v, b.b)] }
            var t = loc(x) + [b.a.x, b.a.y, b.a.z, b.a.w, b.b.x, b.b.y, b.b.z, b.b.w, b.c.x, b.c.y, b.c.z, b.c.w]
            for h in st.tunHoles where h.open > 0.005 { t += [h.r] + loc(h.dir) + [h.open] }
            rec.tun = t
        } else if st.runLine && st.drillK > 0.01 {                          // ダイブ画面の超球ラン：金色の線の点（多い時は間引く）
            let p = st.runPathPoints(), m = 160
            let pick = p.count > m ? (0..<m).map { p[$0 * (p.count - 1) / (m - 1)] } : p
            rec.run = pick.flatMap { [$0.x, $0.y, $0.z, $0.w] }
        }
        return rec
    }
    func paneTexture(_ w: Int, _ h: Int) -> MTLTexture? {
        if let t = exPaneTex, t.width == w, t.height == h { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private; exPaneTex = device.makeTexture(descriptor: d); return exPaneTex
    }
    func wipeTexture(_ cb: MTLCommandBuffer, _ w: Int, _ h: Int, first: Bool = false) -> MTLTexture? {
        if exWipe == nil { exWipe = HyperLabRenderer(side: .right, state: st, view: nil); exWipe?.diveWipe = true }
        if first && exWipe1 == nil { exWipe1 = HyperLabRenderer(side: .right, state: st, view: nil); exWipe1?.diveWipe = true; exWipe1?.wipeFirst = true }
        guard let v = first ? exWipe1 : exWipe, let t = v.paneTexture(w, h) else { return nil }
        v.walkOverride = walkOverride; v.clockOverride = clockOverride; v.domOverride = domOverride
        return v.renderExport(cb, into: t, w: w, h: h, withMap: false) ? t : nil
    }
    /// 書き出し：外から見た超球の全体像（地図）を w×h に描いた絵（黒地のまま）
    func overviewTexture(_ cb: MTLCommandBuffer, _ w: Int, _ h: Int, motion: Bool = false) -> MTLTexture? {
        if exOverview == nil { exOverview = HyperLabRenderer(side: .right, state: st, view: nil); exOverview?.overview = true }
        if motion && exOverview2 == nil { exOverview2 = HyperLabRenderer(side: .right, state: st, view: nil); exOverview2?.overview = true; exOverview2?.ovMotion = true }
        guard let ov = motion ? exOverview2 : exOverview else { return nil }
        ov.walkOverride = walkOverride; ov.clockOverride = clockOverride; ov.domOverride = domOverride; ov.renderKOverride = 1
        return ov.renderInsetTexture(cb, w, h)
    }
    func ballTexture(_ cb: MTLCommandBuffer, _ w: Int, _ h: Int) -> MTLTexture? {
        if exBall == nil { exBall = HyperLabRenderer(side: .left, state: st, view: nil) }
        guard let b = exBall, let t = b.paneTexture(w, h) else { return nil }
        b.walkOverride = walkOverride; b.clockOverride = clockOverride; b.domOverride = domOverride; b.renderKOverride = 1
        b.renderLeft(cb, into: t); return t
    }
    func walkSceneTexture(_ cb: MTLCommandBuffer, _ w: Int, _ h: Int, cam: Camera?) -> MTLTexture? {
        guard let wr = VideoExport.shared.gen ?? HyperLabState.walkRendererGet?() else { return nil }   // 決まった道から作る時は、裏で歩くさんぽで
        if exWalkTex?.width != w || exWalkTex?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private; exWalkTex = device.makeTexture(descriptor: d)
        }
        guard let t = exWalkTex else { return nil }
        let rp = MTLRenderPassDescriptor(); rp.colorAttachments[0].texture = t; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        let saved = wr.cam
        if let cam { wr.cam = cam }
        wr.encode(cb, rp, .rgba16Float, w, h)
        wr.cam = saved
        return t
    }
    /// 書き出しの左上の小さな地図：小さく描いた絵を返す（重ねるのは InsetGlass）
    func renderInsetTexture(_ cb: MTLCommandBuffer, _ w: Int, _ h: Int) -> MTLTexture? {
        exAlloc(w, h)
        guard let out = exOut, exPass(cb, out, w, h) else { return nil }
        return out
    }
    /// 描く命令を積む（cb を覚えておいて、網目の点の答えを先に計算する別の cb を同じ列に入れられるように）。
    ///   点の計算は 1 つの別の cb（preCB）にまとめて、描き終わったら（描く cb を送る前に）送る
    func encodeWith(_ cb: MTLCommandBuffer, _ e: MTLRenderCommandEncoder, _ sz: CGSize) {
        wcUsed = []; encCB = cb
        if HLProf.inApp { let pn = paneName; HLProf.lock.lock(); HLProf.pane = pn; HLProf.sizes[pn] = sz; HLProf.lock.unlock() }
        encode(e, sz)
        if let ce = preCE { ce.endEncoding() }
        if let pc = preCB {
            let b = m1b
            pc.addCompletedHandler { c in let ms = (c.gpuEndTime - c.gpuStartTime) * 1000; if ms > 0 && ms < 200 { b.addPre(ms) } }
            pc.commit()
        }
        preCE = nil; preCB = nil; encCB = nil; wcUsed = []
    }
    /// 殻（線の番号の範囲 l）が使う点の番号の範囲
    func wireVRange(_ riw: MTLBuffer, _ l: Range<Int>) -> Range<Int>? {
        if wcVRBuf != ObjectIdentifier(riw) { wcVR = [:]; wcVRBuf = ObjectIdentifier(riw) }
        let k = "\(l.lowerBound) \(l.upperBound)"
        if let r = wcVR[k] { return r }
        guard riw.storageMode == .shared, l.upperBound * 4 <= riw.length, !l.isEmpty else { return nil }
        let p = riw.contents().bindMemory(to: UInt32.self, capacity: riw.length / 4)
        var lo = UInt32.max, hi: UInt32 = 0
        for i in l { let v = p[i]; lo = min(lo, v); hi = max(hi, v) }
        let r = Int(lo)..<(Int(hi) + 1)
        wcVR[k] = r; return r
    }
    /// たぬおエンジン：網目の点ごとの答え（場所・色・ぼかし・断面カットの角度）を、この描く中で 1 回だけ計算して入れ物を返す。
    ///   殻ごとに、その殻の点だけを計算する（同じ uniform・同じ殻は 1 回だけ）。uniform（殻ごとの濃さ ms.x 以外）がちがう時は別の入れ物（3 つまで）。
    ///   できない時は nil（前の描き方）
    func wireCache(_ h: HLRight, _ u: HLUni, _ base: MTLBuffer, _ lc: MTLBuffer, _ riw: MTLBuffer, _ l: Range<Int>) -> MTLBuffer? {
        guard !Self.wireCacheOff, let cb0 = encCB, let p = hcachePipe, let vr = wireVRange(riw, l) else { return nil }
        let n = base.length / 16
        guard vr.upperBound <= n else { return nil }
        var hh = h; hh.ms.x = 1
        var uu = u
        var key = withUnsafeBytes(of: &hh) { Array($0) }
        let ku: [SIMD4<Float>] = [u.cut, u.cutN, u.camR, SIMD4(u.camU.x, u.camU.y, u.camU.z, 0)]
        key += ku.withUnsafeBytes { Array($0) }
        var ids = [UInt64(UInt(bitPattern: ObjectIdentifier(base).hashValue)), UInt64(UInt(bitPattern: ObjectIdentifier(lc).hashValue))]
        key += ids.withUnsafeBytes { Array($0) }                        // 配列の中身（withUnsafeBytes(of: &ids) は配列の置き場所の番地になって、毎回ちがう名札になっていた）
        var slot = wcUsed.firstIndex { $0.key == key }
        if slot == nil {
            let i = wcUsed.count
            guard i < 3 else { return nil }
            let need = max(32, n * 32)
            if i >= wcPool.count || wcPool[i].length < need {
                guard let nb = device.makeBuffer(length: need, options: .storageModePrivate) else { return nil }
                if i < wcPool.count { wcPool[i] = nb } else { wcPool.append(nb) }
            }
            wcUsed.append((key, wcPool[i], [])); slot = i
        }
        guard let si = slot else { return nil }
        let buf = wcUsed[si].buf
        if wcUsed[si].done.contains(where: { $0.lowerBound <= vr.lowerBound && vr.upperBound <= $0.upperBound }) { return buf }
        if preCB == nil { preCB = cb0.commandQueue.makeCommandBuffer(); preCE = preCB?.makeComputeCommandEncoder() }
        guard let ce = preCE else { return nil }
        var rg = SIMD2<UInt32>(UInt32(vr.lowerBound), UInt32(vr.count))
        ce.setComputePipelineState(p)
        ce.setBuffer(base, offset: 0, index: 0); ce.setBytes(&uu, length: MemoryLayout<HLUni>.stride, index: 1); ce.setBytes(&hh, length: MemoryLayout<HLRight>.stride, index: 2)
        ce.setBuffer(lc, offset: 0, index: 3); ce.setBuffer(buf, offset: 0, index: 4); ce.setBytes(&rg, length: 8, index: 5)
        let tg = min(256, p.maxTotalThreadsPerThreadgroup)
        ce.dispatchThreadgroups(MTLSize(width: (vr.count + tg - 1) / tg, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: tg, height: 1, depth: 1))
        wcUsed[si].done.append(vr)
        return buf
    }
    /// 1 コマの GPU の時間を測って、ならして覚える（コマ数を決めるのに使う）。網目の点の答えを先に計算した分も足す
    /// たぬおエンジン：この画面の名前（画面ごとの GPU の記録 S3_GPU_LOG）
    var paneName: String {
        if side == .left { return "左" }
        if overview { return ovMotion ? "下の地図" : "自分地図" }
        if diveWipe { return "左下のダイブ" }
        if mapOnly { return "地図の写し" }
        return dvT > 0 ? "右・ダイブ（鏡）" : "右の超球"
    }
    static let gpuLogPath = ProcessInfo.processInfo.environment["S3_GPU_LOG"]
    static let paneLock = NSLock()
    static var m1ModeNow = false
    static var profFlushes = 0
    static var profFrames: [String: Int] = [:]
    static var paneGPU: [String: (ms: Double, n: Int)] = [:]
    /// 1 秒ぶんの画面ごとの GPU の時間を 1 行にして書く（大きな窓の係が 1 秒ごとに呼ぶ）
    static func flushPaneLog(fps: Int) {
        guard let path = gpuLogPath else { return }
        paneLock.lock(); let d = paneGPU; paneGPU = [:]; paneLock.unlock()
        profFlushes += 1
        var block = ""
        if HLProf.inApp && profFlushes % 5 == 0 {
            HLProf.lock.lock(); let sn = HLProf.seen, sz = HLProf.sizes; HLProf.seen = [:]; HLProf.lock.unlock()
            let fr = profFrames; profFrames = [:]
            var byPane: [String: [(String, Int)]] = [:]
            for (k, v) in sn { let p = k.split(separator: "｜", maxSplits: 1).map(String.init); if p.count == 2 { byPane[p[0], default: []].append((p[1], v)) } }
            for (p, rows) in byPane.sorted(by: { $0.key < $1.key }) {
                let n = max(1, fr[p] ?? 1), s = sz[p] ?? .zero, tot = rows.reduce(0) { $0 + $1.1 } / n
                block += String(format: "  ■ %@ %.0f×%.0f・%d コマ・1 コマの頂点 %d\n", p, s.width, s.height, n, tot)
                for (site, v) in rows.sorted(by: { $0.1 > $1.1 }).prefix(12) { block += String(format: "      %9d  %@\n", v / n, site) }
            }
            HLProf.lock.lock(); let fl = fuseLog; fuseLog = [:]; HLProf.lock.unlock()
            if !fl.isEmpty { block += "  線を面の中で（5 秒）：" + fl.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "、") + "\n" }
        }
        for (k, v) in d { profFrames[k, default: 0] += v.n }
        let tot = d.values.reduce(0) { $0 + $1.ms }
        var line = String(format: "%.1f fps %d 合計 GPU %.0f ms/秒", CACurrentMediaTime(), fps, tot) + (HyperLabState.m1On ? "【M1 のつもり】" : "") + (m1ModeNow ? "【M1 モード】" : "")
        for (k, v) in d.sorted(by: { $0.value.ms > $1.value.ms }) { line += String(format: "｜%@ %.1f ms×%d", k, v.ms / Double(max(1, v.n)), v.n) }
        line += "\n" + block
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { FileManager.default.createFile(atPath: path, contents: line.data(using: .utf8)) }
    }
    func timeGPU(_ cb: MTLCommandBuffer) {
        let left = side == .left, s = st
        let pn: String? = Self.gpuLogPath != nil ? paneName : nil
        // M1 のつもり：おもりを止めている間（始まりの 0.06 秒は前のおもりの残りがあるので待つ）のコマだけを、素の時間として覚える
        let m1 = HyperLabState.m1On, ph = CACurrentMediaTime() - HyperLabState.m1CleanFrom
        let clean = ph < HyperLabState.m1Window && M1Burn.inflight() == 0, b = m1b, w = m1 ? 0.5 : 0.1
        cb.addCompletedHandler { c in
            let ms = (c.gpuEndTime - c.gpuStartTime) * 1000 + b.takePre()
            if let pn, ms > 0 { Self.paneLock.lock(); let o = Self.paneGPU[pn] ?? (0, 0); Self.paneGPU[pn] = (o.ms + ms, o.n + 1); Self.paneLock.unlock() }
            guard ms > 0 && ms < 200 else { return }
            if m1 { guard clean else { return }; b.setRaw(ms) }
            DispatchQueue.main.async { if left { s.gpuL = s.gpuL * (1 - w) + ms * w } else { s.gpuR = s.gpuR * (1 - w) + ms * w } }
        }
    }
    /// M1 のつもり：この画面の素の GPU の時間の 3 倍ぶん、GPU に空回りの計算をさせる（合わせて 4 倍＝M1 の GPU 8 コアの目安）。
    ///   画素を 4 倍にするやり方は、この窓では GPU の時間が 1〜1.5 倍にしかならない（画素の数より、描く回数・頂点が重い）ので使わない
    func m1Ballast() {
        guard HyperLabState.m1On else { return }
        if CACurrentMediaTime() - HyperLabState.m1CleanFrom < HyperLabState.m1Window { return }   // 素の重さを測る間は休む
        let b = m1b, (it, raw) = b.plan()
        guard raw > 0, let cb = queue.makeCommandBuffer(), Self.m1Dispatch(cb, device, b, it) else { return }
        M1Burn.flight(1)
        cb.addCompletedHandler { c in M1Burn.flight(-1); let ms = (c.gpuEndTime - c.gpuStartTime) * 1000; if ms > 0 { b.adjust(used: it, ms: ms) } }
        cb.commit()
    }
    static var m1Pipes: [UInt64: MTLComputePipelineState] = [:]
    static let m1Src = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void m1burn(device float *o [[buffer(0)]], constant uint &n [[buffer(1)]], uint id [[thread_position_in_grid]]) {
        float a = float(id) * 1e-6, k = 1.0001;
        for (uint i = 0; i < n; i++) { a = fma(a, k, 1e-7); k = fma(k, 0.99999, 1e-6); }
        if (a == 12345.0) { o[0] = a; }
    }
    """
    /// おもりの計算を cb に積む（GPU 全体を埋めるように 128×256 本）
    static func m1Dispatch(_ cb: MTLCommandBuffer, _ d: MTLDevice, _ b: M1Burn, _ n: UInt32) -> Bool {
        gpuLock.lock()
        var pipe = m1Pipes[d.registryID]
        if pipe == nil, let lib = try? d.makeLibrary(source: m1Src, options: nil), let f = lib.makeFunction(name: "m1burn") { pipe = try? d.makeComputePipelineState(function: f); m1Pipes[d.registryID] = pipe }
        gpuLock.unlock()
        if b.buf == nil { b.buf = d.makeBuffer(length: 16, options: .storageModePrivate) }
        guard let p = pipe, let buf = b.buf, let e = cb.makeComputeCommandEncoder() else { return false }
        var nn = n
        e.setComputePipelineState(p); e.setBuffer(buf, offset: 0, index: 0); e.setBytes(&nn, length: 4, index: 1)
        e.dispatchThreadgroups(MTLSize(width: 128, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: min(256, p.maxTotalThreadsPerThreadgroup), height: 1, depth: 1))
        e.endEncoding()
        return true
    }
    /// このアプリが使っているメモリ（GB。GPU の分も入る）
    static func footprintGB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_073_741_824 : 0
    }
    /// 画面なしで描いて絵にする（確かめ用。4 倍のなめらかさ）
    /// M1 モード：中の大きさ（画面 × m1Cap）に 4 倍のなめらかさで描いて、MetalFX で画面の大きさへ引きのばす。できない時は false（いつもの描き方へ）
    func fxDraw(_ cb: MTLCommandBuffer, _ rpd: MTLRenderPassDescriptor, _ dst: MTLTexture) -> Bool {
        #if os(macOS)
        let ck = Self.capK(overview), W = dst.width, H = dst.height, w = max(8, Int((Double(W) * ck).rounded())), h = max(8, Int((Double(H) * ck).rounded()))
        guard w < W else { return false }
        let key = "\(W)x\(H) \(w)x\(h)"
        if key != fxKey {
            fxKey = key; fxScaler = nil
            let sd = MTLFXSpatialScalerDescriptor()
            sd.inputWidth = w; sd.inputHeight = h; sd.outputWidth = W; sd.outputHeight = H
            sd.colorTextureFormat = .bgra8Unorm; sd.outputTextureFormat = .bgra8Unorm; sd.colorProcessingMode = .perceptual
            guard let sc = sd.makeSpatialScaler(device: device) else { Self.fxOff = true; return false }
            fxScaler = sc
            func tex(_ f: MTLPixelFormat, _ tw: Int, _ th: Int, _ ms: Bool, _ use: MTLTextureUsage) -> MTLTexture? {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: tw, height: th, mipmapped: false)
                d.usage = use; d.storageMode = .private
                if ms { d.textureType = .type2DMultisample; d.sampleCount = 4 }
                return device.makeTexture(descriptor: d)
            }
            fxMS = tex(.bgra8Unorm, w, h, true, .renderTarget); fxDep = tex(.depth32Float, w, h, true, .renderTarget)
            fxIn = tex(.bgra8Unorm, w, h, false, sc.colorTextureUsage.union([.renderTarget, .shaderRead]))
            fxMir = tex(.bgra8Unorm, w, h, false, sc.colorTextureUsage.union([.renderTarget, .shaderRead]))
            fxOut = tex(.bgra8Unorm, W, H, false, sc.outputTextureUsage.union([.shaderRead, .renderTarget]))
        }
        guard let sc = fxScaler as? MTLFXSpatialScaler, let ms = fxMS, let dep = fxDep, let fin = fxIn, let fmir = fxMir, let out = fxOut else { return false }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = ms; rp.colorAttachments[0].resolveTexture = fin
        rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .multisampleResolve
        rp.colorAttachments[0].clearColor = rpd.colorAttachments[0].clearColor
        rp.depthAttachment.texture = dep; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare; rp.depthAttachment.clearDepth = 1
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return false }
        encodeWith(cb, e, CGSize(width: w, height: h)); e.endEncoding()
        var src = fin
        if dvT > 0 { mirrorPass(cb, fin, fmir); src = fmir }           // ダイブ：鏡を広げてから
        sc.colorTexture = src; sc.outputTexture = out; sc.inputContentWidth = w; sc.inputContentHeight = h
        sc.encode(commandBuffer: cb)
        if exGlass == nil { exGlass = InsetGlass(device) }
        exGlass?.blend(cb, out, into: dst, x: 0, y: 0, w: W, h: H, a: 1)
        return true
        #else
        return false
        #endif
    }
    func image(_ w: Int, _ h: Int) -> CGImage? {
        func tex(_ f: MTLPixelFormat, _ ms: Bool) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = ms ? .private : .shared
            if ms { d.textureType = .type2DMultisample; d.sampleCount = 4 }
            return device.makeTexture(descriptor: d)
        }
        guard let ms = tex(.bgra8Unorm, true), let out = tex(.bgra8Unorm, false), let dep = tex(.depth32Float, true), let cb = queue.makeCommandBuffer() else { return nil }
        if side == .left { renderLeft(cb, into: out); cb.commit(); cb.waitUntilCompleted(); return readImage(out, w, h) }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = ms; rp.colorAttachments[0].resolveTexture = out
        rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .multisampleResolve
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 3 / 255, green: 7 / 255, blue: 18 / 255, alpha: 1)
        rp.depthAttachment.texture = dep; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare; rp.depthAttachment.clearDepth = 1
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        encodeWith(cb, e, CGSize(width: w, height: h)); e.endEncoding()
        if dvT > 0, let o2 = tex(.bgra8Unorm, false) { mirrorPass(cb, out, o2); cb.commit(); cb.waitUntilCompleted(); return readImage(o2, w, h) }   // ダイブ：鏡を広げて
        cb.commit(); cb.waitUntilCompleted()
        return readImage(out, w, h)
    }
    /// 重さを測る（確かめ用）：この大きさで n コマ描いて、1 コマの GPU と CPU の時間（ミリ秒）
    func bench(_ w: Int, _ h: Int, frames n: Int = 30) -> (gpu: Double, cpu: Double) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
        let out = device.makeTexture(descriptor: d)!
        d.textureType = .type2DMultisample; d.sampleCount = 4; let ms = device.makeTexture(descriptor: d)!
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        dd.usage = [.renderTarget]; dd.storageMode = .private; dd.textureType = .type2DMultisample; dd.sampleCount = 4
        let dep = device.makeTexture(descriptor: dd)!
        var g = 0.0, c = 0.0
        for i in 0..<(n + 5) {
            st.pitch += 0.01; st.roll += 0.007; st.version &+= 1
            let t0 = CACurrentMediaTime(), cb = queue.makeCommandBuffer()!
            if side == .left { renderLeft(cb, into: out) }
            else {
                let rp = MTLRenderPassDescriptor()
                rp.colorAttachments[0].texture = ms; rp.colorAttachments[0].resolveTexture = out; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .multisampleResolve
                rp.depthAttachment.texture = dep; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare; rp.depthAttachment.clearDepth = 1
                let e = cb.makeRenderCommandEncoder(descriptor: rp)!; encodeWith(cb, e, CGSize(width: w, height: h)); e.endEncoding()
            }
            let t1 = CACurrentMediaTime(); cb.commit(); cb.waitUntilCompleted()
            if i >= 5 { g += (cb.gpuEndTime - cb.gpuStartTime) * 1000; c += (t1 - t0) * 1000 }
        }
        return (g / Double(n), c / Double(n))
    }
    func readImage(_ out: MTLTexture, _ w: Int, _ h: Int) -> CGImage? {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        out.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return ctx?.makeImage()
    }
}

/// M1 のつもりのおもり（画面ごと）：素の GPU の時間と、空回りの回数。回数は、おもりの実際の時間が素の 3 倍になるように合わせていく
final class M1Burn {
    private let lock = NSLock()
    private var iters: UInt32 = 4000
    private var raw = 0.0
    var buf: MTLBuffer?
    private static let regLock = NSLock()
    private static var reg: [ObjectIdentifier: (ms: Double, t: Double)] = [:]
    private static var inFlight = 0
    /// 積んだけれどまだ終わっていないおもりの数（全部の画面で）
    static func flight(_ d: Int) { regLock.lock(); inFlight = max(0, inFlight + d); regLock.unlock() }
    static func inflight() -> Int { regLock.lock(); defer { regLock.unlock() }; return inFlight }
    func setRaw(_ ms: Double) {
        lock.lock(); raw = raw == 0 ? ms : raw * 0.5 + ms * 0.5; let r = raw; lock.unlock()
        Self.regLock.lock(); Self.reg[ObjectIdentifier(self)] = (r, CACurrentMediaTime()); Self.regLock.unlock()
    }
    private var pre = 0.0
    /// 網目の点の答えを先に計算した cb の GPU の時間（次の timeGPU で足す）
    func addPre(_ ms: Double) { lock.lock(); pre += ms; lock.unlock() }
    func takePre() -> Double { lock.lock(); defer { lock.unlock() }; let p = pre; pre = 0; return p }
    func plan() -> (UInt32, Double) { lock.lock(); defer { lock.unlock() }; return (iters, raw) }
    func adjust(used: UInt32, ms: Double) {
        lock.lock(); defer { lock.unlock() }
        let want = raw * Double(HyperLabState.m1K - 1), r = min(2, max(0.5, want / ms))
        iters = UInt32(min(20_000_000, max(16, Double(used) * r)))
    }
    /// 今描いている画面ぜんぶの素の GPU の時間の合計（ミリ秒。7 秒より前に測ったきりの画面は数えない）
    static func total() -> Double {
        let now = CACurrentMediaTime()
        regLock.lock(); defer { regLock.unlock() }
        return reg.values.filter { now - $0.t < 7 }.reduce(0) { $0 + $1.ms }
    }
    deinit { Self.regLock.lock(); Self.reg[ObjectIdentifier(self)] = nil; Self.regLock.unlock() }
}

/// たぬおエンジンの重さの見える化：描く命令の場所ごとに、頂点の数を数えたり、1 か所だけ描かずに GPU の時間の差を測ったりする（--hlbench の S3_HLB_PROF）。
///   ふだんは on が false なので、描く命令ごとに 1 回 false を見るだけ
enum HLProf {
    /// アプリの中で（S3_GPU_LOG と S3_PROF_APP がある時）：画面ごと・描く命令ごとの頂点の数を数えて、5 秒ごとに記録へ
    static let inApp = ProcessInfo.processInfo.environment["S3_PROF_APP"] != nil
    static var on = inApp
    static var skipKey = ""
    static var seen: [String: Int] = [:]
    static var pane = ""
    static var sizes: [String: CGSize] = [:]
    static let lock = NSLock()
    @inline(__always) static func pass(_ f: String, _ l: Int, _ n: Int) -> Bool {
        guard on else { return true }
        let k = "\(f):\(l)"
        lock.lock(); seen[inApp ? pane + "｜" + k : k, default: 0] += n; lock.unlock()
        return k != skipKey
    }
}
extension MTLRenderCommandEncoder {
    func hlDraw(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int, file: String = #fileID, line: Int = #line) {
        if HLProf.pass(file, line, vertexCount) { drawPrimitives(type: type, vertexStart: vertexStart, vertexCount: vertexCount) }
    }
    func hlDraw(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int, instanceCount: Int, file: String = #fileID, line: Int = #line) {
        if HLProf.pass(file, line, vertexCount * instanceCount) { drawPrimitives(type: type, vertexStart: vertexStart, vertexCount: vertexCount, instanceCount: instanceCount) }
    }
    func hlDrawIdx(type: MTLPrimitiveType, indexCount: Int, indexType: MTLIndexType, indexBuffer: MTLBuffer, indexBufferOffset: Int, file: String = #fileID, line: Int = #line) {
        if HLProf.pass(file, line, indexCount) { drawIndexedPrimitives(type: type, indexCount: indexCount, indexType: indexType, indexBuffer: indexBuffer, indexBufferOffset: indexBufferOffset) }
    }
}
