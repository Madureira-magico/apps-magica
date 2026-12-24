import UIKit

/// RETRATO — folha de compartilhar igual à do app Fotos: a foto encolhe e pousa na fileira enquanto a folha sobe.
/// Em cima (miniatura, "1 Foto Selecionada", fileira de fotos) é desenhado aqui; embaixo é a folha de verdade do iPhone
/// (contatos, AirDrop, apps), então o que se toca nela é tudo original.
/// Medidas tiradas do vídeo do app Fotos (iOS 26), em pontos de uma tela de 402.
final class FolhaFotos: UIViewController {
    private let imagem: UIImage, antigas: [UIImage]
    private let real: UIActivityViewController
    private let caixa = UIView(), rolo = UIScrollView(), vizinhas = UIView()
    private let principal = UIImageView(), visto = UIImageView()
    private var k: CGFloat { view.bounds.width / 402 }
    /// largura da foto na fileira: em pé 185; deitada, mais larga na mesma altura
    private lazy var larg: CGFloat = { let a = imagem.size.width / max(1, imagem.size.height); return a > 0.7 && a < 0.8 ? 185 : min(330, max(139, 247 * a)) }()
    /// quanto do topo da folha verdadeira (nome do arquivo e X) fica escondido atrás da nossa parte de cima
    static var topoReal: CGFloat = 107
    /// a folha verdadeira não carregou: quem chamou abre a comum
    var falhou: (() -> Void)?

    init(_ im: UIImage, antigas: [UIImage], arquivo: URL) {
        imagem = im; self.antigas = antigas
        real = UIActivityViewController(activityItems: [arquivo], applicationActivities: nil)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        if let s = sheetPresentationController {
            // um fio abaixo do tamanho cheio: assim a tela de trás só escurece, sem encolher (como no Fotos)
            if #available(iOS 16.0, *) { s.detents = [.custom { $0.maximumDetentValue - 0.5 }] } else { s.detents = [.large()] }
            s.prefersGrabberVisible = false
        }
        real.completionWithItemsHandler = { [weak self] _, feito, _, _ in
            guard feito, let s = self, s.presentingViewController != nil else { return }
            s.presentingViewController?.dismiss(animated: true)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    private let cor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.11, alpha: 1) : UIColor(red: 242 / 255, green: 242 / 255, blue: 240 / 255, alpha: 1) }
    /// Botão da folha: quase da cor do fundo, só com um fio de borda (medido no original).
    private func placa(_ r: CGRect, borda: UIColor, _ forca: CGFloat) -> UIView {
        let v = UIView(frame: r)
        v.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.1) : UIColor(white: 1, alpha: forca) }
        v.layer.cornerRadius = r.height / 2; v.layer.borderWidth = 0.7; v.layer.borderColor = borda.cgColor
        return v
    }
    private func quadro(_ v: UIImageView, _ im: UIImage?, _ r: CGRect, _ canto: CGFloat) {
        v.image = im; v.frame = r; v.contentMode = .scaleAspectFill; v.clipsToBounds = true
        v.layer.cornerRadius = canto; v.layer.cornerCurve = .continuous
    }
    private func bolinha(_ marcada: Bool) -> UIImage {
        let t = CGSize(width: 24, height: 24)
        return UIGraphicsImageRenderer(size: t).image { c in
            let r = CGRect(x: 1.8, y: 1.8, width: 20.4, height: 20.4), p = UIBezierPath(ovalIn: r)
            if marcada { UIColor.systemBlue.setFill(); p.fill() }
            UIColor.white.setStroke(); p.lineWidth = 1.7; p.stroke()
            if marcada {
                let v = UIBezierPath(); v.move(to: CGPoint(x: 7.4, y: 12.4)); v.addLine(to: CGPoint(x: 10.7, y: 16)); v.addLine(to: CGPoint(x: 16.6, y: 8.2))
                v.lineWidth = 1.9; v.lineCapStyle = .round; v.lineJoinStyle = .round; v.stroke()
            }
        }
    }

    private let mini = UIImageView(), titulo = UILabel(), opcoes = UILabel(), seta = UIImageView(), fechar = UIButton(type: .system)
    private var pilula: UIView!, redondo: UIView!
    private var montada = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = cor
        // a folha de verdade
        caixa.clipsToBounds = true; view.addSubview(caixa)
        titulo.text = "1 Foto Selecionada"; titulo.font = .systemFont(ofSize: 17, weight: .semibold); titulo.textColor = .label
        titulo.adjustsFontSizeToFitWidth = true
        view.addSubview(titulo); view.addSubview(mini); mini.layer.shadowOpacity = 0
        rolo.showsHorizontalScrollIndicator = false; rolo.clipsToBounds = false; rolo.alwaysBounceHorizontal = true
        rolo.addSubview(vizinhas); rolo.addSubview(principal); principal.addSubview(visto); view.addSubview(rolo)
        fechar.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.5, weight: .medium)), for: .normal)
        fechar.tintColor = .label; fechar.addTarget(self, action: #selector(sair), for: .touchUpInside)
    }
    override func viewWillAppear(_ a: Bool) {
        super.viewWillAppear(a)
        if real.parent != nil { return }
        // só entra com a folha já no tamanho certo
        addChild(real); real.view.backgroundColor = .clear
        caixa.addSubview(real.view); view.setNeedsLayout(); view.layoutIfNeeded(); real.didMove(toParent: self)
    }
    @objc private func sair() { presentingViewController?.dismiss(animated: true) }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let k = self.k, W = view.bounds.width
        func q(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * k, y: y * k, width: w * k, height: h * k) }
        // contatos começam em 384,7 a partir do topo da folha
        let topo = 377 * k
        caixa.frame = CGRect(x: 0, y: topo, width: W, height: max(0, view.bounds.height - topo))
        if real.parent != nil { real.view.frame = CGRect(x: 0, y: -Self.topoReal, width: W, height: caixa.bounds.height + Self.topoReal) }
        if montada { return }
        montada = true
        quadro(mini, imagem, q(31.3, 31.3, 64, 64), 14 * k)
        titulo.frame = q(110.8, 32, 220, 22)
        let escuro = traitCollection.userInterfaceStyle == .dark
        pilula = placa(q(110.3, 65.6, 107, 40), borda: UIColor(white: 1, alpha: escuro ? 0.12 : 0.85), 0.2); view.addSubview(pilula)
        opcoes.text = "Opções"; opcoes.font = .systemFont(ofSize: 17 * k); opcoes.textColor = .label
        opcoes.frame = q(12.5, 9, 72, 22); pilula.addSubview(opcoes)
        seta.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13 * k, weight: .semibold))
        seta.tintColor = .secondaryLabel; seta.contentMode = .center; seta.frame = q(82, 10, 14, 20); pilula.addSubview(seta)
        redondo = placa(q(341.5, 15.5, 45, 45), borda: UIColor(white: escuro ? 1 : 0, alpha: escuro ? 0.12 : 0.2), 0.5)
        redondo.layer.shadowOpacity = 0.05; redondo.layer.shadowRadius = 6; redondo.layer.shadowOffset = CGSize(width: 0, height: 3); view.addSubview(redondo)
        fechar.frame = redondo.bounds; redondo.addSubview(fechar)
        titulo.font = .systemFont(ofSize: 17 * k, weight: .semibold)
        // fileira: a foto no meio, as anteriores à esquerda, nada à direita
        let w = 185 * k, wp = larg * k, h = 247 * k, vao = 8 * k, n = CGFloat(antigas.count), lado = (W - wp) / 2
        rolo.frame = CGRect(x: 0, y: 121.7 * k, width: W, height: h)
        rolo.contentSize = CGSize(width: n * (w + vao) + wp, height: h)
        rolo.contentInset = UIEdgeInsets(top: 0, left: n > 0 ? 16 * k : lado, bottom: 0, right: lado)
        rolo.contentOffset = CGPoint(x: n * (w + vao) - lado, y: 0)
        vizinhas.frame = CGRect(x: 0, y: 0, width: n * (w + vao), height: h)
        func marca(_ v: UIImageView, _ sim: Bool, _ w: CGFloat) { v.image = bolinha(sim); v.frame = CGRect(x: w - 33 * k, y: h - 33 * k, width: 24 * k, height: 24 * k) }
        for (i, im) in antigas.enumerated() {
            let v = UIImageView(); quadro(v, im, CGRect(x: (n - 1 - CGFloat(i)) * (w + vao), y: 0, width: w, height: h), 20 * k)
            let b = UIImageView(); marca(b, false, w); v.addSubview(b); vizinhas.addSubview(v)
        }
        quadro(principal, imagem, CGRect(x: n * (w + vao), y: 0, width: wp, height: h), 20 * k)
        marca(visto, true, wp)
    }

    // MARK: o voo da foto
    private var voo: UIImageView?, marca: UIImageView?, relogio: CADisplayLink?, atras: ((Bool) -> Void)?
    private var partida = CGRect.zero, comecou: CFTimeInterval = 0, subindo = false, apareceu = false
    private var ultimo: CGFloat = 0, duvida = false, giro: CGFloat = 0

    /// Sobe a folha com a foto voando de `de` (no espaço da janela) até a fileira. `atras` esconde/mostra a foto da tela de trás.
    func abrir(em tela: UIViewController, de: CGRect, giro g: CGFloat = 0, atras: @escaping (Bool) -> Void) {
        guard let janela = tela.view.window else { return }
        view.frame = CGRect(x: 0, y: 0, width: janela.bounds.width, height: janela.bounds.height - 62 * janela.bounds.width / 402)
        view.layoutIfNeeded()
        let v = UIImageView(); quadro(v, imagem, de, 0); v.isUserInteractionEnabled = false
        giro = g; v.transform = CGAffineTransform(rotationAngle: g)
        let m = UIImageView(image: visto.image); m.alpha = 0; v.addSubview(m)
        janela.addSubview(v)
        voo = v; marca = m; partida = de; self.atras = atras; comecou = CACurrentMediaTime()
        principal.isHidden = true
        vizinhas.transform = CGAffineTransform(translationX: -520 * k, y: 0)
        atras(true)
        let r = CADisplayLink(target: self, selector: #selector(seguir)); r.add(to: .main, forMode: .common); relogio = r
        tela.present(self, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.pousar() }   // garantia: a foto de trás nunca fica escondida
    }
    override func viewDidAppear(_ a: Bool) {
        super.viewDidAppear(a)
        if apareceu { return }
        apareceu = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.pousar() }
        // a folha do iPhone não veio: abre a comum
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let s = self, s.presentingViewController != nil, s.presentedViewController == nil, s.real.view.subviews.isEmpty else { return }
            s.presentingViewController?.dismiss(animated: false) { s.falhou?() }
        }
    }
    /// A cada quadro: onde a folha está agora? A foto fica no mesmo ponto do caminho.
    @objc private func seguir() {
        guard let v = voo, let j = v.superview as? UIWindow ?? v.window else { return pousar() }
        j.bringSubviewToFront(v)
        guard view.window != nil, let f = view.layer.presentation(), let base = j.layer.presentation() else { return }
        let H = j.bounds.height, k = self.k, fim = H - view.bounds.height
        let y = f.convert(CGPoint.zero, to: base).y
        let p = min(1, max(0, (H - y) / max(1, H - fim)))
        // no primeiro quadro o iPhone já dá a folha como "em cima": espera ela aparecer lá embaixo para a foto sair junto
        if !subindo {
            if p < 0.6 { subindo = true; comecou = CACurrentMediaTime() } else if !apareceu { return }
        }
        // num engasgo o iPhone informa a folha adiantada por um quadro: salto grande só vale se o quadro seguinte confirmar
        if p - ultimo > 0.3, !duvida { duvida = true; return }
        duvida = false; ultimo = p
        let alvo = CGRect(x: j.bounds.width / 2 - larg / 2 * k, y: fim + 121.7 * k, width: larg * k, height: 247 * k)
        func e(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }
        v.bounds = CGRect(x: 0, y: 0, width: e(partida.width, alvo.width), height: e(partida.height, alvo.height))
        v.center = CGPoint(x: e(partida.midX, alvo.midX), y: e(partida.midY, alvo.midY))
        v.transform = CGAffineTransform(rotationAngle: giro * (1 - p))
        v.layer.cornerRadius = 20 * k * p
        vizinhas.transform = CGAffineTransform(translationX: -520 * k * (1 - p), y: 0)
        // o ✓ azul entra no fim
        let t = CGFloat(CACurrentMediaTime() - comecou)
        marca?.frame = CGRect(x: v.bounds.width - 33 * k, y: v.bounds.height - 33 * k, width: 24 * k, height: 24 * k)
        marca?.alpha = p > 0.9 ? min(1, max(0, (t - 0.28) / 0.2)) : 0
        if p > 0.9995, t > 0.48 { pousar() }
    }
    private func pousar() {
        relogio?.invalidate(); relogio = nil
        guard let v = voo else { return }
        voo = nil; marca = nil
        principal.isHidden = false; vizinhas.transform = .identity
        v.removeFromSuperview()
        atras?(false); atras = nil
    }
    override func viewWillDisappear(_ a: Bool) { super.viewWillDisappear(a); if isBeingDismissed { pousar() } }

    #if targetEnvironment(simulator)
    func raioX() { print(real.view.perform(NSSelectorFromString("recursiveDescription")).takeUnretainedValue()) }
    #endif
}
