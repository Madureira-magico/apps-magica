import SwiftUI
import UIKit

// Mostrador "Circuit H" (quadro de referência 1800 x 2200, centro dos ponteiros em 900,1100).
// Um número grande e inclinado por hora (ch_1 ... ch_12), trocado em corte seco na virada da hora.
// Ponteiros, cores e logo vêm do kit (fundo #444444, números #ADB5BF, horas/minutos e logo brancos).
// Apagado (pulso abaixado): só o fundo fica preto e o ponteiro dos segundos some.
// Palavra: numa faixa da cor do fundo, rente à parte de baixo, que corta o número e fica por cima dos ponteiros;
// a faixa cresce com a letra.

let CH_FUNDO = Color(red: 0x44 / 255, green: 0x44 / 255, blue: 0x44 / 255)
let CH_NUMERO = Color(red: 0xAD / 255, green: 0xB5 / 255, blue: 0xBF / 255)

/// tamanho da letra (no quadro de 1800) que cabe na largura, para a faixa acompanhar a palavra
func letraQueCabe(_ texto: String, base: CGFloat, largura: CGFloat) -> CGFloat {
    guard !texto.isEmpty, base > 0 else { return base }
    var f = UIFont.systemFont(ofSize: base, weight: .bold)
    if let d = f.fontDescriptor.withDesign(.rounded) { f = UIFont(descriptor: d, size: base) }
    let larg = (texto as NSString).size(withAttributes: [.font: f]).width
    return larg > largura ? base * largura / larg : base
}

struct MostradorCircuit: View {
    @ObservedObject var aj: Ajustes
    let esmaecido: Bool
    let corPonto: Color?
    let palavra: String          // vazia = não mostra (pulso abaixado, sem palavra ou Post-It na frente)
    let w: CGFloat
    let h: CGFloat

    var body: some View {
        let k = w / 1800
        let ky = h / 2200
        let cx = 900 * k, cy = 1100 * ky
        TimelineView(.periodic(from: .now, by: esmaecido ? 60 : 1.0 / 30.0)) { ctx in   // apagado: 1 vez por minuto
            let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: ctx.date)
            let s = Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1_000_000_000
            let m = Double(c.minute ?? 0) + s / 60
            let h12 = (c.hour ?? 0) % 12
            let hn = h12 == 0 ? 12 : h12                       // número da hora (corte seco na virada)
            let ha = (Double(h12) + m / 60) * 30
            let ma = m * 6
            let sa = s * 6
            let texto = palavra.uppercased()
            let comPalavra = !esmaecido && !texto.isEmpty
            // letra e faixa (no quadro de 1800): a faixa é a altura da letra mais a margem, rente embaixo
            let f = letraQueCabe(texto, base: 170 * aj.palavraEscalaCH, largura: 1480)
            let faixa = f * 2.2
            ZStack {
                if esmaecido { Color.black } else { CH_FUNDO }

                // o número grande da hora
                if let u = carregar("ch_\(hn)") {
                    Image(uiImage: u).resizable().frame(width: w, height: h).position(x: w / 2, y: h / 2)
                }

                // logo/texto na área do "HERMÈS PARIS" (718,650 / 359 x 127), em branco como no kit
                logoTexto(k: k, ky: ky)

                // ponteiros (horas, minutos e, acordado, os segundos)
                ponteiro("ch_ph", ang: ha, k: k, cx: cx, cy: cy)
                ponteiro("ch_pm", ang: ma, k: k, cx: cx, cy: cy)
                if !esmaecido { ponteiro("ch_ps", ang: sa, k: k, cx: cx, cy: cy) }

                // palavra: faixa da cor do fundo cortando o número e por cima dos ponteiros (a palavra nunca fica tapada)
                if comPalavra {
                    Rectangle().fill(CH_FUNDO)
                        .frame(width: w, height: faixa * ky)
                        .position(x: w / 2, y: h - faixa * ky / 2)
                    Text(texto)
                        .font(.system(size: f * k, weight: .bold, design: .rounded))
                        .foregroundColor(CH_NUMERO)
                        .lineLimit(1)
                        .fixedSize()
                        .position(x: cx, y: (2200 - f * 1.29) * ky)
                }

                // pontinho de cima (mesmo lugar e tamanho do aviso do relógio)
                if let cor = corPonto {
                    Circle().fill(cor)
                        .frame(width: 82 * k, height: 82 * k)
                        .opacity(esmaecido ? 0.78 : 1)
                        .position(x: cx, y: 79 * ky)
                }
            }
        }
    }

    @ViewBuilder
    func logoTexto(k: CGFloat, ky: CGFloat) -> some View {
        let bx = 897.5 * k, by = 713.5 * ky
        ZStack {
            if let lg = aj.logo {
                Image(uiImage: lg.withRenderingMode(.alwaysTemplate)).resizable().scaledToFit()
                    .foregroundColor(.white)
                    .frame(width: 359 * k * aj.logoEscala, height: 127 * k * aj.logoEscala)
                    .position(x: bx + aj.logoDX * k, y: by + aj.logoDY * k)
            }
            if !aj.texto.isEmpty {
                Text(aj.texto)
                    .font(.system(size: 127 * k * 0.62 * aj.textoEscala, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1).minimumScaleFactor(0.2)
                    .position(x: bx + aj.textoDX * k, y: by + aj.textoDY * k)
            }
        }
    }

    @ViewBuilder
    func ponteiro(_ nome: String, ang: Double, k: CGFloat, cx: CGFloat, cy: CGFloat) -> some View {
        if let u = carregar(nome) {
            Image(uiImage: u).resizable()
                .frame(width: 1700 * k, height: 1700 * k)        // recorte de 1700 x 1700 em volta do eixo
                .rotationEffect(.degrees(ang))
                .position(x: cx, y: cy)
        }
    }
}
