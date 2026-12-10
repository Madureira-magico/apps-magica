import UIKit
import WebKit
import WatchConnectivity
import UniformTypeIdentifiers

/// Parte do iPhone só do app PeekMadu: leva os ajustes para o relógio e faz a cópia (exportar / importar).
/// Recados da página: window.webkit.messageHandlers.peek.postMessage({cmd: ...}) -> devolve uma resposta
///   enviar {ajustes}        -> manda os ajustes (texto JSON) para o relógio
///   estado                  -> {pareado, instalado, alcance, ativo}: como está a ligação com o relógio
///   exportar {dados, nome}  -> cria o arquivo de cópia e abre o "Compartilhar" do iPhone
///   importar                -> abre o app Arquivos; devolve o texto dos ajustes (ou null se cancelou)
@objc(PonteExtra)
final class PonteExtra: NSObject, ExtraDoApp, WKScriptMessageHandlerWithReply, WCSessionDelegate, UIDocumentPickerDelegate {
    private weak var tela: UIViewController?
    private var pendente: String? = nil          // ajustes esperando a ligação com o relógio ficar pronta
    private var aoEscolher: ((URL?) -> Void)? = nil

    func instalar(_ config: WKWebViewConfiguration) {
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "peek")
    }

    func ligar(_ webView: WKWebView, tela: UIViewController) {
        self.tela = tela
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: recados da página
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        let responder: (Any?) -> Void = { valor in DispatchQueue.main.async { replyHandler(valor, nil) } }
        guard let d = message.body as? [String: Any], let cmd = d["cmd"] as? String else { return responder(false) }
        switch cmd {
        case "enviar":
            let s = d["ajustes"] as? String ?? "{}"
            DispatchQueue.main.async { responder(self.enviar(s)) }
        case "estado":
            DispatchQueue.main.async { responder(self.estado()) }
        case "exportar":
            let dados = d["dados"] as? String ?? "{}"
            let nome = d["nome"] as? String ?? "PeekMadu-ajustes.json"
            DispatchQueue.main.async { self.exportar(dados, nome: nome, responder) }
        case "importar":
            DispatchQueue.main.async { self.importar(responder) }
        default:
            responder(false)
        }
    }

    // MARK: relógio
    private func estado() -> [String: Any] {
        guard WCSession.isSupported() else { return ["ativo": false, "pareado": false, "instalado": false, "alcance": false] }
        let s = WCSession.default
        let ativo = s.activationState == .activated
        return ["ativo": ativo,
                "pareado": ativo && s.isPaired,
                "instalado": ativo && s.isWatchAppInstalled,
                "alcance": ativo && s.isReachable]
    }

    /// guarda o pedido e manda assim que der (o relógio recebe mesmo se o app dele estiver fechado)
    private func enviar(_ s: String) -> [String: Any] {
        pendente = s
        mandarPendente()
        var e = estado()
        e["ok"] = (pendente == nil)
        return e
    }

    private func mandarPendente() {
        guard let s = pendente, WCSession.isSupported() else { return }
        let sessao = WCSession.default
        guard sessao.activationState == .activated, sessao.isPaired, sessao.isWatchAppInstalled else { return }
        do {
            try sessao.updateApplicationContext(["ajustes": s, "t": Date().timeIntervalSince1970])
            pendente = nil
        } catch {
            return
        }
        // com o app do relógio aberto, chega na hora
        if sessao.isReachable {
            sessao.sendMessage(["ajustes": s], replyHandler: nil, errorHandler: nil)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { self.mandarPendente() }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.mandarPendente() }
    }

    // MARK: cópia (exportar / importar)
    private func exportar(_ dados: String, nome: String, _ r: @escaping (Any?) -> Void) {
        guard let t = tela else { return r(false) }
        let limpo = nome.replacingOccurrences(of: "/", with: "-")
        let destino = FileManager.default.temporaryDirectory.appendingPathComponent(limpo.isEmpty ? "PeekMadu-ajustes.json" : limpo)
        guard (try? Data(dados.utf8).write(to: destino, options: .atomic)) != nil else { return r(false) }
        let av = UIActivityViewController(activityItems: [destino], applicationActivities: nil)
        av.popoverPresentationController?.sourceView = t.view
        av.popoverPresentationController?.sourceRect = CGRect(x: t.view.bounds.midX, y: t.view.bounds.midY, width: 1, height: 1)
        av.completionWithItemsHandler = { _, ok, _, _ in r(ok) }
        t.present(av, animated: true)
    }

    private func importar(_ r: @escaping (Any?) -> Void) {
        guard let t = tela else { return r(NSNull()) }
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .data, .item], asCopy: true)
        aoEscolher = { url in
            guard let url = url, let d = try? Data(contentsOf: url), let s = String(data: d, encoding: .utf8) else { return r(NSNull()) }
            r(s)
        }
        p.delegate = self
        t.present(p, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        aoEscolher?(urls.first); aoEscolher = nil
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        aoEscolher?(nil); aoEscolher = nil
    }
}
