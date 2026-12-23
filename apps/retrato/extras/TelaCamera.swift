import UIKit
import AVFoundation

/// RETRATO — cópia da tela da Câmera (medida no iPhone 16 Pro, 402 x 874 pontos) por cima da câmera de verdade.
/// O segredo: polegar na fileira do zoom -> a carta aparece fraquinha e segue o dedo -> um segundo dedo gira e muda o tamanho
/// -> tirou os dedos em cima da imagem: marca o lugar e bate a foto. Soltou na parte preta: cancela.
final class TelaCamera: UIView {
    struct Carta { var centro: CGPoint; var largura: CGFloat; var angulo: CGFloat; var girou: Bool }   // frações da imagem (0 a 1)
    let motor: Motor
    var soltou: ((Carta) -> Void)?
    var bateu: (() -> Void)?
    var abrirMini: (() -> Void)?

    let imagem = UIView()               // área 3:4
    let quadro = UIImageView()          // no simulador, no lugar da câmera
    private let sombra = UIView()       // imagem começa escura
    private let controles = UIView()
    private let fantasma = UIImageView()
    private var botoesZoom = [UIButton]()
    private let fileira = UIView()
    private let flash = UIButton(type: .custom)
    private let disparo = UIButton(type: .custom)
    private let miolo = UIView()
    let mini = UIButton(type: .custom)
    private let foco = UIView()
    private let toques = Toques()
    private var k: CGFloat { bounds.width / 402 }
    private var ky: CGFloat { bounds.height / 874 }
    private var primeiraVez = true

    init(_ m: Motor) {
        motor = m
        super.init(frame: .zero)
        backgroundColor = .black
        imagem.clipsToBounds = true; imagem.backgroundColor = .black
        addSubview(imagem)
        quadro.contentMode = .scaleAspectFill
        imagem.addSubview(quadro)
        imagem.layer.addSublayer(m.camada)
        sombra.backgroundColor = .black
        imagem.addSubview(sombra)
        fantasma.contentMode = .scaleAspectFit; fantasma.isHidden = true
        imagem.addSubview(fantasma)
        foco.layer.borderColor = UIColor.systemYellow.cgColor; foco.layer.borderWidth = 1; foco.alpha = 0
        imagem.addSubview(foco)
        controles.isUserInteractionEnabled = true
        addSubview(controles)
        toques.dono = self; toques.isMultipleTouchEnabled = true
        controles.addSubview(toques)
        fileira.isUserInteractionEnabled = false
        controles.addSubview(fileira)
        montar()
        m.aoAparecer = { [weak self] in self?.apareceu() }
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: desenho
    private func simb(_ nomes: [String], _ t: CGFloat, _ peso: UIImage.SymbolWeight = .regular) -> UIImage? {
        for n in nomes { if let i = UIImage(systemName: n, withConfiguration: UIImage.SymbolConfiguration(pointSize: t, weight: peso)) { return i } }
        return nil
    }
    private var fixos = [(UIView, CGRect)]()
    private func por(_ v: UIView, _ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        controles.addSubview(v); fixos.append((v, CGRect(x: cx, y: cy, width: w, height: h)))
    }
    private func redondo(_ im: UIImage?) -> UIButton {
        let b = UIButton(type: .custom)
        b.backgroundColor = UIColor(white: 0.115, alpha: 1); b.tintColor = .white
        b.setImage(im, for: .normal); b.adjustsImageWhenHighlighted = false
        return b
    }
    private func montar() {
        flash.tintColor = .white
        flash.addTarget(self, action: #selector(trocarFlash), for: .touchUpInside)
        por(flash, 203, 90, 60, 44)
        por(redondo(simb(["f.cursive"], 17)), 58, 719.7, 48, 48)
        let grade = redondo(nil)
        for i in 0..<6 {
            let p = UIView(frame: CGRect(x: 15.3 + CGFloat(i % 3) * 6.7, y: 18.4 + CGFloat(i / 3) * 6.7, width: 4.6, height: 4.6))
            p.backgroundColor = .white; p.layer.cornerRadius = 2.3; p.isUserInteractionEnabled = false
            grade.addSubview(p)
        }
        por(grade, 344, 719.7, 48, 48)
        disparo.backgroundColor = UIColor(white: 0.13, alpha: 1)
        disparo.layer.borderWidth = 1; disparo.layer.borderColor = UIColor(white: 0.3, alpha: 1).cgColor
        miolo.backgroundColor = .white; miolo.isUserInteractionEnabled = false
        disparo.addSubview(miolo)
        disparo.addTarget(self, action: #selector(apertou), for: .touchDown)
        disparo.addTarget(self, action: #selector(largou), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        disparo.addTarget(self, action: #selector(disparar), for: .touchUpInside)
        por(disparo, 201, 719.7, 80, 80)
        mini.backgroundColor = UIColor(white: 0.115, alpha: 1); mini.clipsToBounds = true
        mini.imageView?.contentMode = .scaleAspectFill; mini.contentHorizontalAlignment = .fill; mini.contentVerticalAlignment = .fill
        mini.adjustsImageWhenHighlighted = false
        mini.addTarget(self, action: #selector(tocouMini), for: .touchUpInside)
        por(mini, 58, 815.7, 48, 48)
        let modos = UIView(); modos.backgroundColor = UIColor(white: 0.075, alpha: 1); modos.clipsToBounds = true
        let sel = UIView(); sel.backgroundColor = UIColor(white: 0.115, alpha: 1)
        sel.layer.borderWidth = 0.8; sel.layer.borderColor = UIColor(white: 0.33, alpha: 1).cgColor
        sel.frame = CGRect(x: 66.7, y: 3.2, width: 86, height: 41); sel.layer.cornerRadius = 20.5
        modos.addSubview(sel)
        for (t, x, cor) in [("VÍDEO", 28.5, UIColor.white), ("FOTO", 109.7, UIColor(red: 1, green: 0.84, blue: 0.04, alpha: 1)), ("SIRI", 180.5, UIColor.white)] as [(String, CGFloat, UIColor)] {
            let l = UILabel(); l.text = t; l.textColor = cor; l.font = .systemFont(ofSize: 17, weight: .medium); l.sizeToFit()
            l.center = CGPoint(x: x, y: 23.8); modos.addSubview(l)
        }
        let mas = CAGradientLayer(); mas.frame = CGRect(x: 0, y: 0, width: 220, height: 47.5)
        mas.startPoint = CGPoint(x: 0, y: 0.5); mas.endPoint = CGPoint(x: 1, y: 0.5)
        let some = UIColor(white: 0, alpha: 0.35).cgColor, cheio = UIColor.black.cgColor
        mas.colors = [some, cheio, cheio, some]; mas.locations = [0, 0.2, 0.82, 0.96]
        let texto = modos.subviews; let cam = UIView(frame: mas.frame); texto.forEach { cam.addSubview($0) }
        cam.layer.mask = mas; modos.addSubview(cam)
        por(modos, 201, 815.7, 220, 47.5)
        let vira = redondo(simb(["arrow.trianglehead.2.clockwise.rotate.90", "arrow.triangle.2.circlepath"], 19))
        vira.addTarget(self, action: #selector(virar), for: .touchUpInside)
        por(vira, 344, 815.7, 48, 48)
        desenharFlash()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        controles.frame = bounds
        let a = bounds.width * 4 / 3
        let topo = 128 * ky + (536 * ky - a) / 2
        imagem.frame = CGRect(x: 0, y: topo, width: bounds.width, height: a)
        quadro.frame = imagem.bounds; sombra.frame = imagem.bounds
        CATransaction.begin(); CATransaction.setDisableActions(true); motor.camada.frame = imagem.bounds; CATransaction.commit()
        for (v, r) in fixos {
            v.transform = .identity
            v.bounds = CGRect(x: 0, y: 0, width: r.width, height: r.height)
            v.center = CGPoint(x: r.minX * k, y: r.minY * ky)
            v.transform = CGAffineTransform(scaleX: k, y: k)
            v.layer.cornerRadius = r.height / 2
        }
        miolo.frame = CGRect(x: 6, y: 6, width: 68, height: 68); miolo.layer.cornerRadius = 34
        toques.frame = CGRect(x: 0, y: imagem.frame.minY, width: bounds.width, height: imagem.frame.height + 4)
        zooms()
    }

    // MARK: zoom
    private var niveisAgora = [CGFloat]()
    private func zooms() {
        let n: [CGFloat] = motor.aparelho == nil ? [0.5, 1, 2, 5] : (motor.frontal ? [1] : motor.niveis)
        fileira.frame = CGRect(x: 0, y: 604.5 * ky, width: bounds.width, height: 42 * k)
        if n != niveisAgora {
            niveisAgora = n
            botoesZoom.forEach { $0.removeFromSuperview() }
            botoesZoom = n.map { _ in
                let b = UIButton(type: .custom); b.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
                b.titleLabel?.shadowOffset = .zero; fileira.addSubview(b); return b
            }
        }
        let i1 = n.firstIndex(of: 1) ?? 0
        for (i, b) in botoesZoom.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: 42 * k, height: 42 * k)
            b.center = CGPoint(x: (201 + CGFloat(i - i1) * 43) * k, y: 21 * k)
            b.layer.cornerRadius = 21 * k
        }
        marcarZoom(motor.zoom)
    }
    private func marcarZoom(_ z: CGFloat) {
        guard !botoesZoom.isEmpty else { return }
        var ativo = 0
        for (i, n) in niveisAgora.enumerated() where z >= n - 0.02 { ativo = i }
        let f = NumberFormatter(); f.locale = Locale(identifier: "pt_BR"); f.maximumFractionDigits = 1
        for (i, b) in botoesZoom.enumerated() {
            let on = i == ativo, v = on ? z : niveisAgora[i]
            let t = f.string(from: NSNumber(value: Double((v * 10).rounded() / 10))) ?? ""
            b.setTitle(on ? t + "×" : t, for: .normal)
            b.setTitleColor(on ? UIColor(red: 1, green: 0.84, blue: 0.04, alpha: 1) : .white, for: .normal)
            b.backgroundColor = on ? UIColor(white: 0.2, alpha: 0.7) : .clear
        }
    }
    func tocouZoom(_ x: CGFloat) {
        var melhor = 0, dist = CGFloat.infinity
        for (i, b) in botoesZoom.enumerated() { let d = abs(b.center.x - x); if d < dist { dist = d; melhor = i } }
        guard dist < 26 * k, melhor < niveisAgora.count else { return }
        let z = niveisAgora[melhor]
        motor.zoom(z, suave: true); marcarZoom(z)
        UISelectionFeedbackGenerator().selectionChanged()
    }
    func naFileira(_ p: CGPoint) -> Bool {   // p na área de toques
        let y = p.y + toques.frame.minY
        return y > fileira.frame.minY - 10 * k && abs(p.x - bounds.midX) < 145 * k
    }

    // MARK: aparecer
    func vaiAbrir(_ carta: UIImage?) {
        fantasma.image = carta; fantasma.isHidden = true
        zooms(); setNeedsLayout()
        sombra.layer.removeAllAnimations(); sombra.alpha = 1
        controles.alpha = primeiraVez ? 0 : 1   // 1ª vez: tela toda preta; depois os botões já vêm junto
        #if targetEnvironment(simulator)
        DispatchQueue.main.asyncAfter(deadline: .now() + (primeiraVez ? 0.65 : 0.22)) { self.apareceu() }
        #endif
    }
    private func apareceu() {
        zooms()
        primeiraVez = false
        controles.alpha = 1
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) { self.sombra.alpha = 0 }
    }
    func semPermissao() { controles.alpha = 1; primeiraVez = false }
    func carta(_ c: UIImage?) { fantasma.image = c }
    func piscar() {
        sombra.layer.removeAllAnimations(); sombra.alpha = 1
        UIView.animate(withDuration: 0.14, delay: 0.05, options: []) { self.sombra.alpha = 0 }
    }
    func miniatura(_ im: UIImage?) { mini.setImage(im, for: .normal) }

    // MARK: botões
    @objc private func apertou() { UIView.animate(withDuration: 0.1) { self.miolo.transform = CGAffineTransform(scaleX: 0.88, y: 0.88) } }
    @objc private func largou() { UIView.animate(withDuration: 0.15) { self.miolo.transform = .identity } }
    @objc private func disparar() { bateu?() }
    @objc private func tocouMini() { abrirMini?() }
    @objc private func trocarFlash() { motor.flash = motor.flash == .auto ? .off : .auto; desenharFlash() }
    private func desenharFlash() {
        flash.setImage(simb(motor.flash == .auto ? ["bolt.badge.automatic.fill", "bolt.badge.a.fill", "bolt.fill"] : ["bolt.slash.fill"], 19), for: .normal)
    }
    @objc private func virar() {
        UIView.animate(withDuration: 0.15) { self.sombra.alpha = 1 }
        motor.virar { [weak self] in
            self?.zooms()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { UIView.animate(withDuration: 0.2) { self?.sombra.alpha = 0 } }
        }
    }
    func focar(_ p: CGPoint) {
        motor.focar(p)
        foco.layer.removeAllAnimations()
        foco.bounds = CGRect(x: 0, y: 0, width: 78 * k, height: 78 * k); foco.center = p
        foco.transform = CGAffineTransform(scaleX: 1.4, y: 1.4); foco.alpha = 1
        UIView.animate(withDuration: 0.25) { self.foco.transform = .identity }
        UIView.animate(withDuration: 0.3, delay: 1.2, options: []) { self.foco.alpha = 0 }
    }
    func zoomPinca(_ z: CGFloat) {
        let lo = niveisAgora.first ?? 1, v = min(15, max(lo, z))
        motor.zoom(v, suave: false); marcarZoom(v)
    }

    // MARK: fantasma
    func fantasma(_ c: Carta?) {
        guard let c = c, let im = fantasma.image else { fantasma.isHidden = true; return }
        let W = imagem.bounds.width, H = imagem.bounds.height, w = c.largura * W
        fantasma.isHidden = false
        fantasma.alpha = Arquivo.num("fantasma")
        fantasma.transform = .identity
        fantasma.bounds = CGRect(x: 0, y: 0, width: w, height: w * im.size.height / max(1, im.size.width))
        fantasma.center = CGPoint(x: c.centro.x * W, y: c.centro.y * H)
        fantasma.transform = CGAffineTransform(rotationAngle: c.angulo)
    }
    /// Apaga devagarzinho, como no app que ele usava.
    func apagarFantasma() {
        UIView.animate(withDuration: 0.12, animations: { self.fantasma.alpha = 0 }) { _ in self.fantasma.isHidden = true }
    }
    var proporcao: CGFloat { (fantasma.image.map { $0.size.height / max(1, $0.size.width) } ?? 1.4) }
}

/// Área de toques: fileira do zoom (o segredo), foco e pinça do zoom.
final class Toques: UIView {
    weak var dono: TelaCamera?
    private var modo = ""             // "" | espera | carta | zoom | foco | fim
    private var dedo1: UITouch?, dedo2: UITouch?
    private var inicio = CGPoint.zero, quando: TimeInterval = 0
    private var c = TelaCamera.Carta(centro: .zero, largura: 0.2, angulo: 0, girou: false)
    private var folga = CGVector.zero
    private var dist0: CGFloat = 1, ang0: CGFloat = 0, larg0: CGFloat = 0.2, giro0: CGFloat = 0, z0: CGFloat = 1
    private var historia = [(TimeInterval, TelaCamera.Carta, CGPoint)]()
    private var espera: Timer?
    private var zoomSoltou = false

    private func fr(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / bounds.width, y: p.y / (dono?.imagem.bounds.height ?? bounds.height)) }
    private func par() -> (CGFloat, CGFloat)? {
        guard let a = dedo1?.location(in: self), let b = dedo2?.location(in: self) else { return nil }
        return (max(20, hypot(b.x - a.x, b.y - a.y)), atan2(b.y - a.y, b.x - a.x))
    }

    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) {
        for t in ts {
            let p = t.location(in: self)
            if dedo1 == nil {
                dedo1 = t; inicio = p; quando = t.timestamp; historia.removeAll()
                if dono?.naFileira(p) == true {
                    modo = "espera"
                    espera?.invalidate()
                    espera = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: false) { [weak self] _ in self?.mostrar() }
                } else { modo = "foco" }
            } else if dedo2 == nil {
                dedo2 = t
                if modo == "espera" { mostrar() }
                guard let (d, a) = par() else { continue }
                dist0 = d; ang0 = a; larg0 = c.largura; giro0 = c.angulo
                if modo == "foco" { modo = "zoom"; z0 = dono?.motor.zoom ?? 1 }
            }
        }
    }
    /// A carta aparece logo acima do polegar (para o dedo não tapar).
    private func mostrar() {
        espera?.invalidate()
        guard modo == "espera", let d = dono, let t = dedo1 else { return }
        modo = "carta"
        let larg = Arquivo.sim("lembrar") ? Arquivo.num("ultimo") : Arquivo.num("tamanho")
        let p = t.location(in: self)
        c = TelaCamera.Carta(centro: .zero, largura: min(0.8, max(0.08, larg)), angulo: 0, girou: false)
        folga = CGVector(dx: 0, dy: -(c.largura * bounds.width * d.proporcao / 2 + 26))
        c.centro = fr(CGPoint(x: p.x + folga.dx, y: p.y + folga.dy))
        d.fantasma(c)
        UISelectionFeedbackGenerator().selectionChanged()
    }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) {
        guard let d = dono else { return }
        if modo == "espera", let p = dedo1?.location(in: self), hypot(p.x - inicio.x, p.y - inicio.y) > 9 { mostrar() }
        if modo == "zoom", let (dd, _) = par() { d.zoomPinca(z0 * dd / dist0); return }
        guard modo == "carta", let t = dedo1 else { return }
        let p = t.location(in: self)
        if let (dd, a) = par() {
            c.largura = min(0.9, max(0.06, larg0 * dd / dist0))
            var g = a - ang0; while g > .pi { g -= 2 * .pi }; while g < -.pi { g += 2 * .pi }
            let novo = giro0 + g
            if c.girou || abs(novo) > 0.05 { c.girou = true; c.angulo = novo }
        }
        c.centro = fr(CGPoint(x: p.x + folga.dx, y: p.y + folga.dy))
        d.fantasma(c)
        historia.append((t.timestamp, c, p)); if historia.count > 40 { historia.removeFirst() }
    }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) { acabou(ts, false) }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { acabou(ts, true) }

    private func acabou(_ ts: Set<UITouch>, _ cancelou: Bool) {
        guard let d = dono else { return }
        if cancelou { limpar(); d.fantasma(nil); return }
        for t in ts {
            if t === dedo2 {
                dedo2 = nil
                voltarUmPouco(t.timestamp)   // tira o tranco do dedo saindo
            } else if t === dedo1 {
                if modo == "carta", let outro = dedo2 {
                    // o polegar saiu antes: o outro dedo passa a segurar, sem a carta pular
                    voltarUmPouco(t.timestamp)
                    let p = outro.location(in: self)
                    folga = CGVector(dx: c.centro.x * bounds.width - p.x, dy: c.centro.y * d.imagem.bounds.height - p.y)
                    dedo1 = outro; dedo2 = nil
                } else {
                    let p = t.location(in: self), parado = hypot(p.x - inicio.x, p.y - inicio.y) < 9
                    let m = modo
                    if m == "carta" { voltarUmPouco(t.timestamp) }
                    let carta = c, andou = hypot(p.x - inicio.x, p.y - inicio.y)
                    let resta = dedo2
                    limpar()
                    if m == "espera" { d.tocouZoom(p.x) }
                    else if m == "foco", parado { d.focar(p) }
                    else if m == "carta" {
                        // fora da imagem ou quase sem sair do lugar: cancela
                        let dentro = p.y < d.imagem.bounds.height - 4 && p.y > 0
                        if dentro, andou > 34 || carta.girou {
                            Arquivo.por("ultimo", Double(carta.largura))
                            d.soltou?(carta)
                        } else { d.apagarFantasma() }
                    }
                    if resta != nil { modo = "fim"; dedo1 = resta }
                }
            }
        }
    }
    private func voltarUmPouco(_ agora: TimeInterval) {
        if let h = historia.last(where: { agora - $0.0 > 0.05 }), let u = historia.last, agora - h.0 < 0.2,
           hypot(u.2.x - h.2.x, u.2.y - h.2.y) < 14 { c = h.1; dono?.fantasma(c) }
        historia.removeAll()
    }
    private func limpar() { espera?.invalidate(); espera = nil; modo = ""; dedo1 = nil; dedo2 = nil; historia.removeAll() }
}
