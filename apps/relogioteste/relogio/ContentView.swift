import SwiftUI
import UIKit

// ====== Conexão ao vivo com o site (Ably via SSE) ======
@MainActor
final class Conexao: ObservableObject {
    @Published var palavra: String = ""
    @Published var conectado: Bool = false
    @Published var estado: String = "iniciando"

    private let key = "-WkBxA.FUModg:DGe6U1wyeEuOu4_3iuubjnS144Ol3ojOlTb9mmqgmv0"
    private let canal = "relogio:wikipeido-pesquisa"   // código fixo: "pesquisa"
    private var task: Task<Void, Never>? = nil

    func iniciar() {
        guard task == nil else { return }
        task = Task { await laco() }
    }

    private func laco() async {
        while !Task.isCancelled {
            do { try await conectarUmaVez() }
            catch { estado = "erro: \(error.localizedDescription)" }
            conectado = false
            try? await Task.sleep(nanoseconds: 2_000_000_000)   // reconecta em 2s
        }
    }

    private func conectarUmaVez() async throws {
        estado = "conectando"
        var comp = URLComponents(string: "https://main.realtime.ably.net/sse")!
        comp.queryItems = [
            .init(name: "v", value: "1.2"),
            .init(name: "key", value: key),
            .init(name: "channels", value: canal),
            .init(name: "rewind", value: "1")
        ]
        var req = URLRequest(url: comp.url!)
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 70
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        if code == 200 {
            conectado = true; estado = "OK 200"
        } else {
            estado = "HTTP \(code)"
        }
        for try await linha in bytes.lines {
            if linha.hasPrefix("data:") {
                let corpo = String(linha.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                processar(corpo)
            }
        }
        estado = "fim do stream"
    }

    private func processar(_ json: String) {
        guard let d = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return }
        // evento de erro do Ably (ex.: chave inválida, sem permissão)
        if let msg = obj["message"] as? String {
            let sc = obj["statusCode"] as? Int ?? 0
            estado = "Ably \(sc): " + msg.prefix(40)
            return
        }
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
            let D = w * 0.966          // diâmetro do mostrador (igual proporção do oficial)
            let cx = w * 0.5
            let cy = h * 0.496         // centro vertical (igual ao oficial)
            let discBottom = cy + D * 0.5

            ZStack {
                Color.black

                if let dial = carregar("dial") {
                    Image(uiImage: dial).resizable().scaledToFit()
                        .frame(width: D, height: D)
                        .position(x: cx, y: cy)
                }

                dataView(D: D).position(x: cx, y: cy + D * 0.1335)

                // ponteiros com varredura suave (30x por segundo)
                TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { ctx in
                    let (ha, ma, sa) = angulos(ctx.date)
                    ZStack {
                        ponteiro("ph", ang: ha, D: D, cx: cx, cy: cy)
                        ponteiro("pm", ang: ma, D: D, cx: cx, cy: cy)
                        ponteiro("ps", ang: sa, D: D, cx: cx, cy: cy)
                    }
                }

                // palavra do espectador (faixa de baixo, MAIÚSCULAS, ajusta sozinha)
                Text(con.palavra.uppercased())
                    .font(.system(size: 60, weight: .bold, design: .rounded))
                    .foregroundColor(Color(white: 0.66))
                    .minimumScaleFactor(0.12)
                    .lineLimit(1)
                    .frame(width: w * 0.82, height: max(8, h - discBottom - 4))
                    .position(x: cx, y: (discBottom + h) / 2)

                // pontinho de status (verde = conectado / vermelho = não)
                Circle()
                    .fill(con.conectado ? Color.green : Color.red)
                    .frame(width: w * 0.043, height: w * 0.043)
                    .position(x: cx, y: h * 0.040)

                // DIAGNÓSTICO TEMPORÁRIO (remover quando a conexão estiver ok)
                Text(con.estado)
                    .font(.system(size: w * 0.075, weight: .semibold))
                    .foregroundColor(con.conectado ? Color(white: 0.55) : Color(red: 0.9, green: 0.5, blue: 0.3))
                    .lineLimit(1).minimumScaleFactor(0.4)
                    .frame(width: w * 0.92)
                    .position(x: cx, y: h * 0.972)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .persistentSystemOverlays(.hidden)   // tentativa segura de esconder overlays do sistema
        .onAppear { con.iniciar() }
    }

    func angulos(_ date: Date) -> (Double, Double, Double) {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let s = Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1_000_000_000
        let m = Double(c.minute ?? 0) + s / 60
        let hh = Double((c.hour ?? 0) % 12) + m / 60
        return (hh * 30, m * 6, s * 6)
    }

    @ViewBuilder
    func ponteiro(_ nome: String, ang: Double, D: CGFloat, cx: CGFloat, cy: CGFloat) -> some View {
        if let u = carregar(nome) {
            Image(uiImage: u).resizable().scaledToFit()
                .frame(width: D, height: D)
                .rotationEffect(.degrees(ang))
                .position(x: cx, y: cy)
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
