import SwiftUI
import UIKit
import WatchKit

// Mostrador "Bicolor" (quadro de referência 1800 x 2200, centro dos ponteiros em 900,1100).
// Fundo bege/azul dividido por uma linha que passa pelo centro e acompanha o ponteiro dos minutos
// (azul "à frente" do ponteiro, no sentido horário). Números, ponteiros e dígitos vêm do kit.
// Apagado (pulso abaixado): fundo preto, laranja mais escuro, ponteiros com contorno branco e eixo com miolo preto.

let BI_AZUL = Color(red: 34 / 255, green: 47 / 255, blue: 61 / 255)
let BI_BEGE = Color(red: 252 / 255, green: 228 / 255, blue: 202 / 255)
let BI_LARANJA = Color(red: 254 / 255, green: 119 / 255, blue: 0)
let BI_APAGADO: Double = 0.75          // brilho do laranja com o pulso abaixado

/// fase da lua: 0 = nova, π = cheia, 2π = nova de novo
func faseDaLua(_ d: Date) -> Double {
    let nova = Date(timeIntervalSince1970: 1_796_777_520)     // Lua Nova de 09/12/2026 00:52 UTC
    let ciclo = 29.530588853 * 86400
    var idade = d.timeIntervalSince(nova).truncatingRemainder(dividingBy: ciclo)
    if idade < 0 { idade += ciclo }
    return 2 * Double.pi * idade / ciclo
}

/// parte acesa da lua, vista do Hemisfério Sul: crescente acesa à esquerda, minguante à direita
struct LuaAcesa: Shape {
    var fi: Double
    func path(in r: CGRect) -> Path {
        let R = Double(min(r.width, r.height)) / 2
        let cx = Double(r.midX), cy = Double(r.midY)
        let crescente = fi <= Double.pi
        let lado: Double = crescente ? -1 : 1
        let t: Double = crescente ? -cos(fi) : cos(fi)
        let n = 48
        var pts: [CGPoint] = []
        for i in 0...n {
            let y = -R + 2 * R * Double(i) / Double(n)
            let l = sqrt(max(0, R * R - y * y))
            pts.append(CGPoint(x: cx + lado * l, y: cy + y))
        }
        for i in stride(from: n, through: 0, by: -1) {
            let y = -R + 2 * R * Double(i) / Double(n)
            let l = sqrt(max(0, R * R - y * y))
            pts.append(CGPoint(x: cx + t * l, y: cy + y))
        }
        var p = Path()
        p.addLines(pts)
        p.closeSubpath()
        return p
    }
}

/// os quatro cantinhos da caixa da data (medidas no quadro de 1800)
struct CantosData: Shape {
    var k: CGFloat           // escala (pontos por unidade do quadro)
    func path(in r: CGRect) -> Path {
        let t = 9 * k, ah = 68 * k, av = 77 * k
        var p = Path()
        let (x0, y0, x1, y1) = (r.minX, r.minY, r.maxX, r.maxY)
        // em cima à esquerda / direita
        p.addRect(CGRect(x: x0, y: y0, width: ah, height: t)); p.addRect(CGRect(x: x0, y: y0, width: t, height: av))
        p.addRect(CGRect(x: x1 - ah, y: y0, width: ah, height: t)); p.addRect(CGRect(x: x1 - t, y: y0, width: t, height: av))
        // embaixo à esquerda / direita
        p.addRect(CGRect(x: x0, y: y1 - t, width: ah, height: t)); p.addRect(CGRect(x: x0, y: y1 - av, width: t, height: av))
        p.addRect(CGRect(x: x1 - ah, y: y1 - t, width: ah, height: t)); p.addRect(CGRect(x: x1 - t, y: y1 - av, width: t, height: av))
        return p
    }
}

/// fundo: bege inteiro e a metade "à frente" do ponteiro dos minutos em azul
struct FundoBicolor: View {
    let graus: Double, cx: CGFloat, cy: CGFloat, lado: CGFloat
    var body: some View {
        ZStack {
            BI_BEGE
            Rectangle().fill(BI_AZUL)
                .frame(width: lado, height: lado * 2)
                .rotationEffect(.degrees(graus), anchor: UnitPoint(x: 0, y: 0.5))
                .position(x: cx + lado / 2, y: cy)
        }
    }
}

struct DataBicolor: View {
    let k: CGFloat
    let dia: Int
    var body: some View {
        let chars = Array(String(dia))
        let larg = chars.reduce(CGFloat(0)) { $0 + ($1 == "1" ? 14 : 132) } + CGFloat(max(0, chars.count - 1)) * 18
        let caixa: CGFloat = larg > 200 ? 364 : 264
        ZStack {
            CantosData(k: k).fill(BI_LARANJA)
            HStack(spacing: 18 * k) {
                ForEach(Array(chars.enumerated()), id: \.offset) { _, ch in
                    if ch == "1" {
                        Rectangle().fill(BI_LARANJA).frame(width: 14 * k, height: 132 * k)
                    } else if let u = carregar("bi_d\(ch)") {
                        Image(uiImage: u).resizable().frame(width: 132 * k, height: 132 * k)
                    }
                }
            }
        }
        .frame(width: caixa * k, height: 200 * k)
    }
}

struct MostradorBicolor: View {
    @ObservedObject var con: Conexao
    @ObservedObject var aj: Ajustes
    let esmaecido: Bool
    let corPonto: Color?
    let palavra: String          // vazia = não mostra (pulso abaixado, sem palavra ou Post-It na frente)
    let w: CGFloat
    let h: CGFloat

    var body: some View {
        let k = w / 1800                  // pontos por unidade do quadro
        let ky = h / 2200
        let cx = 900 * k, cy = 1100 * ky
        TimelineView(.periodic(from: .now, by: esmaecido ? 60 : 1)) { ctx in   // apagado: 1 vez por minuto
            let c = Calendar.current.dateComponents([.hour, .minute, .second, .day], from: ctx.date)
            let m = Double(c.minute ?? 0) + Double(c.second ?? 0) / 60
            let ma = m * 6
            let ha = (Double((c.hour ?? 0) % 12) + m / 60) * 30
            // com palavra para mostrar (pulso levantado): o 7, o 6 e o 5 somem e a palavra entra grande no lugar
            let palavraGrande = !esmaecido && !palavra.isEmpty
            ZStack {
                // fundo
                if esmaecido { Color.black } else {
                    FundoBicolor(graus: ma, cx: cx, cy: cy, lado: max(w, h) * 1.6)
                }

                // números, data, lua e logo/texto (no apagado, mais escuros)
                Group {
                    if let u = carregar(palavraGrande ? "bi_numeros_sem567" : "bi_numeros") {
                        Image(uiImage: u).resizable().frame(width: w, height: h).position(x: w / 2, y: h / 2)
                    }
                    DataBicolor(k: k, dia: c.day ?? 1)
                        .position(x: cx, y: (1373 + 100) * ky)
                    logoTexto(k: k, ky: ky)
                }
                .colorMultiply(Color(white: esmaecido ? BI_APAGADO : 1))

                // lua (disco + parte acesa), um pouco mais fraca no apagado
                let fi = faseDaLua(ctx.date)
                ZStack {
                    Circle().fill(BI_LARANJA.opacity(0.25))
                    LuaAcesa(fi: fi).fill(BI_LARANJA.opacity(0.49))
                }
                .frame(width: 73 * k, height: 73 * k)
                .opacity(esmaecido ? 0.8 : 1)
                .position(x: 900.5 * k, y: 791.5 * ky)

                // ponteiros
                ponteiro(esmaecido ? "bi_ph_dim" : "bi_ph", ang: ha, k: k, cx: cx, cy: cy)
                ponteiro(esmaecido ? "bi_pm_dim" : "bi_pm", ang: ma, k: k, cx: cx, cy: cy)
                ponteiro(esmaecido ? "bi_eixo_dim" : "bi_eixo", ang: 0, k: k, cx: cx, cy: cy)

                // palavra (Wiki, Inject ou frase da cor): laranja e grande, no lugar do 7, 6 e 5
                if palavraGrande {
                    Text(palavra.uppercased())
                        .font(.system(size: 330 * k * aj.palavraEscalaBi, weight: .bold, design: .rounded))
                        .foregroundColor(BI_LARANJA)
                        .minimumScaleFactor(0.1)
                        .lineLimit(1)
                        .frame(width: 1480 * k, height: 440 * ky)
                        .position(x: cx, y: 1910 * ky)
                }

                // pontinho de cima (mesmo lugar dos avisos do relógio)
                if let cor = corPonto {
                    Circle().fill(cor)
                        .frame(width: 86 * k, height: 86 * k)          // medida do ponto de aviso do relógio
                        .opacity(esmaecido ? 0.6 : 1)
                        .position(x: cx, y: 79 * ky)
                }
            }
        }
    }

    /// logo/texto na área do "HERMÈS PARIS" (645,500 / 500 x 173), sempre na cor dos números
    @ViewBuilder
    func logoTexto(k: CGFloat, ky: CGFloat) -> some View {
        let bx = 895 * k, by = 586.5 * ky
        ZStack {
            if let lg = aj.logo {
                Image(uiImage: lg.withRenderingMode(.alwaysTemplate)).resizable().scaledToFit()
                    .foregroundColor(BI_LARANJA)
                    .frame(width: 500 * k * aj.logoEscala, height: 173 * k * aj.logoEscala)
                    .position(x: bx + aj.logoDX * k, y: by + aj.logoDY * k)
            }
            if !aj.texto.isEmpty {
                Text(aj.texto)
                    .font(.system(size: 173 * k * 0.62 * aj.textoEscala, weight: .bold, design: .rounded))
                    .foregroundColor(BI_LARANJA)
                    .lineLimit(1).minimumScaleFactor(0.2)
                    .position(x: bx + aj.textoDX * k, y: by + aj.textoDY * k)
            }
        }
    }

    @ViewBuilder
    func ponteiro(_ nome: String, ang: Double, k: CGFloat, cx: CGFloat, cy: CGFloat) -> some View {
        if let u = carregar(nome) {
            Image(uiImage: u).resizable()
                .frame(width: 1560 * k, height: 1560 * k)
                .rotationEffect(.degrees(ang))
                .position(x: cx, y: cy)
        }
    }
}
