import UIKit

/// Camada que só segura os botões: onde não há botão, o toque passa para a foto que está atrás.
final class Vazada: UIView {
    override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? {
        let v = super.hitTest(p, with: e)
        return v === self ? nil : v
    }
}

/// RETRATO — cópia da tela de uma foto no app Fotos (medida no iPhone 16 Pro).
final class TelaFoto: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var fechou: (() -> Void)?
    var compartilhar: ((UIView) -> Void)?
    var telefone: (() -> Void)?         // segurar o compartilhar: WhatsApp pelo número
    var barra: ((Bool, Bool) -> Void)?  // esconder, letras escuras
    var podeCompartilhar = false
    private let rolagem = UIScrollView()
    let foto = UIImageView()
    private let cor = UIView()
    private let chrome = Vazada()
    private let titulo = UILabel(), hora = UILabel()
    private let tira = UIView()
    private let cortar = UIView()
    private var fixos = [(UIView, CGRect)]()
    private var botaoShare: UIButton?
    private(set) var limpa = false      // sem botões, fundo preto
    private(set) var arrastando = false
    /// iPhone deitado: a tela inteira gira e os botões vão para as pontas
    private var deitada: Bool { bounds.width > bounds.height }
    var ampliada: Bool { rolagem.zoomScale > 1.01 }
    private var k: CGFloat { min(bounds.width, bounds.height) / 402 }
    private var ky: CGFloat { bounds.height / 874 }
    private var escura: Bool { traitCollection.userInterfaceStyle == .dark }

    override init(frame: CGRect) {
        super.init(frame: frame)
        cor.backgroundColor = .systemBackground
        addSubview(cor)
        rolagem.delegate = self
        rolagem.showsVerticalScrollIndicator = false; rolagem.showsHorizontalScrollIndicator = false
        rolagem.contentInsetAdjustmentBehavior = .never
        rolagem.minimumZoomScale = 1; rolagem.maximumZoomScale = 6
        rolagem.decelerationRate = .fast; rolagem.clipsToBounds = false
        addSubview(rolagem)
        foto.contentMode = .scaleAspectFill; foto.clipsToBounds = true
        rolagem.addSubview(foto)
        addSubview(chrome)
        montar()
        let dois = UITapGestureRecognizer(target: self, action: #selector(doisToques)); dois.numberOfTapsRequired = 2
        let um = UITapGestureRecognizer(target: self, action: #selector(umToque)); um.require(toFail: dois)
        rolagem.addGestureRecognizer(dois); rolagem.addGestureRecognizer(um)
        let p = UIPanGestureRecognizer(target: self, action: #selector(descer)); p.delegate = self
        rolagem.addGestureRecognizer(p)
        p.maximumNumberOfTouches = 1
        rolagem.isScrollEnabled = false   // só passeia pela foto quando está ampliada
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: desenho
    private func vidro(_ w: CGFloat, _ h: CGFloat) -> UIVisualEffectView {
        let v: UIVisualEffectView
        if #available(iOS 26.0, *) {
            v = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            v.cornerConfiguration = .capsule()
        } else {
            v = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
            v.layer.cornerRadius = h / 2; v.clipsToBounds = true
            v.layer.borderWidth = 0.5; v.layer.borderColor = UIColor(white: 0.5, alpha: 0.3).cgColor
        }
        v.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        return v
    }
    private func por(_ v: UIView, _ cx: CGFloat, _ cy: CGFloat) { chrome.addSubview(v); fixos.append((v, CGRect(x: cx, y: cy, width: v.bounds.width, height: v.bounds.height))) }
    private func botao(_ n: String, _ t: CGFloat, _ peso: UIImage.SymbolWeight = .regular, _ r: CGRect) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: n, withConfiguration: UIImage.SymbolConfiguration(pointSize: t, weight: peso)), for: .normal)
        b.tintColor = .label; b.frame = r
        return b
    }
    private func montar() {
        let v = vidro(45, 45), bv = botao("chevron.left", 19, .medium, CGRect(x: 0, y: 0, width: 44, height: 45))
        bv.addTarget(self, action: #selector(voltar), for: .touchUpInside); v.contentView.addSubview(bv); por(v, 38, 84)
        let t = vidro(160.5, 54.7)
        titulo.font = .systemFont(ofSize: 17, weight: .semibold); hora.font = .systemFont(ofSize: 12.5, weight: .medium)
        for l in [titulo, hora] { l.textAlignment = .center; l.textColor = .label; t.contentView.addSubview(l) }
        titulo.frame = CGRect(x: 6, y: 8.5, width: 148.5, height: 21); hora.frame = CGRect(x: 6, y: 31, width: 148.5, height: 16)
        por(t, 200.8, 84)
        let m = vidro(45, 45); m.contentView.addSubview(botao("ellipsis", 19, .bold, CGRect(x: 0, y: 0, width: 45, height: 45))); por(m, 363.6, 84)
        let c = vidro(48.6, 48.6), bs = botao("square.and.arrow.up", 21, .regular, CGRect(x: 0, y: -1.5, width: 48.6, height: 48.6))
        bs.addTarget(self, action: #selector(share), for: .touchUpInside); botaoShare = bs
        let seg = UILongPressGestureRecognizer(target: self, action: #selector(segurouShare)); seg.minimumPressDuration = 0.45
        bs.addGestureRecognizer(seg)
        c.contentView.addSubview(bs); por(c, 52, 822)
        let g = vidro(180, 48.6)
        for (n, x) in [("heart", 29.5), ("info.circle", 89.6), ("slider.horizontal.3", 149.8)] as [(String, CGFloat)] {
            g.contentView.addSubview(botao(n, 21, .regular, CGRect(x: x - 26, y: 0, width: 52, height: 48.6)))
        }
        por(g, 201, 822)
        let l = vidro(48.6, 48.6); l.contentView.addSubview(botao("trash", 20, .regular, CGRect(x: 0, y: 0, width: 48.6, height: 48.6))); por(l, 349.7, 822)
        tira.bounds = CGRect(x: 0, y: 0, width: 402, height: 30); tira.clipsToBounds = true; por(tira, 201, 764)
        // botãozinho de cortar, que aparece com zoom
        cortar.backgroundColor = UIColor(white: 0.25, alpha: 0.75); cortar.layer.cornerRadius = 13; cortar.alpha = 0
        cortar.bounds = CGRect(x: 0, y: 0, width: 66, height: 26); cortar.isUserInteractionEnabled = false
        let ci = UIImageView(image: UIImage(systemName: "crop", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)))
        ci.tintColor = .white; ci.center = CGPoint(x: 33, y: 13); cortar.addSubview(ci); addSubview(cortar)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if arrastando { return }
        cor.frame = bounds; chrome.frame = bounds
        for (v, r) in fixos {
            v.transform = .identity; v.bounds.size = r.size
            v.center = deitada ? noDeitado(r) : CGPoint(x: r.minX * k, y: r.minY * ky)
            v.transform = CGAffineTransform(scaleX: k, y: k)
        }
        tira.isHidden = deitada
        cortar.center = deitada ? CGPoint(x: bounds.width - 100 * k, y: 26 * k) : CGPoint(x: 324 * k, y: 32 * ky)
        if rolagem.frame != bounds { rolagem.frame = bounds; encaixar() }
    }
    /// Mesmos botões, nas pontas da tela deitada (longe da câmera de cima).
    private func noDeitado(_ r: CGRect) -> CGPoint {
        let x: CGFloat = r.minX < 100 ? 90 * k : (r.minX > 300 ? bounds.width - 90 * k : bounds.midX)
        return CGPoint(x: x, y: r.minY < 437 ? 40 * k : bounds.height - 44 * k)
    }
    private func encaixar() {
        rolagem.zoomScale = 1; rolagem.isScrollEnabled = false
        let s = foto.image?.size ?? CGSize(width: 3, height: 4)
        let f = min(bounds.width / max(1, s.width), bounds.height / max(1, s.height))
        let t = CGSize(width: s.width * f, height: s.height * f)
        foto.frame = CGRect(origin: .zero, size: t); rolagem.contentSize = t
        centrar()
        rolagem.contentOffset = CGPoint(x: -rolagem.contentInset.left, y: -rolagem.contentInset.top)
    }
    private func centrar() {
        let c = rolagem.contentSize
        rolagem.contentInset = UIEdgeInsets(top: max(0, (bounds.height - c.height) / 2), left: max(0, (bounds.width - c.width) / 2),
                                            bottom: max(0, (bounds.height - c.height) / 2), right: max(0, (bounds.width - c.width) / 2))
    }
    func esconderFoto(_ v: Bool) { foto.isHidden = v }
    var lugarDaFoto: CGRect { rolagem.convert(foto.frame, to: self) }

    func mostrar(_ im: UIImage, quando: Date) {
        foto.image = im
        let cal = Calendar.current, f = DateFormatter(); f.locale = Locale(identifier: "pt_BR")
        f.dateFormat = "d 'de' MMMM"
        titulo.text = cal.isDateInToday(quando) ? "Hoje" : (cal.isDateInYesterday(quando) ? "Ontem" : f.string(from: quando))
        f.dateFormat = "HH:mm"; hora.text = f.string(from: quando)
        sujar(false); encaixar()
    }
    private(set) var ultimas = [UIImage]()
    /// Miniaturas de verdade; a foto aberta é a última, no meio da tela.
    func tirinha(_ antigas: [UIImage], _ esta: UIImage?) {
        ultimas = antigas
        tira.subviews.forEach { $0.removeFromSuperview() }
        func p(_ im: UIImage, _ x: CGFloat, _ w: CGFloat) {
            let v = UIImageView(image: im); v.contentMode = .scaleAspectFill; v.clipsToBounds = true; v.layer.cornerRadius = 2.5
            v.frame = CGRect(x: x, y: 0, width: w, height: 30); tira.addSubview(v)
        }
        if let e = esta { p(e, 186, 30) }
        var x: CGFloat = 186 - 13 - 20
        for im in antigas { if x < -20 { break }; p(im, x, 20); x -= 23 }
    }
    func trocar(_ im: UIImage, mini: UIImage?, devagar: Bool) {
        if devagar {
            UIView.transition(with: foto, duration: 1.1, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.foto.image = im }
        } else {
            rolagem.setZoomScale(1, animated: false); foto.image = im; encaixar(); sujar(false)
        }
        tirinha(ultimas, mini)
    }

    // MARK: botões some/aparece
    private func sujar(_ v: Bool, _ dur: TimeInterval = 0) {
        limpa = v
        acertarBarra()
        let f = { self.chrome.alpha = v ? 0 : 1; self.cor.backgroundColor = v ? .black : .systemBackground }
        if dur > 0 { UIView.animate(withDuration: dur, delay: 0, options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState], animations: f) } else { f() }
        if !v { mostrarCortar(false) }
    }
    func acertarBarra() { barra?(limpa || deitada, !limpa && !escura) }
    private func mostrarCortar(_ v: Bool) {
        let a: CGFloat = v ? 1 : 0
        if cortar.alpha != a { UIView.animate(withDuration: 0.2) { self.cortar.alpha = a } }
    }
    @objc private func umToque() { if rolagem.zoomScale <= 1.01 { sujar(!limpa, 0.2) } }
    @objc private func doisToques(_ g: UITapGestureRecognizer) {
        if rolagem.zoomScale > 1.05 { rolagem.setZoomScale(1, animated: true); return }
        let p = g.location(in: foto), z = max(2.4, bounds.height / max(1, foto.bounds.height))
        let t = CGSize(width: bounds.width / z, height: bounds.height / z)
        rolagem.zoom(to: CGRect(x: p.x - t.width / 2, y: p.y - t.height / 2, width: t.width, height: t.height), animated: true)
        if !limpa { sujar(true, 0.13) }
    }
    @objc private func voltar() { fechou?() }
    @objc private func share() { if podeCompartilhar, let b = botaoShare { compartilhar?(b) } }
    @objc private func segurouShare(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, podeCompartilhar else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        telefone?()
    }

    // MARK: zoom
    func viewForZooming(in s: UIScrollView) -> UIView? { foto }
    func scrollViewWillBeginZooming(_ s: UIScrollView, with v: UIView?) { rolagem.isScrollEnabled = true; if !limpa { sujar(true, 0.13) } }
    func scrollViewDidZoom(_ s: UIScrollView) { centrar(); mostrarCortar(s.zoomScale > 1.35) }
    func scrollViewDidEndZooming(_ s: UIScrollView, with v: UIView?, atScale e: CGFloat) {
        rolagem.isScrollEnabled = e > 1.01
        if e <= 1.01 { sujar(false, 0.2) }
    }

    // MARK: arrastar para baixo = descartar e voltar para a câmera
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let p = g as? UIPanGestureRecognizer, p.view === rolagem, p !== rolagem.panGestureRecognizer else { return true }
        let v = p.velocity(in: self)
        return rolagem.zoomScale <= 1.01 && v.y > 0 && v.y > abs(v.x)
    }
    var descendo: ((CGFloat) -> Void)?   // 0 = no lugar, 1 = quase saindo
    @objc private func descer(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self), a = min(1, max(0, t.y / 260))
        switch g.state {
        case .began: arrastando = true; barra?(true, false)
        case .changed:
            let s = 1 - 0.3 * a
            rolagem.transform = CGAffineTransform(translationX: t.x, y: t.y).scaledBy(x: s, y: s)
            cor.alpha = 1 - a; chrome.alpha = limpa ? 0 : max(0, 1 - a * 3); descendo?(a)
        case .ended, .cancelled:
            if g.state == .ended, t.y > 90 || g.velocity(in: self).y > 700 { fechou?() }
            else {
                UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: []) {
                    self.rolagem.transform = .identity; self.cor.alpha = 1; self.chrome.alpha = self.limpa ? 0 : 1
                } completion: { _ in self.arrastando = false; self.acertarBarra() }
            }
        default: break
        }
    }

    // MARK: entrar e sair pela miniatura da câmera
    /// Garante que o fim acontece uma vez só, mesmo se o iPhone atrasar o aviso da animação.
    private func umaVez(_ prazo: TimeInterval, _ f: @escaping () -> Void) -> () -> Void {
        var foi = false
        let g = { if !foi { foi = true; f() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + prazo, execute: g)
        return g
    }
    func entrar(de r: CGRect, _ fim: @escaping () -> Void) {
        layoutIfNeeded()
        let alvo = lugarDaFoto
        let v = UIImageView(image: foto.image); v.contentMode = .scaleAspectFill; v.clipsToBounds = true
        v.frame = r; v.layer.cornerRadius = r.width / 2
        addSubview(v)
        foto.isHidden = true; cor.alpha = 0; chrome.alpha = 0
        let acabou = umaVez(0.6) { self.foto.isHidden = false; v.removeFromSuperview(); fim() }
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0.3, options: [.curveEaseOut]) {
            v.frame = alvo; v.layer.cornerRadius = 0
        } completion: { _ in acabou() }
        UIView.animate(withDuration: 0.22, delay: 0.06, options: []) { self.cor.alpha = 1; self.chrome.alpha = 1 }
    }
    func sair(para r: CGRect, _ fim: @escaping () -> Void) {
        let v = UIImageView(image: foto.image); v.contentMode = .scaleAspectFill; v.clipsToBounds = true
        v.frame = lugarDaFoto; addSubview(v)
        foto.isHidden = true
        let acabou = umaVez(0.5) { v.removeFromSuperview(); self.foto.isHidden = false; self.rolagem.transform = .identity; self.arrastando = false; fim() }
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.95, initialSpringVelocity: 0.2, options: []) {
            v.frame = r; v.layer.cornerRadius = r.width / 2
        } completion: { _ in acabou() }
        UIView.animate(withDuration: 0.2) { self.cor.alpha = 0; self.chrome.alpha = 0; self.cortar.alpha = 0 }
    }
}
