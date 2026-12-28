import Foundation
#if canImport(MLKit)
import MLKit
#endif

/* Leitor de escrita à mão do Google (ML Kit Digital Ink) para o Post-It.
   Diferente do leitor da Apple (que lê uma IMAGEM), este lê os TRAÇOS da caneta, na ordem em que foram feitos.
   Roda no próprio iPhone; só o modelo de português (~20 MB) é baixado uma vez.
   Se a biblioteca não entrou na montagem, tudo aqui responde "indisponível" e o app usa só o leitor da Apple. */
final class TintaGoogle {
    static let shared = TintaGoogle()

    #if canImport(MLKit)
    private var modelo: DigitalInkRecognitionModel?
    private var leitor: DigitalInkRecognizer?
    private var baixando = false
    private var observadores: [NSObjectProtocol] = []

    private init() {
        let id = DigitalInkRecognitionModelIdentifier(forLanguageTag: "pt-BR") ?? DigitalInkRecognitionModelIdentifier(forLanguageTag: "pt")
        if let id = id { modelo = DigitalInkRecognitionModel(modelIdentifier: id) }
        let nc = NotificationCenter.default
        observadores.append(nc.addObserver(forName: .mlkitModelDownloadDidSucceed, object: nil, queue: .main) { [weak self] _ in
            self?.baixando = false; self?.criarLeitor()
        })
        observadores.append(nc.addObserver(forName: .mlkitModelDownloadDidFail, object: nil, queue: .main) { [weak self] _ in
            self?.baixando = false
        })
    }

    /// "pronto", "baixando", "sem modelo" ou "indisponivel"
    var estado: String {
        guard let m = modelo else { return "indisponivel" }
        if leitor != nil { return "pronto" }
        if ModelManager.modelManager().isModelDownloaded(m) { criarLeitor(); return leitor != nil ? "pronto" : "sem modelo" }
        return baixando ? "baixando" : "sem modelo"
    }

    /// chamado ao abrir o app: se o modelo ainda não está no iPhone, baixa (uma vez só)
    func preparar() {
        guard let m = modelo else { return }
        if ModelManager.modelManager().isModelDownloaded(m) { criarLeitor(); return }
        if baixando { return }
        baixando = true
        let cond = ModelDownloadConditions(allowsCellularAccess: true, allowsBackgroundDownloading: true)
        _ = ModelManager.modelManager().download(m, conditions: cond)
    }

    private func criarLeitor() {
        guard leitor == nil, let m = modelo, ModelManager.modelManager().isModelDownloaded(m) else { return }
        leitor = DigitalInkRecognizer.digitalInkRecognizer(options: DigitalInkRecognizerOptions(model: m))
    }

    /// grupos: cada grupo é uma lista de traços; cada traço é uma lista de [x, y] (ou [x, y, t]).
    /// Responde, para cada grupo, os palpites do Google em ordem (o mais provável primeiro).
    func ler(_ grupos: [[[[Double]]]], _ fim: @escaping ([[String]]?) -> Void) {
        DispatchQueue.main.async {
            if self.leitor == nil { self.criarLeitor() }
            guard let leitor = self.leitor else { fim(nil); return }
            var saida = Array(repeating: [String](), count: grupos.count)
            let grupo = DispatchGroup()
            for (k, tracos) in grupos.enumerated() {
                var tempo = 0   // o Post-It não manda o horário de cada ponto: cria um relógio crescente (10 ms por ponto)
                let strokes: [Stroke] = tracos.compactMap { t in
                    let pts = t.compactMap { p -> StrokePoint? in
                        guard p.count >= 2 else { return nil }
                        tempo = p.count >= 3 ? max(tempo + 1, Int(p[2])) : tempo + 10
                        return StrokePoint(x: Float(p[0]), y: Float(p[1]), t: tempo)
                    }
                    tempo += 120   // levantou a caneta
                    return pts.isEmpty ? nil : Stroke(points: pts)
                }
                if strokes.isEmpty { continue }
                grupo.enter()
                leitor.recognize(ink: Ink(strokes: strokes)) { res, _ in
                    saida[k] = (res?.candidates ?? []).prefix(8).map { $0.text }
                    grupo.leave()
                }
            }
            grupo.notify(queue: .main) { fim(saida) }
        }
    }
    #else
    private init() {}
    var estado: String { "indisponivel" }
    func preparar() {}
    func ler(_ grupos: [[[[Double]]]], _ fim: @escaping ([[String]]?) -> Void) { fim(nil) }
    #endif
}
