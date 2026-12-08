import UIKit
import WebKit

/// Parte do iPhone só do app Wiki: uma vibração leve (haptic) quando a página pede.
/// Recado da página: window.webkit.messageHandlers.wiki.postMessage({cmd:"vibrar", forte:false})
@objc(PonteExtra)
final class PonteExtra: NSObject, ExtraDoApp, WKScriptMessageHandler {
    func instalar(_ config: WKWebViewConfiguration) {
        config.userContentController.add(self, name: "wiki")
    }
    func ligar(_ webView: WKWebView, tela: UIViewController) {}

    func userContentController(_ userContentController: WKUserContentController,
                              didReceive message: WKScriptMessage) {
        guard let d = message.body as? [String: Any] else { return }
        let cmd = d["cmd"] as? String
        if cmd == "vibrar" {
            let forte = (d["forte"] as? Bool) ?? false
            DispatchQueue.main.async {
                let g = UIImpactFeedbackGenerator(style: forte ? .medium : .light)
                g.prepare(); g.impactOccurred()
            }
        } else if cmd == "abrir", let s = d["url"] as? String, let u = URL(string: s) {
            // abre um endereço no Safari (ex.: a página de controle do relógio)
            DispatchQueue.main.async { UIApplication.shared.open(u) }
        }
    }
}
