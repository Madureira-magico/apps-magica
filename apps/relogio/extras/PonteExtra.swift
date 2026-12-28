import UIKit
import WebKit

/// Parte do iPhone do app Relógio (e do Teste Post-It): o leitor de escrita do Google (ML Kit), pelos traços da caneta.
/// Recados da página (window.webkit.messageHandlers.tp.postMessage({cmd: ...}) devolve uma resposta):
///   tintaPreparar, tintaEstado, lerTinta {grupos}, vibrar
@objc(PonteExtra)
final class PonteExtra: NSObject, ExtraDoApp, WKScriptMessageHandlerWithReply {
    typealias Resposta = (Any?, String?) -> Void
    private weak var web: WKWebView?

    func instalar(_ config: WKWebViewConfiguration) {
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "tp")
    }

    func ligar(_ webView: WKWebView, tela: UIViewController) { web = webView }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping Resposta) {
        let responder: Resposta = { valor, erro in DispatchQueue.main.async { replyHandler(valor, erro) } }
        guard let m = message.body as? [String: Any], let cmd = m["cmd"] as? String else {
            return responder(nil, "recado inválido")
        }
        switch cmd {
        case "tintaPreparar":   // baixa o modelo de português uma vez (precisa de internet só nessa vez)
            TintaGoogle.shared.preparar()
            responder(TintaGoogle.shared.estado, nil)
        case "tintaEstado":
            responder(TintaGoogle.shared.estado, nil)
        case "lerTinta":   // grupos = uma lista de traços por linha escrita; cada traço = lista de [x, y]
            let grupos: [[[[Double]]]] = ((m["grupos"] as? [Any]) ?? []).map { g in
                ((g as? [Any]) ?? []).map { t in ((t as? [Any]) ?? []).map { p in ((p as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.doubleValue } } }
            }
            TintaGoogle.shared.ler(grupos) { r in responder(r, nil) }
        case "vibrar":
            let g = UIImpactFeedbackGenerator(style: .light); g.prepare(); g.impactOccurred()
            responder(true, nil)
        default:
            responder(nil, "recado desconhecido: \(cmd)")
        }
    }
}
