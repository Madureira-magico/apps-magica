import UIKit

/// RETRATO — a janela do app falso crescendo do ícone e encolhendo de volta, medida quadro a quadro
/// numa gravação do iPhone (iOS 26). Cada lado da janela anda no seu próprio ritmo (o de cima chega antes do de baixo),
/// a base fica mais estreita que o topo no caminho, e o fim é devagar, sem quicar.
final class Janela: UIView {
    let dentro = UIView()            // o app falso, sempre no tamanho da tela
    private let recorte = UIView()   // a moldura que cresce (cantos redondos)
    private let capaIcone = UIView()
    private let desenhoIcone = UIImageView()
    private let preto = UIView()
    private let fundo = UIView()
    private let borrado = UIVisualEffectView(effect: nil)
    private let escuro = UIView()
    private var borrador: UIViewPropertyAnimator?
    private var relogio: CADisplayLink?
    private var passo: ((CFTimeInterval) -> Bool)?
    private var t0: CFTimeInterval = 0
    private(set) var andando = false
    var icone = CGRect(x: 300, y: 600, width: 64, height: 64)
    private var atual = CGRect.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        escuro.backgroundColor = .black; escuro.alpha = 0
        recorte.clipsToBounds = true
        recorte.layer.cornerCurve = .continuous
        recorte.layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        recorte.backgroundColor = .black
        capaIcone.backgroundColor = UIColor(white: 0.72, alpha: 1)
        capaIcone.isUserInteractionEnabled = false
        preto.backgroundColor = .black; preto.alpha = 0
        for v in [fundo, borrado, escuro] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }
        addSubview(recorte)
        recorte.addSubview(dentro); recorte.addSubview(capaIcone)
        capaIcone.addSubview(desenhoIcone); capaIcone.addSubview(preto)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Prepara com a foto da tela de ícones e o desenho do ícone.
    func preparar(fundo f: UIView?, icone ic: UIImage?) {
        fundo.transform = .identity
        fundo.subviews.forEach { $0.removeFromSuperview() }
        if let f = f { f.frame = bounds; fundo.addSubview(f) }
        desenhoIcone.image = ic
        for v in [fundo, borrado, escuro] as [UIView] { v.frame = bounds }
        dentro.frame = bounds
    }

    private func fundoBorrado(_ v: CGFloat) {
        if borrador == nil {
            borrado.effect = nil
            let a = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak self] in self?.borrado.effect = UIBlurEffect(style: .regular) }
            a.pausesOnCompletion = true
            borrador = a
        }
        borrador?.fractionComplete = min(0.6, max(0, v * 0.6))
        escuro.alpha = 0.42 * v
        let k = 1 - 0.06 * v
        fundo.transform = CGAffineTransform(scaleX: k, y: k)
    }

    /// Desenha a janela com esta moldura. ponta: o quanto a base é mais estreita que o topo (0 a 0,2).
    private func por(_ r: CGRect, ponta: CGFloat, aberto: CGFloat) {
        atual = r
        let W = bounds.width, s = max(0.01, r.width / W), alt = max(1, r.height / s)
        let raioIcone = 0.2237 * icone.width / s
        let raio = aberto > 0.995 ? 0 : raioIcone * pow(1 - aberto, 1.5) + 55 * min(1, aberto * 1.4)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        recorte.layer.transform = CATransform3DIdentity
        recorte.bounds = CGRect(x: 0, y: 0, width: W, height: alt)
        recorte.layer.position = CGPoint(x: r.midX, y: r.minY)
        recorte.layer.cornerRadius = min(raio, min(W, alt) / 2)
        dentro.frame = CGRect(x: 0, y: 0, width: W, height: bounds.height)
        capaIcone.frame = CGRect(x: 0, y: 0, width: W, height: max(alt, W))
        desenhoIcone.frame = CGRect(x: 0, y: 0, width: W, height: W)
        preto.frame = capaIcone.bounds
        // trapézio: a largura diminui de cima para baixo
        let k = 1 - max(0, min(0.3, ponta)), b = (1 / k - 1) / alt
        var t = CATransform3DIdentity
        t.m11 = s
        t.m22 = r.height * (1 + b * alt) / alt
        t.m24 = b
        recorte.layer.transform = t
        CATransaction.commit()
    }

    /// 1 no começo e 0 no fim, sem quicar (mola amortecida na medida).
    private func resto(_ t: CFTimeInterval, _ w: Double) -> CGFloat { t <= 0 ? 1 : CGFloat((1 + w * t) * exp(-w * t)) }

    private func andar(_ f: @escaping (CFTimeInterval) -> Bool) {
        relogio?.invalidate()
        passo = f; t0 = 0; andando = true
        let r = CADisplayLink(target: self, selector: #selector(quadro))
        if #available(iOS 15.0, *) { r.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120) }
        r.add(to: .main, forMode: .common)
        relogio = r
    }
    @objc private func quadro(_ r: CADisplayLink) {
        if t0 == 0 { t0 = r.timestamp }
        if passo?(r.targetTimestamp - t0) != true { parar() }
    }
    private func parar() { relogio?.invalidate(); relogio = nil; passo = nil; andando = false }

    private func inteira() {
        por(bounds, ponta: 0, aberto: 1)
        capaIcone.isHidden = true
    }

    /// Já aberta, sem animação (vindo do atalho no ícone do iPhone).
    func abrirDireto() { parar(); fundoBorrado(1); inteira() }

    func abrir(_ fim: @escaping () -> Void) {
        let I = icone, B = bounds
        capaIcone.isHidden = false; capaIcone.alpha = 1; preto.alpha = 0
        por(I, ponta: 0, aberto: 0); fundoBorrado(0)
        andar { [weak self] t in
            guard let s = self else { return false }
            // ritmos medidos: esquerda/direita, topo e base
            let l = s.resto(t, 26), d = s.resto(t, 23), c = s.resto(t, 22), b = s.resto(t, 17)
            let r = CGRect(x: B.minX + (I.minX - B.minX) * l, y: B.minY + (I.minY - B.minY) * c,
                           width: 0, height: 0)
            let dir = B.maxX + (I.maxX - B.maxX) * d, bai = B.maxY + (I.maxY - B.maxY) * b
            let ponta = 0.22 * c / (c + 0.2) * CGFloat(min(1, t / 0.035)) * min(1, c / 0.04)
            let aberto = 1 - max(l, d)
            s.por(CGRect(x: r.minX, y: r.minY, width: dir - r.minX, height: bai - r.minY), ponta: ponta, aberto: aberto)
            s.preto.alpha = min(1, max(0, (aberto - 0.12) / 0.22))
            s.capaIcone.alpha = 1 - min(1, max(0, (aberto - 0.34) / 0.12))
            s.fundoBorrado(min(1, aberto * 1.5))
            if t > 0.46 { s.inteira(); fim(); return false }
            return true
        }
    }

    /// Dedo puxando a janela para cima, antes de soltar.
    func puxar(_ dx: CGFloat, _ dy: CGFloat) {
        let B = bounds, k = 1 - min(0.5, max(0, -dy) / B.height * 0.9)
        let w = B.width * k, h = B.height * k
        por(CGRect(x: B.midX - w / 2 + dx * 0.6, y: B.maxY - h + min(0, dy) * 0.35, width: w, height: h), ponta: 0, aberto: 0.9 * k)
        fundoBorrado(1)
    }
    func devolver() {
        let de = atual, B = bounds
        andar { [weak self] t in
            guard let s = self else { return false }
            let e = s.resto(t, 22)
            func m(_ a: CGFloat, _ b: CGFloat) -> CGFloat { b + (a - b) * e }
            s.por(CGRect(x: m(de.minX, B.minX), y: m(de.minY, B.minY), width: m(de.width, B.width), height: m(de.height, B.height)), ponta: 0, aberto: 0.99)
            if t > 0.4 { s.inteira(); return false }
            return true
        }
    }

    func fechar(_ fim: @escaping () -> Void) {
        let de = atual == .zero ? bounds : atual, I = icone
        capaIcone.isHidden = false; capaIcone.alpha = 0; preto.alpha = 0
        fundoBorrado(1)
        andar { [weak self] t in
            guard let s = self else { return false }
            let h = s.resto(t, 22), c = s.resto(t, 19), b = s.resto(t, 24)
            let esq = I.minX + (de.minX - I.minX) * h, dir = I.maxX + (de.maxX - I.maxX) * h
            let top = I.minY + (de.minY - I.minY) * c, bai = I.maxY + (de.maxY - I.maxY) * b
            let ponta = 0.2 * CGFloat(min(1, t / 0.06)) * min(1, h / 0.12)
            s.por(CGRect(x: esq, y: top, width: dir - esq, height: max(bai - top, 10)), ponta: ponta, aberto: h)
            s.capaIcone.alpha = min(1, max(0, (0.36 - h) / 0.2))
            s.fundoBorrado(min(1, max(0, h * 3)))
            if t > 0.5 { fim(); return false }
            return true
        }
    }
}
