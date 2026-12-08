import SwiftUI
import UIKit
import CoreMotion

// ====== Conexão ao vivo com o site (Ably via SSE) ======
@MainActor
final class Conexao: ObservableObject {
    @Published var palavra: String = ""
    @Published var conectado: Bool = false      // ligado no servidor
    @Published var siteOuvido: Bool = false      // ouviu o site (modo mágica ligado)
    @Published var pub: String = "pub:—"         // diagnóstico do envio relógio→site (temporário)

    private let key = "-WkBxA.FUModg:DGe6U1wyeEuOu4_3iuubjnS144Ol3ojOlTb9mmqgmv0"
    private let canal = "relogio:wikipeido-pesquisa"
    private var task: Task<Void, Never>? = nil
    private var ultima = Date.distantPast      // quando entrou a última palavra
    private var ouviSite = Date.distantPast    // quando ouvi o site pela última vez
    private var temVida = false                // o site manda "sinal de vida"? (só então uso o tempo p/ voltar ao verde)
    private var token = ""                       // "crachá" identificado p/ publicar (relógio→site)
    private var tokenExp = Date.distantPast

    func iniciar() {
        guard task == nil else { return }
        task = Task { await laco() }
        Task { await lacoBatida() }
        Task { await lacoVigia() }
    }

    private func laco() async {
        while !Task.isCancelled {
            do { try await conectarUmaVez() } catch { }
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
            .init(name: "clientId", value: "relogio"),
            .init(name: "rewind", value: "100")
        ]
        var req = URLRequest(url: comp.url!)
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 70
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        conectado = ((resp as? HTTPURLResponse)?.statusCode == 200)
        for try await linha in bytes.lines {
            let L = linha.trimmingCharacters(in: .whitespaces)
            if L.hasPrefix("data:") {
                processar(String(L.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
        }
    }

    private func processar(_ json: String) {
        guard let d = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return }
        if obj["message"] != nil { return }   // evento de erro: ignora
        let nome = obj["name"] as? String ?? ""
        if nome == "relogio" { return }        // a nossa própria batida: ignora
        if nome == "voltar" { siteOuvido = false; palavra = ""; temVida = false; return }
        // qualquer mensagem do site = site ligado
        siteOuvido = true
        ouviSite = Date()
        if nome == "vida" { temVida = true }   // este site manda sinal de vida
        var dentro: [String: Any]? = obj["data"] as? [String: Any]
        if dentro == nil, let s = obj["data"] as? String, let sd = s.data(using: .utf8) {
            dentro = (try? JSONSerialization.jsonObject(with: sd)) as? [String: Any]
        }
        if let txt = dentro?["txt"] as? String, !txt.isEmpty { palavra = txt; ultima = Date() }
    }

    // vigia: a palavra some 1 min após a última; volta ao verde se o site sumir (~15 s sem sinal)
    private func lacoVigia() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if temVida && siteOuvido && Date().timeIntervalSince(ouviSite) > 15 {
                siteOuvido = false
                palavra = ""
                temVida = false
            }
            if !palavra.isEmpty && Date().timeIntervalSince(ultima) > 60 {
                palavra = ""
            }
        }
    }

    // avisa o site, de tempos em tempos, que o relógio está ligado (encolhe o traço de cima)
    private func lacoBatida() async {
        while !Task.isCancelled {
            await baterRelogio()
            try? await Task.sleep(nanoseconds: 8_000_000_000)
        }
    }
    // pega um "crachá" (token) identificado como clientId "relogio", usando a chave
    private func garantirToken() async {
        if !token.isEmpty && Date() < tokenExp.addingTimeInterval(-60) { return }
        let keyName = String(key.split(separator: ":").first ?? "")
        guard let url = URL(string: "https://rest.ably.io/keys/\(keyName)/requestToken") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Basic \(Data(key.utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        let ts = Int64(Date().timeIntervalSince1970 * 1000)   // ms: cabe em Int64 (Int do watchOS é 32-bit e estoura)
        req.httpBody = "{\"keyName\":\"\(keyName)\",\"timestamp\":\(ts),\"clientId\":\"relogio\"}".data(using: .utf8)
        do {
            let (d, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            if code == 200 || code == 201,
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let t = obj["token"] as? String {
                token = t
                if let exp = obj["expires"] as? Double { tokenExp = Date(timeIntervalSince1970: exp / 1000) }
                else { tokenExp = Date().addingTimeInterval(3600) }
            } else {
                pub = "tok\(code):" + (String(data: d, encoding: .utf8)?.replacingOccurrences(of: "\n", with: " ").prefix(60) ?? "")
            }
        } catch { pub = "tok:x " + error.localizedDescription.prefix(40) }
    }
    private func baterRelogio() async {
        await garantirToken()
        if token.isEmpty { return }   // sem token, já reportei o erro no pub
        var cs = CharacterSet.alphanumerics; cs.insert(charactersIn: "-_")
        let c = canal.addingPercentEncoding(withAllowedCharacters: cs) ?? canal
        guard let url = URL(string: "https://rest.ably.io/channels/\(c)/messages") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(Data(token.utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        req.httpBody = "{\"name\":\"relogio\",\"clientId\":\"relogio\",\"data\":\"\"}".data(using: .utf8)
        do {
            let (d, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            if code == 200 || code == 201 { pub = "pub:\(code) ok" }
            else { token = ""; pub = "\(code):" + (String(data: d, encoding: .utf8)?.replacingOccurrences(of: "\n", with: " ").prefix(70) ?? "") }
        } catch {
            pub = "pub:x " + error.localizedDescription.prefix(40)
        }
    }
}

// ====== Postura: inclinação do relógio (palavra só na posição de olhar) ======
final class Postura: ObservableObject {
    @Published var tilt: Double = 0          // graus: 0 = deitado (face pra cima), 90 = em pé
    @Published var olhando: Bool = false
    var limiar: Double = 55                   // a partir deste ângulo conta como "posição de olhar"
    private let mm = CMMotionManager()
    func iniciar() {
        guard mm.isDeviceMotionAvailable, !mm.isDeviceMotionActive else { return }
        mm.deviceMotionUpdateInterval = 0.1
        mm.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self = self, let g = m?.gravity else { return }
            let t = acos(max(-1.0, min(1.0, -g.z))) * 180.0 / .pi
            self.tilt = t
            // histerese p/ não piscar: liga no limiar, desliga um pouco abaixo
            if t >= self.limiar { self.olhando = true }
            else if t <= self.limiar - 12 { self.olhando = false }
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
    @StateObject private var postura = Postura()
    @Environment(\.isLuminanceReduced) private var esmaecido

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let D = w * 0.966
            let cx = w * 0.5
            let cy = h * 0.496
            let visBottom = cy + D * 0.436   // fundo visível do mostrador (p/ centralizar a palavra no espaço)

            ZStack {
                Color.black

                // mostrador (ativo ou esmaecido)
                if let dial = carregar(esmaecido ? "dial_dim" : "dial") {
                    Image(uiImage: dial).resizable().scaledToFit()
                        .frame(width: D, height: D)
                        .position(x: cx, y: cy)
                }

                // data (apagada no esmaecido, mas NÃO some)
                dataView(D: D)
                    .opacity(esmaecido ? 0.55 : 1.0)
                    .position(x: cx, y: cy + D * 0.1335)

                // ponteiros
                TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { ctx in
                    let (ha, ma, sa) = angulos(ctx.date)
                    ZStack {
                        if esmaecido {
                            ponteiro("ph_dim", ang: ha, D: D, cx: cx, cy: cy)
                            ponteiro("pm_dim", ang: ma, D: D, cx: cx, cy: cy)
                            // hub pequeno (sem ponteiro de segundos no esmaecido)
                            Circle().fill(Color(red: 0.80, green: 0.78, blue: 0.71))
                                .frame(width: w * 0.035, height: w * 0.035)
                                .position(x: cx, y: cy)
                        } else {
                            ponteiro("ph", ang: ha, D: D, cx: cx, cy: cy)
                            ponteiro("pm", ang: ma, D: D, cx: cx, cy: cy)
                            ponteiro("ps", ang: sa, D: D, cx: cx, cy: cy)
                        }
                    }
                }

                // palavra do espectador: só ativo E na posição de olhar (o dial não muda)
                if !esmaecido && postura.olhando {
                    Text(con.palavra.uppercased())
                        .font(.system(size: 47, weight: .bold, design: .rounded))
                        .foregroundColor(Color(white: 0.66))
                        .minimumScaleFactor(0.12)
                        .lineLimit(1)
                        .frame(width: w * 0.86, height: max(8, h - visBottom - 6))
                        .position(x: cx, y: (visBottom + h) / 2)
                }

                // luz de status: vermelho/verde/laranja
                Circle()
                    .fill(corStatus)
                    .frame(width: w * 0.043, height: w * 0.043)
                    .position(x: cx, y: h * 0.040)

                // CALIBRAÇÃO (só nesta versão de teste): ângulo atual, p/ acertar o limiar
                if !esmaecido {
                    Text("\(Int(postura.tilt))°")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(white: 0.5))
                        .position(x: w * 0.13, y: h * 0.055)
                }

                // DIAGNÓSTICO (só nesta versão de teste): status do envio relógio→site
                if !esmaecido {
                    Text(con.pub)
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundColor(Color(white: 0.6))
                        .lineLimit(2).minimumScaleFactor(0.5)
                        .frame(width: w * 0.92)
                        .position(x: cx, y: h * 0.12)
                }
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        ._statusBarHidden()
        .onAppear { con.iniciar(); postura.iniciar() }
    }

    private var corStatus: Color {
        if !con.conectado { return .red }
        return con.siteOuvido ? .orange : .green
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
