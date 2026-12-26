import UIKit
import WebKit
import Security

/// Parte do iPhone só do Caixinha: junta a pulseira (Pulseira.swift) com o Wiki e o Inject (Fontes.swift).
/// Recados da página: window.webkit.messageHandlers.caixa.postMessage({cmd: ...})
///   estado                -> tudo o que a tela mostra
///   chave {t}             -> guarda a chave (só no cofre do iPhone) e conecta; devolve false se estiver incompleta
///   esquecer | recomecar | preta | registro
///   mandar {t}            -> manda uma palavra digitada
///   ajustar {k: v ...}    -> muda ajustes
@objc(PonteExtra)
final class PonteExtra: NSObject, ExtraDoApp, WKScriptMessageHandlerWithReply {
    private let pulseira = Pulseira()
    private var fontes: Fontes? = nil
    private var linhas: [String] = []
    private var ultima = "", origem = ""
    private var numero = UserDefaults.standard.integer(forKey: "numero")
    private var aj: [String: Any] = [
        "tamanho": "media", "virada": false, "rapido": false, "wiki": true, "injectId": "",
        "apagar": ["desenhos simples de", "desenhos de", "imagens de"]
    ]

    func instalar(_ config: WKWebViewConfiguration) {
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "caixa")
    }

    func ligar(_ webView: WKWebView, tela: UIViewController) {
        if let g = UserDefaults.standard.dictionary(forKey: "ajustes") { aj.merge(g) { $1 } }
        pulseira.aoRegistrar = { [weak self] in self?.anotar($0) }
        pulseira.fabrica = { [weak self] palavra, lugar, r in self?.fabricar(palavra, lugar, r) ?? [] }
        Task { @MainActor in
            let f = Fontes()
            f.aoChegar = { [weak self] t, de in self?.chegou(t, de) }
            self.fontes = f
            self.aplicar()
            f.iniciar()
        }
        if let k = Cofre.ler() { pulseira.ligar(k) }
    }

    private func fabricar(_ palavra: String, _ lugar: String, _ r: Receita) -> Bytes {
        if r.paris {
            guard let u = Bundle.main.url(forResource: "PARIS", withExtension: "bin", subdirectory: "www"), let d = try? Data(contentsOf: u) else { return [] }
            return Bytes(d)
        }
        numero += 1                                 // cada arquivo sai diferente do anterior, mesmo com a mesma palavra
        UserDefaults.standard.set(numero, forKey: "numero")
        let t = Mostrador.deitar(Mostrador.escrever(palavra, tamanho: aj["tamanho"] as? String ?? "media"), virada: aj["virada"] as? Bool ?? false)
        return Mostrador.arquivo(r.cheia ? Mostrador.telaInteira(t) : t, id: lugar, titulo: "Caixinha \(numero)", rapido: aj["rapido"] as? Bool ?? false)
    }
    private func chegou(_ t: String, _ de: String) {
        ultima = t; origem = de
        anotar("chegou do \(de): \(t)")
        pulseira.mandar(t)
    }
    @MainActor private func aplicar() {
        fontes?.wikiLigado = aj["wiki"] as? Bool ?? true
        fontes?.injectId = (aj["injectId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        fontes?.apagar = aj["apagar"] as? [String] ?? []
    }
    private static let hora: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()
    private func anotar(_ s: String) {
        linhas.append(PonteExtra.hora.string(from: Date()) + "  " + s)
        if linhas.count > 300 { linhas.removeFirst(100) }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard let d = m.body as? [String: Any], let cmd = d["cmd"] as? String else { return replyHandler(false, nil) }
        Task { @MainActor in replyHandler(self.fazer(cmd, d), nil) }
    }
    @MainActor private func fazer(_ cmd: String, _ d: [String: Any]) -> Any {
        switch cmd {
        case "estado":
            fontes?.batendo = pulseira.pronta
            return ["fase": pulseira.fase, "naTela": (pulseira.naTela as Any?) ?? NSNull(), "enviando": (pulseira.enviando as Any?) ?? NSNull(),
                    "andamento": pulseira.andamento, "tempo": pulseira.tempo, "kb": pulseira.tamanho, "erro": pulseira.erro,
                    "temChave": Cofre.tem, "recado": pulseira.recado, "teste": pulseira.teste.map { [$0.0, $0.1] as Any } ?? NSNull(), "ultima": ultima, "origem": origem, "ajustes": aj,
                    "wiki": fontes?.wikiOk ?? false, "inject": fontes?.injectOk ?? false,
                    "site": Date().timeIntervalSince(fontes?.siteAberto ?? .distantPast) < 20] as [String: Any]
        case "chave":
            guard let k = Conta.chave(de: d["t"] as? String ?? "") else { return false }
            guard Cofre.guardar(k) else { return "cofre" }
            pulseira.ligar(k)
            return true
        case "esquecer": Cofre.apagar(); pulseira.esquecer()
        case "recomecar": pulseira.recomecar()
        case "testar": pulseira.testar()
        case "mandar":
            let t = (d["t"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return false }
            ultima = t; origem = "digitada"
            pulseira.mandar(t, repetir: true)
        case "preta": pulseira.mandar("", repetir: true)
        case "ajustar":
            for (k, v) in d where aj[k] != nil { aj[k] = v }
            UserDefaults.standard.set(aj, forKey: "ajustes")
            aplicar()
        case "registro":
            let t = linhas.joined(separator: "\n")
            if d["copiar"] as? Bool == true { UIPasteboard.general.string = t }
            return t
        default: return false
        }
        return true
    }
}

/// a chave da pulseira fica no cofre do iPhone (Keychain), nunca no registro nem na internet
enum Cofre {
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                              kSecAttrService as String: "caixinha", kSecAttrAccount as String: "pulseira"]
    private static var lida: Bytes? = nil
    static var tem: Bool { ler() != nil }
    static func ler() -> Bytes? {
        if let l = lida { return l }
        var q = base; q[kSecReturnData as String] = true
        var r: CFTypeRef? = nil
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data, d.count == 16 else { return nil }
        lida = Bytes(d)
        return lida
    }
    static func guardar(_ k: Bytes) -> Bool {
        apagar()
        var q = base
        q[kSecValueData as String] = Data(k)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { return false }
        lida = k
        return true
    }
    static func apagar() { lida = nil; SecItemDelete(base as CFDictionary) }
}
