import Foundation
import CoreGraphics
import Vision

/// RETRATO — imprime a carta no papel da foto, como se fosse tinta.
/// Tudo é conta feita dentro do iPhone (sem internet). O caminho:
///   1) acha as bordas e vincos retos do papel (contas) e o contorno dele (Vision) e acompanha a inclinação
///   2) as dobras (claro e escuro do papel) entortam a carta um pouquinho
///   3) a tinta MULTIPLICA o papel: sombra, relevo e cor da luz continuam aparecendo por dentro dela
///   4) a carta ganha o mesmo desfoque da foto
///   5) o que não é papel (dedo, fundo escuro) fica na frente da carta: detector de mãos do iPhone + cores
/// Protótipo com as mesmas contas foi testado em fotos reais antes de virar este arquivo.
struct PedidoImpressao {
    var centro: CGPoint        // em pixels da foto, y para baixo
    var largura: CGFloat       // largura da carta inteira, em pixels da foto
    var angulo: CGFloat        // radianos, positivo = horário
    var girou: Bool            // a pessoa girou com a pinça: respeita o ângulo dela
    var dobras = true
    var inclinar = true
    var desfocar = true
    var tinta: Double = 0.5     // barrinha do menu: 0 mais clara, 0,5 automático, 1 mais escura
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

    /// Até onde a carta acompanha o papel (34 graus). Mais que isso é guardanapo segurado pela ponta: fica como a pessoa colocou.
    static let limiteGiro = 0.594

    /// Começa pelo canto que deixa o lado "de cima" mais deitado (o Vision às vezes devolve os cantos girados).
    static func emOrdem(_ q: [CGPoint]) -> [CGPoint] {
        var melhor = q, menor = Double.infinity
        for k in 0..<4 {
            let r = (0..<4).map { q[($0 + k) % 4] }
            let a = abs(atan2(Double(r[1].y - r[0].y + r[2].y - r[3].y), Double(r[1].x - r[0].x + r[2].x - r[3].x)))
            if a < menor { menor = a; melhor = r }
        }
        return melhor
    }

    /// Inclinação do papel pelas linhas retas dele (bordas e vincos), mesmo com o guardanapo cortado pela foto.
    /// Só vale quando dois tamanhos de busca concordam. Radianos, positivo = horário.
    static func inclinacao(_ foto: CGImage, _ p: PedidoImpressao, _ cs: CGColorSpace) -> Double? {
        let v = [1.5, 2.0, 2.5].compactMap { retas(foto, p, cs, $0) }
        for i in 0..<v.count {
            let perto = v.filter { abs($0.0 - v[i].0) <= 5 }
            if perto.count >= 2, perto.contains(where: { $0.1 > 1.35 }) {
                let g = perto.map { $0.0 }.reduce(0, +) / Double(perto.count) * .pi / 180
                return abs(g) < limiteGiro ? g : nil
            }
        }
        return nil
    }
    /// (ângulo em graus, quanto ganha do segundo colocado) num raio de tantas larguras de carta.
    static func retas(_ foto: CGImage, _ p: PedidoImpressao, _ cs: CGColorSpace, _ raio: Double) -> (Double, Double)? {
        let G = 90.0, k = G / Double(p.largura), R = raio * Double(p.largura), X0 = Double(p.centro.x), Y0 = Double(p.centro.y)
        let ax = max(0, Int(X0 - R)), ay = max(0, Int(Y0 - R))
        let bx = min(foto.width, Int(X0 + R)), by = min(foto.height, Int(Y0 + R))
        guard bx - ax > 40, by - ay > 40, let corte = foto.cropping(to: CGRect(x: ax, y: ay, width: bx - ax, height: by - ay)) else { return nil }
        let w = max(1, Int((Double(bx - ax) * k).rounded())), h = max(1, Int((Double(by - ay) * k).rounded()))
        guard w > 30, h > 30 else { return nil }
        var px = [UInt8](repeating: 255, count: w * h * 4)
        px.withUnsafeMutableBytes { m in
            guard let g = CGContext(data: m.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            g.interpolationQuality = .high
            g.draw(corte, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let (E, A, B) = lab(px, w, h)
        let L = borrar(E, 1.6), l2 = borrar(E, 2), a2 = borrar(A, 2), b2 = borrar(B, 2)
        let cx = (X0 - Double(ax)) * k, cy = (Y0 - Double(ay)) * k
        // cor do papel: a do lugar onde a carta vai
        var ve = [Float](), va = [Float](), vb = [Float]()
        for y in 0..<h where abs(Double(y) - cy) < 0.55 * G { for x in 0..<w where abs(Double(x) - cx) < 0.4 * G {
            let i = y * w + x; ve.append(l2.p[i]); va.append(a2.p[i]); vb.append(b2.p[i])
        } }
        guard ve.count > 200 else { return nil }
        let me = percentil(ve, 0.5), ma = percentil(va, 0.5), mb = percentil(vb, 0.5)
        var papel = [Bool](repeating: false, count: w * h)
        for i in 0..<(w * h) {
            let e = (l2.p[i] - me) * 0.55, a = a2.p[i] - ma, b = b2.p[i] - mb
            papel[i] = e * e + a * a + b * b < 196
        }
        var gx = Plano(w, h), gy = Plano(w, h), M = Plano(w, h)
        for y in 1..<(h - 1) { for x in 1..<(w - 1) {
            let i = y * w + x, e = L.p
            gx.p[i] = (e[i - w + 1] + 2 * e[i + 1] + e[i + w + 1] - e[i - w - 1] - 2 * e[i - 1] - e[i + w - 1]) / 8
            gy.p[i] = (e[i + w - 1] + 2 * e[i + w] + e[i + w + 1] - e[i - w - 1] - 2 * e[i - w] - e[i - w + 1]) / 8
            M.p[i] = hypotf(gx.p[i], gy.p[i])
        } }
        // cada pedacinho de borda vota na reta em que está; retas compridas ganham
        let cs180 = (0..<180).map { cos(Double($0) * .pi / 180) }, sn180 = (0..<180).map { sin(Double($0) * .pi / 180) }
        let meio = Int(raio * G / 1.5) + 4, N = 2 * meio + 1
        var votos = [Int32](repeating: 0, count: 180 * N)
        guard w > 10, h > 10 else { return nil }
        for y in 5..<(h - 5) { for x in 5..<(w - 5) {
            let i = y * w + x, m = M.p[i]
            let dx = Double(x) - cx, dy = Double(y) - cy
            if m <= 0.35 || dx * dx + dy * dy > raio * raio * G * G { continue }
            let ux = gx.p[i] / m, uy = gy.p[i] / m
            func em(_ t: Float) -> Int { (y + Int((uy * t).rounded())) * w + x + Int((ux * t).rounded()) }
            if m < M.p[em(1)] || m < M.p[em(-1)] { continue }
            if !papel[em(4)] && !papel[em(-4)] { continue }
            let t = Int((atan2f(uy, ux) * 180 / .pi).rounded())
            for d in -2...2 {
                let q = ((t + d) % 180 + 180) % 180
                let r = Int(((dx * cs180[q] + dy * sn180[q]) / 1.5).rounded()) + meio
                if r >= 0 && r < N { votos[q * N + r] += 1 }
            }
        } }
        var s = [Double](repeating: 0, count: 90)
        for q in 0..<180 { for r in 0..<N { let v = votos[q * N + r]; if v > 14 { s[q % 90] += pow(Double(v - 14), 1.5) } } }
        var u = [Double](repeating: 0, count: 90)
        for q in 0..<90 { for d in -6...6 { u[q] += s[(q + d + 90) % 90] * exp(-0.5 * pow(Double(d) / 1.8, 2)) } }
        guard let i = u.indices.max(by: { u[$0] < u[$1] }), u[i] > 45 else { return nil }
        var segundo = 1.0
        for j in 0..<90 { let d = abs(j - i); if min(d, 90 - d) > 10 { segundo = max(segundo, u[j]) } }
        return (Double(i < 45 ? i : i - 90), u[i] / segundo)
    }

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
            let q = emOrdem([c(o.topLeft), c(o.topRight), c(o.bottomRight), c(o.bottomLeft)])
            let cima = dist(q[0], q[1]), baixo = dist(q[3], q[2]), esq = dist(q[0], q[3]), dir = dist(q[1], q[2])
            guard min(cima, baixo, esq, dir) > Double(p.largura) * 0.9 else { continue }
            guard min(cima, baixo) / max(cima, baixo) > 0.72, min(esq, dir) / max(esq, dir) > 0.72 else { continue }
            let ang = atan2(Double(q[1].y - q[0].y + q[2].y - q[3].y), Double(q[1].x - q[0].x + q[2].x - q[3].x))
            let vert = atan2(Double(q[3].x - q[0].x + q[2].x - q[1].x), Double(q[3].y - q[0].y + q[2].y - q[1].y))
            guard abs(ang) < limiteGiro, abs(vert) < limiteGiro + 0.09 else { continue }   // papel de ponta: fica como a pessoa colocou
            let (u, v) = Mat.cantos(q).inversa.em(Double(p.centro.x), Double(p.centro.y))
            guard u > 0.12, u < 0.88, v > 0.12, v < 0.88 else { continue }
            return q
        }
        return nil
    }

    /// Onde a carta vai: do quadrado da carta (-0,5…0,5) para os pixels da foto.
    static func lugar(_ foto: CGImage, _ p: PedidoImpressao, _ cs: CGColorSpace, proporcao: Double) -> (Mat, Bool) {
        let w = Double(p.largura), h = w * proporcao
        let simples = Mat.mover(Double(p.centro.x), Double(p.centro.y)) * .girar(Double(p.angulo)) * .crescer(w, h)
        guard p.inclinar, !p.girou else { return (simples, false) }
        let giro = inclinacao(foto, p, cs)
        let girada = giro.map { Mat.mover(Double(p.centro.x), Double(p.centro.y)) * .girar($0) * .crescer(w, h) } ?? simples
        guard let q = acharPapel(foto, p) else { return (girada, giro != nil) }
        let doPapel = atan2(Double(q[1].y - q[0].y + q[2].y - q[3].y), Double(q[1].x - q[0].x + q[2].x - q[3].x))
        if let g = giro, abs(g - doPapel) > 0.14 { return (girada, true) }   // o contorno pegou outra coisa: valem as linhas do papel
        let cima = dist(q[0], q[1]), baixo = dist(q[3], q[2]), esq = dist(q[0], q[3]), dir = dist(q[1], q[2])
        let W = (cima + baixo) / 2, H = (esq + dir) / 2
        let plano = Mat.cantos(q) * .crescer(1 / W, 1 / H)
        var (cx, cy) = plano.inversa.em(Double(p.centro.x), Double(p.centro.y))
        // tamanho: o mesmo que a pessoa viu, medido naquele ponto do papel
        let a = plano.em(cx - 5, cy), b = plano.em(cx + 5, cy), c = plano.em(cx, cy - 5), d = plano.em(cx, cy + 5)
        let escala = sqrt(abs((b.0 - a.0) * (d.1 - c.1) - (b.1 - a.1) * (d.0 - c.0))) / 10
        guard escala > 0.5, escala < 2 else { return (girada, giro != nil) }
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

    static func lab(_ P: [UInt8], _ w: Int, _ h: Int) -> (Plano, Plano, Plano) {
        var A = Plano(w, h), B = Plano(w, h), E = Plano(w, h)
        func f(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16 / 116 }
        for i in 0..<(w * h) {
            let r = linear[Int(P[i * 4])], g = linear[Int(P[i * 4 + 1])], b = linear[Int(P[i * 4 + 2])]
            let fx = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.9505), fy = f(0.2126 * r + 0.7152 * g + 0.0722 * b)
            let fz = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.089)
            E.p[i] = 116 * fy - 16; A.p[i] = 500 * (fx - fy); B.p[i] = 200 * (fy - fz)
        }
        return (E, A, B)
    }

    // MARK: dedos na frente da carta
    /// Ossos dos dedos que o iPhone achou perto da carta: (ponta a, ponta b, meia largura do dedo), em pixels da foto.
    typealias Osso = (CGPoint, CGPoint, CGFloat)
    static func ossos(_ foto: CGImage, _ area: CGRect) -> [[Osso]] {
        guard #available(iOS 14.0, macOS 11.0, *) else { return [] }
        let m = max(area.width, area.height) * 0.45
        let r = area.insetBy(dx: -m, dy: -m).intersection(CGRect(x: 0, y: 0, width: foto.width, height: foto.height)).integral
        guard r.width > 80, r.height > 80, let corte = foto.cropping(to: r) else { return [] }
        let pedido = VNDetectHumanHandPoseRequest(); pedido.maximumHandCount = 4
        try? VNImageRequestHandler(cgImage: corte, orientation: .up).perform([pedido])
        let dedos: [[VNHumanHandPoseObservation.JointName]] = [
            [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip], [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
            [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip], [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
            [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip]]
        return (pedido.results ?? []).compactMap { mao -> [Osso]? in
            guard let pts = try? mao.recognizedPoints(.all) else { return nil }
            func ponto(_ n: VNHumanHandPoseObservation.JointName) -> CGPoint? {
                guard let q = pts[n], q.confidence > 0.3 else { return nil }
                return CGPoint(x: r.minX + q.location.x * r.width, y: r.minY + (1 - q.location.y) * r.height)
            }
            var o = [(CGPoint, CGPoint)](), curtos = [Float]()
            for d in dedos {
                for i in 1..<d.count {
                    guard let a = ponto(d[i - 1]), let b = ponto(d[i]) else { continue }
                    o.append((a, b)); if i >= 3 { curtos.append(Float(dist(a, b))) }
                }
            }
            guard !curtos.isEmpty else { return nil }
            let meia = CGFloat(percentil(curtos, 0.6)) * 0.36     // meia largura de um dedo
            return meia > 2 ? o.map { ($0.0, $0.1, meia) } : nil
        }
    }

    private static func crescer(_ m: [Bool], _ w: Int, _ h: Int, _ r: Int, _ valor: Bool) -> [Bool] {
        // espalha "valor" r pontos para cada lado (r com valor=true engorda; com false emagrece)
        if r < 1 { return m }
        var t = m, o = m
        for y in 0..<h { var ult = -9999
            for x in 0..<w { if m[y * w + x] == valor { ult = x }; if x - ult <= r { t[y * w + x] = valor } }
            ult = 99999
            for x in stride(from: w - 1, through: 0, by: -1) { if m[y * w + x] == valor { ult = x }; if ult - x <= r { t[y * w + x] = valor } }
        }
        o = t
        for x in 0..<w { var ult = -9999
            for y in 0..<h { if t[y * w + x] == valor { ult = y }; if y - ult <= r { o[y * w + x] = valor } }
            ult = 99999
            for y in stride(from: h - 1, through: 0, by: -1) { if t[y * w + x] == valor { ult = y }; if ult - y <= r { o[y * w + x] = valor } }
        }
        return o
    }

    /// 1 = está na frente da carta (dedo, fundo escuro), 0 = papel. Conta feita num tamanho menor: o dedo sai inteiro, com unha e tudo.
    static func naFrente(_ P: [UInt8], _ w: Int, _ h: Int, larg: Float, dentro: [Bool], maos: [[Osso]], x0: Int, y0: Int) -> Plano {
        let k = max(1, Int(larg / 300)), gw = w / k, gh = h / k, l = larg / Float(k)
        guard gw > 8, gh > 8 else { return Plano(w, h) }
        var q = [UInt8](repeating: 255, count: gw * gh * 4)
        for y in 0..<gh { for x in 0..<gw { for c in 0..<3 {
            var s = 0
            for a in 0..<k { let b = ((y * k + a) * w + x * k) * 4 + c; for d in 0..<k { s += Int(P[b + d * 4]) } }
            q[(y * gw + x) * 4 + c] = UInt8(s / (k * k))
        } } }
        var (E, A, B) = lab(q, gw, gh)
        var ve = [Float](), va = [Float](), vb = [Float]()
        for y in stride(from: 0, to: gh, by: 2) { for x in stride(from: 0, to: gw, by: 2) where dentro[(y * k) * w + x * k] {
            let i = y * gw + x; ve.append(E.p[i]); va.append(A.p[i]); vb.append(B.p[i])
        } }
        let me = percentil(ve, 0.5), ma = percentil(va, 0.5), mb = percentil(vb, 0.5)
        E = borrar(E, 0.006 * l); A = borrar(A, 0.006 * l); B = borrar(B, 0.006 * l)
        let n = gw * gh
        var forte = [Bool](repeating: false, count: n), fraco = forte
        for i in 0..<n {
            let c = hypotf(A.p[i] - ma, B.p[i] - mb), e = me - E.p[i]
            forte[i] = c > 18 || e > 46; fraco[i] = c > 9.5 || e > 42
        }
        let r1 = max(1, Int(0.007 * l))
        forte = crescer(crescer(forte, gw, gh, r1, false), gw, gh, r1, true)   // tira pontinhos soltos
        // detector de mãos: dentro do dedo, o que tem mais cara de pele do que de papel
        for mao in maos {
            var perto = [Float](repeating: 9, count: n)      // distância ao osso, em meias larguras
            for (a, b, meia) in mao {
                let ax = (Float(a.x) - Float(x0)) / Float(k), ay = (Float(a.y) - Float(y0)) / Float(k)
                let bx = (Float(b.x) - Float(x0)) / Float(k), by = (Float(b.y) - Float(y0)) / Float(k), m = Float(meia) / Float(k)
                let R = m * 1.7, dx = bx - ax, dy = by - ay, c2 = max(1e-3, dx * dx + dy * dy)
                let xa = max(0, Int(min(ax, bx) - R)), xb = min(gw - 1, Int(max(ax, bx) + R)), ya = max(0, Int(min(ay, by) - R)), yb = min(gh - 1, Int(max(ay, by) + R))
                if xa > xb || ya > yb { continue }
                for y in ya...yb { for x in xa...xb {
                    let t = min(1, max(0, ((Float(x) - ax) * dx + (Float(y) - ay) * dy) / c2))
                    let d = hypotf(Float(x) - ax - t * dx, Float(y) - ay - t * dy) / m
                    if d < perto[y * gw + x] { perto[y * gw + x] = d }
                } }
            }
            var pe = [Float](), pa = [Float](), pb = [Float]()
            for i in 0..<n where perto[i] < 0.6 {
                // osso atrás do papel não conta: só o que já não parece papel
                if hypotf(A.p[i] - ma, B.p[i] - mb) + 0.5 * abs(E.p[i] - me) > 9 { pe.append(E.p[i]); pa.append(A.p[i]); pb.append(B.p[i]) }
            }
            if pe.count < 12 { continue }
            let ve = (percentil(pe, 0.5) - me) * 0.6, va = percentil(pa, 0.5) - ma, vb = percentil(pb, 0.5) - mb
            let tam = ve * ve + va * va + vb * vb
            if tam < 49 { continue }                          // pele igual ao papel: não dá para separar pela cor
            for i in 0..<n where perto[i] < 1.7 {
                let t = ((E.p[i] - me) * 0.6 * ve + (A.p[i] - ma) * va + (B.p[i] - mb) * vb) / tam
                if t > (perto[i] < 0.8 ? 0.32 : 0.48) { forte[i] = true; fraco[i] = true }
            }
        }
        // cresce a partir do que é certeza, sem parar no meio do dedo
        var m = [Bool](repeating: false, count: n), pilha = [Int]()
        for i in 0..<n where forte[i] && fraco[i] { m[i] = true; pilha.append(i) }
        while let i = pilha.popLast() {
            let x = i % gw
            for (j, ok) in [(i - 1, x > 0), (i + 1, x < gw - 1), (i - gw, i >= gw), (i + gw, i + gw < n)] where ok && !m[j] && fraco[j] { m[j] = true; pilha.append(j) }
        }
        let r2 = max(1, Int(0.02 * l))
        m = crescer(crescer(m, gw, gh, r2, true), gw, gh, r2, false)
        // buraco pequeno no meio (brilho da unha, anel) também é dedo
        var visto = m
        for c in 0..<n where !visto[c] {
            var g = [c], i = 0, borda = false; visto[c] = true
            while i < g.count {
                let v = g[i], x = v % gw; i += 1
                if x == 0 || x == gw - 1 || v < gw || v + gw >= n { borda = true }
                for (j, ok) in [(v - 1, x > 0), (v + 1, x < gw - 1), (v - gw, v >= gw), (v + gw, v + gw < n)] where ok && !visto[j] { visto[j] = true; g.append(j) }
            }
            if !borda, Float(g.count) < 0.03 * l * l { for v in g { m[v] = true } }
        }
        // de volta ao tamanho da foto, com a beirada macia
        var F = Plano(w, h), soma: Float = 0, tot: Float = 0
        for y in 0..<h {
            let fy = min(Float(gh - 1), max(0, (Float(y) + 0.5) / Float(k) - 0.5)), yi = min(gh - 2, Int(fy)), v = fy - Float(yi)
            for x in 0..<w {
                let fx = min(Float(gw - 1), max(0, (Float(x) + 0.5) / Float(k) - 0.5)), xi = min(gw - 2, Int(fx)), u = fx - Float(xi), j = yi * gw + xi
                let a: Float = (m[j] ? 1 - u : 0) + (m[j + 1] ? u : 0), b: Float = (m[j + gw] ? 1 - u : 0) + (m[j + gw + 1] ? u : 0)
                let i = y * w + x
                F.p[i] = a * (1 - v) + b * v
                if dentro[i] { soma += F.p[i]; tot += 1 }
            }
        }
        if tot == 0 || soma / tot > 0.35 { return Plano(w, h) }     // quase tudo "na frente": leu errado, imprime a carta inteira
        return borrar(F, 0.003 * larg)
    }

    /// O granulado da própria foto naquele pedaço (foto à noite), para a tinta não ficar lisa demais.
    /// Devolve os pontinhos por cor (0 a 255) e quanto usar: foto limpa, de dia = zero.
    static func granulado(_ P: [UInt8], _ L: Plano, _ w: Int, _ h: Int, _ dentro: [Bool]) -> ([Plano], Float) {
        let m = borrar(L, 1.5)
        var v = [Float](), i = 0
        while i < w * h { if dentro[i] { v.append(abs(L.p[i] - m.p[i]) * 255) }; i += 3 }
        let s = percentil(v, 0.5) * 1.48, forca = min(1, max(0, (s - 1.2) / 1.3))
        guard forca > 0 else { return ([], 0) }
        var o = [Plano(w, h), Plano(w, h), Plano(w, h)]
        for c in 0..<3 {
            for i in 0..<(w * h) { o[c].p[i] = Float(P[i * 4 + c]) }
            let b = borrar(o[c], 1.5), teto = 3 * s        // dobra e borda do papel não são granulado
            for i in 0..<(w * h) { o[c].p[i] = min(teto, max(-teto, o[c].p[i] - b.p[i])) }
        }
        return (o, forca)
    }

    /// A foto com a carta impressa e o ângulo em que ela ficou. A foto precisa estar em pé (sem rotação guardada).
    static func imprimir(_ foto: CGImage, carta: CGImage, _ p: PedidoImpressao) -> (CGImage, Double)? {
        let cs = foto.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        let kw = carta.width, kh = carta.height
        let (M, _) = lugar(foto, p, cs, proporcao: Double(kh) / Double(kw))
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
            for i in 0..<(w * h) { D.p[i] = 0.013 * larg * tanhf((a.p[i] - b.p[i]) / 0.05) }
            D = borrar(D, 0.018 * larg)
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
        var sig = 0.0015 * larg
        if p.desfocar { sig = min(0.03 * larg, max(sig, desfoque(L))) }
        for c in 0..<3 { I[c] = borrar(I[c], sig) }

        // o que não é papel (dedo, fundo) fica na frente
        let F = naFrente(P, w, h, larg: larg, dentro: dentro, maos: ossos(foto, area), x0: x0, y0: y0)
        var vl = [Float](), i = 0
        while i < w * h { if dentro[i] { vl.append(L.p[i]) }; i += 5 }
        let ml = percentil(vl, 0.5)

        // tinta: em lugar claro sai mais suave, em lugar escuro mais fechada; a barrinha do menu puxa um pouco para um lado ou outro
        let base = min(0.5, max(0.03, 0.17 + 0.13 * ml + Float(0.5 - p.tinta) * 0.28))
        let liso = borrar(L, 0.03 * larg)      // o relevo do papel aparece dentro da tinta
        let (grao, forca) = granulado(P, L, w, h, dentro)
        for i in 0..<(w * h) {
            if min(I[0].p[i], I[1].p[i], I[2].p[i]) > 0.985 { continue }
            let rel = powf(min(1.5, max(0.7, L.p[i] / max(0.05, liso.p[i]))), 1.6) - 1
            for c in 0..<3 {
                let v = I[c].p[i]
                if v > 0.985 { continue }
                var t = min(1, base * 0.95 + (1 - base) * v + min(1, max(0, (v - 0.9) / 0.1)) * base * 0.05)
                t = min(1, max(0, t * (1 + (1 - v) * rel)))
                t += (1 - t) * F.p[i]
                // a tinta escurece o papel e levaria o granulado junto: devolve o que faltou
                let g = forca > 0 ? grao[c].p[i] * max(0, 0.8 - t) * forca : 0
                P[i * 4 + c] = UInt8(min(255, max(0, Float(P[i * 4 + c]) * t + g + 0.5)))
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
        let e = M.em(-0.5, 0), d = M.em(0.5, 0)
        return g.makeImage().map { ($0, atan2(d.1 - e.1, d.0 - e.0)) }
    }
}
