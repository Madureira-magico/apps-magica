import Foundation
import CoreGraphics

/// RETRATO — contas do celular deitado e da aproximação no grupo. Só números, sem tela: testado sozinho na nuvem.
/// lado: 0 = em pé; 1 = topo do iPhone para a esquerda; -1 = topo para a direita.
enum Giro {
    /// Para que lado o iPhone está, pela gravidade. Com folga, para não ficar trocando no meio do caminho;
    /// apontado para o chão (ou de ponta-cabeça) vale o último lado conhecido.
    static func lado(_ gx: Double, _ gy: Double, atual: Int) -> Int {
        guard hypot(gx, gy) > 0.5 else { return atual }
        let g = atan2(-gx, -gy) * 180 / .pi            // quanto o desenho precisa girar (horário) para ficar em pé
        if abs(g) > 140 { return atual }
        let limite = atual == 0 ? 55.0 : 35.0
        if atual != 0, g * Double(atual) < 0, abs(g) > 55 { return -atual }
        return abs(g) < limite ? 0 : (g > 0 ? 1 : -1)
    }
    /// O ângulo, na tela, de uma coisa em pé no mundo.
    static func angulo(_ lado: Int) -> CGFloat { CGFloat(lado) * .pi / 2 }

    /// Do lugar na tela (sempre em pé, 3:4) para o lugar na foto já deitada. Frações de 0 a 1.
    static func naFoto(_ c: CGPoint, _ largura: CGFloat, _ ang: CGFloat, lado: Int, proporcao: CGFloat = 0.75) -> (CGPoint, CGFloat, CGFloat) {
        switch lado {
        case 1: return (CGPoint(x: c.y, y: 1 - c.x), largura * proporcao, ang - .pi / 2)
        case -1: return (CGPoint(x: 1 - c.y, y: c.x), largura * proporcao, ang + .pi / 2)
        default: return (c, largura, ang)
        }
    }
}

/// O pedaço da imagem que aparece na tela durante a aproximação (a foto continua aberta).
struct Lupa: Equatable {
    var z: CGFloat = 1
    var o = CGPoint.zero           // canto de cima à esquerda do pedaço, em frações da imagem
    static let aberta = Lupa()

    func tela(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - o.x) * z, y: (p.y - o.y) * z) }
    func mundo(_ s: CGPoint) -> CGPoint { CGPoint(x: o.x + s.x / z, y: o.y + s.y / z) }
    /// O ponto p da imagem fica no ponto s da tela, sem mostrar nada fora da imagem.
    static func com(_ z: CGFloat, _ p: CGPoint, em s: CGPoint) -> Lupa {
        var l = Lupa(z: max(1, z), o: CGPoint(x: p.x - s.x / max(1, z), y: p.y - s.y / max(1, z))); l.prender(); return l
    }
    mutating func prender() {
        let m = 1 - 1 / z
        o.x = min(m, max(0, o.x)); o.y = min(m, max(0, o.y))
    }
    /// Quanto aproximar para a carta ficar boa de encaixar.
    static func forca(_ largura: CGFloat) -> CGFloat { min(4, max(1.6, 0.34 / max(0.01, largura))) }
}

/// A vista anda sozinha quando a carta chega perto da beirada. Só anda se a pessoa EMPURRAR para lá:
/// uma carta que já nasceu perto da beirada fica quieta.
struct Beirada {
    private var e: CGFloat, d: CGFloat, c: CGFloat, b: CGFloat
    private let mx: CGFloat, my: CGFloat, w: CGFloat, h: CGFloat
    init(_ s: CGPoint, _ w: CGFloat, _ h: CGFloat, margem: CGFloat) {
        mx = min(margem, w * 0.3); my = min(margem, h * 0.3); self.w = w; self.h = h
        e = min(mx, s.x - 14); d = min(mx, w - s.x - 14); c = min(my, s.y - 14); b = min(my, h - s.y - 14)
    }
    /// Direção e força (-1 a 1) para andar, com a carta em s (pontos da tela).
    mutating func andar(_ s: CGPoint) -> CGVector {
        e = max(e, min(mx, s.x - 14)); d = max(d, min(mx, w - s.x - 14)); c = max(c, min(my, s.y - 14)); b = max(b, min(my, h - s.y - 14))
        func f(_ v: CGFloat) -> CGFloat { v <= 0 ? 0 : min(1, 0.15 + v / 60) }
        return CGVector(dx: f(s.x - (w - d)) - f(e - s.x), dy: f(s.y - (h - b)) - f(c - s.y))
    }
}
