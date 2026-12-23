import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// RETRATO — número, mensagem pronta e qual WhatsApp abrir.
enum Zap {
    /// Texto de fábrica (o mesmo da página, em MSG).
    static let original = "Olá, {nome}! Aqui é o Ricardo Madureira, mágico. Nos conhecemos hoje no evento, e aqui está a nossa foto mágica! ✨\n\nSe quiser publicar ou me seguir, meu Instagram é @oricardomadureira:\nhttps://instagram.com/oricardomadureira"

    /// Só os números, com o código do país. Aceita com ou sem 55, com ou sem DDD (sem DDD = 11), e estrangeiro com +.
    static func numero(_ t: String) -> String? {
        let d = t.filter { $0.isASCII && $0.isNumber }
        if t.trimmingCharacters(in: .whitespaces).hasPrefix("+") { return (8...15).contains(d.count) ? d : nil }
        var n = d
        while n.hasPrefix("0") { n.removeFirst() }          // 021… vira 21…
        switch n.count {
        case 12, 13: return n.hasPrefix("55") ? n : nil      // já veio com o 55
        case 10, 11: return "55" + n                         // DDD + número
        case 8, 9: return "5511" + n                         // só o número
        default: return nil
        }
    }
    static func bonito(_ n: String) -> String {
        guard n.hasPrefix("55"), n.count == 12 || n.count == 13 else { return "+" + n }
        let r = Array(n.dropFirst(2)), corpo = String(r[2...])
        return "+55 (\(String(r[0..<2]))) \(corpo.dropLast(4))-\(corpo.suffix(4))"
    }

    /// Troca {nome}. Sem nome, tira junto a vírgula e o espaço de antes: "Olá, {nome}!" vira "Olá!".
    static func mensagem(_ texto: String, nome: String) -> String {
        let n = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { return texto.replacingOccurrences(of: "{nome}", with: n, options: .caseInsensitive) }
        let o: String.CompareOptions = [.regularExpression, .caseInsensitive]
        var t = texto.replacingOccurrences(of: "(?m)^\\{nome\\}[,;:!. ]*", with: "", options: o)      // {nome} começando a linha
        t = t.replacingOccurrences(of: "[,]?[ ]*\\{nome\\}", with: "", options: o)
        if let c = t.first, texto.first == "{", c.isLowercase { t = c.uppercased() + t.dropFirst() }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Endereços, do preferido para a reserva.
    static func enderecos(_ n: String, via: String, texto: String) -> [URL] {
        let livres = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let t = texto.addingPercentEncoding(withAllowedCharacters: livres) ?? ""
        let e = "send?phone=" + n + (t.isEmpty ? "" : "&text=" + t)
        var l = [String]()
        if via == "business" { l.append("whatsapp-smb://" + e) }
        if via == "pessoal" { l.append("whatsapp-consumer://" + e) }
        l.append("whatsapp://" + e)
        l.append("https://wa.me/" + n + (t.isEmpty ? "" : "?text=" + t))
        return l.compactMap { URL(string: $0) }
    }
    #if canImport(UIKit)
    static func abrir(_ n: String, nome: String) {
        let a = Arquivo.ajustes, texto = Arquivo.sim("zapTexto") ? mensagem((a["zapMsg"] as? String) ?? original, nome: nome) : ""
        tentar(enderecos(n, via: (a["zapVia"] as? String) ?? "business", texto: texto))
    }
    private static func tentar(_ l: [URL]) {
        guard let u = l.first else { return }
        UIApplication.shared.open(u, options: [:]) { ok in if !ok { tentar(Array(l.dropFirst())) } }
    }
    #endif
}
