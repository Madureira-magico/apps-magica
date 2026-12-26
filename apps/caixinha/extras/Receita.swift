import Foundation

// O jeito de conversar com a pulseira. Enquanto não sabemos o que ela exige, o app testa várias receitas e guarda a que funcionar.
struct Receita: Codable, Equatable {
    var perfil = "samsung"          // samsung, ios (se apresenta como iPhone), antigo (como na 1.0)
    var abertura = true             // acerta a hora e faz as mesmas perguntas do Gadgetbridge ao conectar
    var pausa = 0.0                 // segundos entre o "pode instalar" e o começo do envio
    var direto = false              // começa o envio sem pedir para instalar
    var extra = false               // diz que o arquivo não está comprimido
    var cheia = false               // imagem da tela inteira, não só a palavra
    var paris = false               // o mesmo arquivo que entrou pelo Android

    /// o que só muda reconectando
    func mesmaSessao(_ o: Receita) -> Bool { perfil == o.perfil && abertura == o.abertura }
    var nome: String {
        var n = perfil + (abertura ? " com abertura" : " sem abertura")
        if pausa > 0 { n += ", pausa \(Int(pausa)) s" }
        if direto { n += ", direto" }
        if extra { n += ", sem compressão" }
        if cheia { n += ", tela inteira" }
        if paris { n += ", arquivo PARIS" }
        return n
    }
    static let plano: [Receita] = [
        Receita(), Receita(pausa: 2), Receita(cheia: true), Receita(paris: true), Receita(extra: true), Receita(direto: true),
        Receita(perfil: "ios"), Receita(perfil: "ios", pausa: 2), Receita(perfil: "ios", paris: true),
        Receita(perfil: "samsung", abertura: false), Receita(perfil: "samsung", abertura: false, paris: true),
        Receita(perfil: "ios", abertura: false)
    ]
}

/// passa pelas receitas uma a uma, reconectando quando precisa, até uma funcionar
final class Testador {
    var registro: (String) -> Void = { _ in }
    var reconectar: (Receita) -> Void = { _ in }
    var enviar: (Receita, @escaping (Falha?) -> Void) -> Void = { _, _ in }
    var fim: (Receita?, Bool) -> Void = { _, _ in }        // (a que funcionou, o PARIS entrou?)
    private(set) var ativo = false
    private(set) var numero = 0
    let total: Int
    private let plano: [Receita]
    private var sessao: Receita? = nil
    private var parisEntrou = false
    private var vez = 0

    init(_ p: [Receita] = Receita.plano) { plano = p; total = p.count }

    func comecar(sessao s: Receita?) {
        ativo = true; numero = 0; parisEntrou = false; sessao = s
        registro("===== teste das formas de envio =====")
        passo()
    }
    func parar() { ativo = false; vez += 1 }
    /// a pulseira conectou e entrou com esta receita
    func abriu(_ r: Receita) { guard ativo else { return }; sessao = r; passo() }
    /// a ligação caiu: a tentativa que estava no meio não conta como resposta
    func caiu() { sessao = nil; vez += 1 }

    private func passo() {
        guard ativo else { return }
        guard numero < plano.count else {
            ativo = false
            registro("===== fim do teste: nenhuma forma mandou a palavra\(parisEntrou ? ", mas o arquivo PARIS entrou" : "") =====")
            return fim(nil, parisEntrou)
        }
        let r = plano[numero]
        guard let s = sessao, s.mesmaSessao(r) else { sessao = nil; return reconectar(r) }
        numero += 1; vez += 1
        let v = vez
        registro("--- teste \(numero) de \(plano.count): \(r.nome)")
        enviar(r) { [weak self] f in
            guard let self = self, self.ativo, self.vez == v else { return }
            if let f = f {
                self.registro("teste \(self.numero): não (\(f.texto))")
                if f.caiu { self.sessao = nil }
            } else {
                self.registro("teste \(self.numero): FUNCIONOU")
                if !r.paris { self.ativo = false; return self.fim(r, self.parisEntrou) }
                self.parisEntrou = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self = self, self.ativo, self.vez == v else { return }
                self.passo()
            }
        }
    }
}
