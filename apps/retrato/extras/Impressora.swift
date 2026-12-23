import Foundation
import CoreGraphics
import Vision

/// RETRATO — imprime a carta no papel da foto, como se fosse tinta.
/// Tudo é conta feita dentro do iPhone (sem internet). O caminho:
///   1) acha o contorno do papel (Vision) e, se der, acompanha a inclinação e a perspectiva dele
///   2) as dobras (claro e escuro do papel) entortam a carta um pouquinho
///   3) a tinta MULTIPLICA o papel: sombra, relevo e cor da luz continuam aparecendo por dentro dela
///   4) a carta ganha o mesmo desfoque da foto
///   5) o que não é papel (dedo, fundo escuro) fica na frente da carta
/// Protótipo com as mesmas contas foi testado em fotos reais antes de virar este arquivo.
struct PedidoImpressao {
    var centro: CGPoint        // em pixels da foto, y para baixo
    var largura: CGFloat       // largura da carta inteira, em pixels da foto
    var angulo: CGFloat        // radianos, positivo = horário
    var girou: Bool            // a pessoa girou com a pinça: respeita o ângulo dela
    var dobras = true
    var inclinar = true
    var desfocar = true
}

enum Impressora {
    // MARK: contas com planos de Float
    struct Plano {
        let w: Int, h: Int
        var p: [Float]
        init(_ w: Int, _ h: Int, _ v: Float = 0) { self.w = w; self.h = h; p = [Float](repeating: v, count: w * h) }
    }

    /// Desfoque gaussiano (exato para valores pequenos; três caixas para os grandes).
    static func borrar(_ a: Plano, _ s: Float) -> Plano {
        if s < 0.25 { return a }
        return s > 4 ? caixas(a, s) : gauss(a, s)
    }

    private static func gauss(_ a: Plano, _ s: Float) -> Plano {
        let r = max(1, Int(ceil(s * 3)))
        var k = [Float](repeating: 0, count: 2 * r + 1), soma: Float = 0
        for i in -r...r { let v = expf(-Float(i * i) / (2 * s * s)); k[i + r] = v; soma += v }
        for i in 0..<k.count { k[i] /= soma }
        let w = a.w, h = a.h
        var t = Plano(w, h), o = Plano(w, h)
        a.p.withUnsafeBufferPointer { e in t.p.withUnsafeMutableBufferPointer { d in k.withUnsafeBufferPointer { kk in
            for y in 0..<h {
                let l = y * w
                for x in 0..<w {
                    var v: Float = 0
                    if x >= r && x < w - r { for i in 0...(2 * r) { v += e[l + x - r + i] * kk[i] } }
                    else { for i in 0...(2 * r) { v += e[l + min(w - 1, max(0, x - r + i))] * kk[i] } }
                    d[l + x] = v
                }
            }
        } } }
        t.p.withUnsafeBufferPointer { e in o.p.withUnsafeMutableBufferPointer { d in k.withUnsafeBufferPointer { kk in
            for y in 0..<h {
                for i in 0...(2 * r) {
                    let l = min(h - 1, max(0, y - r + i)) * w, f = kk[i], m = y * w
                    for x in 0..<w { d[m + x] += e[l + x] * f }
                }
            }
        } } }
        return o
    }

    private static func caixas(_ a: Plano, _ s: Float) -> Plano {
        // largura das 3 caixas que imitam o gaussiano
        let ideal = sqrtf(12 * s * s / 3 + 1)
        var l = Int(ideal); if l % 2 == 0 { l -= 1 }
        let u = l + 2
        let m = Int(((12 * s * s - Float(3 * l * l + 12 * l + 9)) / Float(-4 * l - 4)).rounded())
        var r = a
        for i in 0..<3 { r = caixa(r, ((i < m ? l : u) - 1) / 2) }
        return r
    }

    private static func caixa(_ a: Plano, _ r: Int) -> Plano {
        if r < 1 { return a }
        let w = a.w, h = a.h, f = 1 / Float(2 * r + 1)
        var t = Plano(w, h), o = Plano(w, h)
        a.p.withUnsafeBufferPointer { e in t.p.withUnsafeMutableBufferPointer { d in
            for y in 0..<h {
                let l = y * w
                var s: Float = 0
                for i in -r...r { s += e[l + min(w - 1, max(0, i))] }
                for x in 0..<w {
                    d[l + x] = s * f
                    s += e[l + min(w - 1, x + r + 1)] - e[l + max(0, x - r)]
                }
            }
        } }
        t.p.withUnsafeBufferPointer { e in o.p.withUnsafeMutableBufferPointer { d in
            var s = [Float](repeating: 0, count: w)
            for i in -r...r { let l = min(h - 1, max(0, i)) * w; for x in 0..<w { s[x] += e[l + x] } }
            for y in 0..<h {
                let m = y * w, mais = min(h - 1, y + r + 1) * w, menos = max(0, y - r) * w
                for x in 0..<w { d[m + x] = s[x] * f; s[x] += e[mais + x] - e[menos + x] }
            }
        } }
        return o
    }

    private static func gradiente(_ a: Plano) -> Plano {
        let w = a.w, h = a.h
        var o = Plano(w, h)
        guard w > 2, h > 2 else { return o }
        a.p.withUnsafeBufferPointer { e in o.p.withUnsafeMutableBufferPointer { d in
            for y in 1..<(h - 1) {
                for x in 1..<(w - 1) {
                    let i = y * w + x
                    let gx = (e[i - w + 1] + 2 * e[i + 1] + e[i + w + 1] - e[i - w - 1] - 2 * e[i - 1] - e[i + w - 1]) / 8
                    let gy = (e[i + w - 1] + 2 * e[i + w] + e[i + w + 1] - e[i - w - 1] - 2 * e[i - w] - e[i - w + 1]) / 8
                    d[i] = sqrtf(gx * gx + gy * gy)
                }
            }
        } }
        return o
    }

    private static func percentil(_ v: [Float], _ p: Float) -> Float {
        if v.isEmpty { return 0 }
        let s = v.sorted()
        return s[min(s.count - 1, max(0, Int(Float(s.count - 1) * p)))]
    }

    /// Quanto a foto está desfocada naquele pedaço (em pixels): olha as bordas mais fortes, borra de novo e compara.
    static func desfoque(_ L: Plano) -> Float {
        let s0: Float = 1
        let G = gradiente(L), G1 = gradiente(borrar(L, s0))
        var amostra = [Float](); amostra.reserveCapacity(G.p.count / 7 + 1)
        var i = 0
        while i < G.p.count { amostra.append(G.p[i]); i += 7 }
        let t = max(0.02, percentil(amostra, 0.985))
        var s = [Float]()
        for j in 0..<G.p.count where G.p[j] >= t {
            let r = min(5, max(1.0005, G.p[j] / max(G1.p[j], 1e-5)))
            s.append(s0 / sqrtf(r * r - 1))
        }
        return s.isEmpty ? 0 : percentil(s, 0.25)
    }

    // MARK: perspectiva
    struct Mat {   // 3x3, ponto coluna
        var m: [Double]
        static func * (a: Mat, b: Mat) -> Mat {
            var r = [Double](repeating: 0, count: 9)
            for i in 0..<3 { for j in 0..<3 { for k in 0..<3 { r[i * 3 + j] += a.m[i * 3 + k] * b.m[k * 3 + j] } } }
            return Mat(m: r)
        }
        func em(_ x: Double, _ y: Double) -> (Double, Double) {
            let z = m[6] * x + m[7] * y + m[8]
            return ((m[0] * x + m[1] * y + m[2]) / z, (m[3] * x + m[4] * y + m[5]) / z)
        }
        var inversa: Mat {
            let a = m
            let c = [a[4] * a[8] - a[5] * a[7], a[2] * a[7] - a[1] * a[8], a[1] * a[5] - a[2] * a[4],
                     a[5] * a[6] - a[3] * a[8], a[0] * a[8] - a[2] * a[6], a[2] * a[3] - a[0] * a[5],
                     a[3] * a[7] - a[4] * a[6], a[1] * a[6] - a[0] * a[7], a[0] * a[4] - a[1] * a[3]]
            let d = a[0] * c[0] + a[1] * c[3] + a[2] * c[6]
            return Mat(m: c.map { $0 / d })
        }
        static func mover(_ x: Double, _ y: Double) -> Mat { Mat(m: [1, 0, x, 0, 1, y, 0, 0, 1]) }
        static func crescer(_ x: Double, _ y: Double) -> Mat { Mat(m: [x, 0, 0, 0, y, 0, 0, 0, 1]) }
        static func girar(_ a: Double) -> Mat { Mat(m: [cos(a), -sin(a), 0, sin(a), cos(a), 0, 0, 0, 1]) }
        /// quadrado 0..1 -> quatro cantos (em cima à esquerda, em cima à direita, embaixo à direita, embaixo à esquerda)
        static func cantos(_ q: [CGPoint]) -> Mat {
            let x = q.map { Double($0.x) }, y = q.map { Double($0.y) }
            let sx = x[0] - x[1] + x[2] - x[3], sy = y[0] - y[1] + y[2] - y[3]
            let dx1 = x[1] - x[2], dx2 = x[3] - x[2], dy1 = y[1] - y[2], dy2 = y[3] - y[2]
            let d = dx1 * dy2 - dx2 * dy1
            let g = (sx * dy2 - dx2 * sy) / d, h = (dx1 * sy - sx * dy1) / d
            return Mat(m: [x[1] - x[0] + g * x[1], x[3] - x[0] + h * x[3], x[0],
                           y[1] - y[0] + g * y[1], y[3] - y[0] + h * y[3], y[0], g, h, 1])
        }
    }

    private static func dist(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(Double(a.x - b.x), Double(a.y - b.y)) }

    /// Procura o papel em volta da carta. Devolve os quatro cantos em pixels da foto, ou nada se não tiver certeza.
    static func acharPapel(_ foto: CGImage, _ p: PedidoImpressao) -> [CGPoint]? {
        let W = CGFloat(foto.width), H = CGFloat(foto.height)
        let lado = p.largura * 4.6
        let area = CGRect(x: p.centro.x - lado / 2, y: p.centro.y - lado / 2, width: lado, height: lado)
            .intersection(CGRect(x: 0, y: 0, width: W, height: H)).integral
        guard area.width > 80, area.height > 80, let corte = foto.cropping(to: area) else { return nil }
        var achados = [VNRectangleObservation]()
        let ret = VNDetectRectanglesRequest()
        ret.minimumAspectRatio = 0.35; ret.maximumAspectRatio = 1; ret.minimumSize = 0.25
        ret.quadratureTolerance = 28; ret.minimumConfidence = 0.6; ret.maximumObservations = 6
        let caixa = VNImageRequestHandler(cgImage: corte, orientation: .up)
        if #available(iOS 15.0, macOS 12.0, *) {
            let doc = VNDetectDocumentSegmentationRequest()
            try? caixa.perform([doc])
            achados += (doc.results ?? []).filter { $0.confidence > 0.75 }
        }
        try? caixa.perform([ret])
        achados += ret.results ?? []
        for o in achados {
            func c(_ q: CGPoint) -> CGPoint { CGPoint(x: area.minX + q.x * area.width, y: area.minY + (1 - q.y) * area.height) }
            let q = [c(o.topLeft), c(o.topRight), c(o.bottomRight), c(o.bottomLeft)]
            let cima = dist(q[0], q[1]), baixo = dist(q[3], q[2]), esq = dist(q[0], q[3]), dir = dist(q[1], q[2])
            guard min(cima, baixo, esq, dir) > Double(p.largura) * 0.9 else { continue }
            guard min(cima, baixo) / max(cima, baixo) > 0.72, min(esq, dir) / max(esq, dir) > 0.72 else { continue }
            let ang = atan2(Double(q[1].y - q[0].y + q[2].y - q[3].y), Double(q[1].x - q[0].x + q[2].x - q[3].x))
            let vert = atan2(Double(q[3].x - q[0].x + q[2].x - q[1].x), Double(q[3].y - q[0].y + q[2].y - q[1].y))
            guard abs(ang) < 0.42, abs(vert) < 0.42 else { continue }   // papel de ponta: fica como a pessoa colocou
            let (u, v) = Mat.cantos(q).inversa.em(Double(p.centro.x), Double(p.centro.y))
            guard u > 0.12, u < 0.88, v > 0.12, v < 0.88 else { continue }
            return q
        }
        return nil
    }

    /// Onde a carta vai: do quadrado da carta (-0,5…0,5) para os pixels da foto.
    static func lugar(_ foto: CGImage, _ p: PedidoImpressao, proporcao: Double) -> (Mat, Bool) {
        let w = Double(p.largura), h = w * proporcao
        let simples = Mat.mover(Double(p.centro.x), Double(p.centro.y)) * .girar(Double(p.angulo)) * .crescer(w, h)
        guard p.inclinar, !p.girou, let q = acharPapel(foto, p) else { return (simples, false) }
        let cima = dist(q[0], q[1]), baixo = dist(q[3], q[2]), esq = dist(q[0], q[3]), dir = dist(q[1], q[2])
        let W = (cima + baixo) / 2, H = (esq + dir) / 2
        let plano = Mat.cantos(q) * .crescer(1 / W, 1 / H)
        var (cx, cy) = plano.inversa.em(Double(p.centro.x), Double(p.centro.y))
        // tamanho: o mesmo que a pessoa viu, medido naquele ponto do papel
        let a = plano.em(cx - 5, cy), b = plano.em(cx + 5, cy), c = plano.em(cx, cy - 5), d = plano.em(cx, cy + 5)
        let escala = sqrt(abs((b.0 - a.0) * (d.1 - c.1) - (b.1 - a.1) * (d.0 - c.0))) / 10
        guard escala > 0.5, escala < 2 else { return (simples, false) }
        let cw = w / escala, ch = h / escala
        // ajuste fino: se passou um pouquinho da borda, volta para dentro (nunca para longe)
        let folga = cw * 0.04, limite = cw * 0.2
        func dentro(_ v: Double, _ meia: Double, _ total: Double) -> Double {
            if meia * 2 + folga * 2 > total { return v }
            let alvo = min(max(v, meia + folga), total - meia - folga)
            return abs(alvo - v) <= limite ? alvo : v
        }
        cx = dentro(cx, cw / 2, W); cy = dentro(cy, ch / 2, H)
        return (plano * .mover(cx, cy) * .crescer(cw, ch), true)
    }

    // MARK: imprimir
    static func pixels(_ im: CGImage, _ r: CGRect, _ cs: CGColorSpace, branco: Bool) -> [UInt8] {
        let w = Int(r.width), h = Int(r.height)
        var b = [UInt8](repeating: 255, count: w * h * 4)
        b.withUnsafeMutableBytes { m in
            guard let g = CGContext(data: m.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            if branco { g.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
            g.interpolationQuality = .high
            g.draw(im, in: CGRect(x: -r.minX, y: r.minY + r.height - CGFloat(im.height), width: CGFloat(im.width), height: CGFloat(im.height)))
        }
        return b
    }

    private static let linear: [Float] = (0...255).map { let v = Float($0) / 255; return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }

    /// A foto com a carta impressa. A foto precisa estar em pé (sem rotação guardada).
    static func imprimir(_ foto: CGImage, carta: CGImage, _ p: PedidoImpressao) -> CGImage? {
        let cs = foto.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        let kw = carta.width, kh = carta.height
        let (M, _) = lugar(foto, p, proporcao: Double(kh) / Double(kw))
        let inv = M.inversa
        let larg = Float(p.largura)
        // pedaço da foto em volta da carta
        let cantos = [M.em(-0.5, -0.5), M.em(0.5, -0.5), M.em(0.5, 0.5), M.em(-0.5, 0.5)]
        let sobra = Double(larg) * 0.35
        let xs = cantos.map { $0.0 }, ys = cantos.map { $0.1 }
        let x0 = max(0, Int(xs.min()! - sobra)), y0 = max(0, Int(ys.min()! - sobra))
        let x1 = min(foto.width, Int(xs.max()! + sobra)), y1 = min(foto.height, Int(ys.max()! + sobra))
        let w = x1 - x0, h = y1 - y0
        guard w > 20, h > 20 else { return nil }
        let area = CGRect(x: x0, y: y0, width: w, height: h)
        var P = pixels(foto, area, cs, branco: false)
        // carta sobre branco, amaciada para o tamanho em que vai aparecer
        let K = pixels(carta, CGRect(x: 0, y: 0, width: kw, height: kh), cs, branco: true)
        var kc = [Plano(kw, kh), Plano(kw, kh), Plano(kw, kh)]
        for c in 0..<3 { for i in 0..<(kw * kh) { kc[c].p[i] = Float(K[i * 4 + c]) / 255 } }
        let reducao = Float(kw) / larg * 0.5
        if reducao > 0.3 { for c in 0..<3 { kc[c] = borrar(kc[c], reducao) } }

        var L = Plano(w, h)
        for i in 0..<(w * h) { L.p[i] = (0.299 * Float(P[i * 4]) + 0.587 * Float(P[i * 4 + 1]) + 0.114 * Float(P[i * 4 + 2])) / 255 }

        // dobras: o claro e escuro do papel empurra a carta
        var D = Plano(w, h)
        if p.dobras {
            let a = borrar(L, 0.02 * larg), b = borrar(L, 0.09 * larg)
            for i in 0..<(w * h) { D.p[i] = 0.009 * larg * tanhf((a.p[i] - b.p[i]) / 0.06) }
            D = borrar(D, 0.012 * larg)
        }

        // carta no lugar
        var I = [Plano(w, h, 1), Plano(w, h, 1), Plano(w, h, 1)]
        var dentro = [Bool](repeating: false, count: w * h)
        let im = inv.m.map { Float($0) }
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x, d = D.p[i]
                let X = Float(x0 + x) + 0.5, Y = Float(y0 + y) + 0.5
                let z0 = im[6] * X + im[7] * Y + im[8]
                let u0 = (im[0] * X + im[1] * Y + im[2]) / z0, v0 = (im[3] * X + im[4] * Y + im[5]) / z0
                dentro[i] = abs(u0) < 0.5 && abs(v0) < 0.5
                let Xd = X + d, Yd = Y + d
                let z = im[6] * Xd + im[7] * Yd + im[8]
                let u = ((im[0] * Xd + im[1] * Yd + im[2]) / z + 0.5) * Float(kw) - 0.5
                let v = ((im[3] * Xd + im[4] * Yd + im[5]) / z + 0.5) * Float(kh) - 0.5
                if u < 0 || v < 0 || u >= Float(kw - 1) || v >= Float(kh - 1) { continue }
                let ui = Int(u), vi = Int(v), fu = u - Float(ui), fv = v - Float(vi), k = vi * kw + ui
                for c in 0..<3 {
                    let a = kc[c].p[k] * (1 - fu) + kc[c].p[k + 1] * fu
                    let b = kc[c].p[k + kw] * (1 - fu) + kc[c].p[k + kw + 1] * fu
                    I[c].p[i] = a * (1 - fv) + b * fv
                }
            }
        }

        // mesmo desfoque da foto (no mínimo, a maciez da tinta no papel)
        var sig = 0.0011 * larg
        if p.desfocar { sig = min(0.03 * larg, max(sig, desfoque(L))) }
        for c in 0..<3 { I[c] = borrar(I[c], sig) }

        // o que não é papel (dedo, fundo) fica na frente
        var A = Plano(w, h), B = Plano(w, h), E = Plano(w, h)
        for i in 0..<(w * h) {
            let r = linear[Int(P[i * 4])], g = linear[Int(P[i * 4 + 1])], b = linear[Int(P[i * 4 + 2])]
            func f(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16 / 116 }
            let fx = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.9505), fy = f(0.2126 * r + 0.7152 * g + 0.0722 * b)
            let fz = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.089)
            E.p[i] = 116 * fy - 16; A.p[i] = 500 * (fx - fy); B.p[i] = 200 * (fy - fz)
        }
        var ve = [Float](), va = [Float](), vb = [Float](), vl = [Float]()
        var i = 0
        while i < w * h { if dentro[i] { ve.append(E.p[i]); va.append(A.p[i]); vb.append(B.p[i]); vl.append(L.p[i]) }; i += 5 }
        let me = percentil(ve, 0.5), ma = percentil(va, 0.5), mb = percentil(vb, 0.5), ml = percentil(vl, 0.5)
        var Q = Plano(w, h), S = Plano(w, h)
        for i in 0..<(w * h) { let a = A.p[i] - ma, b = B.p[i] - mb; Q.p[i] = sqrtf(a * a + b * b); S.p[i] = me - E.p[i] }
        Q = borrar(Q, 0.008 * larg); S = borrar(S, 0.008 * larg)
        var F = Plano(w, h)
        var soma: Float = 0, n: Float = 0
        for i in 0..<(w * h) {
            F.p[i] = max(min(1, max(0, (Q.p[i] - 13) / 7)), min(1, max(0, (S.p[i] - 42) / 10)))
            if dentro[i] { soma += F.p[i]; n += 1 }
        }
        if n == 0 || soma / n > 0.3 { F = Plano(w, h) } else { F = borrar(F, 0.004 * larg) }

        // tinta: em lugar claro sai mais suave, em lugar escuro mais fechada
        let base = 0.10 + 0.13 * ml
        for i in 0..<(w * h) {
            for c in 0..<3 {
                let v = I[c].p[i]
                if v > 0.985 { continue }
                var t = min(1, base * 0.95 + (1 - base) * v + min(1, max(0, (v - 0.9) / 0.1)) * base * 0.05)
                t += (1 - t) * F.p[i]
                P[i * 4 + c] = UInt8(min(255, max(0, Float(P[i * 4 + c]) * t + 0.5)))
            }
        }

        // devolve o pedaço para a foto inteira
        guard let g = CGContext(data: nil, width: foto.width, height: foto.height, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        g.interpolationQuality = .none
        g.draw(foto, in: CGRect(x: 0, y: 0, width: foto.width, height: foto.height))
        let pedaco: CGImage? = P.withUnsafeMutableBytes { m in
            CGContext(data: m.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
        guard let ped = pedaco else { return nil }
        g.draw(ped, in: CGRect(x: x0, y: foto.height - y1, width: w, height: h))
        return g.makeImage()
    }
}
