import Foundation

// De onde vem a palavra: Wiki (Ably) e Inject (11z.co), do mesmo jeito que o relógio PeekMadu recebe.
@MainActor
final class Fontes {
    var wikiLigado = true
    var injectId = ""
    var apagar: [String] = []
    var batendo = false                                   // só avisa o site "estou pronto" com a pulseira conectada
    var aoChegar: (String, String) -> Void = { _, _ in }  // (palavra, de onde)
    private(set) var wikiOk = false
    private(set) var injectOk = false
    private(set) var siteAberto = Date.distantPast

    private let key = "-WkBxA.FUModg:DGe6U1wyeEuOu4_3iuubjnS144Ol3ojOlTb9mmqgmv0"
    private let canal = "relogio:wikipeido-pesquisa"
    private var vistos: [String] = []
    private var tecla: Task<Void, Never>? = nil
    private var token = "", vence = Date.distantPast
    private var ligou = false

    func iniciar() {
        guard !ligou else { return }
        ligou = true
        Task { while true { if wikiLigado { try? await ouvirWiki() }; wikiOk = false; await pausa(2) } }
        Task { while true { if wikiLigado && batendo { await bater() }; await pausa(8) } }
        Task { await perguntarInject() }
    }
    private func pausa(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }

    // ---- Wiki ----
    private func ouvirWiki() async throws {
        var u = URLComponents(string: "https://main.realtime.ably.net/sse")!
        u.queryItems = [.init(name: "v", value: "1.2"), .init(name: "key", value: key), .init(name: "channels", value: canal),
                        .init(name: "clientId", value: "relogio"), .init(name: "rewind", value: "10")]
        var r = URLRequest(url: u.url!)
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        r.timeoutInterval = 70
        let (linhas, resp) = try await URLSession.shared.bytes(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
        wikiOk = true
        for try await l in linhas.lines {
            if !wikiLigado { return }
            if l.hasPrefix("data:") { recado(String(l.dropFirst(5))) }
        }
    }
    private func recado(_ s: String) {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] else { return }
        let nome = o["name"] as? String ?? ""
        guard nome != "relogio", nome != "paint" else { return }
        if let id = o["id"] as? String {                    // ao reconectar, os recados antigos vêm de novo
            if vistos.contains(id) { return }
            vistos.append(id); if vistos.count > 60 { vistos.removeFirst() }
        }
        let agora = Date().timeIntervalSince1970
        let ts = (o["timestamp"] as? NSNumber)?.doubleValue ?? agora * 1000
        guard agora - ts / 1000 < 20 else { return }
        siteAberto = Date()
        var d = o["data"] as? [String: Any]
        if d == nil, let t = o["data"] as? String { d = (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any] }
        let txt = (d?["txt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if nome == "busca" {
            tecla?.cancel()
            if !txt.isEmpty { aoChegar(txt, "Wiki") }
        } else if nome == "tecla" {
            // ainda digitando: só manda se ficar 4 segundos parado sem apertar a busca
            tecla?.cancel()
            guard txt.count > 1 else { return }
            tecla = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if !Task.isCancelled { self?.aoChegar(txt, "Wiki") }
            }
        } else if nome == "voltar" { tecla?.cancel() }
    }
    /// os 2 tracinhos do site: avisam que tem alguém recebendo
    private func bater() async {
        if token.isEmpty || Date() > vence.addingTimeInterval(-60) {
            let k = String(key.split(separator: ":")[0])
            var r = URLRequest(url: URL(string: "https://rest.ably.io/keys/\(k)/requestToken")!)
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue("Basic \(Data(key.utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
            r.httpBody = Data("{\"keyName\":\"\(k)\",\"timestamp\":\(Int64(Date().timeIntervalSince1970 * 1000)),\"clientId\":\"relogio\"}".utf8)
            guard let (d, _) = try? await URLSession.shared.data(for: r),
                  let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let t = o["token"] as? String else { return }
            token = t
            vence = Date(timeIntervalSince1970: ((o["expires"] as? NSNumber)?.doubleValue ?? 0) / 1000)
        }
        var r = URLRequest(url: URL(string: "https://rest.ably.io/channels/relogio%3Awikipeido-pesquisa/messages")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(Data(token.utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        r.httpBody = Data("{\"name\":\"relogio\",\"clientId\":\"relogio\",\"data\":\"\"}".utf8)
        if let (_, resp) = try? await URLSession.shared.data(for: r), let c = (resp as? HTTPURLResponse)?.statusCode, c >= 400 { token = "" }
    }

    // ---- Inject: pergunta a cada segundo; só vale quando o contador muda ----
    private func perguntarInject() async {
        var base: String? = nil, usado = ""
        while true {
            let id = injectId
            if id.isEmpty { base = nil; usado = ""; injectOk = false; await pausa(1); continue }
            if id != usado { base = nil; usado = id; injectOk = false }
            var cs = CharacterSet.alphanumerics; cs.insert(charactersIn: "-_.")
            let idc = id.addingPercentEncoding(withAllowedCharacters: cs) ?? id
            var ok = false
            if let u = URL(string: "https://11z.co/_w/\(idc)/selection?_=\(Int64(Date().timeIntervalSince1970 * 1000))") {
                var r = URLRequest(url: u)
                r.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                r.timeoutInterval = 5
                if let (d, _) = try? await URLSession.shared.data(for: r),
                   let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], o["error"] == nil {
                    ok = true
                    let n = "\(o["count"] ?? "")"
                    if id == injectId, base != nil, base != n {
                        let v = (o["value"] as? String) ?? (o["value"] as? NSNumber)?.stringValue ?? ""
                        let t = semFrase(v)
                        if !t.isEmpty { aoChegar(t, "Inject") }
                    }
                    base = n
                }
            }
            if id == injectId { injectOk = ok }
            await pausa(1)
        }
    }
    /// "imagens de gato" -> "gato"
    func semFrase(_ txt: String) -> String {
        let limpo: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR")) }
        let pal = txt.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let frases = apagar.map { limpo($0).split(whereSeparator: { $0.isWhitespace }).map(String.init) }
            .filter { !$0.isEmpty }.sorted { $0.count > $1.count }
        for f in frases where f.count < pal.count && zip(f, pal).allSatisfy({ $0 == limpo($1) }) {
            return pal.dropFirst(f.count).joined(separator: " ")
        }
        return pal.joined(separator: " ")
    }
}
