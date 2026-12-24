import UIKit
import AVFoundation
import CoreMotion

/// RETRATO — a câmera de verdade (lentes do iPhone) por trás da tela falsa.
final class Motor: NSObject, AVCapturePhotoCaptureDelegate {
    let sessao = AVCaptureSession()
    let camada = AVCaptureVideoPreviewLayer()
    private let saida = AVCapturePhotoOutput()
    private let fila = DispatchQueue(label: "retrato.camera")
    private var pronta = false
    private(set) var aparelho: AVCaptureDevice?
    private(set) var frontal = false
    private(set) var base: CGFloat = 1        // fator do sistema que corresponde a "1x"
    private(set) var niveis: [CGFloat] = [1]  // botões do zoom: 0,5 1 2 5
    var flash: AVCaptureDevice.FlashMode = .auto
    private var obs: NSKeyValueObservation?
    private var entregar: ((Data?) -> Void)?
    var aoAparecer: (() -> Void)?

    override init() {
        super.init()
        camada.session = sessao
        camada.videoGravity = .resizeAspectFill
        obs = camada.observe(\.isPreviewing, options: [.new]) { [weak self] c, _ in
            if c.isPreviewing { DispatchQueue.main.async { self?.aoAparecer?() } }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(interrompeu), name: .AVCaptureSessionInterruptionEnded, object: sessao)
    }

    static func escolher(_ frontal: Bool) -> AVCaptureDevice? {
        let tipos: [AVCaptureDevice.DeviceType] = frontal ? [.builtInTrueDepthCamera, .builtInWideAngleCamera]
            : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        for t in tipos { if let d = AVCaptureDevice.default(t, for: .video, position: frontal ? .front : .back) { return d } }
        return nil
    }

    private func montar(_ f: Bool) {
        guard let d = Motor.escolher(f), let e = try? AVCaptureDeviceInput(device: d) else { return }
        sessao.beginConfiguration()
        sessao.inputs.forEach { sessao.removeInput($0) }
        sessao.sessionPreset = .photo
        if sessao.canAddInput(e) { sessao.addInput(e) }
        if !sessao.outputs.contains(saida), sessao.canAddOutput(saida) { sessao.addOutput(saida) }
        saida.maxPhotoQualityPrioritization = .quality
        if #available(iOS 17.0, *) {
            if saida.isZeroShutterLagSupported { saida.isZeroShutterLagEnabled = true }
            if saida.isResponsiveCaptureSupported { saida.isResponsiveCaptureEnabled = true }
        }
        sessao.commitConfiguration()
        aparelho = d; frontal = f; pronta = true
        // com a ultra-angular junto, o fator 1 do sistema é o "0,5x"
        let trocas = d.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
        let temUltra = d.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
        base = temUltra ? (trocas.first ?? 2) : 1
        var n: [CGFloat] = temUltra ? [0.5, 1] : [1]
        if !f { n.append(2) }
        if let tele = trocas.last, trocas.count > (temUltra ? 1 : 0), tele / base > 2.1 { n.append((tele / base).rounded()) }
        niveis = n
        if (try? d.lockForConfiguration()) != nil {
            d.videoZoomFactor = min(max(base, d.minAvailableVideoZoomFactor), d.maxAvailableVideoZoomFactor)
            d.isSubjectAreaChangeMonitoringEnabled = true
            d.unlockForConfiguration()
        }
    }

    func ligar(_ depois: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { return DispatchQueue.main.async { depois(false) } }
            self.fila.async {
                if !self.pronta { self.montar(false) }
                if self.pronta && !self.sessao.isRunning { self.sessao.startRunning() }
                DispatchQueue.main.async { depois(self.pronta) }
            }
        }
    }
    func desligar() { fila.async { if self.sessao.isRunning { self.sessao.stopRunning() } } }
    @objc private func interrompeu() { fila.async { if self.pronta && !self.sessao.isRunning { self.sessao.startRunning() } } }

    func virar(_ depois: @escaping () -> Void) {
        fila.async { self.montar(!self.frontal); DispatchQueue.main.async(execute: depois) }
    }

    var zoom: CGFloat { (aparelho?.videoZoomFactor ?? base) / base }
    func zoom(_ z: CGFloat, suave: Bool) {
        fila.async {
            guard let d = self.aparelho, (try? d.lockForConfiguration()) != nil else { return }
            let f = min(max(z * self.base, d.minAvailableVideoZoomFactor), min(d.maxAvailableVideoZoomFactor, self.base * 15))
            if suave { d.ramp(toVideoZoomFactor: f, withRate: 24) } else { d.cancelVideoZoomRamp(); d.videoZoomFactor = f }
            d.unlockForConfiguration()
        }
    }

    func focar(_ p: CGPoint) {
        let q = camada.captureDevicePointConverted(fromLayerPoint: p)
        fila.async {
            guard let d = self.aparelho, (try? d.lockForConfiguration()) != nil else { return }
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = q; if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus } }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = q; if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } }
            d.unlockForConfiguration()
        }
    }

    /// lado: 0 em pé, 1 / -1 deitado (Giro.swift). A foto já sai na horizontal.
    func bater(lado: Int, _ fim: @escaping (Data?) -> Void) {
        entregar = fim
        fila.async {
            guard self.sessao.isRunning, let con = self.saida.connection(with: .video) else {
                return DispatchQueue.main.async { self.entregar?(nil); self.entregar = nil }
            }
            // a frontal enxerga espelhado: o giro é para o outro lado
            let l = self.frontal ? -lado : lado
            if #available(iOS 17.0, *) {
                let g: CGFloat = l == 0 ? 90 : (l == 1 ? 0 : 180)
                if con.isVideoRotationAngleSupported(g) { con.videoRotationAngle = g }
            } else if con.isVideoOrientationSupported { con.videoOrientation = lado == 0 ? .portrait : (lado == 1 ? .landscapeRight : .landscapeLeft) }
            let s = AVCapturePhotoSettings()
            s.photoQualityPrioritization = .balanced
            if self.saida.supportedFlashModes.contains(self.flash) { s.flashMode = self.flash }
            self.saida.capturePhoto(with: s, delegate: self)
        }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let d = error == nil ? photo.fileDataRepresentation() : nil
        DispatchQueue.main.async { self.entregar?(d); self.entregar = nil }
    }
}

/// Sente a posição do iPhone: virado para baixo (só quando está vigiando) e em pé / deitado (sempre que a câmera está aberta).
final class Virada {
    private let m = CMMotionManager()
    private var vigiando = false
    var mudou: ((Double) -> Void)?              // gravidade no eixo da tela: 1 = virada para baixo, -1 = para cima
    var inclinou: ((Double, Double) -> Void)?   // gravidade no plano da tela
    func sensor(_ sim: Bool) {
        guard sim else { vigiando = false; m.stopDeviceMotionUpdates(); return }
        guard m.isDeviceMotionAvailable, !m.isDeviceMotionActive else { return }
        m.deviceMotionUpdateInterval = 1 / 40
        m.startDeviceMotionUpdates(to: .main) { [weak self] d, _ in
            guard let s = self, let g = d?.gravity else { return }
            s.inclinou?(g.x, g.y)
            if s.vigiando { s.mudou?(g.z) }
        }
    }
    func ligar() { vigiando = true }
    func desligar() { vigiando = false }
}
