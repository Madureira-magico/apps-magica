import Foundation
import CoreGraphics
import ImageIO
setvbuf(stdout, nil, _IOLBF, 0)

// Teste do Caixinha sem iPhone: uma pulseira de mentira que responde como a de verdade.
var erros = 0
func confere(_ ok: Bool, _ nome: String) { print((ok ? "ok    " : "ERRO  ") + nome); if !ok { erros += 1; print("::error::\(nome)") } }
func hex(_ s: String) -> Bytes { stride(from: 0, to: s.count, by: 2).map { i in let a = s.index(s.startIndex, offsetBy: i); return UInt8(s[a..<s.index(a, offsetBy: 2)], radix: 16)! } }

// ---- contas comparadas com valores feitos em Python (biblioteca cryptography) ----
let V = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [String: Any]
for c in V["ccm"] as! [[String: String]] {
    let k = hex(c["k"]!), n = hex(c["n"]!), d = hex(c["d"]!), s = hex(c["s"]!)
    confere(Conta.ccmCifrar(k, n, d) == s, "cifrar \(d.count) bytes")
    confere(Conta.ccmAbrir(k, n, s) == d, "abrir \(d.count) bytes")
}
let dv = V["derivar"] as! [String: String]
confere(Conta.derivar(hex(dv["segredo"]!), hex(dv["meu"]!), hex(dv["dela"]!)) == hex(dv["s"]!), "chaves da conversa")
confere(Conta.crc32(Bytes("123456789".utf8)) == 0xCBF43926, "crc32")
confere(Conta.chave(de: " 0x00112233445566778899AABBCCDDEEFF \n") == hex("00112233445566778899aabbccddeeff"), "chave com 0x e espaços")
confere(Conta.chave(de: "00112233445566778899AABBCCDDEEF") == nil, "chave com 31 letras recusada")
let ref = V["rosto"] as! [String: Any]
let rt = Tons(w: ref["w"] as! Int, h: ref["h"] as! Int, p: hex(ref["p"] as! String))
let arq = Mostrador.arquivo(rt, id: "167219903", titulo: "T", rapido: true), ra = hex(ref["bin"] as! String)
confere(arq.count == ra.count && Bytes(arq.prefix(ref["semPrevia"] as! Int)) == Bytes(ra.prefix(ref["semPrevia"] as! Int)), "arquivo igual ao que já fizemos")

// ---- a pulseira de mentira ----
final class Falsa {
    let segredo: Bytes; let cv: Conversa
    var max = 182, chunk: Int? = nil, dela = Bytes((0..<16).map { _ in UInt8.random(in: 0...255) })
    var enc: Cifra! = nil, dec: Cifra! = nil, dentro = false
    var rostos: [(String, Bool, Bool)] = [("100", true, false), ("167219901", false, true)]
    var arquivos: [String: Bytes] = [:]
    var instalando = "", tamanho = 0, md5 = Bytes(), recebido = Bytes(), maiorQt = 0
    var limite = 99, perder = true, calar = false, statusForcado: Int? = nil, ignorarVirar = 0
    var rx: [Int: (Int, [Int: Bytes], Bool)] = [:]
    var tx: [Bytes] = [], txPedacos: Bytes? = nil
    init(_ s: Bytes, _ c: Conversa) {
        segredo = s; cv = c
        for (i, k) in c.canais.enumerated() { k.maximo = max; k.escrever = { [unowned self] b in
            precondition(b.count <= self.max, "escrita maior que o limite")
            DispatchQueue.main.async { self.chegou(i, b) } } }
    }
    func dar(_ i: Int, _ b: Bytes) { DispatchQueue.main.async { self.cv.canais[i].recebeu(b) } }
    func chegou(_ i: Int, _ b: Bytes) {
        if calar { return }
        let n = Int(b[0]) | Int(b[1]) << 8
        if n > 0 {
            guard var r = rx[i] else { return confere(false, "pedaço sem aviso") }
            if perder && i == 3 && n == 2 { perder = false; return }       // perde um pedaço de propósito
            r.1[n] = Bytes(b[2...]); rx[i] = r
            if n == r.0 && r.1.count < r.0 {
                let faltam = (1...r.0).filter { r.1[$0] == nil }
                return dar(i, [0, 0, 1, 5] + faltam.flatMap { le16($0) })
            }
            if r.1.count == r.0 {
                rx[i] = nil
                var t = (1...r.0).flatMap { r.1[$0]! }
                if r.2 { var idx = 0; if i != 3 { idx = Int(t[0]) | Int(t[1]) << 8; t.removeFirst(2) }; t = dec.abrir(t, idx) }
                dar(i, [0, 0, 1, 0])
                mensagem(i, t)
            }
            return
        }
        switch b[2] {
        case 0: rx[i] = (Int(b[4]) | Int(b[5]) << 8, [:], b[3] == 1); dar(i, [0, 0, 1, 1])
        case 1:
            if b[3] == 1, let p = txPedacos { let por = max - 2; for k in 0..<((p.count + por - 1) / por) { dar(0, le16(k + 1) + p[(k * por)..<min((k + 1) * por, p.count)]) } }
            if b[3] == 0 { txPedacos = nil }
        case 2:
            dar(i, [0, 0, 3, 0])
            if b[3] == 1 { let idx = Int(b[4]) | Int(b[5]) << 8; mensagem(i, dec.abrir(Bytes(b[6...]), idx)) } else { mensagem(i, Bytes(b[4...])) }
        default: break
        }
    }
    func responder(_ d: Bytes) {
        let c = enc != nil ? enc.cifrar(d, 0) : d, f: UInt8 = enc != nil ? 1 : 0
        if c.count + 6 > max { txPedacos = c; dar(0, [0, 0, 0, f] + le16((c.count + max - 3) / (max - 2))) }
        else { dar(0, [0, 0, 2, f == 1 ? 1 : 2] + c) }
    }
    func mensagem(_ i: Int, _ d: Bytes) {
        if i == 3 { return bloco(d) }
        guard let c = PB(d) else { return confere(false, "a pulseira não entendeu a mensagem") }
        switch (c.num(1)!, c.num(2)!) {
        case (1, 26):
            let meu = c.dentro(3)!.dentro(30)!.bytes(1)!, k = Conta.derivar(segredo, meu, dela)
            responder(PB.n(1, 1) + PB.n(2, 26) + PB.b(3, PB.b(31, PB.b(1, dela) + PB.b(2, Conta.hmac(Bytes(k[0..<16]), dela + meu)))))
            enc = Cifra(chave: Bytes(k[0..<16]), nonce: Bytes(k[32..<36])); dec = Cifra(chave: Bytes(k[16..<32]), nonce: Bytes(k[36..<40]))
            esperado = Conta.hmac(Bytes(k[16..<32]), meu + dela)
        case (1, 27):
            let p = c.dentro(3)!.dentro(32)!
            confere(p.bytes(1)! == esperado, "prova do iPhone")
            confere(PB(dec.abrir(p.bytes(2)!, 0))?.texto(3) == (cv.receita.perfil == "samsung" ? "SM-G973F" : "iPhone"), "dados do celular")
            dentro = true
            responder(PB.n(1, 1) + PB.n(2, 27) + PB.b(3, PB.b(33, PB.n(1, 1))))
        case (4, 0):
            let l = rostos.map { r in PB.b(1, PB.t(1, r.0) + PB.t(2, nomes[r.0] ?? "mostrador número \(r.0)") + PB.n(3, r.1 ? 1 : 0) + PB.n(4, r.2 ? 1 : 0)) }.flatMap { $0 }
            responder(PB.n(1, 4) + PB.n(2, 0) + PB.b(6, PB.b(1, l)))
        case (4, 2):
            let id = c.dentro(6)!.texto(2)!
            confere(rostos.first { $0.0 == id }?.1 != true && rostos.first { $0.0 == id }?.2 == true, "só apaga o que pode e não está na tela")
            rostos.removeAll { $0.0 == id }
            responder(PB.n(1, 4) + PB.n(2, 2) + PB.b(6, PB.n(4, 1)))
        case (4, 4):
            let s = c.dentro(6)!.dentro(6)!; instalando = s.texto(1)!; tamanho = s.num(2)!
            let st = statusForcado ?? (rostos.contains { $0.0 == instalando } ? 2 : 0)
            responder(PB.n(1, 4) + PB.n(2, 4) + PB.b(6, PB.n(5, st)))
        case (22, 0):
            let r = c.dentro(24)!.dentro(1)!; md5 = r.bytes(2)!; recebido = []
            confere(r.num(1) == 16 && r.num(3) == tamanho, "pedido de envio")
            if rostos.count >= limite || recusar() { return responder(PB.n(1, 22) + PB.n(2, 0) + PB.n(100, 1)) }
            responder(PB.n(1, 22) + PB.n(2, 0) + PB.b(24, PB.b(2, PB.b(1, md5) + PB.n(2, 0) + PB.n(4, 0) + (chunk.map { PB.n(5, $0) } ?? []))))
        case (4, 1):
            let id = c.dentro(6)!.texto(2)!
            if ignorarVirar > 0 { ignorarVirar -= 1 } else { rostos = rostos.map { ($0.0, $0.0 == id, $0.2) } }
            responder(PB.n(1, 4) + PB.n(2, 1) + PB.b(6, PB.n(4, 1)))
        case (2, 3):
            let r = c.dentro(4)!.dentro(4)!
            confere((r.dentro(1)?.num(1) ?? 0) > 2000 && r.dentro(2)?.num(2) != nil && r.dentro(3)?.texto(3) != nil, "acertou a hora")
            horas += 1
        case (2, _), (7, _), (8, _), (10, _), (17, _): perguntas += 1; responder(PB.n(1, c.num(1)!) + PB.n(2, c.num(2)!) + PB.n(100, 1))
        default: confere(false, "mensagem inesperada")
        }
    }
    var nomes: [String: String] = [:]
    var esperado = Bytes(), horas = 0, perguntas = 0, recusar: () -> Bool = { false }
    func bloco(_ d: Bytes) {
        let n = Int(d[0]) | Int(d[1]) << 8, q = Int(d[2]) | Int(d[3]) << 8
        if q == 1 { recebido = [] }
        recebido += d[4...]
        if q == n {
            let t = Bytes(recebido.dropLast(4)), a = Bytes(t.dropFirst(22))
            confere(Bytes(recebido.suffix(4)) == le32(Int(Conta.crc32(t))) && Bytes(t[2..<18]) == Conta.md5(a) && a.count == tamanho && md5 == Conta.md5(a), "arquivo chegou inteiro (\(a.count) bytes, \(n) blocos)")
            arquivos[instalando] = a; rostos.append((instalando, false, true)); maiorQt = Swift.max(maiorQt, rostos.count)
        }
    }
}

func girar(_ s: Double, ate: () -> Bool) { let f = Date().addingTimeInterval(s); while Date() < f && !ate() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
let segredo = Bytes(0..<16)
for (max, chunk) in [(182, nil), (244, 4096), (20, nil), (509, 2048)] as [(Int, Int?)] {
    print("--- escrita de \(max), bloco \(chunk ?? 0)")
    let c = Conversa(segredo: segredo), f = Falsa(segredo, c)
    f.max = max; f.chunk = chunk; for k in c.canais { k.maximo = max }
    var abriu = false, negou = ""
    c.aoAbrir = { abriu = true }; c.aoNegar = { negou = $0 }
    c.comecar(); girar(5) { abriu || negou != "" }
    confere(abriu && f.dentro, "entrou")
    let lista: [String] = max == 20 ? ["ROMA"] : ["PARIS", "MADONNA", "", "TORRE EIFFEL"]
    for (i, p) in lista.enumerated() {
        if i == 1 { f.ignorarVirar = 1 }
        var r: Falha?? = nil, ult = 0.0
        c.progresso = { ult = $0 }
        c.mostrar({ Mostrador.arquivo(Mostrador.deitar(Mostrador.escrever(p, tamanho: "media"), virada: false), id: $0, titulo: p, rapido: false) }, preta: p.isEmpty, fim: { r = .some($0) })
        girar(60) { r != nil }
        confere(r != nil && r! == nil && ult == 1, "mandou '\(p)' \(r.flatMap { $0 }?.texto ?? "")")
        let ativo = f.rostos.first { $0.1 }?.0 ?? ""
        confere(ativo == [Conversa.A, Conversa.B, Conversa.P, Conversa.A][i], "na tela o lugar certo")
        confere(Bytes((f.arquivos[ativo] ?? [])[safe: 40..<49]) == Bytes(ativo.utf8), "identificação dentro do arquivo")
    }
    confere(f.maiorQt <= 5, "no máximo duas palavras e o preto")
    f.statusForcado = 3
    var r: Falha?? = nil
    c.mostrar({ _ in Bytes(repeating: 0, count: 500) }, fim: { r = .some($0) }); girar(5) { r != nil }
    confere(r.flatMap { $0 }?.caiu == false, "recusa vira aviso, sem travar")
    f.statusForcado = nil
}
do {
    let c = Conversa(segredo: Bytes(repeating: 9, count: 16)), f = Falsa(segredo, c); var negou = ""
    c.aoNegar = { negou = $0 }; c.comecar(); girar(5) { negou != "" }
    confere(negou == "chave" && !f.dentro, "chave errada é avisada")
}
do {
    let c = Conversa(segredo: segredo), f = Falsa(segredo, c); var abriu = false, r: Falha?? = nil
    c.aoAbrir = { abriu = true }; c.comecar(); girar(5) { abriu }
    f.calar = true
    c.mostrar({ _ in [] }, fim: { r = .some($0) }); girar(9) { r != nil }
    confere(r.flatMap { $0 }?.caiu == true, "pulseira muda vira aviso, sem travar")
}

// ---- pulseira cheia ----
for (nome, limite, apagaFabrica, parisNaTela) in [("fábrica fixa, PARIS na tela", 5, false, true), ("fábrica fixa, PARIS guardado", 5, false, false),
                                                  ("dá para apagar a fábrica", 5, true, true), ("sem saída", 4, false, false)] as [(String, Int, Bool, Bool)] {
    print("--- cheia: \(nome)")
    let c = Conversa(segredo: segredo), f = Falsa(segredo, c)
    f.limite = limite
    f.nomes = ["100": "Rainbow", "101": "Activity", "102": "Digits", "103": "Pointer", "167219901": "PARIS"]
    f.rostos = []
    for id in ["100", "101", "102", "103"] { f.rostos.append((id, id == "102" && !parisNaTela, apagaFabrica)) }
    f.rostos.append(("167219901", parisNaTela, true))
    var abriu = false
    c.aoAbrir = { abriu = true }; c.registro = { print("      " + $0) }; c.comecar(); girar(5) { abriu }
    var envios = 0
    for (i, p) in ["ROMA", "LONDRES", "", "MILÃO", "", "PARIS", "OSLO"].enumerated() {
        var r: Falha?? = nil
        let antes = envios
        c.mostrar({ envios += 1; return Mostrador.arquivo(Mostrador.deitar(Mostrador.escrever(p, tamanho: "pequena"), virada: false), id: $0, titulo: p, rapido: true) },
                  preta: p.isEmpty, fim: { r = .some($0) })
        girar(30) { r != nil }
        if limite == 4 { confere(r.flatMap { $0 }?.cheia == true, "avisa que não coube"); break }
        let ativo = f.rostos.first { $0.1 }?.0 ?? ""
        confere(r != nil && r! == nil && (p.isEmpty ? ativo == Conversa.P : [Conversa.A, Conversa.B].contains(ativo)), "'\(p)' na tela")
        confere(f.rostos.contains { $0.0 == "101" }, "o relógio reserva continua")
        if i > 0 { confere(!f.rostos.contains { $0.0 == "167219901" }, "PARIS foi apagado") }
        if apagaFabrica && i == 4 { confere(envios == antes, "voltar ao preto não envia nada") }
        if apagaFabrica && i > 1 { confere(f.rostos.contains { $0.0 == Conversa.P }, "o preto continua guardado") }
    }
}

// ---- teste das formas de envio, com uma pulseira que só aceita uma delas ----
for (nome, aceita, esperada) in [
    ("só com pausa", { $0.pausa > 0 && $0.perfil == "ios" }, 8), ("primeira já serve", { !$0.paris }, 1),
    ("só o PARIS", { $0.paris }, 0), ("nada serve", { _ in false }, 0), ("só sem abertura", { !$0.abertura && !$0.paris }, 10), ("direto", { $0.direto }, 6)
] as [(String, (Receita) -> Bool, Int)] {
    print("--- receitas: \(nome)")
    let t = Testador()
    var c: Conversa! = nil, f: Falsa! = nil, acabou = false, achou: Receita? = nil, paris = false, enviados = 0
    var guardados: [(String, Bool, Bool)] = [("101", true, false)], caiuUma = false
    func ligar(_ r: Receita) {
        c?.encerrar()
        let k = Conversa(segredo: segredo, receita: r); c = k
        f = Falsa(segredo, k); f.rostos = guardados
        f.recusar = { !aceita(k.receita) }
        k.aoAbrir = { t.abriu(k.receita) }
        k.aoNegar = { confere(false, "não entrou: \($0)") }
        k.comecar()
    }
    t.reconectar = { ligar($0) }
    t.enviar = { r, fim in
        enviados += 1
        if nome == "nada serve" && enviados == 3 && !caiuUma {          // a ligação cai no meio
            caiuUma = true; t.caiu(); ligar(r); return
        }
        c.receita = r
        c.mostrar({ Mostrador.arquivo(Mostrador.telaInteira(Mostrador.deitar(Mostrador.escrever("ROMA", tamanho: "pequena"), virada: false)), id: $0, titulo: "x", rapido: true) },
                  teste: true, fim: { x in guardados = f.rostos; fim(x) })
    }
    t.fim = { achou = $0; paris = $1; acabou = true }
    t.comecar(sessao: nil); girar(90) { acabou }
    confere(acabou && !t.ativo, "o teste termina")
    confere(esperada == 0 ? achou == nil : achou == Receita.plano[esperada - 1], "resultado certo (\(achou?.nome ?? "nenhuma"))")
    confere(paris == (nome == "só o PARIS"), "aviso do PARIS certo")
    confere(enviados == (esperada == 0 ? Receita.plano.count : esperada), "fez \(enviados) tentativas")
}

// ---- desenhos ----
let palavras = ["Paris", "Madonna", "IA", "Coração", "Torre Eiffel", "Leonardo da Vinci", "Paralelepípedo", "Cataratas do Iguaçu Paraná"]
let W = Mostrador.W, H = Mostrador.H, esp = 8
var folha = [UInt8](repeating: 90, count: (W + esp) * palavras.count * H * 3), larg = (W + esp) * palavras.count
for (li, tam) in ["pequena", "media", "grande"].enumerated() { for (co, p) in palavras.enumerated() {
    let t = Mostrador.deitar(Mostrador.escrever(p, tamanho: tam), virada: false)
    confere(t.w % 4 == 0 && t.h % 4 == 0 && t.w <= W && t.h <= H && t.p.contains(255), "\(p) \(tam) \(t.w)x\(t.h) \(t.w * t.h * 3 / 1000) KB")
    let x = (W - t.w) / 4 * 2, y = (H - t.h) / 4 * 2
    for a in 0..<H { for b in 0..<W {
        let u = b - x, v = a - y
        folha[(li * H + a) * larg + co * (W + esp) + b] = u >= 0 && u < t.w && v >= 0 && v < t.h ? t.p[v * t.w + u] : 0
    } }
} }
let cg = CGImage(width: larg, height: H * 3, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: larg, space: CGColorSpaceCreateDeviceGray(),
                 bitmapInfo: CGBitmapInfo(rawValue: 0), provider: CGDataProvider(data: Data(folha) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "folha.png") as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dst, cg, nil); CGImageDestinationFinalize(dst)
print(erros == 0 ? "::notice::Caixinha: todos os testes passaram" : "::error::Caixinha: \(erros) testes falharam")
exit(erros == 0 ? 0 : 1)

extension Array { subscript(safe r: Range<Int>) -> ArraySlice<Element> { r.upperBound <= count ? self[r] : [] } }
