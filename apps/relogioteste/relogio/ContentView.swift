import SwiftUI
import UIKit

// ====== Conexão ao vivo com o site (Ably via SSE) ======
@MainActor
final class Conexao: ObservableObject {
    @Published var palavra: String = ""
    @Published var conectado: Bool = false

    private let key = "-WkBxA.FUModg:DGe6U1wyeEuOu4_3iuubjnS144Ol3ojOlTb9mmqgmv0"
    private let canal = "relogio:wikipeido-pesquisa"   // código fixo: "pesquisa"
    private var task: Task<Void, Never>? = nil

    func iniciar() {
        guard task == nil else { return }
        task = Task { await laco() }
    }

    private func laco() async {
        while !Task.isCancelled {
            do { try await conectarUmaVez() } catch { }
            conectado = false
            try? await Task.sleep(nanoseconds: 2_000_000_000)   // reconecta em 2s
        }
    }

    private func conectarUmaVez() async throws {
        var comp = URLComponents(string: "https://realtime.ably.io/sse")!
        comp.queryItems = [
            .init(name: "v", value: "1.2"),
            .init(name: "key", value: key),
            .init(name: "channels", value: canal),
            .init(name: "rewind", value: "2m")
        ]
        var req = URLRequest(url: comp.url!)
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 3600
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
            conectado = true
        }
        for try await linha in bytes.lines {
            if linha.hasPrefix("data:") {
                let corpo = String(linha.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                processar(corpo)
            }
        }
    }

    private func processar(_ json: String) {
        guard let d = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return }
        var dentro: [String: Any]? = obj["data"] as? [String: Any]
        if dentro == nil, let s = obj["data"] as? String,
           let sd = s.data(using: .utf8) {
            dentro = (try? JSONSerialization.jsonObject(with: sd)) as? [String: Any]
        }
        if let txt = dentro?["txt"] as? String, !txt.isEmpty {
            palavra = txt
        }
    }
}

// ====== Carregar imagem (asset catalog ou arquivo solto no bundle) ======
func carregar(_ nome: String) -> UIImage? {
    if let u = UIImage(named: nome) { return u }
    if let url = Bundle.main.url(forResource: nome, withExtension: "png"),
       let d = try? Data(contentsOf: url) { return UIImage(data: d) }
    return nil
}

struct ContentView: View {
    @StateObject private var con = Conexao()

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let D = w                 // lado do mostrador = largura da tela
            let cx = w / 2
            let cy = h * 0.47         // centro do mostrador
            let bandTop = cy + D * 0.5

            ZStack {
                Color.black

                // mostrador (números, círculos, caixa de data vazia)
                if let dial = carregar("dial") {
                    Image(uiImage: dial).resizable().scaledToFit()
                        .frame(width: D, height: D)
                        .position(x: cx, y: cy)
                }

                // data
                dataView(D: D).position(x: cx, y: cy + D * 0.1335)

                // ponteiros girando pela hora
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let (ha, ma, sa) = angulos(ctx.date)
                    ZStack {
                        ponteiro("ph", frac: 0.857, ang: ha, D: D)
                        ponteiro("pm", frac: 0.667, ang: ma, D: D)
                        ponteiro("ps", frac: 0.875, ang: sa, D: D)
                    }
                    .position(x: cx, y: cy)
                }

                // palavra do espectador (faixa de baixo, maiúsculas, ajusta sozinha)
                Text(con.palavra.uppercased())
                    .font(.system(size: 60, weight: .bold, design: .rounded))
                    .foregroundColor(Color(white: 0.66))
                    .minimumScaleFactor(0.15)
                    .lineLimit(1)
                    .frame(width: w * 0.82, height: max(8, h - bandTop - 6))
                    .position(x: cx, y: (bandTop + h) / 2)

                // pontinho de status (verde = conectado / vermelho = não)
                Circle()
                    .fill(con.conectado ? Color.green : Color.red)
                    .frame(width: w * 0.045, height: w * 0.045)
                    .position(x: cx, y: h * 0.045)
            }
            .ignoresSafeArea()
        }
        .onAppear { con.iniciar() }
    }

    func angulos(_ date: Date) -> (Double, Double, Double) {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let hh = Double(c.hour ?? 0).truncatingRemainder(dividingBy: 12)
        let mm = Double(c.minute ?? 0)
        let ss = Double(c.second ?? 0)
        return ((hh + mm / 60) * 30, (mm + ss / 60) * 6, ss * 6)
    }

    @ViewBuilder
    func ponteiro(_ nome: String, frac: CGFloat, ang: Double, D: CGFloat) -> some View {
        if let u = carregar(nome) {
            Image(uiImage: u).resizable().scaledToFit()
                .frame(width: D * frac, height: D * frac)
                .rotationEffect(.degrees(ang))
        }
    }

    @ViewBuilder
    func dataView(D: CGFloat) -> some View {
        let dia = Calendar.current.component(.day, from: Date())
        let s = Array(String(dia))
        HStack(spacing: D * 0.006) {
            ForEach(Array(s.enumerated()), id: \.offset) { _, ch in
                if let u = carregar("d\(ch)") {
                    Image(uiImage: u).resizable().scaledToFit().frame(height: D * 0.055)
                }
            }
        }
    }
}
