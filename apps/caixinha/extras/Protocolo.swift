import Foundation
import CryptoKit
import CommonCrypto

// Conversa com a Redmi Smart Band Pro (protocolo da Xiaomi), sem depender do Bluetooth do iPhone:
// assim dá para testar com uma pulseira de mentira (teste/main.swift).
// O funcionamento do protocolo foi documentado pelo projeto livre Gadgetbridge (gadgetbridge.org).

typealias Bytes = [UInt8]

func le16(_ v: Int) -> Bytes { [UInt8(v & 255), UInt8((v >> 8) & 255)] }
func le32(_ v: Int) -> Bytes { [UInt8(v & 255), UInt8((v >> 8) & 255), UInt8((v >> 16) & 255), UInt8((v >> 24) & 255)] }

// ====== mensagens (protobuf bem simples) ======
struct PB {
    var varints: [Int: UInt64] = [:]
    var blocos: [Int: [Bytes]] = [:]

    init?(_ b: Bytes) {
        var i = 0
        func varint() -> UInt64? {
            var v: UInt64 = 0, s: UInt64 = 0
            while i < b.count, s < 64 {
                let x = b[i]; i += 1
                v |= UInt64(x & 0x7f) << s
                if x & 0x80 == 0 { return v }
                s += 7
            }
            return nil
        }
        while i < b.count {
            guard let t = varint() else { return nil }
            let campo = Int(truncatingIfNeeded: t >> 3)
            switch t & 7 {
            case 0:
                guard let v = varint() else { return nil }
                varints[campo] = v
            case 1:
                guard i + 8 <= b.count else { return nil }
                i += 8
            case 2:
                guard let n = varint(), n <= UInt64(b.count - i) else { return nil }
                blocos[campo, default: []].append(Bytes(b[i..<(i + Int(n))])); i += Int(n)
            case 5:
                guard i + 4 <= b.count else { return nil }
                i += 4
            default: return nil
            }
        }
    }
    func num(_ c: Int) -> Int? { varints[c].map { Int(truncatingIfNeeded: $0) } }
    func bytes(_ c: Int) -> Bytes? { blocos[c]?.last }
    func texto(_ c: Int) -> String? { bytes(c).map { String(decoding: $0, as: UTF8.self) } }
    func dentro(_ c: Int) -> PB? { bytes(c).flatMap { PB($0) } }

    static func v(_ n: Int) -> Bytes {
        var x = UInt64(n), o = Bytes()
        repeat { let b = UInt8(x & 0x7f); x >>= 7; o.append(x == 0 ? b : b | 0x80) } while x != 0
        return o
    }
    static func n(_ campo: Int, _ valor: Int) -> Bytes { v(campo << 3) + v(valor) }
    static func b(_ campo: Int, _ dados: Bytes) -> Bytes { v(campo << 3 | 2) + v(dados.count) + dados }
    static func t(_ campo: Int, _ s: String) -> Bytes { b(campo, Bytes(s.utf8)) }
    static func f(_ campo: Int, _ x: Float) -> Bytes { v(campo << 3 | 5) + le32(Int(x.bitPattern)) }
}

// ====== contas ======
enum Conta {
    static func hmac(_ chave: Bytes, _ d: Bytes) -> Bytes {
        Bytes(HMAC<SHA256>.authenticationCode(for: d, using: SymmetricKey(data: chave)))
    }
    static func md5(_ d: Bytes) -> Bytes { Bytes(Insecure.MD5.hash(data: d)) }
    private static let tabela: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }
    static func crc32(_ d: Bytes) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for x in d { c = tabela[Int((c ^ UInt32(x)) & 255)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }
    private static func aes(_ chave: Bytes, _ d: Bytes, ecb: Bool) -> Bytes {
        var saida = Bytes(repeating: 0, count: d.count + 16), n = 0
        let r = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(ecb ? kCCOptionECBMode : 0), chave, chave.count, nil,
                        d, d.count, &saida, saida.count, &n)
        return r == kCCSuccess ? Bytes(saida[0..<n]) : Bytes(repeating: 0, count: d.count)
    }
    private static func fluxo(_ chave: Bytes, _ nonce: Bytes, _ tamanho: Int) -> Bytes {
        var c = Bytes(); c.reserveCapacity(tamanho + 32)
        for i in 0...((tamanho + 15) / 16) {
            c.append(2); c += nonce
            c += [UInt8((i >> 16) & 255), UInt8((i >> 8) & 255), UInt8(i & 255)]
        }
        return aes(chave, c, ecb: true)
    }
    /// AES-CCM com nonce de 12 e assinatura de 4 (o iPhone não tem pronto)
    static func ccmCifrar(_ chave: Bytes, _ nonce: Bytes, _ d: Bytes) -> Bytes {
        let s = fluxo(chave, nonce, d.count)
        var m: Bytes = [0x0A]
        m += nonce
        m += le32(d.count).prefix(3).reversed()
        m += d
        while m.count % 16 != 0 { m.append(0) }
        let mac = aes(chave, m, ecb: false).suffix(16)
        var o = Bytes(); o.reserveCapacity(d.count + 4)
        for i in 0..<d.count { o.append(d[i] ^ s[16 + i]) }
        for (i, x) in mac.prefix(4).enumerated() { o.append(x ^ s[i]) }
        return o
    }
    /// não confere a assinatura: essa pulseira às vezes manda errada (o Gadgetbridge também ignora nela)
    static func ccmAbrir(_ chave: Bytes, _ nonce: Bytes, _ c: Bytes) -> Bytes {
        guard c.count >= 4 else { return [] }
        let n = c.count - 4, s = fluxo(chave, nonce, n)
        return (0..<n).map { c[$0] ^ s[16 + $0] }
    }
    /// chaves da conversa: 64 bytes a partir da chave da pulseira e dos dois números sorteados
    static func derivar(_ segredo: Bytes, _ meu: Bytes, _ dela: Bytes) -> Bytes {
        let k = hmac(meu + dela, segredo)
        var o = Bytes(), t = Bytes(), i: UInt8 = 1
        while o.count < 64 { t = hmac(k, t + Bytes("miwear-auth".utf8) + [i]); o += t; i += 1 }
        return Bytes(o.prefix(64))
    }
    static func chave(de texto: String) -> Bytes? {
        var s = texto.lowercased().filter { !$0.isWhitespace }
        if s.hasPrefix("0x") { s.removeFirst(2) }
        let c = Array(s.utf8)
        guard c.count == 32 else { return nil }
        var o = Bytes()
        for i in stride(from: 0, to: 32, by: 2) {
            guard let a = Character(UnicodeScalar(c[i])).hexDigitValue,
                  let b = Character(UnicodeScalar(c[i + 1])).hexDigitValue else { return nil }
            o.append(UInt8(a * 16 + b))
        }
        return o
    }
}

struct Cifra {
    let chave: Bytes
    let nonce: Bytes      // 4 bytes
    func cifrar(_ d: Bytes, _ i: Int) -> Bytes { Conta.ccmCifrar(chave, nonce + [0, 0, 0, 0] + le32(i), d) }
    func abrir(_ d: Bytes, _ i: Int = 0) -> Bytes { Conta.ccmAbrir(chave, nonce + [0, 0, 0, 0] + le32(i), d) }
}

// ====== um "cano" do Bluetooth: corta em pedaços, espera o "recebi" e junta o que chega ======
final class Canal {
    private struct Item { let dados: Bytes; let fim: ((Bool) -> Void)? }
    private let contaIndice: Bool
    var maximo = 182                       // tamanho de cada escrita (o Bluetooth informa)
    var manda: Cifra? = nil
    var ouve: Cifra? = nil
    var escrever: (Bytes) -> Void = { _ in }
    var chegou: (Bytes) -> Void = { _ in }

    private var fila: [Item] = []
    private var atual: Item? = nil
    private var pacote = Bytes()
    private var maximoAtual = 182
    private var indice = 0
    private var total = 0
    private var partes: [Int: Bytes] = [:]
    private var partesCifradas = false

    init(contaIndice: Bool) { self.contaIndice = contaIndice }

    func zerar(indice i: Int) {
        fila = []; atual = nil; pacote = []; total = 0; partes = [:]; indice = i
    }
    func mandar(_ d: Bytes, fim: ((Bool) -> Void)? = nil) { fila.append(Item(dados: d, fim: fim)); proximo() }

    private func proximo() {
        guard atual == nil, !fila.isEmpty else { return }
        let it = fila.removeFirst(); atual = it
        maximoAtual = maximo
        var b = it.dados
        if let c = manda { b = c.cifrar(b, contaIndice ? indice : 0) }
        if b.count + 6 > maximoAtual {
            if manda != nil && contaIndice { b = le16(indice) + b; indice += 1 }
            pacote = b
            let porVez = maximoAtual - 2
            escrever([0, 0, 0, manda != nil ? 1 : 0] + le16((b.count + porVez - 1) / porVez))
        } else {
            var c: Bytes = [0, 0, 2, manda != nil ? 1 : 2]
            if manda != nil { c += le16(contaIndice ? indice : 0); if contaIndice { indice += 1 } }
            escrever(c + b)
        }
    }
    private func pedaco(_ i: Int) {        // i começa em 1
        let porVez = maximoAtual - 2, a = (i - 1) * porVez
        guard i >= 1, a < pacote.count else { return }
        escrever(le16(i) + pacote[a..<min(a + porVez, pacote.count)])
    }
    private func terminou(_ ok: Bool) {
        let it = atual; atual = nil; pacote = []
        it?.fim?(ok)
        proximo()
    }

    func recebeu(_ v: Bytes) {
        guard v.count >= 3 else { return }
        let n = Int(v[0]) | Int(v[1]) << 8
        if n != 0 {
            guard n <= total else { return }
            partes[n] = Bytes(v[2...])
            if partes.count == total {
                let tudo = (1...total).flatMap { partes[$0] ?? [] }
                let cif = partesCifradas
                total = 0; partes = [:]
                escrever([0, 0, 1, 0])
                entregar(tudo, cifrado: cif)
            }
            return
        }
        switch v[2] {
        case 0:                                                    // vem coisa grande, em pedaços
            guard v.count >= 6 else { return }
            partesCifradas = v[3] == 1
            total = Int(v[4]) | Int(v[5]) << 8
            partes = [:]
            escrever([0, 0, 1, 1])
        case 1:                                                    // resposta ao meu envio em pedaços
            guard v.count >= 4, atual != nil, !pacote.isEmpty else { return }
            switch v[3] {
            case 0: terminou(true)
            case 1:
                let porVez = maximoAtual - 2
                for i in 1...((pacote.count + porVez - 1) / porVez) { pedaco(i) }
            case 2: terminou(false)
            case 5:                                                // faltaram pedaços: manda de novo só esses
                var i = 4
                while i + 1 < v.count { pedaco(Int(v[i]) | Int(v[i + 1]) << 8); i += 2 }
            default: break
            }
        case 2:                                                    // mensagem inteira
            guard v.count >= 4 else { return }
            escrever([0, 0, 3, 0])
            entregar(Bytes(v[4...]), cifrado: v[3] == 1)
        case 3:                                                    // "recebi"
            guard atual != nil, pacote.isEmpty else { return }
            terminou(v.count < 4 || v[3] == 0)
        default: break
        }
    }
    private func entregar(_ d: Bytes, cifrado: Bool) {
        if cifrado { if let c = ouve { chegou(c.abrir(d)) } } else { chegou(d) }
    }
}

// ====== a conversa: senha, lista de mostradores, apagar, instalar, ativar ======
struct Rosto: Equatable { let id: String; let nome: String; let ativo: Bool; let podeApagar: Bool }

struct Falha: Error { let texto: String; let caiu: Bool; var cheia = false }   // caiu = vale a pena reconectar e tentar de novo; cheia = recusou o envio

final class Conversa {
    static let A = "167219911", B = "167219912"      // os dois lugares que se revezam
    static let P = "167219910"                       // a tela preta
    let ler = Canal(contaIndice: true)
    let comando = Canal(contaIndice: true)
    let atividade = Canal(contaIndice: true)
    let envio = Canal(contaIndice: false)
    var canais: [Canal] { [ler, comando, atividade, envio] }

    var aoAbrir: () -> Void = {}
    var aoNegar: (String) -> Void = { _ in }
    var registro: (String) -> Void = { _ in }
    var progresso: (Double) -> Void = { _ in }
    private(set) var aberta = false

    private let segredo: Bytes
    private var meu = Bytes()
    private var minha: Cifra? = nil
    private var espera: [String: (Int, (PB?) -> Void)] = [:]
    private var senha = 0
    private var vigia = 0
    private var morta = false

    var receita: Receita

    init(segredo: Bytes, receita: Receita = Receita()) {
        self.segredo = segredo
        self.receita = receita
        ler.chegou = { [weak self] in self?.tratar($0) }
        comando.chegou = { [weak self] in self?.tratar($0) }
    }
    func encerrar() {
        morta = true; aberta = false; vigia += 1; espera = [:]
        for c in canais { c.zerar(indice: 0); c.escrever = { _ in } }
    }

    // ---- senha ----
    func comecar() {
        meu = Bytes((0..<16).map { _ in UInt8.random(in: 0...255) })
        registro("pedindo para entrar")
        comando.mandar(PB.n(1, 1) + PB.n(2, 26) + PB.b(3, PB.b(30, PB.b(1, meu))))
        vigia += 1
        let v = vigia
        depois(12) { [weak self] in
            guard let s = self, s.vigia == v, !s.aberta else { return }
            s.aoNegar("sem resposta")
        }
    }
    private func numeroDela(_ a: PB) {
        guard let w = a.dentro(31), let dela = w.bytes(1), let prova = w.bytes(2) else { return aoNegar("resposta estranha") }
        let k = Conta.derivar(segredo, meu, dela)
        let kd = Bytes(k[0..<16]), ke = Bytes(k[16..<32])
        guard Conta.hmac(kd, dela + meu) == prova else { return aoNegar("chave") }
        let ouve = Cifra(chave: kd, nonce: Bytes(k[32..<36])), manda = Cifra(chave: ke, nonce: Bytes(k[36..<40]))
        minha = manda
        for c in canais { c.ouve = ouve }
        var aparelho = PB.n(1, receita.perfil == "ios" ? 1 : 0)
        aparelho += PB.f(2, receita.perfil == "samsung" ? 31 : receita.perfil == "ios" ? 17 : 33)
        aparelho += PB.t(3, receita.perfil == "samsung" ? "SM-G973F" : "iPhone")
        aparelho += PB.n(4, 224)
        aparelho += PB.t(5, "PT")
        let passo = PB.b(1, Conta.hmac(ke, meu + dela)) + PB.b(2, manda.cifrar(aparelho, 0))
        registro("a chave confere, terminando de entrar")
        comando.mandar(PB.n(1, 1) + PB.n(2, 27) + PB.b(3, PB.b(32, passo)))
    }

    private func tratar(_ d: Bytes) {
        guard !morta else { return }
        guard let c = PB(d), let tipo = c.num(1) else { return registro("mensagem que não entendi (\(d.count) bytes)") }
        let sub = c.num(2) ?? 0
        if tipo == 1 {
            if sub == 26, let a = c.dentro(3) { return numeroDela(a) }
            if sub == 27, let m = minha, !aberta {
                vigia += 1; aberta = true
                for x in canais { x.manda = m; x.zerar(indice: 1) }
                registro("entrou na pulseira (\(receita.nome))")
                guard receita.abertura else { return aoAbrir() }
                abrirComoGadgetbridge()
                depois(1.5) { [weak self] in if let s = self, s.aberta { s.aoAbrir() } }
            }
            return
        }
        let k = "\(tipo).\(sub)"
        if tipo != 4 && tipo != 22, espera[k] == nil {
            let st = c.num(100) ?? 0
            registro("pulseira: \(k)" + (st == 0 ? "" : " código \(st)"))
        }
        if tipo == 4 || tipo == 22 {
            registro("pulseira: \(k) " + (sub == 0 && tipo == 4 ? "lista" : d.prefix(24).map { String(format: "%02x", $0) }.joined()))
        }
        if let (_, f) = espera.removeValue(forKey: k) { f(c) }
    }

    /// acerta a hora e faz as mesmas perguntas que o Gadgetbridge faz logo ao conectar (não muda nenhum ajuste da pulseira)
    private func abrirComoGadgetbridge() {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        let fuso = TimeZone.current.secondsFromGMT() / 900
        let data = PB.n(1, c.year ?? 2026) + PB.n(2, c.month ?? 1) + PB.n(3, c.day ?? 1)
        let hora = PB.n(1, c.hour ?? 0) + PB.n(2, c.minute ?? 0) + PB.n(3, c.second ?? 0)
        let zona = PB.n(1, fuso >= 0 ? fuso * 2 : -fuso * 2 - 1) + PB.n(2, 0) + PB.t(3, TimeZone.current.identifier)
        var relogio = PB.b(1, data)
        relogio += PB.b(2, hora)
        relogio += PB.b(3, zona)
        relogio += PB.n(4, 0)
        comando.mandar(PB.n(1, 2) + PB.n(2, 3) + PB.b(4, PB.b(4, relogio)))
        let perguntas: [(Int, [Int])] = [(8, [8, 10, 12, 14, 21, 42, 35]), (7, [6, 9]), (17, [0, 14, 10, 8]), (10, [5]), (2, [78, 9, 29, 7, 51, 53, 39])]
        for (t, l) in perguntas { for x in l { comando.mandar(PB.n(1, t) + PB.n(2, x)) } }
    }

    // ---- pedido com resposta e prazo ----
    private func pedir(_ tipo: Int, _ sub: Int, _ corpo: Bytes, prazo: Double = 6, _ f: @escaping (PB?) -> Void) {
        senha += 1
        let s = senha, k = "\(tipo).\(sub)"
        espera[k] = (s, f)
        let msg = PB.n(1, tipo) + PB.n(2, sub) + corpo
        if tipo == 22 || (tipo == 4 && sub == 4) { registro("app: \(k) " + msg.map { String(format: "%02x", $0) }.joined()) }
        comando.mandar(msg)
        depois(prazo) { [weak self] in
            guard let self = self, let (t, g) = self.espera[k], t == s else { return }
            self.espera[k] = nil
            self.registro("sem resposta para \(k)")
            g(nil)
        }
    }
    private func depois(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }

    func lista(_ f: @escaping ([Rosto]?) -> Void) {
        pedir(4, 0, []) { r in
            guard let r = r else { return f(nil) }
            let l = r.dentro(6)?.dentro(1)?.blocos[1] ?? []
            f(l.compactMap { PB($0) }.map { Rosto(id: $0.texto(1) ?? "", nome: $0.texto(2) ?? "", ativo: $0.num(3) == 1, podeApagar: $0.num(4) == 1) })
        }
    }
    private func apagar(_ id: String, _ f: @escaping (Bool) -> Void) {
        pedir(4, 2, PB.b(6, PB.t(2, id))) { f($0 != nil) }
    }

    /// os mostradores feitos por nós (inclusive os testes PARIS, MADONNA...)
    static func nosso(_ r: Rosto) -> Bool { r.id.hasPrefix("1672199") }
    /// o relógio de fábrica que nunca é apagado
    static func reserva(_ l: [Rosto]) -> Rosto? {
        let f = l.filter { !nosso($0) }
        return f.first { $0.nome.lowercased().contains("activity") } ?? f.first
    }

    /// Põe a palavra no lugar (A ou B) que NÃO está na tela e vira para ele. O preto (P) fica sempre guardado: voltar para ele é só virar.
    /// Se a pulseira recusar por falta de espaço: 1) apaga o que não está em uso; 2) mostra o preto (ou o relógio) e apaga a palavra antiga;
    /// 3) mostra o relógio de fábrica e apaga tudo que é nosso.
    func mostrar(_ fabrica: @escaping (String) -> Bytes, preta: Bool = false, teste: Bool = false, fim: @escaping (Falha?) -> Void) {
        guard aberta else { return fim(Falha(texto: "a pulseira não está conectada", caiu: true)) }
        tentar(0, preta, teste, fabrica, fim)
    }
    private func tentar(_ etapa: Int, _ preta: Bool, _ teste: Bool, _ fabrica: @escaping (String) -> Bytes, _ fim: @escaping (Falha?) -> Void) {
        lista { [weak self] l in
            guard let self = self else { return }
            guard let l = l else { return fim(Falha(texto: "a pulseira não respondeu", caiu: true)) }
            self.registro("mostradores: " + l.map { "\($0.nome)\($0.podeApagar ? "" : " (fixo)")\($0.ativo ? " (na tela)" : "")" }.joined(separator: ", "))
            let ativo = l.first { $0.ativo }, fabricaReserva = Conversa.reserva(l), preto = l.first { $0.id == Conversa.P }
            if preta, preto != nil { return self.virar(Conversa.P, 1, fim) }
            let seguir: (Rosto?) -> Void = { naTela in
                let alvo = self.receita.paris ? "167219901" : preta ? Conversa.P : naTela?.id == Conversa.A ? Conversa.B : Conversa.A
                let aindaTem = etapa == 0 && l.contains { $0.id == alvo }
                let por = {
                    self.instalar(alvo, fabrica(alvo), primeira: !aindaTem) { f in
                        guard let f = f, f.cheia, !teste, etapa < 3 else { return fim(f) }
                        self.registro("sem espaço? abrindo lugar (\(etapa + 1))")
                        self.tentar(etapa + 1, preta, teste, fabrica, fim)
                    }
                }
                guard aindaTem else { return por() }
                let tirar = { self.apagar(alvo) { $0 ? por() : fim(Falha(texto: "a pulseira não respondeu ao apagar", caiu: true)) } }
                if naTela?.id == alvo, let r = fabricaReserva {      // o que está na tela não pode ser apagado: mostra o relógio antes
                    self.virar(r.id, 1) { f in if let f = f { fim(f) } else { tirar() } }
                } else { tirar() }
            }
            switch etapa {
            case 0:                       // aproveita para tirar os testes antigos que ficaram guardados
                self.apagarTodos(l.filter { Conversa.nosso($0) && !$0.ativo && ![Conversa.A, Conversa.B, Conversa.P].contains($0.id) }) { seguir(ativo) }
            case 1:
                self.apagarTodos(l.filter { $0.podeApagar && !$0.ativo && $0.id != fabricaReserva?.id && $0.id != Conversa.P }) { seguir(ativo) }
            default:
                guard let r = etapa == 2 ? (preto ?? fabricaReserva) : fabricaReserva else { return fim(Falha(texto: "a pulseira está sem espaço", caiu: false)) }
                let limpar = { self.apagarTodos(l.filter { Conversa.nosso($0) && $0.id != r.id }) { seguir(r) } }
                if let a = ativo, Conversa.nosso(a), a.id != r.id { self.virar(r.id, 1) { f in if let f = f { fim(f) } else { limpar() } } } else { limpar() }
            }
        }
    }
    private func apagarTodos(_ l: [Rosto], _ f: @escaping () -> Void) {
        guard let r = l.first else { return f() }
        registro("apagando \(r.nome)")
        apagar(r.id) { [weak self] _ in self?.apagarTodos(Array(l.dropFirst()), f) }
    }
    /// bateria e versão da pulseira, só para o registro
    func seApresentar() {
        pedir(2, 1, []) { [weak self] r in
            if let n = r?.dentro(4)?.dentro(2)?.dentro(1)?.num(1) { self?.registro("bateria da pulseira: \(n)%") }
        }
        pedir(2, 2, []) { [weak self] r in
            if let v = r?.dentro(4)?.dentro(3)?.texto(2) { self?.registro("versão da pulseira: \(v)") }
        }
    }
    private func instalar(_ id: String, _ d: Bytes, primeira: Bool, _ fim: @escaping (Falha?) -> Void) {
        if receita.direto { return subir(id, d, fim) }
        pedir(4, 4, PB.b(6, PB.b(6, PB.t(1, id) + PB.n(2, d.count)))) { [weak self] r in
            guard let self = self else { return }
            guard let r = r else { return fim(Falha(texto: "a pulseira não respondeu ao pedido de envio", caiu: true)) }
            let st = r.dentro(6)?.num(5) ?? 0
            if st == 0 {
                guard self.receita.pausa > 0 else { return self.subir(id, d, fim) }
                return self.depois(self.receita.pausa) { [weak self] in if let s = self, s.aberta { s.subir(id, d, fim) } }
            }
            if st == 2 && primeira {
                return self.apagar(id) { _ in self.instalar(id, d, primeira: false, fim) }
            }
            fim(Falha(texto: "a pulseira recusou o mostrador (código \(st))", caiu: false))
        }
    }
    private func subir(_ id: String, _ d: Bytes, _ fim: @escaping (Falha?) -> Void) {
        let md5 = Conta.md5(d)
        var pedido = PB.n(1, 16)
        pedido += PB.b(2, md5)
        pedido += PB.n(3, d.count)
        if receita.extra { pedido += PB.n(4, 0) }
        pedir(22, 0, PB.b(24, PB.b(1, pedido))) { [weak self] r in
            guard let self = self else { return }
            guard let r = r else { return fim(Falha(texto: "a pulseira não respondeu ao começo do envio", caiu: true)) }
            guard let a = r.dentro(24)?.dentro(2) else {
                return fim(Falha(texto: "a pulseira não aceitou começar o envio (código \(r.num(100) ?? -1))", caiu: false, cheia: true))
            }
            guard (a.num(2) ?? 0) == 0, (a.num(4) ?? 0) == 0 else {
                return fim(Falha(texto: "a pulseira não aceitou o envio (código \(a.num(2) ?? 0), posição \(a.num(4) ?? 0))", caiu: true))
            }
            let bloco = max(64, a.num(5) ?? 2048)
            var tudo: Bytes = [0, 16] + md5 + le32(d.count) + d
            tudo += le32(Int(Conta.crc32(tudo)))
            let por = bloco - 4, n = (tudo.count + por - 1) / por
            self.registro("enviando \(d.count) bytes em \(n) blocos de \(bloco)")
            var acabou = false
            func parado(_ feitos: Int) {
                self.vigia += 1
                let v = self.vigia
                self.depois(10) { [weak self] in
                    guard let s = self, s.vigia == v, !acabou else { return }
                    acabou = true
                    fim(Falha(texto: "o envio parou no bloco \(feitos) de \(n)", caiu: true))
                }
            }
            parado(0)
            for i in 0..<n {
                self.envio.mandar(le16(n) + le16(i + 1) + tudo[(i * por)..<min((i + 1) * por, tudo.count)]) { ok in
                    guard !acabou else { return }
                    guard ok else { acabou = true; self.vigia += 1; return fim(Falha(texto: "a pulseira recusou o bloco \(i + 1)", caiu: true)) }
                    self.progresso(Double(i + 1) / Double(n))
                    if i + 1 == n { acabou = true; self.vigia += 1; self.virar(id, 1, fim) } else { parado(i + 1) }
                }
            }
        }
    }
    private func virar(_ id: String, _ vez: Int, _ fim: @escaping (Falha?) -> Void) {
        pedir(4, 1, PB.b(6, PB.t(2, id)), prazo: 3) { [weak self] _ in
            guard let self = self else { return }
            self.lista { l in
                if l?.first(where: { $0.ativo })?.id == id { return fim(nil) }
                guard vez < 4 else { return fim(Falha(texto: "enviou, mas a pulseira não trocou de tela", caiu: true)) }
                self.depois(0.6) { self.virar(id, vez + 1, fim) }
            }
        }
    }
}
