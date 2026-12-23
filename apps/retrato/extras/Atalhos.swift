import UIKit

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
    static func pegar() -> String? { defer { pedida = nil }; return pedida }
}

extension AppDelegate {
    @objc(application:performActionForShortcutItem:completionHandler:)
    func application(_ application: UIApplication, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(Atalhos.receber(item))
    }
}
