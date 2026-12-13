import SwiftUI
import CoreBluetooth
import WatchKit

// Post-It da Iarvel (Pad Mini) direto no relógio, pelo Bluetooth do próprio relógio.
//  - sempre ligado: o relógio guarda o Post-It conhecido e deixa um "pedido de conexão" esperando;
//    quando o Post-It acorda (mexeu nele / encostou a caneta), conecta sozinho
//  - ao vivo: os traços aparecem enquanto escrevem (pulso levantado)
//  - 3 s sem a caneta: fica a versão limpa (sem círculo e sem riscos soltos), no maior tamanho que cabe
//  - escrita fixa até a caneta escrever de novo DE VERDADE (um sinal solto não apaga)
// Protocolo (o mesmo do Mosaic): serviço 58570001, escreve na 58570002, os pontos chegam pela 58570003.

let POSTIT_AMARELO = Color(red: 1.0, green: 0.89, blue: 0.36)   // amarelo Post-It

struct PontoPI { var x: Double; var y: Double }
typealias TracoPI = [PontoPI]

@MainActor
final class PostIt: NSObject, ObservableObject {
    @Published private(set) var tracos: [TracoPI] = []     // tudo o que foi escrito (ao vivo), como veio do Post-It
    @Published private(set) var limpos: [TracoPI] = []     // depois da pausa: só a escrita (sem círculo e riscos)
    @Published private(set) var limpo = false               // true = já passou a pausa (versão limpa)
    var pausa: Double = 3                                   // segundos sem a caneta até a versão limpa (menu)
    private(set) var papel = CaixaPI(x0: 0, y0: 0, x1: 1, y1: 1)   // tamanho do papel (aprende com o que já foi escrito)
    @Published private(set) var ligado = false              // conectado ao Post-It
    @Published private(set) var toques = 0                  // aumenta a cada toque novo da caneta
    var aoTocar: (@MainActor () -> Void)? = nil                        // avisa a Conexão (bolinha amarela, última chegada)

    private var central: CBCentralManager!
    private var pad: CBPeripheral? = nil
    private var escrita: CBCharacteristic? = nil
    private var tipo: UInt8 = 0x1B
    private var brutos: [TracoPI] = []                      // tudo o que foi escrito desde o último zero
    private var atual: TracoPI? = nil
    private var ultimoPonto = Date.distantPast
    private var novo: TracoPI? = nil                        // escrita nova começando por cima da fixa
    private var ultimoPacote: [UInt8] = []
    private var procurando = false
    private var espera: Task<Void, Never>? = nil
    private var busca: Task<Void, Never>? = nil

    private let SVC = CBUUID(string: "58570001-B5A3-F393-E0A9-E50E24DCCA9E")
    private let WR = CBUUID(string: "58570002-B5A3-F393-E0A9-E50E24DCCA9E")
    private let NT = CBUUID(string: "58570003-B5A3-F393-E0A9-E50E24DCCA9E")
    private let PROP = 1.7          // o Post-It mede a largura numa escala menor que a altura

    var temEscrita: Bool { !tracos.isEmpty }

    func iniciar() {
        guard central == nil else { return }
        if let t = UserDefaults.standard.object(forKey: "postitTipo") as? Int { tipo = UInt8(t & 0xff) }
        let d = UserDefaults.standard
        if d.double(forKey: "papelX1") > 0 {
            papel = CaixaPI(x0: d.double(forKey: "papelX0"), y0: d.double(forKey: "papelY0"),
                            x1: d.double(forKey: "papelX1"), y1: d.double(forKey: "papelY1"))
        } else { papel = CaixaPI(x0: .infinity, y0: .infinity, x1: -.infinity, y1: -.infinity) }
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: - conexão

    fileprivate func ficouPronto() {
        guard central.state == .poweredOn else { return }
        // 1) já conectado por outro app do relógio
        if let p = central.retrieveConnectedPeripherals(withServices: [SVC]).first { usar(p); return }
        // 2) o Post-It que já conhecemos: fica um pedido de conexão esperando (gasta quase nada)
        if let s = UserDefaults.standard.string(forKey: "postitID"), let id = UUID(uuidString: s),
           let p = central.retrievePeripherals(withIdentifiers: [id]).first { usar(p); return }
        // 3) ainda não conhece: procura de tempos em tempos (15 s procurando, 45 s descansando)
        procurar()
    }

    private func usar(_ p: CBPeripheral) {
        pad = p
        p.delegate = self
        UserDefaults.standard.set(p.identifier.uuidString, forKey: "postitID")
        central.connect(p, options: nil)
    }

    private func procurar() {
        guard busca == nil else { return }
        busca = Task { [weak self] in
            while let self = self, !Task.isCancelled, self.pad == nil {
                if self.central.state == .poweredOn {
                    self.procurando = true
                    self.central.scanForPeripherals(withServices: nil, options: nil)
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    if self.procurando { self.central.stopScan(); self.procurando = false }
                }
                if self.pad != nil { break }
                try? await Task.sleep(nanoseconds: 45_000_000_000)
            }
            self?.busca = nil
        }
    }

    fileprivate func achou(_ p: CBPeripheral, nome: String?, servicos: [CBUUID]) {
        guard pad == nil else { return }
        let n = (nome ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        guard n.hasPrefix("PAD") || servicos.contains(SVC) else { return }
        central.stopScan(); procurando = false
        busca?.cancel(); busca = nil
        usar(p)
    }

    fileprivate func conectou(_ p: CBPeripheral) {
        guard p == pad else { return }
        p.discoverServices([SVC])
    }

    fileprivate func caiu(_ p: CBPeripheral) {
        guard p == pad else { return }
        ligado = false
        escrita = nil
        if atual != nil { fimTraco() }
        central.connect(p, options: nil)          // fica esperando ele voltar
    }

    fileprivate func caracteristicas(_ p: CBPeripheral, _ cs: [CBCharacteristic]) {
        for c in cs {
            if c.uuid == WR { escrita = c }
            if c.uuid == NT { p.setNotifyValue(true, for: c) }
        }
        ligado = escrita != nil
        abrir()
    }

    /// manda o Post-It começar a mandar os pontos (duas vezes, como o app da Iarvel)
    private func abrir() {
        Task { [weak self] in
            self?.mandar([0x58, 0x57, self?.tipo ?? 0x1B, 0x51, 0, 0, 0, 0])
            try? await Task.sleep(nanoseconds: 250_000_000)
            self?.mandar([0x58, 0x57, self?.tipo ?? 0x1B, 0x51, 0, 0, 0, 0])
        }
    }

    private func mandar(_ b: [UInt8]) {
        guard let p = pad, let c = escrita, p.state == .connected else { return }
        let t: CBCharacteristicWriteType = c.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(Data(b), for: c, type: t)
    }

    // MARK: - pontos da caneta

    fileprivate func chegou(_ d: Data) {
        let b = [UInt8](d)
        guard b.count >= 5, b[0] == 0x58, b[1] == 0x57 else { return }
        if b[2] != tipo && b[2] != 0x05 {             // aprendeu o tipo do Post-It: abre de novo com o tipo certo
            tipo = b[2]
            UserDefaults.standard.set(Int(tipo), forKey: "postitTipo")
            abrir()
        }
        if b == ultimoPacote { return }               // pacote repetido
        ultimoPacote = b
        guard b[4] == 0x00, b.count >= 11 else { return }
        let n = Int(b[10])
        guard n > 0, n <= 40, b.count >= 11 + n * 5 else { return }
        let agora = Date()
        if atual != nil && agora.timeIntervalSince(ultimoPonto) > 0.35 { fimTraco() }
        var tocou = false
        for i in 0..<n {
            let o = 11 + i * 5
            let down = b[o] != 0
            let x = Double((Int(b[o + 1]) << 8) | Int(b[o + 2]))
            let y = Double((Int(b[o + 3]) << 8) | Int(b[o + 4]))
            if limpo {
                // escrita fixa na tela: só apaga quando começa uma escrita nova de verdade (caneta andando)
                if !down { novo = nil; continue }
                novo = (novo ?? []) + [PontoPI(x: x, y: y)]
                if let nv = novo, nv.count >= 4, let p0 = nv.first,
                   nv.contains(where: { hypot($0.x - p0.x, $0.y - p0.y) > 400 }) {
                    brutos = []; atual = nv; novo = nil; limpo = false; limpos = []
                    nv.forEach { aprenderPapel($0.x, $0.y) }
                    ultimoPonto = agora; tocou = true
                }
                continue
            }
            if down {
                if atual == nil { atual = [] }
                atual!.append(PontoPI(x: x, y: y))
                aprenderPapel(x, y)
                ultimoPonto = agora
                tocou = true
            } else if atual != nil { fimTraco() }
        }
        if tocou {
            tracos = brutos + (atual.map { [$0] } ?? [])
            toques += 1
            aoTocar?()
            esperarPausa()
        }
    }

    private func fimTraco() {
        if let a = atual, !a.isEmpty { brutos.append(a) }
        atual = nil
    }

    /// a área do papel vai crescendo com o que já foi escrito (para o zoom desligado mostrar o papel inteiro)
    private func aprenderPapel(_ x: Double, _ y: Double) {
        guard x < papel.x0 || x > papel.x1 || y < papel.y0 || y > papel.y1 else { return }
        papel = CaixaPI(x0: min(papel.x0, x), y0: min(papel.y0, y), x1: max(papel.x1, x), y1: max(papel.y1, y))
        let d = UserDefaults.standard
        d.set(papel.x0, forKey: "papelX0"); d.set(papel.y0, forKey: "papelY0")
        d.set(papel.x1, forKey: "papelX1"); d.set(papel.y1, forKey: "papelY1")
    }

    /// a pausa sem a caneta (menu): troca o ao vivo pela versão limpa
    private func esperarPausa() {
        espera?.cancel()
        let p = max(1, pausa)
        espera = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(p * 1_000_000_000))
            guard let self = self, !Task.isCancelled else { return }
            if Date().timeIntervalSince(self.ultimoPonto) < max(1, self.pausa) - 0.05 { self.esperarPausa(); return }
            self.fimTraco()
            self.limpos = escritaLimpa(self.brutos, prop: self.PROP)
            self.tracos = self.brutos
            self.limpo = true
        }
    }

    /// o que vai para a tela: com zoom, a versão limpa (depois da pausa) ou o ao vivo; sem zoom, sempre tudo como veio
    func tracosNaTela(zoom: Bool) -> [TracoPI] {
        if zoom && limpo { return limpos }
        return tracos.map { $0.map { PontoPI(x: $0.x * PROP, y: $0.y) } }
    }
    /// o papel inteiro, na mesma proporção (zoom desligado)
    var papelNaTela: CaixaPI? {
        guard papel.x1 > papel.x0, papel.y1 > papel.y0 else { return nil }
        return CaixaPI(x0: papel.x0 * PROP, y0: papel.y0, x1: papel.x1 * PROP, y1: papel.y1)
    }
}

// MARK: - Bluetooth (os avisos chegam na fila principal)

extension PostIt: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { self.ficouPronto() }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let nome = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let svs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        MainActor.assumeIsolated { self.achou(peripheral, nome: nome, servicos: svs) }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated { self.conectou(peripheral) }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { self.caiu(peripheral) }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { self.caiu(peripheral) }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let s = peripheral.services?.first(where: { $0.uuid == self.SVC }) else { return }
            peripheral.discoverCharacteristics([self.WR, self.NT], for: s)
        }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let cs = service.characteristics ?? []
        MainActor.assumeIsolated { self.caracteristicas(peripheral, cs) }
    }
    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let d = characteristic.value else { return }
        MainActor.assumeIsolated { self.chegou(d) }
    }
}

// MARK: - limpeza da escrita (a mesma do Mosaic): tira círculo, setas e riscos compridos

struct CaixaPI { var x0, y0, x1, y1: Double
    var w: Double { x1 - x0 }; var h: Double { y1 - y0 }
    var cx: Double { (x0 + x1) / 2 }; var cy: Double { (y0 + y1) / 2 }
}
func caixaPI(_ t: [PontoPI]) -> CaixaPI {
    var c = CaixaPI(x0: .infinity, y0: .infinity, x1: -.infinity, y1: -.infinity)
    for p in t { c.x0 = min(c.x0, p.x); c.x1 = max(c.x1, p.x); c.y0 = min(c.y0, p.y); c.y1 = max(c.y1, p.y) }
    return c
}
private func comprPI(_ t: TracoPI) -> Double {
    var L = 0.0
    for i in 1..<max(1, t.count) { L += hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y) }
    return L
}
private func medianaPI(_ a: [Double]) -> Double {
    if a.isEmpty { return 0 }
    let b = a.sorted(); return b[b.count / 2]
}
/// quantas vezes o risco muda de direção de verdade num eixo
private func viradasPI(_ t: TracoPI, _ lim: Double, _ eixoX: Bool) -> Int {
    var dir = 0, ext = 0.0, lo = Double.infinity, hi = -Double.infinity, n = 0
    for p in t {
        let v = eixoX ? p.x : p.y
        if dir == 0 {
            lo = min(lo, v); hi = max(hi, v)
            if v - lo > lim { dir = 1; ext = v } else if hi - v > lim { dir = -1; ext = v }
        } else if dir == 1 {
            if v > ext { ext = v } else if ext - v > lim { n += 1; dir = -1; ext = v }
        } else {
            if v < ext { ext = v } else if v - ext > lim { n += 1; dir = 1; ext = v }
        }
    }
    return n
}
/// quanto o risco gira "para o lado contrário" (arco e círculo giram só para um lado)
private func giroPI(_ t: TracoPI, _ d: Double) -> Double {
    guard let f = t.first else { return 0 }
    var r = [f]; var acc = 0.0
    for i in 1..<max(1, t.count) {
        acc += hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y)
        if acc >= d { r.append(t[i]); acc = 0 }
    }
    var pos = 0.0, neg = 0.0
    if r.count >= 3 {
        for i in 2..<r.count {
            let a1 = atan2(r[i - 1].y - r[i - 2].y, r[i - 1].x - r[i - 2].x)
            let a2 = atan2(r[i].y - r[i - 1].y, r[i].x - r[i - 1].x)
            var da = (a2 - a1) * 180 / .pi
            while da > 180 { da -= 360 }
            while da < -180 { da += 360 }
            if da > 4 { pos += da } else if da < -4 { neg -= da }
        }
    }
    return min(pos, neg)
}

/// devolve só a escrita (sem círculo nem riscos). Se tudo for "desenho" (ex.: só o círculo), devolve tudo.
func escritaLimpa(_ lista: [TracoPI], prop: Double) -> [TracoPI] {
    var tr = lista.filter { !$0.isEmpty }.map { $0.map { PontoPI(x: $0.x * prop, y: $0.y) } }
    if tr.isEmpty { return [] }
    // 0) círculo em volta da escrita: tira ANTES de medir as letras (senão, com a palavra emendada
    //    de 1 ou 2 riscos, o próprio círculo vira o "tamanho da letra" e não some)
    let cercos = acharCercos(tr)
    if !cercos.isEmpty {
        let resto = tr.enumerated().filter { !cercos.contains($0.offset) }.map { $0.element }
        if resto.isEmpty { return tr }                    // só o círculo: mostra o círculo (a checagem)
        let anelCaixas = cercos.map { caixaPI(tr[$0]) }
        tr = resto
        return limpar(tr, aneisExtra: anelCaixas)
    }
    return limpar(tr, aneisExtra: [])
}

/// risco que dá a volta em torno dos outros: pontos em anel, cobrindo quase todos os ângulos, com a escrita dentro
private func acharCercos(_ tr: [TracoPI]) -> Set<Int> {
    var fora = Set<Int>()
    guard tr.count >= 2 else { return fora }
    let bx = tr.map(caixaPI)
    for (i, t) in tr.enumerated() where t.count >= 12 {
        let b = bx[i], tam = max(b.w, b.h)
        guard b.w > 0, b.h > 0, comprPI(t) >= 2.0 * tam else { continue }
        let rx = b.w / 2, ry = b.h / 2
        let r: (PontoPI) -> Double = { hypot(($0.x - b.cx) / rx, ($0.y - b.cy) / ry) }
        let anel = Double(t.filter { let v = r($0); return v >= 0.55 && v <= 1.2 }.count) / Double(t.count)
        var setores = Set<Int>()
        for p in t {
            let a = atan2((p.y - b.cy) / ry, (p.x - b.cx) / rx)
            setores.insert(Int((a + .pi) / (2 * .pi) * 24) % 24)
        }
        guard anel >= 0.85, setores.count >= 20 else { continue }
        let outros = tr.indices.filter { $0 != i && !fora.contains($0) }
        let dentro = outros.filter { j in
            bx[j].cx > b.x0 && bx[j].cx < b.x1 && bx[j].cy > b.y0 && bx[j].cy < b.y1 &&
            Double(tr[j].filter { r($0) < 0.95 }.count) >= 0.8 * Double(tr[j].count)
        }
        guard !dentro.isEmpty, Double(dentro.count) >= 0.6 * Double(outros.count) else { continue }
        // a escrita de dentro tem tamanho de escrita (não é um pontinho dentro de uma letra O)
        let u = caixaPI(dentro.flatMap { tr[$0] })
        guard u.w >= b.w * 0.25 || u.h >= b.h * 0.25, u.w < b.w * 0.95, u.h < b.h * 0.95 else { continue }
        fora.insert(i)
    }
    return fora
}

private func limpar(_ entrada: [TracoPI], aneisExtra: [CaixaPI]) -> [TracoPI] {
    var tr = entrada
    // 1) letras grudadas: a caneta "pulou" para longe sem avisar que levantou → corta o traço ali
    var passos: [Double] = []
    for t in tr where t.count > 1 { for i in 1..<t.count { let d = hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y); if d > 0 { passos.append(d) } } }
    let passo = max(medianaPI(passos), 1)
    var alt0 = medianaPI(tr.map { caixaPI($0).h }.filter { $0 > 0 }); if alt0 <= 0 { alt0 = 1000 }
    let pulo = max(passo * 12, alt0 * 1.5)
    var cortados: [TracoPI] = []
    for t in tr {
        var cur: TracoPI = [t[0]]
        for i in 1..<max(1, t.count) {
            if hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y) > pulo { cortados.append(cur); cur = [t[i]] } else { cur.append(t[i]) }
        }
        cortados.append(cur)
    }
    tr = cortados
    // 2) altura da letra
    let bx = tr.map(caixaPI)
    let maiorH = bx.map { max($0.h, $0.w) }.max() ?? 1
    var ref = medianaPI(bx.map { $0.h }.filter { $0 > maiorH * 0.08 }); if ref <= 0 { ref = alt0 }
    // 3) o que não é letra: círculo/moldura em volta, risco comprido, seta, onda
    var deco = Set<Int>()
    for (i, t) in tr.enumerated() {
        let b = bx[i], L = comprPI(t)
        let corda = hypot(t[t.count - 1].x - t[0].x, t[t.count - 1].y - t[0].y), tam = max(b.w, b.h)
        if tam < ref * 2.4 { continue }
        let dentro = tr.indices.filter { j in j != i && bx[j].cx > b.x0 && bx[j].cx < b.x1 && bx[j].cy > b.y0 && bx[j].cy < b.y1 }.count
        let reto = L > 0 && corda / L > 0.85
        let volta = L > 0 && corda < 0.35 * tam && L > 2.2 * tam
        if (reto && corda > ref * 2.6) || (volta && Double(dentro) >= max(2, Double(tr.count - 1) * 0.5)) || (b.h > ref * 3.2 && dentro >= 2) {
            deco.insert(i); continue
        }
        if tam >= ref * 2.5 {
            let chato = min(b.w, b.h) < ref * 0.5
            if chato || (viradasPI(t, ref * 0.4, true) + viradasPI(t, ref * 0.4, false) <= 3 && giroPI(t, ref * 0.3) < 60) { deco.insert(i) }
        }
    }
    // ponta de seta feita separada
    for i in Array(deco) {
        let t = tr[i]; if max(bx[i].w, bx[i].h) < ref * 2.5 { continue }
        let pontas = [t[0], t[t.count - 1]]
        for (j, u) in tr.enumerated() where !deco.contains(j) && max(bx[j].w, bx[j].h) <= ref * 1.2 {
            if pontas.contains(where: { q in u.allSatisfy { hypot($0.x - q.x, $0.y - q.y) < ref * 0.9 } }) { deco.insert(j) }
        }
    }
    // pedaços que sobraram do círculo: riscos em cima da borda de um círculo descartado
    let aneis = deco.map { bx[$0] }.filter { $0.w > ref * 2 && $0.h > ref * 1.5 } + aneisExtra
    if !aneis.isEmpty {
        let A = CaixaPI(x0: aneis.map { $0.x0 }.min()!, y0: aneis.map { $0.y0 }.min()!, x1: aneis.map { $0.x1 }.max()!, y1: aneis.map { $0.y1 }.max()!)
        let rx = max(1, A.w / 2), ry = max(1, A.h / 2)
        let tol = min(0.14, ref * 0.35 / min(rx, ry))
        for (i, t) in tr.enumerated() where !deco.contains(i) {
            let naBorda = t.filter { abs(hypot(($0.x - A.cx) / rx, ($0.y - A.cy) / ry) - 1) < tol }.count
            if t.count >= 3 && Double(naBorda) >= Double(t.count) * 0.8 { deco.insert(i) }
        }
    }
    let todos = tr.enumerated().filter { !deco.contains($0.offset) }.map { $0.element }
    return todos.isEmpty ? tr : todos
}

// MARK: - tela da escrita

/// a escrita em branco no preto, no maior tamanho que cabe (deixando o alto livre para a bolinha)
struct TelaPostIt: View {
    let tracos: [TracoPI]
    let w: CGFloat, h: CGFloat
    var grossura: Int = 2              // 1 a 10, na escala da Iarvel (cada número ≈ 1,1 ponto)
    var papel: CaixaPI? = nil          // zoom desligado: o papel inteiro cabe na tela
    var body: some View {
        Canvas { g, _ in
            let pts = tracos.flatMap { $0 }
            guard !pts.isEmpty else { return }
            let b = papel ?? caixaPI(pts)
            let mx = w * 0.07, topo = h * 0.11, baixo = h * 0.05
            let aw = w - 2 * mx, ah = h - topo - baixo
            let k = min(aw / CGFloat(max(b.w, 1)), ah / CGFloat(max(b.h, 1)))
            let ox = mx + (aw - CGFloat(b.w) * k) / 2, oy = topo + (ah - CGFloat(b.h) * k) / 2
            let lw = CGFloat(max(1, min(10, grossura))) * 1.1
            let P: (PontoPI) -> CGPoint = { CGPoint(x: ox + CGFloat($0.x - b.x0) * k, y: oy + CGFloat($0.y - b.y0) * k) }
            for t in tracos {
                if t.count == 1 {
                    let c = P(t[0])
                    g.fill(Path(ellipseIn: CGRect(x: c.x - lw / 2, y: c.y - lw / 2, width: lw, height: lw)), with: .color(.white))
                    continue
                }
                var p = Path()
                p.move(to: P(t[0]))
                for q in t.dropFirst() { p.addLine(to: P(q)) }
                g.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: w, height: h)
    }
}
