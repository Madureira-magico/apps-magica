import SwiftUI
import UIKit
import CoreMotion
import WatchKit
import WatchConnectivity

// PeekMadu — o mostrador Hermès que recebe de três lugares:
//   Wiki      -> pelo Ably (canal relogio:wikipeido-pesquisa), como o relógio do Wiki
//   paint.land -> o app Paint do iPhone manda pelo Ably (canal relogio:paint-pesquisa): conectou / cor
//                 ou DIRETO no relógio (PaintDireto.swift), ligado com dois toques na tela
//   Inject    -> o próprio relógio pergunta ao Inject (11z.co) a cada segundo
//   Post-It   -> direto no Bluetooth do relógio (PostIt.swift)
// Modo show / econômico (Acordado.swift): o "tempo extra" da Apple mantém o app rodando com o braço abaixado.
// Os ajustes (logo, texto, palavra, frases e vibrações das cores, Inject ID) vêm do app PeekMadu do iPhone.

// ====== Cores do paint.land (as mesmas do app Paint) ======
let CORES_TINTA: [String: Color] = [
    "vermelho": Color(red: 1.0, green: 26 / 255, blue: 26 / 255),   // vermelho vivo #FF1A1A (separa bem do laranja)
    "laranja":  Color(red: 0.98, green: 0.50, blue: 0.16),
    "verde":    Color(red: 0.16, green: 0.73, blue: 0.15),
    "azul":     Color(red: 0.12, green: 0.36, blue: 1.0),
    "amarelo":  Color(red: 0.98, green: 0.96, blue: 0.13),
    "preto":    Color(red: 0.29, green: 0.29, blue: 0.33)
]

struct CorAjuste: Equatable {
    var t: String
    var v: Int
}

// ====== Ajustes: chegam do iPhone (WatchConnectivity) e ficam guardados no relógio ======
final class Ajustes: NSObject, ObservableObject, WCSessionDelegate {
    @Published var logo: UIImage? = nil
    @Published var logoEscala: CGFloat = 1
    @Published var logoDX: CGFloat = 0
    @Published var logoDY: CGFloat = 0
    @Published var texto: String = ""
    @Published var textoEscala: CGFloat = 1
    @Published var textoDX: CGFloat = 0
    @Published var textoDY: CGFloat = 0
    @Published var textoCor: Color = Color(white: 0.643)   // #A4A4A4
    @Published var palavraEscala: CGFloat = 1
    @Published var palavraEscalaBi: CGFloat = 1        // tamanho da palavra no Bicolor (separado do Clássico)
    @Published var palavraEscalaCH: CGFloat = 1        // tamanho da palavra no Circuit H
    @Published var palavraTimeout: Double = 60
    @Published var injectId: String = ""
    @Published var injectApagar: [String] = ["desenhos simples de", "desenhos de", "imagens de"]
    @Published var paintFrase: Bool = true
    @Published var paintVibrar: Bool = true
    @Published var paintForte: Bool = false
    @Published var direto = DiretoCfg()
    @Published var mostrador: String = "classico"   // "classico", "bicolor" ou "circuit"
    @Published var cores: [String: CorAjuste] = [
        "vermelho": CorAjuste(t: "Balão", v: 1),
        "laranja": CorAjuste(t: "Cabelo", v: 2),
        "verde": CorAjuste(t: "Camisa", v: 3),
        "azul": CorAjuste(t: "Short", v: 4),
        "amarelo": CorAjuste(t: "Sapatos", v: 5),
        "preto": CorAjuste(t: "", v: 0)
    ]
    private var ativo = false

    func iniciar() {
        guard !ativo else { return }
        ativo = true
        if let s = UserDefaults.standard.string(forKey: "ajustes") { aplicar(s) }
        if WCSession.isSupported() {
            let s = WCSession.default
            s.delegate = self
            s.activate()
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let s = session.receivedApplicationContext["ajustes"] as? String { receber(s) }
    }
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let s = applicationContext["ajustes"] as? String { receber(s) }
    }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let s = message["ajustes"] as? String { receber(s) }
    }

    private func receber(_ s: String) {
        UserDefaults.standard.set(s, forKey: "ajustes")
        DispatchQueue.main.async { self.aplicar(s) }
    }

    private func aplicar(_ s: String) {
        guard let d = s.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        let logoOn = o["logoOn"] as? Bool ?? false
        if logoOn, let l = o["logo"] as? String, let img = imagemDataURL(l) { logo = img } else { logo = nil }
        logoEscala = numCG(o["logoEscala"]) ?? 1
        logoDX = numCG(o["logoDX"]) ?? 0
        logoDY = numCG(o["logoDY"]) ?? 0
        let textoOn = o["textoOn"] as? Bool ?? false
        texto = textoOn ? (o["texto"] as? String ?? "") : ""
        textoEscala = numCG(o["textoEscala"]) ?? 1
        textoDX = numCG(o["textoDX"]) ?? 0
        textoDY = numCG(o["textoDY"]) ?? 0
        textoCor = corDeHex(o["textoCor"] as? String ?? "#A4A4A4")
        let mo = o["mostrador"] as? String ?? ""
        mostrador = ["bicolor", "circuit"].contains(mo) ? mo : "classico"
        palavraEscala = numCG(o["palavraEscala"]) ?? 1
        palavraEscalaBi = numCG(o["palavraEscalaBi"]) ?? 1
        palavraEscalaCH = numCG(o["palavraEscalaCH"]) ?? 1
        palavraTimeout = Double(numCG(o["palavraTimeout"]) ?? 60)
        injectId = (o["injectId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let fs = o["injectApagar"] as? [Any] { injectApagar = fs.compactMap { $0 as? String } }
        if let p = o["paint"] as? [String: Any] {
            paintFrase = p["frase"] as? Bool ?? true
            paintVibrar = p["vibrar"] as? Bool ?? true
            paintForte = p["forte"] as? Bool ?? false
            if let d = p["direto"] as? [String: Any] {
                direto = DiretoCfg(on: d["on"] as? Bool ?? false,
                                   email: (d["email"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                   senha: d["senha"] as? String ?? "",
                                   fixa: (d["fixa"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
            } else { direto = DiretoCfg() }
            if let cs = p["cores"] as? [String: Any] {
                var novo = cores
                for (id, v) in cs {
                    guard let c = v as? [String: Any] else { continue }
                    let n = (c["v"] as? NSNumber)?.intValue ?? 0
                    novo[id] = CorAjuste(t: c["t"] as? String ?? "", v: max(0, min(9, n)))
                }
                cores = novo
            }
        }
    }
}

// ====== Conexão ao vivo (Ably via SSE) + Inject ======
@MainActor
final class Conexao: ObservableObject {
    @Published var palavra: String = ""
    @Published var siteOuvido: Bool = false {    // o site do Wiki está aberto (pontinho laranja)
        didSet { if siteOuvido && !oldValue { wikiEm = Date() } }
    }
    @Published var paintVivo: Bool = false {     // o app Paint está conectado ao paint.land (pontinho cinza)
        didSet { if paintVivo && !oldValue { paintEm = Date() } }
    }
    // a bolinha mostra quem chegou por último
    private(set) var wikiEm = Date.distantPast
    private(set) var paintEm = Date.distantPast
    private(set) var postitEm = Date.distantPast
    @Published var postitAtivo: Bool = false     // a caneta do Post-It tocou há pouco (bolinha amarela, escrita visível)
    // a última coisa que chegou (tocar e segurar mostra de novo): "texto" (Wiki, Inject, frase da cor) ou "postit"
    @Published var ultimoTipo: String = ""
    private(set) var ultimaTexto: String = ""
    var aoChegar: (@MainActor () -> Void)? = nil            // avisa o modo econômico que chegou alguma coisa
    @Published var paintCor: String? = nil       // última cor do paint.land (pontinho colorido)
    @Published var paintEvento: Int = 0          // aumenta a cada cor nova (para a tela reagir)

    private let key = "-WkBxA.FUModg:DGe6U1wyeEuOu4_3iuubjnS144Ol3ojOlTb9mmqgmv0"
    private let canalWiki = "relogio:wikipeido-pesquisa"
    private let canalPaint = "relogio:paint-pesquisa"
    private var task: Task<Void, Never>? = nil
    private var ultima = Date.distantPast      // quando entrou a última palavra
    private var ouviSite = Date.distantPast    // quando ouvi o site pela última vez
    private var temVida = false                // o site manda "sinal de vida"?
    private var paintVida = Date.distantPast   // último "estou ligado" do Paint
    var limite: Double = 60                     // segundos até a palavra sumir (ajustes)
    var injectId: String = ""                  // vem dos ajustes
    var injectApagar: [String] = []            // frases que saem do começo do que vem do Inject
    private var token = ""
    private var tokenExp = Date.distantPast
    private var vibracao: Task<Void, Never>? = nil
    let direto = PaintDireto()                 // paint.land direto no relógio
    private var limiteAtual: Double = 60       // tempo da palavra que está na tela (o número da página: 10 s)
    private(set) var mostrandoNumero = false   // o que está embaixo é o número da página
    private var ultimaCorId = ""
    private var ultimaCorEm = Date.distantPast
    private var ultimaCorOrigem = ""

    func iniciar() {
        guard task == nil else { return }
        direto.con = self
        task = Task { await laco() }
        Task { await lacoBatida() }
        Task { await lacoVigia() }
        Task { await lacoInject() }
    }

    /// mostra uma palavra embaixo (Wiki, Inject ou a frase de uma cor do paint.land)
    func mostrar(_ txt: String, em: Date = Date()) {
        palavra = txt
        ultima = em
        limiteAtual = limite
        mostrandoNumero = false
        ultimaTexto = txt
        ultimoTipo = "texto"
        aoChegar?()
    }

    /// a caneta do Post-It tocou: bolinha amarela e a escrita passa a ser a última coisa que chegou
    func postitToque() {
        postitEm = Date()
        postitAtivo = true
        if ultimoTipo != "postit" { palavra = ""; mostrandoNumero = false }
        ultimoTipo = "postit"
        aoChegar?()
    }

    // ---- paint.land: a mesma cor pode chegar pelo app Paint e pelo direto; a repetida é ignorada ----
    func novaCor(_ id: String, origem: String) {
        let agora = Date()
        if id == ultimaCorId && origem != ultimaCorOrigem && agora.timeIntervalSince(ultimaCorEm) < 6 { return }
        ultimaCorId = id; ultimaCorEm = agora; ultimaCorOrigem = origem
        if mostrandoNumero { palavra = ""; mostrandoNumero = false }   // 1ª cor: o número da página some
        paintVida = agora; paintVivo = true
        paintEm = agora
        paintCor = id
        paintEvento += 1
        aoChegar?()
    }

    func apagarPalavra() {
        palavra = ""
        mostrandoNumero = false
        ultimaTexto = ""            // cor sem frase também é "a última que chegou" (sai a escrita do Post-It)
        ultimoTipo = "texto"
    }

    /// o direto conectou (pontinho cinza) ou caiu
    func diretoConectou(_ v: Bool) {
        if v { paintVivo = true; paintVida = Date() }
        else { paintVivo = false; paintCor = nil }
    }

    /// DETETIVE (teste): etapa / motivo do paint.land direto, embaixo do mostrador (some na 1ª cor)
    func diretoAviso(_ t: String, segundos: Double) {
        ultimoTipo = "texto"
        palavra = t
        ultima = Date()
        limiteAtual = segundos
        mostrandoNumero = true
    }

    /// entrou numa página: o número aparece embaixo por 10 s (até a 1ª cor)
    func diretoNaPagina(_ p: String, mostrarNumero: Bool, mudou: Bool) {
        if mudou { paintCor = nil }
        paintVivo = true; paintVida = Date()
        guard mostrarNumero else { return }
        ultimoTipo = "texto"
        palavra = p
        ultima = Date()
        limiteAtual = 10
        mostrandoNumero = true
    }

    private func laco() async {
        while !Task.isCancelled {
            do { try await conectarUmaVez() } catch { }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    private func conectarUmaVez() async throws {
        var comp = URLComponents(string: "https://main.realtime.ably.net/sse")!
        comp.queryItems = [
            .init(name: "v", value: "1.2"),
            .init(name: "key", value: key),
            .init(name: "channels", value: canalWiki + "," + canalPaint),
            .init(name: "clientId", value: "relogio"),
            .init(name: "rewind", value: "20")
        ]
        var req = URLRequest(url: comp.url!)
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 70
        let (bytes, _) = try await URLSession.shared.bytes(for: req)
        for try await linha in bytes.lines {
            let L = linha.trimmingCharacters(in: .whitespaces)
            if L.hasPrefix("data:") {
                processar(String(L.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
        }
    }

    private func dentroDe(_ obj: [String: Any]) -> [String: Any]? {
        if let d = obj["data"] as? [String: Any] { return d }
        if let s = obj["data"] as? String, let sd = s.data(using: .utf8) {
            return (try? JSONSerialization.jsonObject(with: sd)) as? [String: Any]
        }
        return nil
    }

    private func processar(_ json: String) {
        guard let d = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return }
        if obj["message"] != nil { return }   // evento de erro: ignora
        let nome = obj["name"] as? String ?? ""
        if nome == "relogio" { return }        // a nossa própria batida: ignora
        // idade do recado (os antigos chegam de novo quando o relógio reconecta)
        let agora = Date().timeIntervalSince1970
        let ts = (obj["timestamp"] as? NSNumber)?.doubleValue ?? agora * 1000
        let idade = max(0, agora - ts / 1000)

        if nome == "paint" {
            guard idade < 40, let p = dentroDe(obj) else { return }
            let tipo = p["tipo"] as? String ?? ""
            if tipo == "on" {
                paintVida = Date(); paintVivo = true
                if (p["reset"] as? Bool) == true { paintCor = nil }
            } else if tipo == "off" {
                if !direto.conectado { paintVivo = false; paintCor = nil; paintVida = .distantPast }
            } else if tipo == "cor", let c = p["cor"] as? String {
                novaCor(c, origem: "app")
            }
            return
        }

        // ---- Wiki ----
        if nome == "voltar" {
            if idade < 20 { siteOuvido = false; palavra = ""; temVida = false }
            return
        }
        if idade < 20 {                         // recado recente do site = site aberto (laranja)
            siteOuvido = true
            ouviSite = Date()
            if nome == "vida" { temVida = true }
        }
        if let txt = dentroDe(obj)?["txt"] as? String, !txt.isEmpty, idade < limite {
            wikiEm = Date()
            mostrar(txt, em: Date().addingTimeInterval(-idade))
        }
    }

    // vigia: a palavra some depois do tempo escolhido; o laranja apaga se o site sumir (~15 s);
    // o cinza do paint.land apaga se o Paint parar de avisar (~30 s)
    private func lacoVigia() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if temVida && siteOuvido && Date().timeIntervalSince(ouviSite) > 15 {
                siteOuvido = false
                temVida = false
            }
            direto.vigiar()
            if paintVivo && !direto.conectado && Date().timeIntervalSince(paintVida) > 30 {
                paintVivo = false
                paintCor = nil
            }
            if !palavra.isEmpty && Date().timeIntervalSince(ultima) > limiteAtual {
                palavra = ""
                mostrandoNumero = false
            }
            // Post-It: passado o tempo do menu desde o último toque da caneta, a escrita se esconde e o amarelo apaga
            if postitAtivo && Date().timeIntervalSince(postitEm) > limite {
                postitAtivo = false
            }
        }
    }

    // ---- Inject: pergunta ao 11z.co a cada segundo; só mostra quando o contador muda ----
    private func lacoInject() async {
        var base: String? = nil
        var idUsado = ""
        while !Task.isCancelled {
            let id = injectId
            if id.isEmpty {
                base = nil; idUsado = ""
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            if id != idUsado { base = nil; idUsado = id }
            var cs = CharacterSet.alphanumerics; cs.insert(charactersIn: "-_.")
            let idc = id.addingPercentEncoding(withAllowedCharacters: cs) ?? id
            let ms = Int64(Date().timeIntervalSince1970 * 1000)
            if let url = URL(string: "https://11z.co/_w/\(idc)/selection?_=\(ms)") {
                var req = URLRequest(url: url)
                req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                req.timeoutInterval = 5
                if let (d, _) = try? await URLSession.shared.data(for: req),
                   let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                   o["error"] == nil, id == injectId {
                    let contador = "\(o["count"] ?? "")"
                    if base == nil {
                        base = contador                       // primeira leitura: o que já estava lá não vale
                    } else if contador != base {
                        base = contador
                        var bruto = ""
                        if let s = o["value"] as? String { bruto = s }
                        else if let n = o["value"] as? NSNumber { bruto = n.stringValue }
                        let v = bruto.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !v.isEmpty { mostrar(semFrase(v)) }
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    /// tira do começo uma das frases escolhidas ("imagens de gato" -> "gato"); maiúsculas e acentos não importam
    func semFrase(_ txt: String) -> String {
        let norm: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR")) }
        let pal = txt.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let frases = injectApagar
            .map { norm($0).split(whereSeparator: { $0.isWhitespace }).map(String.init) }
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
        for f in frases where f.count < pal.count {
            if zip(f, pal).allSatisfy({ $0 == norm($1) }) {
                return pal.dropFirst(f.count).joined(separator: " ")
            }
        }
        return pal.joined(separator: " ")
    }

    /// n batidinhas no pulso (uma cor nova corta a vibração que ainda estava tocando)
    func vibrar(_ n: Int, forte: Bool) {
        vibracao?.cancel()
        guard n > 0 else { return }
        vibracao = Task {
            for i in 0..<n {
                if Task.isCancelled { return }
                WKInterfaceDevice.current().play(forte ? .directionUp : .click)
                if i < n - 1 { try? await Task.sleep(nanoseconds: 450_000_000) }
            }
        }
    }

    // avisa o site do Wiki, de tempos em tempos, que o relógio está ligado (os 2 tracinhos)
    private func lacoBatida() async {
        while !Task.isCancelled {
            await baterRelogio()
            try? await Task.sleep(nanoseconds: 8_000_000_000)
        }
    }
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
        guard let (d, resp) = try? await URLSession.shared.data(for: req) else { return }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        if code == 200 || code == 201,
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let t = obj["token"] as? String {
            token = t
            if let exp = (obj["expires"] as? NSNumber)?.doubleValue { tokenExp = Date(timeIntervalSince1970: exp / 1000) }
            else { tokenExp = Date().addingTimeInterval(3600) }
        }
    }
    private func baterRelogio() async {
        await garantirToken()
        if token.isEmpty { return }
        var cs = CharacterSet.alphanumerics; cs.insert(charactersIn: "-_")
        let c = canalWiki.addingPercentEncoding(withAllowedCharacters: cs) ?? canalWiki
        guard let url = URL(string: "https://rest.ably.io/channels/\(c)/messages") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(Data(token.utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        req.httpBody = "{\"name\":\"relogio\",\"clientId\":\"relogio\",\"data\":\"\"}".data(using: .utf8)
        if let (_, resp) = try? await URLSession.shared.data(for: req) {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            if code != 200 && code != 201 { token = "" }
        }
    }
}

// ====== Postura: inclinação do relógio (palavra só na posição de olhar) ======
final class Postura: ObservableObject {
    @Published var tilt: Double = 0          // graus: 0 = deitado (face pra cima), 90 = em pé
    @Published var olhando: Bool = false
    var limiar: Double = 55                   // a partir deste ângulo conta como "posição de olhar"
    private let mm = CMMotionManager()
    private var intervalo = 0.1
    func iniciar() {
        guard mm.isDeviceMotionAvailable, !mm.isDeviceMotionActive else { return }
        mm.deviceMotionUpdateInterval = intervalo
        mm.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self = self, let g = m?.gravity else { return }
            let t = acos(max(-1.0, min(1.0, -g.z))) * 180.0 / .pi
            self.tilt = t
            // histerese p/ não piscar: liga no limiar, desliga um pouco abaixo
            if t >= self.limiar { self.olhando = true }
            else if t <= self.limiar - 12 { self.olhando = false }
        }
    }
    /// braço abaixado (tela apagada): lê a posição menos vezes para gastar menos bateria
    func lento(_ sim: Bool) {
        let novo = sim ? 0.5 : 0.1
        guard novo != intervalo else { return }
        intervalo = novo
        guard mm.isDeviceMotionActive else { return }
        mm.stopDeviceMotionUpdates()
        iniciar()
    }
}

let MOSTRADORES = ["classico", "bicolor", "circuit"]

func carregar(_ nome: String) -> UIImage? {
    if let u = UIImage(named: nome) { return u }
    if let url = Bundle.main.url(forResource: nome, withExtension: "png"),
       let d = try? Data(contentsOf: url) { return UIImage(data: d) }
    return nil
}

func numCG(_ a: Any?) -> CGFloat? {
    if let n = a as? NSNumber { return CGFloat(truncating: n) }
    return nil
}
func corDeHex(_ h: String) -> Color {
    let s = h.hasPrefix("#") ? String(h.dropFirst()) : h
    guard s.count == 6, let v = Int(s, radix: 16) else { return Color(white: 0.643) }
    return Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
}
func imagemDataURL(_ s: String) -> UIImage? {
    guard let v = s.range(of: ",") else { return nil }
    guard let d = Data(base64Encoded: String(s[v.upperBound...])) else { return nil }
    return UIImage(data: d)
}

struct ContentView: View {
    @StateObject private var con = Conexao()
    @StateObject private var postura = Postura()
    @StateObject private var aj = Ajustes()
    @StateObject private var postit = PostIt()
    @StateObject private var acordado = Acordado()
    @GestureState private var segurando = false     // tocar e segurar: mostra a última coisa que chegou
    @State private var menuAberto = false
    @State private var menuVez = 0
    @State private var roleta: String? = nil          // "pausa" ou "grossura": a roleta aberta no menu
    @State private var valorRoleta = 0
    @AppStorage("pausaPostit") private var pausaPostit = 3       // segundos sem a caneta até a versão limpa
    @AppStorage("grossuraPostit") private var grossura = 2       // 1 a 10 (escala da Iarvel)
    @AppStorage("zoomPostit") private var zoomPostit = true      // desligado: o papel inteiro, sem limpar
    @Environment(\.isLuminanceReduced) private var esmaecido
    @Environment(\.scenePhase) private var fase
    @AppStorage("mostradorLocal") private var mostradorLocal = ""        // escolhido no relógio (deslizar)
    @AppStorage("mostradorRecebido") private var mostradorRecebido = ""  // último que veio do iPhone

    @State private var saiuEm: Date? = nil
    private var qualMostrador: String {
        let v = mostradorLocal.isEmpty ? aj.mostrador : mostradorLocal
        return MOSTRADORES.contains(v) ? v : "classico"
    }
    private var bicolor: Bool { qualMostrador == "bicolor" }
    private var circuit: Bool { qualMostrador == "circuit" }
    /// Bicolor e Circuit H usam o quadro de 1800 x 2200 (o pontinho fica no mesmo lugar)
    private var quadro2200: Bool { bicolor || circuit }
    private var vendo: Bool { segurando && !menuAberto && !esmaecido }
    /// a palavra embaixo: a de agora, ou (segurando o dedo) a última que chegou
    private var palavraTela: String {
        if vendo { return con.ultimoTipo == "texto" ? con.ultimaTexto : "" }
        return con.ultimoTipo == "postit" ? "" : con.palavra
    }
    private var olharPalavra: Bool { !esmaecido && (postura.olhando || vendo) }
    /// a escrita do Post-It ocupa a tela (pulso levantado, ou segurando o dedo)
    private var telaPostit: Bool {
        guard !esmaecido, !menuAberto, postit.temEscrita, con.ultimoTipo == "postit" else { return false }
        return vendo || (postura.olhando && con.postitAtivo)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let D = w * 0.966
            let cx = w * 0.5
            let cy = h * 0.496
            let visBottom = cy + D * 0.436   // fundo visível do mostrador (p/ centralizar a palavra no espaço)

            Group {
                if circuit {
                    MostradorCircuit(aj: aj, esmaecido: esmaecido,
                                     corPonto: corPonto, palavra: olharPalavra ? palavraTela : "", w: w, h: h)
                } else if bicolor {
                    MostradorBicolor(con: con, aj: aj, esmaecido: esmaecido,
                                     corPonto: corPontoBicolor, palavra: olharPalavra ? palavraTela : "", w: w, h: h)
                } else {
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

                    // logo/texto do centro (ajustes do iPhone) — abaixo dos ponteiros, como o HERMÈS PARIS
                    Group {
                        let e1800 = D / 1800
                        let bx = cx + 2 * e1800            // centro da área (902,566) relativo ao centro do dial (900,900)
                        let by = cy - 334 * e1800
                        if let lg = aj.logo {
                            Image(uiImage: lg).resizable().scaledToFit()
                                .frame(width: 419 * e1800 * aj.logoEscala, height: 152 * e1800 * aj.logoEscala)
                                .grayscale(esmaecido ? 1 : 0)
                                .opacity(esmaecido ? 0.5 : 1)
                                .position(x: bx + aj.logoDX * e1800, y: by + aj.logoDY * e1800)
                        }
                        if !aj.texto.isEmpty {
                            Text(aj.texto)
                                .font(.system(size: 152 * e1800 * 0.62 * aj.textoEscala, weight: .bold, design: .rounded))
                                .foregroundColor(esmaecido ? Color(white: 0.36) : aj.textoCor)
                                .lineLimit(1).minimumScaleFactor(0.2)
                                .position(x: bx + aj.textoDX * e1800, y: by + aj.textoDY * e1800)
                        }
                    }

                    // ponteiros
                    TimelineView(.periodic(from: .now, by: esmaecido ? 60 : 1.0 / 30.0)) { ctx in   // apagado: 1 vez por minuto
                        let (ha, ma, sa) = angulos(ctx.date)
                        ZStack {
                            if esmaecido {
                                ponteiro("ph_dim", ang: ha, D: D, cx: cx, cy: cy)
                                ponteiro("pm_dim", ang: ma, D: D, cx: cx, cy: cy)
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

                    // palavra (Wiki, Inject ou frase da cor): só ativo E na posição de olhar
                    if olharPalavra {
                        Text(palavraTela.uppercased())
                            .font(.system(size: 47 * aj.palavraEscala, weight: .bold, design: .rounded))
                            .foregroundColor(Color(white: 0.66))
                            .minimumScaleFactor(0.12)
                            .lineLimit(1)
                            .frame(width: w * 0.86, height: max(8, h - visBottom - 6))
                            .position(x: cx, y: (visBottom + h) / 2)
                    }

                    // pontinho de cima: nada esperando; laranja = site do Wiki aberto;
                    // cinza = Paint conectado ao paint.land; depois, a cor que chegou
                    if let cor = corPonto {
                        Circle()
                            .fill(cor)
                            .frame(width: w * 0.043, height: w * 0.043)
                            .opacity(esmaecido ? 0.6 : 1)
                            .position(x: cx, y: h * 0.040)
                    }
                }
                }
            }
            .overlay {
                // Post-It: o mostrador some e fica só a escrita (ao vivo, e 3 s depois a versão limpa)
                if telaPostit {
                    ZStack {
                        Color.black
                        TelaPostIt(tracos: postit.tracosNaTela(zoom: zoomPostit), w: w, h: h,
                                   grossura: grossura, papel: zoomPostit ? nil : postit.papelNaTela)
                        if let cor = bicolor ? corPontoBicolor : corPonto {
                            Circle().fill(cor)
                                .frame(width: quadro2200 ? (circuit ? 82 : 86) * w / 1800 : w * 0.043,
                                       height: quadro2200 ? (circuit ? 82 : 86) * w / 1800 : w * 0.043)
                                .position(x: w / 2, y: quadro2200 ? 79 * h / 2200 : h * 0.040)
                        }
                    }
                }
            }
            .overlay { if menuAberto { menu(w: w, h: h) } }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { abrirMenu() }   // dois toques: menu (modo show/econômico, conectar paint.land)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.4)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .updating($segurando) { v, st, _ in
                        if case .second(true, _) = v { st = true }
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 20).onEnded { v in     // deslizar para o lado: troca o mostrador
                    let dx = v.translation.width, dy = v.translation.height
                    if abs(dx) > 40 && abs(dx) > abs(dy) * 1.5 {
                        // para a esquerda: o próximo; para a direita: o anterior (Clássico → Bicolor → Circuit H)
                        let i = MOSTRADORES.firstIndex(of: qualMostrador) ?? 0
                        let n = MOSTRADORES.count
                        mostradorLocal = MOSTRADORES[(i + (dx < 0 ? 1 : n - 1)) % n]
                        WKInterfaceDevice.current().play(.click)
                    }
                }
            )
        }
        .ignoresSafeArea()
        ._statusBarHidden()
        .onAppear {
            aj.iniciar(); con.iniciar(); postura.iniciar()
            postit.aoTocar = { [weak c = con] in c?.postitToque() }
            postit.pausa = Double(pausaPostit)
            postit.iniciar()
            con.aoChegar = { [weak a = acordado] in a?.chegou() }
            acordado.iniciar()
            if fase == .active { acordado.olhou() }
            con.limite = aj.palavraTimeout; con.injectId = aj.injectId; con.injectApagar = aj.injectApagar
            con.direto.cfg = aj.direto
        }
        .onChange(of: aj.direto) { _, v in con.direto.cfg = v }
        .onChange(of: aj.mostrador) { _, v in
            // mudou no iPhone: vale a escolha nova (a do deslizar fica até o iPhone mudar de novo)
            if v != mostradorRecebido { mostradorRecebido = v; mostradorLocal = v }
        }
        .onChange(of: fase) { _, f in
            // pulso abaixado por mais de 10 s: o relógio "dorme" e a conexão cai — ao levantar, reconecta na hora
            if f == .active {
                acordado.olhou()                  // olhou: começa ou renova o tempo extra
                if let t = saiuEm, Date().timeIntervalSince(t) > 10 { con.direto.acordou() }
                saiuEm = nil
            } else {
                acordado.saiu()
                if saiuEm == nil { saiuEm = Date() }
            }
        }
        .onChange(of: esmaecido) { _, v in postura.lento(v) }
        .onChange(of: pausaPostit) { _, v in postit.pausa = Double(v) }
        .onChange(of: aj.palavraTimeout) { _, v in con.limite = v }
        .onChange(of: aj.injectId) { _, v in con.injectId = v }
        .onChange(of: aj.injectApagar) { _, v in con.injectApagar = v }
        .onChange(of: con.paintEvento) { _, _ in chegouCor() }
    }

    /// cor nova do paint.land: frase embaixo e vibrações (como escolhido no iPhone)
    private func chegouCor() {
        guard let id = con.paintCor, let c = aj.cores[id] else { return }
        let frase = c.t.trimmingCharacters(in: .whitespacesAndNewlines)
        if aj.paintFrase && !frase.isEmpty { con.mostrar(frase) }
        else { con.apagarPalavra() }        // cor sem frase: apaga o que estava embaixo
        if aj.paintVibrar { con.vibrar(c.v, forte: aj.paintForte) }
    }

    /// no Bicolor: Wiki no laranja dos ponteiros e o vermelho do paint.land no vermelho da notificação do relógio
    private var corPontoBicolor: Color? {
        switch quemPonto {
        case "paint":
            return corPaint
        case "wiki": return BI_LARANJA
        case "postit": return POSTIT_AMARELO
        default: return nil
        }
    }

    private var corPonto: Color? {
        switch quemPonto {
        case "paint": return corPaint
        case "wiki": return .orange
        case "postit": return POSTIT_AMARELO
        default: return nil
        }
    }

    private var corPaint: Color {
        if let c = con.paintCor { return CORES_TINTA[c] ?? Color(white: 0.8) }
        return Color(white: 0.8)
    }

    /// a bolinha mostra quem chegou por último: Wiki (site aberto), paint.land (Paint conectado) ou Post-It (caneta)
    private var quemPonto: String {
        var op: [(Date, String)] = []
        if con.paintVivo { op.append((con.paintEm, "paint")) }
        if con.siteOuvido { op.append((con.wikiEm, "wiki")) }
        if con.postitAtivo { op.append((con.postitEm, "postit")) }
        return op.max(by: { $0.0 < $1.0 })?.1 ?? ""
    }

    // ---- menu dos dois toques ----
    private func abrirMenu() {
        guard !menuAberto else { return }      // dois toques dentro do menu não reabrem (nem fecham a roleta)
        WKInterfaceDevice.current().play(.click)
        roleta = nil
        menuAberto = true
        menuVez += 1
        fecharDepois()
    }
    private func fecharDepois() {
        let v = menuVez
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if menuVez == v && roleta == nil { menuAberto = false }   // 8 s sem mexer: fecha sozinho
        }
    }

    @ViewBuilder
    func menu(w: CGFloat, h: CGFloat) -> some View {
        ZStack {
            Color.black
            if let r = roleta {
                roletaView(r, h: h)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        itemMenu("Modo", valor: acordado.show ? "Show" : "Econômico") {
                            acordado.modo = acordado.show ? "economico" : "show"
                            WKInterfaceDevice.current().play(.click)
                        }
                        itemMenu("Pausa", valor: "\(pausaPostit) s") { abrirRoleta("pausa", pausaPostit) }
                        itemMenu("Grossura", valor: "\(grossura)") { abrirRoleta("grossura", grossura) }
                        itemMenu("Zoom", valor: zoomPostit ? "Ligado" : "Desligado") {
                            zoomPostit.toggle()
                            WKInterfaceDevice.current().play(.click)
                        }
                        if aj.direto.on {
                            itemMenu("Conectar paint.land", valor: "") {
                                menuAberto = false
                                con.direto.doisToques()
                            }
                        }
                        Button { menuAberto = false } label: {
                            Text("Fechar").font(.system(size: 14)).foregroundColor(.gray)
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, h * 0.09)
                    .padding(.bottom, 10)
                }
            }
        }
        .frame(width: w, height: h)
    }

    /// uma linha do menu, no jeito do app da Iarvel (cinza com contorno verde)
    @ViewBuilder
    func itemMenu(_ nome: String, valor: String, acao: @escaping () -> Void) -> some View {
        Button {
            acao()
            menuVez += 1
            fecharDepois()
        } label: {
            HStack {
                Text(nome).font(.system(size: 15)).foregroundColor(.white)
                Spacer(minLength: 4)
                Text(valor).font(.system(size: 15)).foregroundColor(Color(white: 0.85))
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.2)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.25, green: 0.79, blue: 0.54), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func abrirRoleta(_ qual: String, _ v: Int) {
        valorRoleta = v
        roleta = qual
    }

    /// roleta de números (gira com a coroa ou o dedo) + Cancelar / Confirmar
    @ViewBuilder
    func roletaView(_ qual: String, h: CGFloat) -> some View {
        let faixa = qual == "pausa" ? Array(1...30) : Array(1...10)
        let verde = Color(red: 0.25, green: 0.79, blue: 0.54)
        VStack(spacing: 6) {
            Picker(qual == "pausa" ? "Pausa (s)" : "Grossura", selection: $valorRoleta) {
                ForEach(faixa, id: \.self) { n in Text("\(n)").font(.system(size: 26)).tag(n) }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(verde, lineWidth: 1))
            HStack(spacing: 6) {
                Button { roleta = nil; menuVez += 1; fecharDepois() } label: {
                    Text("Cancelar").font(.system(size: 14)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(verde, lineWidth: 1))
                }
                .buttonStyle(.plain)
                Button {
                    if qual == "pausa" { pausaPostit = valorRoleta } else { grossura = valorRoleta }
                    WKInterfaceDevice.current().play(.click)
                    roleta = nil; menuVez += 1; fecharDepois()
                } label: {
                    Text("Confirmar").font(.system(size: 14)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(verde, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, h * 0.09)
        .padding(.bottom, 6)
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
