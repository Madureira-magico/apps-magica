import Foundation
import CoreGraphics
var ruim = 0
func ok(_ c: Bool, _ n: String) { if !c { ruim += 1; print("GIRO FALHOU", n) } }
func perto(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-6 }
// lados: em pe, deitado para cada lado, de cabeca para baixo, apontado para o chao, no meio do caminho
ok(Giro.lado(0, -1, atual: 0) == 0, "em pe"); ok(Giro.lado(-1, 0, atual: 0) == 1, "topo esquerda"); ok(Giro.lado(1, 0, atual: 0) == -1, "topo direita")
ok(Giro.lado(0, 1, atual: 1) == 1, "ponta cabeca"); ok(Giro.lado(0.1, -0.2, atual: -1) == -1, "chao"); ok(Giro.lado(1, 0, atual: 1) == -1, "de um lado para o outro")
var l = 0, trocas = 0
for i in stride(from: 0, through: 90, by: 1) { let a = Double(i) * .pi / 180, t = 6 * sin(Double(i) * 2.1) * .pi / 180; let n = Giro.lado(-sin(a + t), -cos(a + t), atual: l); if n != l { trocas += 1; l = n } }
ok(l == 1 && trocas == 1, "tremendo no caminho \(trocas)")
// ponto da tela -> foto deitada. topo para a esquerda: o que esta a direita da tela fica em cima na foto
var r = Giro.naFoto(CGPoint(x: 1, y: 0), 0.2, .pi / 2, lado: 1); ok(perto(r.0.x, 0) && perto(r.0.y, 0) && perto(r.1, 0.15) && perto(r.2, 0), "canto 1")
r = Giro.naFoto(CGPoint(x: 0, y: 0), 0.2, -.pi / 2, lado: -1); ok(perto(r.0.x, 1) && perto(r.0.y, 0) && perto(r.2, 0), "canto -1")
r = Giro.naFoto(CGPoint(x: 0.3, y: 0.6), 0.2, 0.1, lado: 0); ok(perto(r.0.x, 0.3) && perto(r.1, 0.2) && perto(r.2, 0.1), "em pe igual")
// frontal: espelhar antes ou depois tem que dar no mesmo lugar
for (x, y) in [(0.2, 0.7), (0.9, 0.1)] as [(CGFloat, CGFloat)] {
    let a = Giro.naFoto(CGPoint(x: x, y: y), 0.2, .pi / 2, lado: 1), b = Giro.naFoto(CGPoint(x: 1 - x, y: y), 0.2, -.pi / 2, lado: -1)
    ok(perto(a.0.x, 1 - b.0.x) && perto(a.0.y, b.0.y) && perto(b.2, 0), "frontal")
}
// lupa: ida e volta, nunca mostra fora da imagem
for i in 0..<2000 {
    let q = { CGFloat(Double((i * 7919 + $0 * 104729) % 1000) / 999) }
    let p = CGPoint(x: q(1), y: q(2)), s = CGPoint(x: q(3), y: q(4)), z = 1 + 3 * q(5), L = Lupa.com(z, p, em: s), t = L.mundo(L.tela(p))
    ok(perto(t.x, p.x) && perto(t.y, p.y), "ida e volta"); let a = L.mundo(.zero), b = L.mundo(CGPoint(x: 1, y: 1))
    ok(a.x > -1e-9 && a.y > -1e-9 && b.x < 1 + 1e-9 && b.y < 1 + 1e-9, "fora")
}
ok(Lupa.com(1, CGPoint(x: 0.2, y: 0.9), em: CGPoint(x: 0.7, y: 0.1)) == .aberta, "aberta")
// beirada: parada nao anda, mesmo nascendo perto; empurrando anda; voltando para
var b = Beirada(CGPoint(x: 30, y: 260), 402, 536, margem: 100)
ok(b.andar(CGPoint(x: 30, y: 260)) == .zero && b.andar(CGPoint(x: 24, y: 262)) == .zero, "parada"); ok(b.andar(CGPoint(x: 8, y: 260)).dx < 0, "empurrou")
ok(b.andar(CGPoint(x: 201, y: 260)) == .zero, "meio"); ok(b.andar(CGPoint(x: 60, y: 260)).dx < 0, "voltou para a beirada"); ok(b.andar(CGPoint(x: 380, y: 260)).dx > 0, "direita"); ok(b.andar(CGPoint(x: 201, y: 520)).dy > 0, "baixo")
print("GIRO", ruim == 0 ? "TUDO OK" : "\(ruim) erros")
