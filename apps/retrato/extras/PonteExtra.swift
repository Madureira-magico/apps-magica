import UIKit
import WebKit

/// Parte do iPhone só do app Retrato. A página (tela de ícones e Ajustes) manda recados:
///   abrir {x,y,s} abre a câmera crescendo do ícone | cfg | gravar {cfg} | vibrar
///   ultimas | ver {id} | refazer {id, x, y, l, a, g, carta, salvar} | exportar {texto}
@objc(PonteExtra)
final class PonteExtra: NSObject, ExtraDoApp, WKScriptMessageHandlerWithReply {
    private weak var web: WKWebView?
    private weak var tela: UIViewController?
    private let cena = Cena()
    private let fila = DispatchQueue(label: "retrato.menu", qos: .userInitiated)

    func instalar(_ config: WKWebViewConfiguration) {
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "retrato")
    }
    func ligar(_ webView: WKWebView, tela: UIViewController) {
        web = webView; self.tela = tela
        cena.web = webView; cena.tela = tela
        cena.fechada = { [weak self] in self?.web?.evaluateJavaScript("window.camFechou&&camFechou()", completionHandler: nil) }
        #if targetEnvironment(simulator)
        if let r = ProcessInfo.processInfo.environment["RETRATO_ENSAIO"] { ensaiar(r) }
        #endif
    }
    #if targetEnvironment(simulator)
    /// roteiro "segundos:passo,segundos:passo" (teste automático na nuvem)
    private func ensaiar(_ r: String) {
        setvbuf(stdout, nil, _IONBF, 0)
        for p in r.split(separator: ",") {
            let v = p.split(separator: ":"); guard v.count == 2, let t = Double(v[0]) else { continue }
            let passo = String(v[1])
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                if passo.hasPrefix("js ") { self?.web?.evaluateJavaScript(String(passo.dropFirst(3)), completionHandler: nil) } else { self?.cena.ensaio(passo) }
            }
        }
    }
    #endif
    private func b64(_ im: UIImage?) -> String { im?.jpegData(compressionQuality: 0.85).map { "data:image/jpeg;base64," + $0.base64EncodedString() } ?? "" }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        let r: (Any?) -> Void = { v in DispatchQueue.main.async { replyHandler(v ?? NSNull(), nil) } }
        guard let m = message.body as? [String: Any], let cmd = m["cmd"] as? String else { return replyHandler(nil, "recado inválido") }
        func n(_ k: String, _ p: Double) -> Double { (m[k] as? NSNumber)?.doubleValue ?? p }
        let id = (m["id"] as? String) ?? ""
        switch cmd {
        case "abrir":
            let s = n("s", 64)
            cena.abrir(CGRect(x: n("x", 0) - s / 2, y: n("y", 0) - s / 2, width: s, height: s)); r(true)
        case "cfg": r(Arquivo.ajustes)
        case "gravar":
            if let g = m["cfg"] as? [String: Any] { var a = Arquivo.ajustes; for (k, v) in g where !(v is NSNull) { a[k] = v }; Arquivo.ajustes = a }
            r(true)
        case "vibrar": UIImpactFeedbackGenerator(style: .medium).impactOccurred(); r(true)
        case "ultimas":
            fila.async {
                r(Arquivo.lista().map { i -> [String: Any] in
                    let d = Arquivo.dados(i)
                    let im = (Arquivo.ler(i, "depois") ?? Arquivo.ler(i, "antes")).flatMap { Arquivo.mini($0, 260) }
                    return ["id": i, "mini": self.b64(im), "quando": d["quando"] ?? 0, "carta": d["carta"] ?? ""]
                })
            }
        case "ver":
            fila.async {
                r(["antes": self.b64(Arquivo.ler(id, "antes").flatMap { Arquivo.mini($0, 1100) }),
                   "depois": self.b64(Arquivo.ler(id, "depois").flatMap { Arquivo.mini($0, 1100) }), "dados": Arquivo.dados(id)])
            }
        case "refazer":
            fila.async {
                guard let a = Arquivo.ler(id, "antes"), let (cg, info) = Arquivo.abrir(a),
                      let nome = m["carta"] as? String, let k = Arquivo.carta(nome)?.cgImage else { return r(false) }
                let W = CGFloat(cg.width), H = CGFloat(cg.height)
                let p = PedidoImpressao(centro: CGPoint(x: n("x", 0.5) * W, y: n("y", 0.5) * H), largura: n("l", 0.2) * W, angulo: CGFloat(n("a", 0)),
                                        girou: true, dobras: Arquivo.sim("dobras"), inclinar: false, desfocar: Arquivo.sim("desfocar"))
                guard let o = Impressora.imprimir(cg, carta: k, p), let j = Arquivo.jpeg(o, info) else { return r(false) }
                let u = Arquivo.pasta.appendingPathComponent(id)
                try? j.write(to: u.appendingPathComponent("depois.jpg"))
                var d = Arquivo.dados(id)
                d["x"] = n("x", 0.5); d["y"] = n("y", 0.5); d["l"] = n("l", 0.2); d["a"] = n("a", 0); d["g"] = true; d["carta"] = nome
                if let js = try? JSONSerialization.data(withJSONObject: d) { try? js.write(to: u.appendingPathComponent("dados.json")) }
                let q = Date(timeIntervalSince1970: (d["quando"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970)
                if (m["salvar"] as? Bool) == true { DispatchQueue.main.async { Arquivo.salvar(j, quando: q) { ok in r(ok ? "salva" : "erro") } } }
                else { r(self.b64(Arquivo.mini(j, 1100))) }
            }
        case "exportar":
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("retrato-ajustes.json")
            try? ((m["texto"] as? String) ?? "").write(to: u, atomically: true, encoding: .utf8)
            let f = UIActivityViewController(activityItems: [u], applicationActivities: nil)
            if let v = web { f.popoverPresentationController?.sourceView = v }
            tela?.present(f, animated: true); r(true)
        #if targetEnvironment(simulator)
        case "ensaio": cena.ensaio((m["passo"] as? String) ?? ""); r(true)
        #endif
        default: replyHandler(nil, "recado desconhecido: \(cmd)")
        }
    }
}
