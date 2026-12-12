import Foundation
import WatchKit

// paint.land direto no relógio (sem o app Paint no iPhone).
//
// O paint.land usa SignalR por "long polling" (só pedidos HTTP comuns, que o relógio pode fazer):
//   1. entra na conta (página de login do site, com o e-mail e a senha dos ajustes)
//   2. abre /PhoneSimulation e pega a página (sala) que o site escolhe: a primeira da lista "group2"
//      (ou a página fixa dos ajustes)
//   3. negocia a conexão em /message?user=<e-mail>, faz o "aperto de mão" e entra na sala (JoinGroup)
//   4. fica perguntando ao servidor (long polling); cada cor chega como ClientSendData {colorName, color...}
// Só liga com os DOIS TOQUES na tela; desliga sozinho depois de 30 minutos sem cor.
// Enquanto não tem espectador na página, confere a lista a cada 5 s e troca para a página nova.

/// O paint.land, ao redirecionar (ex.: para a página de login), manda para "http://" (sem segurança).
/// O relógio bloqueia isso (erro -1022); aqui o endereço volta a ser "https://" antes de seguir.
final class RedirecionaHTTPS: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        var r = request
        if let u = r.url, u.scheme?.lowercased() == "http", var c = URLComponents(url: u, resolvingAgainstBaseURL: false) {
            c.scheme = "https"
            if c.port == 80 { c.port = nil }
            r.url = c.url
        }
        completionHandler(r)
    }
}

struct DiretoCfg: Equatable {
    var on = false
    var email = ""
    var senha = ""
    var fixa = ""
}

@MainActor
final class PaintDireto {
    weak var con: Conexao?
    var cfg = DiretoCfg() {
        didSet { if !cfg.on && ativo { desligar() } }
    }
    private(set) var ativo = false        // ligado pelos dois toques
    private(set) var conectado = false    // dentro de uma página, ouvindo

    private var tarefa: Task<Void, Never>? = nil
    private var geracao = 0               // cada dois toques começa uma "geração" nova
    private var pagina = ""               // página (sala) atual
    private var espectador = false        // o espectador está conectado na página
    private var atividade = Date()        // última cor (ou quando ligou)
    private var user = ""                 // e-mail usado na conexão
    private var connToken = ""
    private var invId = 0
    private var entradas: [String: String] = [:]   // invocationId -> página pedida (JoinGroup)
    private var numeroMostrado = false    // já mostrou o número desde os dois toques
    private var inicio = Date()           // quando foram os dois toques
    private var recebeuCor = false        // já chegou cor desde os dois toques
    private var preferida = ""            // ao reconectar (pulso levantado), volta para esta página
    private var motivo = ""               // DETETIVE (teste): por que não conectou

    private let base = "https://paint.land"
    private let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    private let RS = "\u{1e}"             // separador de recados do SignalR

    private lazy var sessao: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpCookieStorage = HTTPCookieStorage.shared
        c.httpShouldSetCookies = true
        c.httpCookieAcceptPolicy = .always
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.timeoutIntervalForRequest = 130
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: RedirecionaHTTPS(), delegateQueue: nil)
    }()

    // as 6 cores do paint.land (as mesmas chaves do app Paint)
    private let CHAVES: [(String, [String])] = [
        ("azul",     ["blue", "azul", "#0000b8", "#0000ff", "#00f"]),
        ("amarelo",  ["yellow", "amarelo", "amarela", "#f9f622", "#ffff00", "#ff0"]),
        ("vermelho", ["red", "vermelho", "vermelha", "#d80000", "#ff0000", "#f00"]),
        ("verde",    ["green", "verde", "#29ba27", "#008000"]),
        ("laranja",  ["orange", "laranja", "#f9802a", "#ffa500"]),
        ("preto",    ["black", "preto", "preta", "#1f202f", "#000000", "#000"])
    ]

    // MARK: - ligar / desligar

    /// dois toques na tela: liga (ou, se já estava ligado, busca a página mais nova na hora)
    func doisToques() {
        guard cfg.on else { return }
        WKInterfaceDevice.current().play(.click)
        tarefa?.cancel()
        geracao += 1
        ativo = true
        atividade = Date()
        numeroMostrado = false
        inicio = Date()
        recebeuCor = false
        preferida = ""
        let g = geracao
        tarefa = Task { [weak self] in await self?.rodar(g) }
    }

    /// levantou o pulso: o relógio pode ter "dormido" e a conexão caído — reconecta na hora, na mesma página
    func acordou() {
        guard cfg.on, ativo else { return }
        tarefa?.cancel()
        geracao += 1
        preferida = pagina
        let g = geracao
        tarefa = Task { [weak self] in await self?.rodar(g, reconectando: true) }
    }

    func desligar() {
        tarefa?.cancel()
        tarefa = nil
        geracao += 1
        ativo = false
        marcarConectado(false)
        pagina = ""
        espectador = false
    }

    /// chamado pelo vigia da Conexão a cada 2 s
    func vigiar() {
        if ativo && Date().timeIntervalSince(atividade) > 1800 { desligar() }   // 30 min sem cor
    }

    private func vivo(_ g: Int) -> Bool { !Task.isCancelled && ativo && g == geracao }

    private func marcarConectado(_ v: Bool) {
        conectado = v
        con?.diretoConectou(v)
    }

    /// DETETIVE (teste): mostra embaixo do mostrador em que etapa está / por que parou
    private func aviso(_ t: String, segundos: Double = 20) {
        con?.diretoAviso(t, segundos: segundos)
    }

    /// 3 batidinhas rápidas: não conseguiu entrar
    private func falhou(_ g: Int) {
        guard g == geracao else { return }
        ativo = false
        marcarConectado(false)
        aviso(motivo.isEmpty ? "NÃO CONECTOU" : motivo, segundos: 60)
        Task {
            for i in 0..<3 {
                WKInterfaceDevice.current().play(.click)
                if i < 2 { try? await Task.sleep(nanoseconds: 220_000_000) }
            }
        }
    }

    // MARK: - laço principal

    private func rodar(_ g: Int, reconectando: Bool = false) async {
        var primeira = !reconectando
        motivo = ""
        aceitarCookies()
        while vivo(g) {
            let achou: Achou
            if !preferida.isEmpty { achou = .ok(preferida); preferida = "" }   // reconexão: mesma página
            else { achou = await acharPagina() }
            guard vivo(g) else { return }
            switch achou {
            case .semLogin:
                falhou(g); return
            case .semRede:
                if primeira { falhou(g); return }
                aviso(motivo)
                await dormir(5); continue
            case .vazia:
                aviso("SEM PÁGINA NA LISTA")
                primeira = false
                await dormir(5); continue          // ainda não tem página na lista
            case .ok(let p):
                primeira = false
                await conversar(g, pagina: p)      // volta quando a conexão cai
                guard vivo(g) else { return }
                if !conectado && !motivo.isEmpty { aviso(motivo, segundos: 30) }
                marcarConectado(false)
                await dormir(2)
            }
        }
    }

    // MARK: - conexão SignalR (long polling)

    private func conversar(_ g: Int, pagina p: String) async {
        guard let tk = await negociar() else { return }
        connToken = tk
        entradas = [:]
        // 1º pedido: o servidor termina de preparar a conexão e responde na hora
        let (c1, _) = await perguntar(tempo: 20)
        if c1 != 200 { motivo = "CONEXÃO 2: \(numero(c1))" }
        guard vivo(g) else { return }
        guard await mandar("{\"protocol\":\"json\",\"version\":1}") else {
            if motivo.isEmpty || c1 == 200 { motivo = "CONEXÃO 3: \(numero(ultimoCod))" }
            return
        }
        entrar(p, trocando: false)

        await withTaskGroup(of: Void.self) { grupo in
            grupo.addTask { await self.lacoPerguntas(g) }   // termina quando a conexão cai
            grupo.addTask { await self.lacoPing(g) }
            grupo.addTask { await self.lacoLista(g) }
            _ = await grupo.next()                          // a primeira que terminar (perguntas) encerra as outras
            grupo.cancelAll()
        }
    }

    private func lacoPerguntas(_ g: Int) async {
        var erros = 0
        while vivo(g) {
            let (cod, txt) = await perguntar(tempo: 120)
            guard vivo(g) else { return }
            if cod == 200 {
                erros = 0
                if !txt.isEmpty && !tratar(txt) { return }   // o servidor fechou
            } else if cod == 204 || cod == 404 || cod == 400 || cod == 401 || cod == 403 {
                return                                       // conexão encerrada: reconecta do zero
            } else {
                erros += 1
                if erros >= 3 { return }
                await dormir(1)
            }
        }
    }

    private func lacoPing(_ g: Int) async {
        while vivo(g) {
            await dormir(15)
            guard vivo(g) else { return }
            _ = await mandar("{\"type\":6}")
        }
    }

    /// sem espectador na página: confere a cada 5 s se abriu uma página nova (não vale com página fixa)
    private func lacoLista(_ g: Int) async {
        while vivo(g) {
            await dormir(5)
            // só nos primeiros 5 minutos depois dos dois toques e até chegar a 1ª cor
            guard vivo(g), conectado, !espectador, cfg.fixa.isEmpty,
                  !recebeuCor, Date().timeIntervalSince(inicio) < 300 else { continue }
            if case .ok(let p) = await acharPagina(), vivo(g), p != pagina, entradas.values.contains(p) == false {
                entrar(p, trocando: true)
            }
        }
    }

    /// pede para entrar numa página (sala); a resposta chega pelas perguntas
    private func entrar(_ p: String, trocando: Bool) {
        var sair = ""
        if trocando && !pagina.isEmpty {
            invId += 1
            sair = invocar("LeaveGroup", [pagina], id: invId)
        }
        invId += 1
        entradas[String(invId)] = p
        let juntar = invocar("JoinGroup", [p], id: invId)
        Task {
            if !sair.isEmpty { _ = await mandar(sair) }
            _ = await mandar(juntar)
        }
    }

    private func entrou(_ p: String) {
        let mudou = p != pagina
        motivo = ""
        pagina = p
        espectador = false
        marcarConectado(true)
        // o número aparece depois dos dois toques e quando troca de página (numa reconexão na mesma, não)
        con?.diretoNaPagina(p, mostrarNumero: mudou || !numeroMostrado, mudou: mudou)
        numeroMostrado = true
        // como o site faz: avisa a página do espectador que o "admin" está ligado
        invId += 1
        let aviso = invocar("AdminSendData", [p, "{\"adminOnline\":true}"], id: invId)
        Task { _ = await mandar(aviso) }
    }

    /// lê os recados que chegaram; devolve false se o servidor fechou a conexão
    private func tratar(_ txt: String) -> Bool {
        for parte in txt.components(separatedBy: RS) where !parte.isEmpty {
            guard let d = parte.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            let tipo = (o["type"] as? NSNumber)?.intValue ?? 0
            switch tipo {
            case 0:
                if o["error"] != nil { motivo = "CONEXÃO RECUSADA"; return false }   // aperto de mão recusado
            case 1:
                guard (o["target"] as? String) == "ClientSendData",
                      let args = o["arguments"] as? [Any], let a = args.first else { continue }
                if let s = a as? String, let sd = s.data(using: .utf8),
                   let m = try? JSONSerialization.jsonObject(with: sd) as? [String: Any] {
                    recado(m)
                } else if let m = a as? [String: Any] {
                    recado(m)
                }
            case 3:
                if let id = o["invocationId"] as? String, let p = entradas.removeValue(forKey: id) {
                    if o["error"] == nil { entrou(p) }
                    else { aviso("PÁGINA \(p) RECUSADA", segundos: 30) }
                }
            case 7:
                return false
            default:
                break
            }
        }
        return true
    }

    private func recado(_ m: [String: Any]) {
        if let on = m["userOnline"] as? Bool { espectador = on }
        if m["connected"] != nil { espectador = true }
        var id: String? = nil
        for k in ["colorName", "color"] {
            guard let v = m[k] as? String else { continue }
            let t = v.trimmingCharacters(in: .whitespaces).lowercased()
            if let achou = CHAVES.first(where: { $0.1.contains(t) }) { id = achou.0; break }
        }
        if let id = id {
            atividade = Date()
            recebeuCor = true
            con?.novaCor(id, origem: "direto")
        }
    }

    private func invocar(_ alvo: String, _ args: [String], id: Int) -> String {
        let o: [String: Any] = ["type": 1, "invocationId": String(id), "target": alvo, "arguments": args]
        guard let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) else { return "" }
        return s
    }

    // MARK: - HTTP

    private func q(_ s: String) -> String {
        var cs = CharacterSet.alphanumerics
        cs.insert(charactersIn: "-._~@")
        return s.addingPercentEncoding(withAllowedCharacters: cs) ?? s
    }

    private func pedido(_ caminho: String, metodo: String = "GET", corpo: Data? = nil, tipo: String? = nil, tempo: Double = 40) -> URLRequest? {
        guard let url = URL(string: base + caminho) else { return nil }
        var r = URLRequest(url: url)
        r.httpMethod = metodo
        r.timeoutInterval = tempo
        r.setValue(ua, forHTTPHeaderField: "User-Agent")
        // cabeçalhos de navegador (alguns sites cortam a conexão de quem não parece um navegador)
        r.setValue(metodo == "GET" && !caminho.hasPrefix("/message") ? "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" : "*/*",
                   forHTTPHeaderField: "Accept")
        r.setValue("pt-BR,pt;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        if caminho.hasPrefix("/message") { r.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With") }
        if metodo == "POST" {
            r.setValue(base, forHTTPHeaderField: "Origin")
            r.setValue(base + (caminho.hasPrefix("/message") ? "/PhoneSimulation" : caminho), forHTTPHeaderField: "Referer")
        }
        if let t = tipo { r.setValue(t, forHTTPHeaderField: "Content-Type") }
        r.httpBody = corpo
        return r
    }

    private var ultimoCod = 0
    private var ultimoErro = 0            // código do erro de rede (ex.: -1001 tempo esgotado)

    private func buscar(_ r: URLRequest?) async -> (Int, String, URL?) {
        guard let r = r else { ultimoCod = -1; return (-1, "", nil) }
        let res = await tentar(r, sessao)
        ultimoCod = res.0
        return res
    }

    private func tentar(_ r: URLRequest, _ s: URLSession) async -> (Int, String, URL?) {
        do {
            let (d, resp) = try await s.data(for: r)
            let h = resp as? HTTPURLResponse
            return (h?.statusCode ?? -1, String(data: d, encoding: .utf8) ?? "", h?.url)
        } catch {
            ultimoErro = (error as? URLError)?.code.rawValue ?? (error as NSError).code
            return (-1, "", nil)
        }
    }

    private func numero(_ c: Int) -> String { c < 0 ? "SEM RESPOSTA \(ultimoErro)" : "ERRO \(c)" }

    /// o paint.land pede para aceitar os cookies (aviso no rodapé); o relógio aceita, como o navegador
    private func aceitarCookies() {
        guard let u = URL(string: base) else { return }
        let props: [HTTPCookiePropertyKey: Any] = [.name: ".AspNet.Consent", .value: "yes", .domain: "paint.land",
                                                   .path: "/", .secure: "TRUE", .expires: Date().addingTimeInterval(3600 * 24 * 365)]
        if let ck = HTTPCookie(properties: props) { HTTPCookieStorage.shared.setCookies([ck], for: u, mainDocumentURL: nil) }
    }

    private func negociar() async -> String? {
        let r = pedido("/message/negotiate?user=\(q(user))&negotiateVersion=1", metodo: "POST",
                       corpo: Data(), tipo: "text/plain;charset=UTF-8")
        let (cod, txt, u) = await buscar(r)
        guard cod == 200, let d = txt.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            motivo = cod == 200 ? (ehLogin(u) ? "CONEXÃO PEDIU LOGIN" : "CONEXÃO 1: RESPOSTA ESTRANHA") : "CONEXÃO 1: \(numero(cod))"
            return nil
        }
        return (o["connectionToken"] as? String) ?? (o["connectionId"] as? String)
    }

    private func perguntar(tempo: Double) async -> (Int, String) {
        let ms = Int64(Date().timeIntervalSince1970 * 1000)
        let r = pedido("/message?user=\(q(user))&id=\(q(connToken))&_=\(ms)", tempo: tempo)
        let (cod, txt, _) = await buscar(r)
        return (cod, txt)
    }

    @discardableResult
    private func mandar(_ json: String) async -> Bool {
        guard !json.isEmpty else { return false }
        let r = pedido("/message?user=\(q(user))&id=\(q(connToken))", metodo: "POST",
                       corpo: (json + RS).data(using: .utf8), tipo: "text/plain;charset=UTF-8")
        let (cod, _, _) = await buscar(r)
        return cod == 200
    }

    // MARK: - página e login

    private enum Achou { case ok(String), vazia, semLogin, semRede }

    private func ehLogin(_ u: URL?) -> Bool { (u?.path ?? "").lowercased().contains("/identity/account/login") }

    private func acharPagina() async -> Achou {
        var (cod, html, url) = await buscar(pedido("/PhoneSimulation"))
        if cod == 200 && ehLogin(url) {
            guard await fazerLogin() else { return .semLogin }
            (cod, html, url) = await buscar(pedido("/PhoneSimulation"))
            if ehLogin(url) { motivo = "LOGIN NÃO FICOU"; return .semLogin }
        }
        guard cod == 200 else { motivo = "SITE: \(numero(cod))"; return .semRede }
        if let e = pegar(html, "id=\"loginId\"[^>]*>\\s*([^<\\s]+)\\s*<"), !e.isEmpty { user = e }
        else if user.isEmpty { user = cfg.email }
        if !cfg.fixa.isEmpty { return .ok(cfg.fixa) }
        if let p = primeiraPagina(html) { return .ok(p) }
        return .vazia
    }

    /// a página que o site escolhe: a marcada (selected) da lista "group2", senão a primeira
    private func primeiraPagina(_ html: String) -> String? {
        let bloco = pegar(html, "<select[^>]*id=\"group2\"[^>]*>([\\s\\S]*?)</select>") ?? ""
        guard let re = try? NSRegularExpression(pattern: "<option([^>]*)>", options: [.caseInsensitive]) else { return nil }
        let ns = bloco as NSString
        var primeira: String? = nil
        for m in re.matches(in: bloco, range: NSRange(location: 0, length: ns.length)) {
            let attrs = ns.substring(with: m.range(at: 1))
            guard let v = pegar(attrs, "value=\"([^\"]*)\""), !v.isEmpty else { continue }
            if attrs.range(of: "selected", options: .caseInsensitive) != nil { return v }
            if primeira == nil { primeira = v }
        }
        return primeira
    }

    private func fazerLogin() async -> Bool {
        let email = cfg.email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty, !cfg.senha.isEmpty else { motivo = "FALTA E-MAIL OU SENHA"; return false }
        let caminho = "/Identity/Account/Login?ReturnUrl=%2FPhoneSimulation"
        let (cod, html, _) = await buscar(pedido(caminho))
        guard cod == 200 else { motivo = "LOGIN 1: \(numero(cod))"; return false }
        let input = pegar(html, "(<input[^>]*name=\"__RequestVerificationToken\"[^>]*>)") ?? ""
        let token = pegar(input, "value=\"([^\"]*)\"") ?? ""
        func f(_ s: String) -> String {
            var cs = CharacterSet.alphanumerics
            cs.insert(charactersIn: "-._*")
            return (s.addingPercentEncoding(withAllowedCharacters: cs) ?? s)
        }
        // nomes dos campos lidos do próprio formulário (o padrão do site é Input.Email / Input.Password)
        let nEmail = pegar(html, "<input[^>]*name=\"([^\"]*Email[^\"]*)\"") ?? "Input.Email"
        let nSenha = pegar(html, "<input[^>]*name=\"([^\"]*Password[^\"]*)\"") ?? "Input.Password"
        let nLembrar = pegar(html, "<input[^>]*name=\"([^\"]*RememberMe[^\"]*)\"") ?? "Input.RememberMe"
        var campos = "\(f(nEmail))=\(f(email))&\(f(nSenha))=\(f(cfg.senha))&\(f(nLembrar))=true"
        if !token.isEmpty { campos += "&__RequestVerificationToken=\(f(token))" }
        let (c2, _, u2) = await buscar(pedido(caminho, metodo: "POST", corpo: campos.data(using: .utf8),
                                              tipo: "application/x-www-form-urlencoded"))
        if c2 != 200 { motivo = "LOGIN 2: \(numero(c2))"; return false }
        if ehLogin(u2) { motivo = token.isEmpty ? "SENHA RECUSADA (SEM TOKEN)" : "SENHA RECUSADA"; return false }
        return true
    }

    private func pegar(_ texto: String, _ padrao: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: padrao, options: [.caseInsensitive]) else { return nil }
        let ns = texto as NSString
        guard let m = re.firstMatch(in: texto, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1,
              m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private func dormir(_ s: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
    }
}
