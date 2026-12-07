import SwiftUI
import UIKit

// ====== Conexão ao vivo com o site (Ably via SSE) ======
@MainActor
final class Conexao: ObservableObject {
    @Published var palavra: String = ""
    @Published var conectado: Bool = false
    @Published var diag: String = "iniciando"   // diagnóstico FIXO (não pisca)

    private let key = "-WkBxA.FUModg:DGe6U1wyeEuOu4_3iuubjnS144Ol3ojOlTb9mmqgmv0"
    private let canal = "relogio:wikipeido-pesquisa"
    private var task: Task<Void, Never>? = nil

    func iniciar() {
        guard task == nil else { return }
        task = Task { await laco() }
    }

    private func laco() async {
        while !Task.isCancelled {
            do { try await conectarUmaVez() }
            catch { diag = "ERRO: " + String("\(error)".prefix(100)) }
            conectado = false
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    private func conectarUmaVez() async throws {
        var comp = URLComponents(string: "https://main.realtime.ably.net/sse")!
        comp.queryItems = [
            .init(name: "v", value: "1.2"),
            .init(name: "key", value: key),
            .init(name: "channels", value: canal),
            .init(name: "clientId", value: "relogio"),   // cliente identificado (exigido pela chave)
            .init(name: "rewind", value: "1")
        ]
        var req = URLRequest(url: comp.url!)
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 70
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        conectado = (code == 200)
        var buf = "HTTP \(code)"
        diag = buf
        for try await linha in bytes.lines {
            let L = linha.trimmingCharacters(in: .whitespaces)
            if L.isEmpty || L.hasPrefix(":") { continue }   // keepalive/comentário
            if buf.count < 150 { buf += " | " + L; diag = String(buf.prefix(150)) }
            if L.hasPrefix("data:") {
                processar(String(L.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
        }
        // NÃO sobrescreve o diag aqui: mantém o último código/erro visível
    }

    private func processar(_ json: String) {
        guard let d = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return }
        if let msg = obj["message"] as? String {
            let sc = obj["statusCode"] as? Int ?? 0
            diag = "Ably \(sc): " + String(msg.prefix(80))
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
            let D = w * 0.966
            let cx = w * 0.5
            let cy = h * 0.496
            let discBottom = cy + D * 0.5

            ZStack {
                Color.black

                if let dial = carregar("dial") {
                    Image(uiImage: dial).resizable().scaledToFit()
                        .frame(width: D, height: D)
                        .position(x: cx, y: cy)
                }

                dataView(D: D).position(x: cx, y: cy + D * 0.1335)

                TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { ctx in
                    let (ha, ma, sa) = angulos(ctx.date)
                    ZStack {
                        ponteiro("ph", ang: ha, D: D, cx: cx, cy: cy)
                        ponteiro("pm", ang: ma, D: D, cx: cx, cy: cy)
                        ponteiro("ps", ang: sa, D: D, cx: cx, cy: cy)
                    }
                }

                // palavra do espectador (aparece quando conectar)
                Text(con.palavra.uppercased())
                    .font(.system(size: 60, weight: .bold, design: .rounded))
                    .foregroundColor(Color(white: 0.66))
                    .minimumScaleFactor(0.12)
                    .lineLimit(1)
                    .frame(width: w * 0.82, height: max(8, h - discBottom - 4))
                    .position(x: cx, y: (discBottom + h) / 2)

                // pontinho de status
                Circle()
                    .fill(con.conectado ? Color.green : Color.red)
                    .frame(width: w * 0.043, height: w * 0.043)
                    .position(x: cx, y: h * 0.040)

                // DIAGNÓSTICO FIXO (temporário) — mostra o código do erro sem piscar
                Text(con.diag)
                    .font(.system(size: w * 0.060, weight: .semibold))
                    .foregroundColor(con.conectado ? Color.green : Color(red: 1.0, green: 0.55, blue: 0.3))
                    .lineLimit(3).minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center)
                    .frame(width: w * 0.92)
                    .position(x: cx, y: h * 0.90)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        ._statusBarHidden()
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
