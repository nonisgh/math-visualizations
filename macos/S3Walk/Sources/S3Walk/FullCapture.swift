// 画面まるごと書き出し（書き出しのレイアウト「画面まるごと」。Mac だけ）
//   記録の間：超球の窓を裏で録画しておき（パネル・札・ボタンなど全部）、窓（超球・地図・さんぽの景色）と札の場所も覚える。
//   書き出し：録画したコマを下にしいて、窓の所だけ描き直した絵（60 コマぎっしり・重ねるコマ）をはり、その上に札の所を録画から写し戻す
#if os(macOS)
import AppKit
import AVFoundation
import ScreenCaptureKit
import Metal
import CoreVideo

final class FullCapture: NSObject, SCStreamOutput {
    static let shared = FullCapture()
    /// 描き直す窓：kind 0 右の超球・1 自分地図・2 下の地図・3 左の 3D の球・4 ダイブ画面（左の列）・5 一人称のダイブ・6 さんぽの景色。a は濃さ
    struct Pane: Equatable { var kind: Int; var x: Int, y: Int, w: Int, h: Int; var a: Float }
    /// 録画からそのまま写す所（札・ボタン・パネル）
    struct Box: Equatable { var x: Int, y: Int, w: Int, h: Int }
    struct Snap { var t: Double; var panes: [Pane]; var ui: [Box] }
    /// 覚える時は窓の点（左下が原点）のまま。録画のコマの中の窓の場所が分かってから、画素へ直す（snapAt）
    private struct PtPane: Equatable { var kind: Int; var r: CGRect; var a: Float }
    private struct PtSnap { var t: Double; var winW: Double; var winH: Double; var panes: [PtPane]; var ui: [CGRect] }

    private let q = DispatchQueue(label: "s3walk.fullcap")
    private var stream: SCStream? = nil
    private var writer: AVAssetWriter? = nil, vIn: AVAssetWriterInput? = nil
    private var started = false
    private var url: URL? = nil
    private(set) var pxW = 0, pxH = 0
    /// 録画のコマの中で、窓が写っている所（画素。左上が原点）。コマより窓が小さいと、ふちが黒くなるので、書き出しはここだけを使う
    private(set) var cx = 0, cy = 0, cw = 0, ch = 0
    func pxWOr(_ d: Int) -> Int { cw > 0 ? cw / 2 * 2 : pxW > 0 ? pxW : d }
    func pxHOr(_ d: Int) -> Int { ch > 0 ? ch / 2 * 2 : pxH > 0 ? pxH : d }
    private var hostT0 = 0.0
    private weak var win: NSWindow?
    private var ptSnaps: [PtSnap] = []
    private var snapCache: (i: Int, s: Snap)? = nil
    private(set) var active = false, ready = false
    private(set) var frames = 0
    private(set) var failNote: String? = nil

    // ---- 記録の間 ----
    /// 超球の窓を録り始める（前の録画は捨てる）
    func start(_ w: NSWindow?) {
        discard()
        guard let w else { failNote = "超球の窓が見つかりませんでした"; return }
        guard #available(macOS 15.0, *) else { failNote = "画面まるごとは macOS 15 から使えます"; return }
        win = w; active = true; failNote = nil
        let wid = CGWindowID(w.windowNumber), scale = w.backingScaleFactor
        let wf = w.frame
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let sw = content.windows.first(where: { $0.windowID == wid }) else {
                    throw NSError(domain: "S3Walk", code: 1, userInfo: [NSLocalizedDescriptionKey: "録る窓が見つかりません"])
                }
                // 大きさは超球の窓そのもの（SCWindow の frame は画面の大きさになることがあり、窓が小さく写ってふちが黒くなった）
                let W = Int((wf.width * scale).rounded()) / 2 * 2, H = Int((wf.height * scale).rounded()) / 2 * 2
                _ = sw
                let cfg = SCStreamConfiguration()
                cfg.width = W; cfg.height = H
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                cfg.pixelFormat = kCVPixelFormatType_32BGRA; cfg.colorSpaceName = CGColorSpace.displayP3   // 書き出しと同じ Display P3
                cfg.showsCursor = false; cfg.queueDepth = 8
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("s3walk_full_\(Int(Date().timeIntervalSince1970)).mov")
                try? FileManager.default.removeItem(at: u)
                let wr = try AVAssetWriter(outputURL: u, fileType: .mov)
                // 札の文字がにじまないように、高めのビットレート（書き出したら消す、作業用のファイル）
                let br = min(150_000_000, max(40_000_000, Int(Double(W * H) * 60 * 0.25)))
                let vs: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: W, AVVideoHeightKey: H,
                                         AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: br, AVVideoExpectedSourceFrameRateKey: 60, AVVideoMaxKeyFrameIntervalKey: 60],
                                         AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65, AVVideoTransferFunctionKey: kCVImageBufferTransferFunction_sRGB as String,
                                                                     AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]]
                let vi = AVAssetWriterInput(mediaType: .video, outputSettings: vs); vi.expectsMediaDataInRealTime = true
                if wr.canAdd(vi) { wr.add(vi) }
                guard wr.startWriting() else { throw wr.error ?? NSError(domain: "S3Walk", code: 2, userInfo: [NSLocalizedDescriptionKey: "作業用の録画を始められません"]) }
                let st = SCStream(filter: SCContentFilter(desktopIndependentWindow: sw), configuration: cfg, delegate: nil)
                try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
                q.sync { self.writer = wr; self.vIn = vi; self.url = u; self.pxW = W; self.pxH = H; self.cx = 0; self.cy = 0; self.cw = 0; self.ch = 0; self.started = false; self.frames = 0 }
                try await st.startCapture()
                await MainActor.run {
                    if self.active { self.stream = st } else { Task { try? await st.stopCapture() } }   // 始まる前に止められた
                }
            } catch {
                await MainActor.run {
                    self.active = false
                    self.failNote = "画面まるごとの録画を始められませんでした：\(error.localizedDescription)（システム設定 → プライバシーとセキュリティ → 画面とシステムオーディオ収録 で、球面さんぽを許可してください）"
                    NSLog("S3Walk 画面まるごと：%@", error.localizedDescription)
                }
            }
        }
    }
    func stream(_ s: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sb.isValid, sb.imageBuffer != nil, let wr = writer, let vi = vIn else { return }
        // 中身のないコマ（変わらなかった・止まっている）は捨てる
        let att = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first
        if let att, let raw = att[.status] as? Int, let fs = SCFrameStatus(rawValue: raw), fs != .complete { return }
        if cw == 0, let pb = sb.imageBuffer { findContent(att, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb)) }
        let pts = sb.presentationTimeStamp
        if !started {
            started = true; wr.startSession(atSourceTime: pts)
            // コマの時刻は CACurrentMediaTime と同じ時計（ずれていたら、届いた時刻で）
            let now = CACurrentMediaTime(); hostT0 = abs(pts.seconds - now) < 1 ? pts.seconds : now
        }
        if vi.isReadyForMoreMediaData, vi.append(sb) { frames += 1 }
    }
    /// 最初のコマで、窓が写っている所を求める（contentRect は点なので scaleFactor をかける。合わなければ画素のまま、それもだめならコマ全体）
    private func findContent(_ att: [SCStreamFrameInfo: Any]?, _ bw: Int, _ bh: Int) {
        var r = CGRect(x: 0, y: 0, width: bw, height: bh)
        if let att, let d = att[.contentRect], let cr = CGRect(dictionaryRepresentation: d as! CFDictionary) {
            let sf = (att[.scaleFactor] as? NSNumber)?.doubleValue ?? 1
            func ok(_ c: CGRect) -> Bool { c.minX >= -1 && c.minY >= -1 && c.maxX <= Double(bw) + 2 && c.maxY <= Double(bh) + 2 && c.width >= Double(bw) / 2 && c.height >= Double(bh) / 2 }
            let a = CGRect(x: cr.minX * sf, y: cr.minY * sf, width: cr.width * sf, height: cr.height * sf)
            if ok(a) { r = a } else if ok(cr) { r = cr }
            NSLog("S3Walk 画面まるごと：コマ %dx%d・contentRect %@・scaleFactor %.3f → %@", bw, bh, NSStringFromRect(cr), sf, NSStringFromRect(r))
        }
        cx = max(0, Int(r.minX.rounded())); cy = max(0, Int(r.minY.rounded()))
        cw = min(bw - cx, Int(r.width.rounded())); ch = min(bh - cy, Int(r.height.rounded()))
    }
    /// 録るのをやめて、ファイルを閉じる（閉じ終わったら done。メインの糸で）
    func stop(_ done: @escaping () -> Void) {
        guard active else { done(); return }
        active = false
        let st = stream; stream = nil
        Task {
            try? await st?.stopCapture()
            self.q.async {
                guard let wr = self.writer, self.started else { self.writer = nil; self.vIn = nil; DispatchQueue.main.async(execute: done); return }
                self.vIn?.markAsFinished()
                wr.finishWriting {
                    let ok = wr.status == .completed
                    DispatchQueue.main.async {
                        self.writer = nil; self.vIn = nil; self.ready = ok
                        if !ok { self.failNote = "作業用の録画を閉じられませんでした" }
                        done()
                    }
                }
            }
        }
    }
    /// 録画と覚えた場所を捨てる（作業用のファイルも消す）
    func discard() {
        if active { active = false; let st = stream; stream = nil; Task { try? await st?.stopCapture() } }
        closeReader()
        q.sync {
            writer?.cancelWriting(); writer = nil; vIn = nil; started = false
            if let u = url { try? FileManager.default.removeItem(at: u) }; url = nil
        }
        ptSnaps = []; snapCache = nil; ready = false
    }

    /// 今の窓と札の場所を覚える（記録の 1 コマごと。変わった時だけ足す）
    func snap(_ t: Double) {
        guard active, let w = win, let cv = w.contentView else { return }
        let now = CACurrentMediaTime()
        func box(_ v: NSView) -> CGRect? {
            guard v.window === w, !v.isHiddenOrHasHiddenAncestor else { return nil }
            let r = v.convert(v.bounds, to: nil)
            return r.width >= 1 && r.height >= 1 ? r : nil
        }
        // 重なりの順（あとの窓ほど手前）
        var order: [ObjectIdentifier: Int] = [:], n = 0
        func walk(_ v: NSView) { order[ObjectIdentifier(v)] = n; n += 1; for c in v.subviews { walk(c) } }
        walk(cv)
        var ps: [(z: Int, p: PtPane)] = []
        let fade = Float(HyperLabRenderer.liveMain?.st.live.fade ?? 0)
        for c in HLPaneCtl.all.allObjects where c.on {
            guard let v = c.v, let b = box(v) else { continue }
            var kind = -1, a: Float = 1
            if let r = c.r as? HyperLabRenderer {
                kind = r.side == .left ? 3 : r.overview ? (r.ovMotion ? 2 : 1) : r.diveWipe ? (r.wipeFirst ? 5 : 4) : 0
            } else if let ww = c.r as? WalkWipe {
                kind = 6; if ww.big { a = fade }                             // ダイブの最後に重なる、さんぽの景色（薄くなりながら）
            }
            guard kind >= 0, a > 0.001 else { continue }
            ps.append((order[ObjectIdentifier(v)] ?? 0, PtPane(kind: kind, r: b, a: a)))
        }
        ps.sort { $0.z < $1.z }
        // 手前の窓にすっかり隠れている窓は描かない
        var panes: [PtPane] = []
        for (i, e) in ps.enumerated() {
            let p = e.p
            let hidden = ps[(i + 1)...].contains { q in q.p.a >= 0.999 && q.p.r.insetBy(dx: -0.5, dy: -0.5).contains(p.r) }
            if !hidden { panes.append(p) }
        }
        var ui: [CGRect] = []
        for m in HLUIMarkView.all.allObjects where m.on || now - m.offT < 0.8 { if let b = box(m) { ui.append(b) } }   // 消える間（薄くなる 0.8 秒）も写す
        ui.sort { ($0.minY, $0.minX, $0.width, $0.height) < ($1.minY, $1.minX, $1.width, $1.height) }
        let W = Double(w.frame.width), H = Double(w.frame.height)
        if let l = ptSnaps.last, l.panes == panes, l.ui == ui, l.winW == W, l.winH == H { return }
        ptSnaps.append(PtSnap(t: t, winW: W, winH: H, panes: panes, ui: ui))
    }
    /// 窓の点 → 書き出しの画素（窓の写っている所の左上が原点）
    private func px(_ s: PtSnap, _ r: CGRect) -> Box? {
        let kx = Double(cw) / max(1, s.winW), ky = Double(ch) / max(1, s.winH)
        let x0 = max(0, Int((Double(r.minX) * kx).rounded())), y0 = max(0, Int(((s.winH - Double(r.maxY)) * ky).rounded()))
        let x1 = min(cw, Int((Double(r.maxX) * kx).rounded())), y1 = min(ch, Int(((s.winH - Double(r.minY)) * ky).rounded()))
        return x1 - x0 >= 2 && y1 - y0 >= 2 ? Box(x: x0, y: y0, w: x1 - x0, h: y1 - y0) : nil
    }
    /// 時刻 t の窓と札の場所
    func snapAt(_ t: Double) -> Snap? {
        guard !ptSnaps.isEmpty, cw > 0 else { return nil }
        var lo = 0, hi = ptSnaps.count - 1
        if ptSnaps[0].t <= t { while lo < hi { let m = (lo + hi + 1) / 2; if ptSnaps[m].t <= t { lo = m } else { hi = m - 1 } } }
        if let c = snapCache, c.i == lo { return c.s }
        let p = ptSnaps[lo]
        let sn = Snap(t: p.t, panes: p.panes.compactMap { q in px(p, q.r).map { Pane(kind: q.kind, x: $0.x, y: $0.y, w: $0.w, h: $0.h, a: q.a) } }, ui: p.ui.compactMap { px(p, $0) })
        snapCache = (lo, sn)
        return sn
    }

    // ---- 書き出しの間：録画を前から順に読む ----
    private var reader: AVAssetReader? = nil, rOut: AVAssetReaderTrackOutput? = nil, p0: Double? = nil
    private var cur: (t: Double, sb: CMSampleBuffer)? = nil, nxt: (t: Double, sb: CMSampleBuffer)? = nil
    private var texCache: CVMetalTextureCache? = nil
    private var lastSB: CMSampleBuffer? = nil, lastTex: MTLTexture? = nil
    private var keep: [AnyObject] = []                                    // GPU が使い終わるまで持っておく
    /// 書き出しを始める時：録画を読み始める（読めなければ false）
    func openReader(_ dev: MTLDevice) -> Bool {
        closeReader()
        guard ready, let url else { return false }
        let asset = AVURLAsset(url: url)
        guard let tr = asset.tracks(withMediaType: .video).first, let rd = try? AVAssetReader(asset: asset) else { return false }
        let o = AVAssetReaderTrackOutput(track: tr, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                                     kCVPixelBufferMetalCompatibilityKey as String: true])
        o.alwaysCopiesSampleData = false
        guard rd.canAdd(o) else { return false }
        rd.add(o)
        guard rd.startReading() else { return false }
        reader = rd; rOut = o
        var c: CVMetalTextureCache?; CVMetalTextureCacheCreate(nil, nil, dev, nil, &c); texCache = c
        return true
    }
    func closeReader() {
        reader?.cancelReading(); reader = nil; rOut = nil; p0 = nil; cur = nil; nxt = nil; lastSB = nil; lastTex = nil; keep = []; texCache = nil
    }
    private func pull() -> (t: Double, sb: CMSampleBuffer)? {
        guard let o = rOut, let sb = o.copyNextSampleBuffer() else { return nil }
        let p = sb.presentationTimeStamp.seconds
        if p0 == nil { p0 = p }
        return (hostT0 + p - (p0 ?? p), sb)
    }
    /// 時刻 t（記録の時計）に画面に出ていたコマの絵（時刻は前へだけ進む）
    func texture(at t: Double) -> MTLTexture? {
        if cur == nil { cur = pull(); nxt = pull() }
        while let n = nxt, n.t <= t + 0.0005 { cur = n; nxt = pull() }
        guard let c = cur, let pb = c.sb.imageBuffer, let cache = texCache else { return nil }
        if let l = lastSB, l === c.sb, let lt = lastTex { return lt }
        var cvt: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), 0, &cvt) == kCVReturnSuccess,
              let cv = cvt, let tex = CVMetalTextureGetTexture(cv) else { return nil }
        keep.append(cv); keep.append(c.sb); if keep.count > 12 { keep.removeFirst(keep.count - 12) }
        lastSB = c.sb; lastTex = tex
        return tex
    }
    /// 札の所を、録画のコマから dst のそのままの場所へ写す
    func copyBoxes(_ cb: MTLCommandBuffer, _ src: MTLTexture, _ dst: MTLTexture, _ bs: [Box]) {
        guard !bs.isEmpty, src.pixelFormat == dst.pixelFormat, let b = cb.makeBlitCommandEncoder() else { return }
        let mw = min(src.width - cx, dst.width, cw), mh = min(src.height - cy, dst.height, ch)
        for x in bs {
            let x0 = max(0, x.x), y0 = max(0, x.y), x1 = min(mw, x.x + x.w), y1 = min(mh, x.y + x.h)
            guard x1 > x0, y1 > y0 else { continue }
            b.copy(from: src, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: x0 + cx, y: y0 + cy, z: 0), sourceSize: MTLSize(width: x1 - x0, height: y1 - y0, depth: 1),
                   to: dst, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: x0, y: y0, z: 0))
        }
        b.endEncoding()
    }
    /// 下じき：録画のコマの、窓が写っている所だけを dst の左上から（同じ画素の形の時。ちがえば false）
    func copyBack(_ cb: MTLCommandBuffer, _ src: MTLTexture, _ dst: MTLTexture) -> Bool {
        guard src.pixelFormat == dst.pixelFormat, cw > 0, let b = cb.makeBlitCommandEncoder() else { return false }
        let w = min(cw, src.width - cx, dst.width), h = min(ch, src.height - cy, dst.height)
        if w > 0 && h > 0 {
            b.copy(from: src, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: cx, y: cy, z: 0), sourceSize: MTLSize(width: w, height: h, depth: 1),
                   to: dst, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        }
        b.endEncoding(); return true
    }
}
#endif
