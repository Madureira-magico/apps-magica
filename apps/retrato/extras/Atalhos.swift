import UIKit
import AppIntents

/// RETRATO — as 4 favoritas ao segurar o ícone do app na tela de início do iPhone.
/// Escolheu uma: o Retrato abre já na câmera, com essa carta.
enum Atalhos {
    private static let tipo = "retrato.carta"
    private static var pedida: String?
    static var chegou: (() -> Void)?

    static func atualizar() {
        let naipe: [Character: String] = ["S": "♠", "H": "♥", "C": "♣", "D": "♦"]
        let itens = ((Arquivo.ajustes["fav"] as? [String]) ?? []).prefix(4).compactMap { c -> UIApplicationShortcutItem? in
            guard let n = c.last.flatMap({ naipe[$0] }) else { return nil }
            return UIApplicationShortcutItem(type: tipo, localizedTitle: String(c.dropLast()) + n, localizedSubtitle: nil,
                                             icon: UIApplicationShortcutIcon(type: .favorite), userInfo: ["carta": c as NSString])
        }
        DispatchQueue.main.async { UIApplication.shared.shortcutItems = itens }
    }
    static func receber(_ i: UIApplicationShortcutItem) -> Bool {
        guard i.type == tipo, let c = i.userInfo?["carta"] as? String, Arquivo.carta(c) != nil else { return false }
        pedida = c
        chegou?()          // app já aberto; abrindo do zero, a página pergunta quando ficar pronta
        return true
    }
    // MARK: pedido do app Atalhos (Botão de Ação): direto na câmera, com a carta que está fixada
    private static var tampa: UIView?
    static func abrirCamera() {
        pedida = ""        // vazio = a carta que já está escolhida
        if !cameraAberta() { tampar() }
        chegou?()
    }
    static var cameraAberta: () -> Bool = { false }
    /// Preto por cima até a câmera aparecer: os ícones falsos não chegam a ser vistos.
    private static func tampar() {
        guard tampa == nil, let j = (UIApplication.shared.delegate as? AppDelegate)?.window else { return }
        let v = UIView(frame: j.bounds); v.backgroundColor = .black; v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        j.addSubview(v); tampa = v
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak v] in if let v = v, v === tampa { destampar() } }   // nunca fica presa
    }
    static func destampar() { tampa?.removeFromSuperview(); tampa = nil }

    static func pegar() -> String? { defer { pedida = nil }; return pedida }
}

extension AppDelegate {
    @objc(application:performActionForShortcutItem:completionHandler:)
    func application(_ application: UIApplication, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(Atalhos.receber(item))
    }
}

/// Ação que aparece no app Atalhos, dentro de "Retrato". Quem abre pelo ícone continua caindo nos ícones falsos.
@available(iOS 16.0, *)
struct AbrirCameraRetrato: AppIntent {
    static var title: LocalizedStringResource = "Abrir câmera"
    static var description = IntentDescription("Abre o Retrato direto na câmera, com a última carta escolhida.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Atalhos.abrirCamera()
        return .result()
    }
}
