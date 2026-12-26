import Foundation
import CoreBluetooth

// O Bluetooth do iPhone com a pulseira: acha, conecta, reconecta sozinho e guarda a última palavra pedida.
final class Pulseira: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private(set) var fase = "parada"          // parada, bluetooth, procurando, conectando, entrando, pronta, chave
    private(set) var naTela: String? = nil
    private(set) var enviando: String? = nil
    private(set) var andamento = 0.0
    private(set) var tempo = 0.0              // segundos do último envio
    private(set) var tamanho = 0              // KB do último envio
    private(set) var erro = ""
    var aoRegistrar: (String) -> Void = { _ in }
    var fabrica: (String, String, Receita) -> Bytes = { _, _, _ in [] }     // (palavra, lugar, receita) -> arquivo
    private(set) var receita = Receita()
    private(set) var recado = ""              // resultado do teste das formas de envio
    private let testador = Testador()
    var teste: (Int, Int)? { testador.ativo ? (testador.numero, testador.total) : nil }
    var pronta: Bool { fase == "pronta" }

    private var central: CBCentralManager? = nil
    private var aparelho: CBPeripheral? = nil
    private var segredo: Bytes? = nil
    private var conversa: Conversa? = nil
    private var fila: [(CBCharacteristic, Data)] = []
    private var esperandoEscrita = false
    private var faltamAvisos = Set<CBUUID>()
    private var pendente: String? = nil
    private var tentativas = 0
    private var volta = 0
    private var inicioEnvio = Date()
    private var chaveRecusada = false

    private let servico = CBUUID(string: "FE95")
    private let cLer = CBUUID(string: "0051"), cComando = CBUUID(string: "0052")
    private let cAtividade = CBUUID(string: "0053"), cEnvio = CBUUID(string: "0055")
    private let guardado = "pulseiraID"

    override init() {
        super.init()
        if let d = UserDefaults.standard.data(forKey: "receita"), let r = try? JSONDecoder().decode(Receita.self, from: d) { receita = r }
        testador.registro = { [weak self] in self?.aoRegistrar($0) }
        testador.reconectar = { [weak self] r in
            guard let s = self else { return }
            s.receita = r
            if s.aparelho?.state == .connected { s.largar("para se apresentar de outro jeito") }
        }
        testador.enviar = { [weak self] r, fim in self?.enviarTeste(r, fim) }
        testador.fim = { [weak self] r, paris in
            guard let s = self else { return }
            if let r = r {
                s.receita = r
                if let d = try? JSONEncoder().encode(r) { UserDefaults.standard.set(d, forKey: "receita") }
                s.recado = "Achei uma forma que funciona. O app já vai usar essa."
            } else {
                s.receita = Receita()
                s.recado = paris ? "Só o arquivo PARIS entrou. Copie o registro." : "Nenhuma forma funcionou. Copie o registro."
            }
            s.tocarFila()
        }
    }

    // ---- comandos do app ----
    func testar() {
        guard segredo != nil, !testador.ativo, enviando == nil else { return }
        recado = ""; erro = ""; pendente = nil
        testador.comecar(sessao: pronta ? conversa?.receita : nil)
    }
    private func enviarTeste(_ r: Receita, _ fim: @escaping (Falha?) -> Void) {
        guard pronta, let c = conversa else { return fim(Falha(texto: "sem ligação", caiu: true)) }
        let p = r.paris ? "PARIS" : "ROMA"
        receita = r; c.receita = r
        enviando = p; andamento = 0; inicioEnvio = Date()
        var bytes = 0
        c.mostrar({ [weak self] lugar in
            let d = self?.fabrica(p, lugar, r) ?? []
            bytes = d.count
            return d
        }, teste: true, fim: { [weak self, weak c] f in
            guard let s = self, let c = c, s.conversa === c else { return }
            s.enviando = nil; s.andamento = 0
            if f == nil {
                s.naTela = p
                s.tempo = Date().timeIntervalSince(s.inicioEnvio); s.tamanho = bytes / 1000
                s.aoRegistrar(String(format: "na pulseira em %.1f s (%d KB)", s.tempo, s.tamanho))
            }
            fim(f)
            if f?.caiu == true { s.largar(f?.texto ?? "") }
        })
    }
    func ligar(_ chave: Bytes) {
        segredo = chave; chaveRecusada = false; erro = ""
        if central == nil {
            fase = "bluetooth"
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: true])
        } else { recomecar() }
    }
    func recomecar() {
        chaveRecusada = false; erro = ""
        if let p = aparelho, p.state != .disconnected { largar("reconectando") } else { volta += 1; procurar() }
    }
    func esquecer() {
        segredo = nil; pendente = nil; enviando = nil; naTela = nil; testador.parar()
        largar("chave apagada"); central?.stopScan()
        fase = "parada"
    }
    /// só a última palavra importa: se chegar outra durante um envio, ela vai em seguida
    func mandar(_ palavra: String, repetir: Bool = false) {
        if !repetir {
            if enviando == palavra { pendente = nil; return }
            if enviando == nil && pendente == nil && naTela == palavra { return aoRegistrar("já está na pulseira: \(palavra)") }
        }
        pendente = palavra; tentativas = 0; erro = ""
        tocarFila()
    }

    private func tocarFila() {
        guard pronta, !testador.ativo, enviando == nil, let p = pendente, let c = conversa else { return }
        pendente = nil; enviando = p; andamento = 0; tentativas += 1; inicioEnvio = Date()
        aoRegistrar(p.isEmpty ? "mandando a tela preta" : "mandando \(p)")
        var bytes = 0
        c.mostrar({ [weak self] lugar in
            let d = self?.fabrica(p, lugar, c.receita) ?? []
            bytes = d.count
            return d
        }, preta: p.isEmpty, fim: { [weak self, weak c] falha in
            guard let s = self, let c = c, s.conversa === c else { return }
            s.enviando = nil; s.andamento = 0
            if let f = falha {
                s.aoRegistrar("não foi: \(f.texto)")
                s.falhou(p, f)
            } else {
                s.naTela = p; s.tentativas = 0; s.erro = ""
                s.tempo = Date().timeIntervalSince(s.inicioEnvio); s.tamanho = bytes / 1000
                s.aoRegistrar(String(format: "na pulseira em %.1f s (%d KB)", s.tempo, s.tamanho))
                s.tocarFila()
            }
        })
    }
    private func falhou(_ p: String, _ f: Falha) {
        if pendente == nil && tentativas < 3 && f.caiu { pendente = p } else if pendente == nil { erro = f.texto }
        if pendente != nil && pendente != p { tentativas = 0 }
        if f.caiu { largar(f.texto) } else { tocarFila() }
    }

    // ---- achar e conectar ----
    private func procurar() {
        guard let c = central, c.state == .poweredOn, segredo != nil, !chaveRecusada else { return }
        if let s = UserDefaults.standard.string(forKey: guardado), let id = UUID(uuidString: s),
           let p = c.retrievePeripherals(withIdentifiers: [id]).first {
            return conectar(p)
        }
        if let p = c.retrieveConnectedPeripherals(withServices: [servico]).first(where: { ehEla($0.name) }) { return conectar(p) }
        fase = "procurando"
        aoRegistrar("procurando a pulseira")
        c.scanForPeripherals(withServices: nil, options: nil)
    }
    private func ehEla(_ n: String?) -> Bool {
        guard let n = n?.lowercased() else { return false }
        return n.hasPrefix("redmi band pro") || n.hasPrefix("redmi smart band pro")
    }
    private func conectar(_ p: CBPeripheral) {
        central?.stopScan()
        aparelho = p; p.delegate = self
        fase = "conectando"
        aoRegistrar("conectando em \(p.name ?? "pulseira")")
        central?.connect(p, options: nil)        // fica esperando ela aparecer, sem prazo
    }
    private func largar(_ motivo: String) {
        limpar()
        aoRegistrar("soltando a pulseira: \(motivo)")
        let ligada = aparelho?.state == .connected || aparelho?.state == .disconnecting
        if let p = aparelho { central?.cancelPeripheralConnection(p) }
        if !ligada { voltarDepois() }            // ligada: quem continua é o aviso de "desconectou"
    }
    private func limpar() {
        volta += 1
        conversa?.encerrar(); conversa = nil
        if testador.ativo { testador.caiu(); enviando = nil; andamento = 0 }
        fila = []; esperandoEscrita = false; faltamAvisos = []
        if let e = enviando {
            // caiu no meio do envio: tenta de novo quando voltar, se não chegou palavra mais nova
            if pendente == nil { if tentativas < 3 { pendente = e } else { erro = "a pulseira caiu durante o envio" } }
            enviando = nil; andamento = 0
        }
    }
    private func voltarDepois() {
        guard segredo != nil, !chaveRecusada else { return }
        fase = "conectando"
        volta += 1
        let v = volta
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let s = self, s.volta == v else { return }
            s.procurar()
        }
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state == .poweredOn { return procurar() }
        limpar()
        fase = "bluetooth"
        if c.state == .unauthorized { erro = "o iPhone não deixou o Caixinha usar o Bluetooth (Ajustes › Caixinha › Bluetooth)" }
        aoRegistrar("bluetooth do iPhone: estado \(c.state.rawValue)")
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData a: [String: Any], rssi: NSNumber) {
        guard fase == "procurando", ehEla(p.name) || ehEla(a[CBAdvertisementDataLocalNameKey] as? String) else { return }
        conectar(p)
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === aparelho, segredo != nil else { return c.cancelPeripheralConnection(p) }
        fase = "entrando"
        volta += 1
        let v = volta
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let s = self, s.volta == v, s.fase == "entrando" else { return }
            s.largar("demorou para entrar")
        }
        p.discoverServices([servico])
    }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        aoRegistrar("não conectou: \(error?.localizedDescription ?? "?")")
        limpar(); avisarPareamento(error); voltarDepois()
    }
    /// o iPhone lembra de um pareamento que a pulseira já apagou: só o dono resolve, nos Ajustes
    private func avisarPareamento(_ e: Error?) {
        guard let e = e as? CBError, e.code == .peerRemovedPairingInformation else { return }
        erro = "abra Ajustes › Bluetooth, toque no i ao lado da Redmi e escolha Esquecer Este Dispositivo"
    }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === aparelho else { return }
        aoRegistrar("desconectou" + (error.map { ": \($0.localizedDescription)" } ?? ""))
        limpar(); avisarPareamento(error)
        if chaveRecusada || segredo == nil { return }
        voltarDepois()
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == servico }) else {
            aoRegistrar("não achei o serviço da Xiaomi (\(error?.localizedDescription ?? "\(p.services?.count ?? 0) serviços"))")
            return largar("sem serviço")
        }
        p.discoverCharacteristics([cLer, cComando, cAtividade, cEnvio], for: s)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let segredo = segredo else { return }
        var achei: [CBUUID: CBCharacteristic] = [:]
        for c in s.characteristics ?? [] { achei[c.uuid] = c }
        guard achei[cLer] != nil, achei[cComando] != nil, achei[cEnvio] != nil else {
            aoRegistrar("faltam canais: achei \(achei.keys.map { $0.uuidString })")
            return largar("sem canais")
        }
        let k = Conversa(segredo: segredo, receita: receita)
        conversa = k
        let maximo = max(20, p.maximumWriteValueLength(for: .withoutResponse))
        aoRegistrar("canais: " + achei.values.map { "\($0.uuid.uuidString)/\($0.properties.rawValue)" }.sorted().joined(separator: " ") + ", \(maximo) por vez")
        for (u, canal) in [(cLer, k.ler), (cComando, k.comando), (cAtividade, k.atividade), (cEnvio, k.envio)] {
            guard let c = achei[u] else { continue }
            canal.maximo = min(maximo, 509)
            canal.escrever = { [weak self] b in self?.escrever(c, b) }
        }
        k.registro = { [weak self] in self?.aoRegistrar($0) }
        k.progresso = { [weak self] in self?.andamento = $0 }
        k.aoAbrir = { [weak self] in 
            guard let s = self, let c = s.conversa else { return }
            s.fase = "pronta"
            if s.testador.ativo { s.testador.abriu(c.receita) } else { c.seApresentar(); s.tocarFila() }
        }
        k.aoNegar = { [weak self] motivo in
            guard let s = self else { return }
            if motivo == "chave" {
                s.chaveRecusada = true; s.fase = "chave"
                s.erro = "a pulseira não aceitou a chave"
                s.aoRegistrar("a chave não confere")
                s.limpar()
                if let p = s.aparelho { s.central?.cancelPeripheralConnection(p) }
            } else { s.aoRegistrar("não entrou: \(motivo)"); s.largar(motivo) }
        }
        let avisos = achei.values.filter { !$0.properties.isDisjoint(with: [.notify, .indicate]) }
        faltamAvisos = Set(avisos.map { $0.uuid })
        guard !avisos.isEmpty else { return largar("canais sem aviso") }
        for c in avisos { p.setNotifyValue(true, for: c) }
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let e = error { aoRegistrar("canal \(c.uuid.uuidString): \(e.localizedDescription)") }
        guard faltamAvisos.remove(c.uuid) != nil, faltamAvisos.isEmpty else { return }
        UserDefaults.standard.set(p.identifier.uuidString, forKey: guardado)
        conversa?.comecar()
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let k = conversa, let v = c.value, !v.isEmpty else { return }
        let b = Bytes(v)
        switch c.uuid {
        case cLer: k.ler.recebeu(b)
        case cComando: k.comando.recebeu(b)
        case cAtividade: k.atividade.recebeu(b)
        case cEnvio: k.envio.recebeu(b)
        default: break
        }
    }

    // ---- escrita na ordem, no ritmo que o iPhone aguenta ----
    private func escrever(_ c: CBCharacteristic, _ b: Bytes) { fila.append((c, Data(b))); escoar() }
    private func escoar() {
        guard let p = aparelho, p.state == .connected else { return }
        var feitos = 0
        while feitos < fila.count, !esperandoEscrita {
            let (c, d) = fila[feitos]
            if c.properties.contains(.writeWithoutResponse) {
                guard p.canSendWriteWithoutResponse else { break }
                p.writeValue(d, for: c, type: .withoutResponse)
            } else {
                esperandoEscrita = true
                p.writeValue(d, for: c, type: .withResponse)
            }
            feitos += 1
        }
        if feitos > 0 { fila.removeFirst(feitos) }
    }
    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) { escoar() }
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if let e = error { aoRegistrar("escrita no canal \(c.uuid.uuidString): \(e.localizedDescription)") }
        esperandoEscrita = false
        escoar()
    }
}
