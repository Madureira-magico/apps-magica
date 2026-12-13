import SwiftUI
import WatchKit

// "Tempo extra" da Apple (sessão estendida, tipo fisioterapia: até 1 hora, sem mexer nos anéis):
// com ela o app continua rodando com o braço abaixado (recebe Post-It, Wiki, Inject e paint.land)
// e não sai da tela se cobrir o relógio.
//  - Modo show: sempre ligado; renova a cada olhada (pulso levantado); batidinha aos 55 min sem olhar
//  - Modo econômico: ligado enquanto tem coisa acontecendo; 20 min sem chegar nada, deixa dormir
// A sessão só pode COMEÇAR com o app na frente (pulso levantado).

@MainActor
final class Acordado: NSObject, ObservableObject {
    @Published var modo: String = UserDefaults.standard.string(forKey: "modoAcordado") ?? "show" {
        didSet { UserDefaults.standard.set(modo, forKey: "modoAcordado"); ajustar() }
    }
    private var sessao: WKExtendedRuntimeSession? = nil
    private var comecou = Date.distantPast        // quando a sessão atual começou
    private var ultimaOlhada = Date()
    private var ultimaChegada = Date()            // última coisa que chegou (econômico)
    private var renovar = false
    private var avisou = false
    private var ativoAgora = false
    private var vigia: Task<Void, Never>? = nil

    var show: Bool { modo == "show" }
    private var rodando: Bool { sessao?.state == .running || sessao?.state == .notStarted }

    func iniciar() {
        guard vigia == nil else { return }
        vigia = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                self?.conferir()
            }
        }
    }

    /// o app veio para a frente (pulso levantado / tocou): começa ou renova
    func olhou() {
        ativoAgora = true
        ultimaOlhada = Date()
        avisou = false
        ultimaChegada = Date()            // olhar também conta: no econômico, acorda e fica acordado de novo
        if rodando {
            // renova: a sessão vale 1 hora a partir de quando começou; troca por uma nova se já passou um tempo
            if Date().timeIntervalSince(comecou) > 15 * 60 { renovar = true; sessao?.invalidate() }
        } else {
            comecar()
        }
    }

    func saiu() { ativoAgora = false }

    /// chegou alguma coisa (palavra, cor, Post-It): conta para o econômico
    func chegou() { ultimaChegada = Date() }

    private func comecar() {
        guard ativoAgora else { return }
        let s = WKExtendedRuntimeSession()
        s.delegate = self
        sessao = s
        comecou = Date()
        s.start()
    }

    private func ajustar() {
        if ativoAgora && !rodando { comecar() }
    }

    private func conferir() {
        guard rodando else { return }
        if show {
            // 55 min sem olhar: uma batidinha leve para lembrar (olhando, renova)
            if !avisou && Date().timeIntervalSince(comecou) > 55 * 60 && Date().timeIntervalSince(ultimaOlhada) > 50 * 60 {
                avisou = true
                WKInterfaceDevice.current().play(.click)
            }
        } else if Date().timeIntervalSince(ultimaChegada) > 20 * 60 && !ativoAgora {
            renovar = false
            sessao?.invalidate()          // econômico: 20 min sem nada, volta a dormir como antes
        }
    }

    fileprivate func terminou(_ s: WKExtendedRuntimeSession) {
        guard s === sessao else { return }
        sessao = nil
        if renovar { renovar = false; comecar() }
    }
}

extension Acordado: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                            error: Error?) {
        Task { @MainActor in self.terminou(extendedRuntimeSession) }
    }
}
