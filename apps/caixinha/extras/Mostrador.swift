import Foundation
import CoreText
import CoreGraphics

// Desenha a palavra (branca, fundo preto, deitada) e monta o arquivo de mostrador da Redmi Smart Band Pro.
struct Tons { var w: Int; var h: Int; var p: [UInt8] }       // imagem em tons de cinza

enum Mostrador {
    static let W = 194, H = 368
    static let medidas: [String: (Double, Double)] = ["pequena": (230, 60), "media": (324, 84), "grande": (324, 120)]

    private static func linha(_ s: String, _ t: Double) -> (CTLine, CGRect) {
        let f = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, CGFloat(t), nil)
        let a = [kCTFontAttributeName: f, kCTForegroundColorAttributeName: CGColor(gray: 1, alpha: 1)] as CFDictionary
        let l = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, s as CFString, a)!)
        return (l, CTLineGetBoundsWithOptions(l, .useGlyphPathBounds))
    }
    /// todas as formas de quebrar em até n linhas
    private static func quebras(_ p: [String], _ n: Int) -> [[String]] {
        if n == 1 || p.count == 1 { return [[p.joined(separator: " ")]] }
        var o = [[p.joined(separator: " ")]]
        for i in 1..<p.count { for r in quebras(Array(p[i...]), n - 1) { o.append([p[..<i].joined(separator: " ")] + r) } }
        return o
    }
    /// a palavra em pé (de ler), recortada bem rente
    static func escrever(_ texto: String, tamanho: String) -> Tons {
        let (maxL, maxA) = medidas[tamanho] ?? medidas["media"]!
        let pal = texto.uppercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !pal.isEmpty else { return Tons(w: 8, h: 8, p: [UInt8](repeating: 0, count: 64)) }
        var melhor: ([String], Double) = ([], 0)
        for ls in quebras(Array(pal.prefix(10)), 3) {
            let b = ls.map { linha($0, 100).1 }
            let larg = Double(b.map { $0.width }.max() ?? 1), alt = Double(b.map { $0.height }.max() ?? 1)
            let teto = ls.count == 1 ? maxA : max(maxA, 150)
            let t = 100 * min(maxL / max(larg, 1), teto / max(alt * (1 + 1.25 * Double(ls.count - 1)), 1))
            if t > melhor.1 * 1.08 { melhor = (ls, t) }              // só quebra a linha se a letra crescer de verdade
        }
        let ls = melhor.0.map { linha($0, floor(melhor.1)) }
        let alt = ls.map { $0.1.height }.max() ?? 1, passo = alt * 1.25
        let w = Int(ceil(ls.map { $0.1.width }.max() ?? 1)) + 2, h = Int(ceil(alt + passo * CGFloat(ls.count - 1))) + 2
        var px = [UInt8](repeating: 0, count: w * h)
        px.withUnsafeMutableBytes { m in
            guard let c = CGContext(data: m.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            for (i, l) in ls.enumerated() {
                let baixo = CGFloat(h) - 1 - passo * CGFloat(i) - alt
                c.textPosition = CGPoint(x: (CGFloat(w) - l.1.width) / 2 - l.1.minX, y: baixo - l.1.minY + (alt - l.1.height) / 2)
                CTLineDraw(l.0, c)
            }
        }
        return Tons(w: w, h: h, p: px)
    }
    /// deita a palavra no comprimento da pulseira; medidas múltiplas de 4
    static func deitar(_ t: Tons, virada: Bool) -> Tons {
        let w = min(W / 4 * 4, (t.h + 3) / 4 * 4), h = min(H, (t.w + 3) / 4 * 4)
        var o = [UInt8](repeating: 0, count: w * h)
        let dx = (w - t.h) / 2, dy = (h - t.w) / 2
        for y in 0..<t.h { for x in 0..<t.w {
            let (a, b) = virada ? (y, t.w - 1 - x) : (t.h - 1 - y, x)
            let X = a + dx, Y = b + dy
            if X >= 0, X < w, Y >= 0, Y < h { o[Y * w + X] = t.p[y * t.w + x] }
        } }
        return Tons(w: w, h: h, p: o)
    }
    /// a palavra já no lugar, numa imagem do tamanho da tela
    static func telaInteira(_ t: Tons) -> Tons {
        var o = [UInt8](repeating: 0, count: W * H)
        let x = (W - t.w) / 4 * 2, y = (H - t.h) / 4 * 2
        for b in 0..<t.h { for a in 0..<t.w { o[(y + b) * W + x + a] = t.p[b * t.w + a] } }
        return Tons(w: W, h: H, p: o)
    }
    /// a tela inteira reduzida (a miniatura que aparece na escolha de mostradores)
    static func miniatura(_ t: Tons, _ x0: Int, _ y0: Int, _ w: Int, _ h: Int) -> Tons {
        var o = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w {
            var s = 0, n = 0
            for Y in (y * H / h)..<max(y * H / h + 1, (y + 1) * H / h) { for X in (x * W / w)..<max(x * W / w + 1, (x + 1) * W / w) {
                n += 1
                let a = X - x0, b = Y - y0
                if a >= 0, a < t.w, b >= 0, b < t.h { s += Int(t.p[b * t.w + a]) }
            } }
            o[y * w + x] = UInt8(s / n)
        } }
        return Tons(w: w, h: h, p: o)
    }
    private static func bruto(_ t: Tons) -> Bytes {
        let n = t.w * t.h
        var o: Bytes = [4, 0, 0, 0] + le16(t.w) + le16(t.h) + le32(n * 3)
        o.reserveCapacity(n * 3 + 16)
        for g in t.p { let v = Int(g), c = v * 31 / 255; o += le16(c | (v * 63 / 255) << 5 | c << 11) }
        o += Bytes(repeating: 255, count: n)
        return o
    }
    static func arquivo(_ t: Tons, id: String, titulo: String, rapido: Bool) -> Bytes {
        let x = (W - t.w) / 4 * 2, y = (H - t.h) / 4 * 2, fim = 288, imagem = fim + 16
        var im = bruto(t); let tam = im.count
        while im.count % 4 != 0 { im.append(0) }
        var pv = bruto(rapido ? miniatura(t, x, y, 24, 44) : miniatura(t, x, y, 110, 208))
        while pv.count % 4 != 0 { pv.append(0) }
        let previa = imagem + im.count
        var h = Bytes(repeating: 0, count: 256)
        func por(_ o: Int, _ b: Bytes) { for (i, v) in b.enumerated() { h[o + i] = v } }
        por(0, [0x5a, 0xa5, 0x34, 0x12]); por(16, [1, 7]); h[28] = 1
        por(32, le32(previa)); por(40, Bytes(id.utf8.prefix(12)))
        por(104, Bytes(titulo.utf8.prefix(40)))
        por(172, le32(previa))
        let tab = [(1, 256), (0, 272), (1, 272)] + Array(repeating: (0, fim), count: 7)
        for (k, (n, o)) in tab.enumerated() { por(176 + 8 * k, le32(n) + le32(o)) }
        for v in [0, 0, fim, 16, 0x02000000, 0, imagem, tam, 0x02000000] { h += le32(v) }
        h += le16(x); h += le16(y); h += le32(0); h += le32(0)
        h += im; h += pv
        return h
    }
}
