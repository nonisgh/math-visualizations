#if os(macOS)
import Foundation
import Metal
import simd
import CoreGraphics
import ImageIO

/// 試作（Tanuo Graphic Engine の調べ）：S³ の殻（2 次元の球面）を、網目ではなく式で描く。
///   4D → 3D はアプリと同じ遠近（hproj：P = v.xyz · camW／(camW − v.w) · SCALE）。この写し方は 3 次元どうしの射影変換なので、
///   殻（3 次元の平らな所の中の球）は 3D では二次曲面（楕円体）になる。画素ごとに光線と二次曲面の交わりを解くと、
///   ふちは網目の角が出ず、向き（法線）もぴったりになる。
///   `S3Walk --glassproto`：形が網目と合うか・見た目・4K での重さを、アプリとは別の小さな絵でくらべる（保存には何も書かない）
enum GlassProto {
    static let src = """
    #include <metal_stdlib>
    using namespace metal;
    struct GU { float4x4 mvp; float4x4 inv; float4 eye; float4 lit; float4 vp; uint n; uint p0; uint p1; uint p2; };
    struct QD { float4x4 q; float4 col; };
    inline float4 shade(float3 P, float3 N, float3 base, float a0, constant GU& u) {
        float3 V = normalize(u.eye.xyz - P); N = normalize(N); if (dot(N, V) < 0.0) N = -N;
        float3 L = normalize(u.lit.xyz), H = normalize(L + V);
        float df = max(dot(N, L), 0.0), sp = pow(max(dot(N, H), 0.0), 90.0), fr = pow(1.0 - abs(dot(N, V)), 3.0);
        float3 c = base * (0.3 + 0.7 * df) + float3(sp) + base * fr * 0.6;
        float a = clamp(a0 + 0.55 * fr + 0.6 * sp, 0.0, 1.0);
        return float4(min(c, 1.0) * a, a);
    }
    struct MV { float4 pos [[position]]; float3 p; float3 n; float4 col [[flat]]; };
    vertex MV mv(uint vid [[vertex_id]], const device float4* pn [[buffer(0)]], constant GU& u [[buffer(1)]], const device QD* qd [[buffer(2)]], constant uint& per [[buffer(3)]]) {
        float4 a = pn[vid * 2], b = pn[vid * 2 + 1];
        MV o; o.pos = u.mvp * float4(a.xyz, 1.0); o.p = a.xyz; o.n = b.xyz; o.col = qd[vid / per].col; return o;
    }
    fragment float4 mf(MV in [[stage_in]], constant GU& u [[buffer(1)]]) { return shade(in.p, in.n, in.col.rgb, in.col.a, u); }
    struct FV { float4 pos [[position]]; };
    vertex FV fv(uint vid [[vertex_id]]) { float2 p = float2((vid << 1) & 2, vid & 2); FV o; o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0); return o; }
    fragment float4 af(FV in [[stage_in]], constant GU& u [[buffer(1)]], const device QD* qd [[buffer(2)]]) {
        float2 ndc = float2(in.pos.x / u.vp.x * 2.0 - 1.0, 1.0 - in.pos.y / u.vp.y * 2.0);
        float4 a = u.inv * float4(ndc, 0.0, 1.0), b = u.inv * float4(ndc, 1.0, 1.0);
        float3 o = a.xyz / a.w, d = normalize(b.xyz / b.w - o);
        float4 O = float4(o, 1.0), Dv = float4(d, 0.0);
        float tt[48]; float4 cc[48]; int k = 0;
        for (uint s = 0; s < u.n; s++) {
            float4x4 Q = qd[s].q;
            float qa = dot(Dv, Q * Dv), qb = 2.0 * dot(Dv, Q * O), qc = dot(O, Q * O);
            float g = qb * qb - 4.0 * qa * qc, fw = fwidth(g);
            float cov = clamp(0.5 + g / max(fw, 1e-20), 0.0, 1.0);       // ふちの 1 画素をなめらかに（判別式は輪郭でまっすぐ 0 を横切る）
            if (cov <= 0.0 || k > 46) continue;
            float sq = sqrt(max(g, 0.0)), t1 = (-qb - sq) / (2.0 * qa), t2 = (-qb + sq) / (2.0 * qa);
            float ta = min(t1, t2), tb = max(t1, t2);
            float tv[2] = { ta, tb };
            for (int e = 0; e < 2; e++) {
                float t = tv[e]; if (t <= 0.0) continue;
                float3 P = o + t * d, N = (Q * float4(P, 1.0)).xyz;
                float4 c = shade(P, N, qd[s].col.rgb, qd[s].col.a, u) * cov;
                int j = k; while (j > 0 && tt[j - 1] > t) { tt[j] = tt[j - 1]; cc[j] = cc[j - 1]; j--; }
                tt[j] = t; cc[j] = c; k++;
            }
        }
        float4 acc = float4(0.0);
        for (int i = 0; i < k; i++) acc += (1.0 - acc.a) * cc[i];
        return acc;
    }
    """

    struct GU { var mvp: simd_float4x4; var inv: simd_float4x4; var eye: SIMD4<Float>; var lit: SIMD4<Float>; var vp: SIMD4<Float>; var n: UInt32; var p0: UInt32 = 0; var p1: UInt32 = 0; var p2: UInt32 = 0 }
    struct QD { var q: simd_float4x4; var col: SIMD4<Float> }
    struct Shell { var n: SIMD4<Double>; var c: Double; var col: SIMD4<Float> }

    static let R = 1.0, camW = 2.6, scale = 1.0

    /// 4D の回転（xw 面と yz 面）。アプリの m4 と同じく直交行列
    static let m4: simd_double4x4 = {
        let a = 0.55, b = 0.4
        let xw = simd_double4x4(rows: [SIMD4(cos(a), 0, 0, -sin(a)), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(sin(a), 0, 0, cos(a))])
        let yz = simd_double4x4(rows: [SIMD4(1, 0, 0, 0), SIMD4(0, cos(b), -sin(b), 0), SIMD4(0, sin(b), cos(b), 0), SIMD4(0, 0, 0, 1)])
        return xw * yz
    }()

    static func proj(_ b: SIMD4<Double>) -> SIMD3<Double> {
        let v = m4 * b; let s = camW / max(0.05, camW - v.w) * scale
        return SIMD3(v.x, v.y, v.z) * s
    }
    static func basis(_ n: SIMD4<Double>) -> [SIMD4<Double>] {
        var out: [SIMD4<Double>] = []
        for k in 0..<4 {
            var e = SIMD4<Double>(repeating: 0); e[k] = 1
            e -= simd_dot(e, n) * n
            for f in out { e -= simd_dot(e, f) * f }
            if simd_length(e) > 0.2 { out.append(simd_normalize(e)) }
            if out.count == 3 { break }
        }
        return out
    }
    /// 殻の 3D の二次曲面：X = (P, 1) について Xᵀ Q X = 0
    static func quadric(_ sh: Shell) -> simd_float4x4 {
        let np = m4 * sh.n, cv = m4 * (sh.c * sh.n), E = basis(sh.n).map { m4 * $0 }
        let r2 = R * R - sh.c * sh.c, hh = sh.c, K = hh - np.w * camW
        let Dr = SIMD4(np.x / scale, np.y / scale, np.z / scale, -np.w * camW)
        // vD の 4 成分（X についての 1 次式）
        var vD: [SIMD4<Double>] = []
        for k in 0..<3 { var r = SIMD4<Double>(repeating: 0); r[k] = K / scale; vD.append(r) }
        vD.append(camW * Dr - SIMD4(0, 0, 0, camW * K))
        var rows: [SIMD4<Double>] = []
        for e in E {
            var r = SIMD4<Double>(repeating: 0)
            for k in 0..<4 { r += e[k] * (vD[k] - cv[k] * Dr) }
            rows.append(r)
        }
        rows.append(Dr)
        let M = simd_double4x4(rows: rows)
        let G = simd_double4x4(diagonal: SIMD4(1, 1, 1, -r2))
        var Q = M.transpose * G * M
        var mx = 0.0; for i in 0..<4 { for j in 0..<4 { mx = max(mx, abs(Q[i][j])) } }
        Q = Q * (1 / mx)
        func f(_ c: SIMD4<Double>) -> SIMD4<Float> { SIMD4<Float>(Float(c.x), Float(c.y), Float(c.z), Float(c.w)) }
        return simd_float4x4(f(Q[0]), f(Q[1]), f(Q[2]), f(Q[3]))
    }
    /// 網目（アプリと同じく M × M の升、法線は となりの点の差の外積）。1 頂点 = (P, 0), (N, 0)
    static func mesh(_ sh: Shell, _ M: Int) -> [SIMD4<Float>] {
        let E = basis(sh.n), r = sqrt(R * R - sh.c * sh.c), C = sh.c * sh.n
        func p(_ i: Int, _ j: Int) -> SIMD3<Double> {
            let th = Double.pi * Double(min(max(i, 0), M)) / Double(M), ph = 2 * Double.pi * Double((j + M) % M) / Double(M)
            return proj(C + r * (sin(th) * cos(ph) * E[0] + sin(th) * sin(ph) * E[1] + cos(th) * E[2]))
        }
        func nrm(_ i: Int, _ j: Int) -> SIMD3<Double> {
            let a = p(i + 1, j) - p(i - 1, j), c = p(i, j + 1) - p(i, j - 1)
            let n = simd_cross(a, c); return simd_length(n) < 1e-12 ? p(i, j) : n
        }
        var out: [SIMD4<Float>] = []
        func put(_ i: Int, _ j: Int) {
            let a = p(i, j), n = nrm(i, j)
            out.append(SIMD4(Float(a.x), Float(a.y), Float(a.z), 0)); out.append(SIMD4(Float(n.x), Float(n.y), Float(n.z), 0))
        }
        for i in 0..<M { for j in 0..<M { put(i, j); put(i + 1, j); put(i + 1, j + 1); put(i, j); put(i + 1, j + 1); put(i, j + 1) } }
        return out
    }
    static func shells(_ n: Int) -> [Shell] {
        let ax = simd_normalize(SIMD4<Double>(0.2, 0.3, 0.5, 0.78))
        let pal: [SIMD4<Float>] = [SIMD4(0.35, 0.75, 1.0, 0.10), SIMD4(1.0, 0.55, 0.35, 0.10), SIMD4(0.55, 1.0, 0.6, 0.10), SIMD4(0.85, 0.5, 1.0, 0.10)]
        if n == 1 { return [Shell(n: ax, c: 0.3, col: pal[0])] }
        return (0..<n).map { s in
            let th = Double.pi * (Double(s) + 0.5) / Double(n)
            return Shell(n: ax, c: R * cos(th), col: pal[s % pal.count])
        }
    }
    static func camera(_ w: Int, _ h: Int) -> (mvp: simd_float4x4, eye: SIMD3<Float>) {
        let eye = SIMD3<Float>(0.9, 0.7, 3.4), at = SIMD3<Float>(0, 0, 0), up = SIMD3<Float>(0, 1, 0)
        let f = simd_normalize(at - eye), s = simd_normalize(simd_cross(f, up)), u = simd_cross(s, f)
        let view = simd_float4x4(rows: [SIMD4(s.x, s.y, s.z, -simd_dot(s, eye)), SIMD4(u.x, u.y, u.z, -simd_dot(u, eye)), SIMD4(-f.x, -f.y, -f.z, simd_dot(f, eye)), SIMD4(0, 0, 0, 1)])
        let fov: Float = 45 * .pi / 180, asp = Float(w) / Float(h), zn: Float = 0.1, zf: Float = 20, ys = 1 / tan(fov / 2)
        let proj = simd_float4x4(rows: [SIMD4(ys / asp, 0, 0, 0), SIMD4(0, ys, 0, 0), SIMD4(0, 0, zf / (zn - zf), zn * zf / (zn - zf)), SIMD4(0, 0, -1, 0)])
        return (proj * view, eye)
    }

    final class Ctx {
        let d: MTLDevice, q: MTLCommandQueue, pm: MTLRenderPipelineState, pa: MTLRenderPipelineState
        init?() {
            guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(), let lib = try? d.makeLibrary(source: GlassProto.src, options: nil) else { return nil }
            func pipe(_ v: String, _ f: String, _ ms: Int) -> MTLRenderPipelineState? {
                let p = MTLRenderPipelineDescriptor()
                p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = lib.makeFunction(name: f)
                p.rasterSampleCount = ms
                let c = p.colorAttachments[0]!; c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try? d.makeRenderPipelineState(descriptor: p)
            }
            guard let pm = pipe("mv", "mf", 4), let pa = pipe("fv", "af", 1) else { return nil }
            self.d = d; self.q = q; self.pm = pm; self.pa = pa
        }
        /// 網目（mesh M > 0、4 倍 MSAA）か式（M == 0）で描いて、GPU の時間（ms）と画素を返す
        func draw(_ sh: [Shell], _ M: Int, _ w: Int, _ h: Int, frames: Int = 1, read: Bool = true) -> (ms: Double, px: [UInt8]) {
            let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
            guard let out = d.makeTexture(descriptor: td) else { return (0, []) }
            var msT: MTLTexture?
            if M > 0 { let m = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); m.textureType = .type2DMultisample; m.sampleCount = 4; m.usage = .renderTarget; m.storageMode = .private; msT = d.makeTexture(descriptor: m) }
            let cam = GlassProto.camera(w, h)
            var gu = GU(mvp: cam.mvp, inv: cam.mvp.inverse, eye: SIMD4(cam.eye, 1), lit: SIMD4(0.4, 0.8, 0.5, 0), vp: SIMD4(Float(w), Float(h), 0, 0), n: UInt32(sh.count))
            let qds = sh.map { QD(q: GlassProto.quadric($0), col: $0.col) }
            guard let qb = d.makeBuffer(bytes: qds, length: MemoryLayout<QD>.stride * qds.count, options: .storageModeShared) else { return (0, []) }
            var vb: MTLBuffer?, nv = 0, per = UInt32(0)
            if M > 0 {
                // 奥の殻から（アプリと同じく殻ごとに順番に重ねる）
                let ey = SIMD3<Double>(Double(cam.eye.x), Double(cam.eye.y), Double(cam.eye.z))
                func far(_ i: Int) -> Double { simd_length(GlassProto.proj(sh[i].c * sh[i].n) - ey) }
                let order = sh.indices.sorted { far($0) > far($1) }
                var all: [SIMD4<Float>] = []; for i in order { all += GlassProto.mesh(sh[i], M) }
                nv = all.count / 2; per = UInt32(M * M * 6)
                vb = d.makeBuffer(bytes: all, length: all.count * 16, options: .storageModeShared)
                // 色は並べかえた順に合わせる
                let q2 = order.map { qds[$0] }; memcpy(qb.contents(), q2, MemoryLayout<QD>.stride * q2.count)
            }
            var tot = 0.0
            for _ in 0..<frames {
                guard let cb = q.makeCommandBuffer() else { break }
                let rp = MTLRenderPassDescriptor(); let ca = rp.colorAttachments[0]!
                ca.clearColor = MTLClearColor(red: 0.01, green: 0.02, blue: 0.06, alpha: 1); ca.loadAction = .clear
                if let m = msT { ca.texture = m; ca.resolveTexture = out; ca.storeAction = .multisampleResolve } else { ca.texture = out; ca.storeAction = .store }
                guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { break }
                e.setVertexBytes(&gu, length: MemoryLayout<GU>.stride, index: 1); e.setFragmentBytes(&gu, length: MemoryLayout<GU>.stride, index: 1)
                if M > 0, let vb = vb {
                    e.setRenderPipelineState(pm); e.setVertexBuffer(vb, offset: 0, index: 0); e.setVertexBuffer(qb, offset: 0, index: 2)
                    e.setVertexBytes(&per, length: 4, index: 3)
                    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: nv)
                } else {
                    e.setRenderPipelineState(pa); e.setFragmentBuffer(qb, offset: 0, index: 2)
                    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
                e.endEncoding(); cb.commit(); cb.waitUntilCompleted()
                tot += (cb.gpuEndTime - cb.gpuStartTime) * 1000
            }
            var px: [UInt8] = []
            if read { px = [UInt8](repeating: 0, count: w * h * 4); out.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0) }
            return (tot / Double(max(1, frames)), px)
        }
    }

    static func png(_ px: [UInt8], _ w: Int, _ h: Int, _ path: String) {
        var p = px
        guard let ctx = CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let im = ctx.makeImage(), let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dst, im, nil); CGImageDestinationFinalize(dst)
    }
    /// 左右にならべる（同じ大きさ 2 枚）
    static func side(_ a: [UInt8], _ b: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
        var o = [UInt8](repeating: 0, count: w * 2 * h * 4)
        for y in 0..<h { for x in 0..<w { for c in 0..<4 { o[(y * w * 2 + x) * 4 + c] = a[(y * w + x) * 4 + c]; o[(y * w * 2 + w + x) * 4 + c] = b[(y * w + x) * 4 + c] } } }
        return o
    }

    static func run() {
        guard let cx = Ctx() else { print("✗ 試作：Metal の準備ができない"); return }
        let dir = ProcessInfo.processInfo.environment["S3_SHOT_DIR"] ?? FileManager.default.temporaryDirectory.path
        print("試作：殻を式で描く（Tanuo Graphic Engine）")
        // 1. 形：殻 1 枚。式の輪郭（覆い 0.5）と網目の輪郭がどれだけずれるか（網目を細かくすると 0 に近づけば、式の形は正しい）
        let w = 1200, h = 800, one = shells(1)
        let A = cx.draw(one, 0, w, h).px
        let bg: [Int] = [Int(0.06 * 255 + 0.5), Int(0.02 * 255 + 0.5), Int(0.01 * 255 + 0.5)]   // 背景（BGRA の B・G・R）
        func cover(_ p: [UInt8]) -> [Bool] { stride(from: 0, to: p.count, by: 4).map { abs(Int(p[$0]) - bg[0]) + abs(Int(p[$0 + 1]) - bg[1]) + abs(Int(p[$0 + 2]) - bg[2]) > 12 } }
        let ca = cover(A); var area = 0; for v in ca where v { area += 1 }
        for M in [48, 96, 384] {
            let B = cx.draw(one, M, w, h).px, cb = cover(B)
            var diff = 0; for i in 0..<ca.count where ca[i] != cb[i] { diff += 1 }
            print(String(format: "  形：網目 %3d × %3d と式の輪郭のずれ %6d 画素（殻の面積 %d 画素の %.2f%%）", M, M, diff, area, 100 * Double(diff) / Double(max(1, area))))
            if M == 48 { png(side(B, A, w, h), w * 2, h, dir + "/式で殻_1枚_左網目48_右式.png") }
        }
        // 2. 見た目：21 枚（左 網目 48、右 式）
        let many = shells(21)
        let B21 = cx.draw(many, 48, w, h).px, A21 = cx.draw(many, 0, w, h).px
        png(side(B21, A21, w, h), w * 2, h, dir + "/式で殻_21枚_左網目48_右式.png")
        // 3. 重さ：4K（3840 × 2160）、20 コマの平均
        for n in [1, 7, 21] {
            let sh = shells(n)
            _ = cx.draw(sh, 48, 3840, 2160, frames: 2, read: false); _ = cx.draw(sh, 0, 3840, 2160, frames: 2, read: false)
            let tm = cx.draw(sh, 48, 3840, 2160, frames: 20, read: false).ms, ta = cx.draw(sh, 0, 3840, 2160, frames: 20, read: false).ms
            print(String(format: "  重さ 4K・殻 %2d 枚：網目 48（4 倍 MSAA）%.2f ms ｜ 式 %.2f ms", n, tm, ta))
        }
        print("  絵：\(dir)/式で殻_*.png")
    }
}
#endif
