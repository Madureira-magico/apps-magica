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
    /// quanto do topo da folha verdadeira (nome do arquivo e X) fica escondido atrás da nossa parte de cima
    static var topoReal: CGFloat = 96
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
    private func vidro(_ r: CGRect) -> UIVisualEffectView {
        let v: UIVisualEffectView
        if #available(iOS 26.0, *) { v = UIVisualEffectView(effect: UIGlassEffect(style: .regular)); v.cornerConfiguration = .capsule() }
        else { v = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial)); v.layer.cornerRadius = r.height / 2; v.clipsToBounds = true }
        v.frame = r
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
    private var pilula: UIVisualEffectView!, redondo: UIVisualEffectView!
    private var montada = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = cor
        // a folha de verdade
        addChild(real); caixa.clipsToBounds = true; caixa.addSubview(real.view); view.addSubview(caixa); real.didMove(toParent: self)
        real.view.backgroundColor = .clear
        titulo.text = "1 Foto Selecionada"; titulo.font = .systemFont(ofSize: 17, weight: .semibold); titulo.textColor = .label
        titulo.adjustsFontSizeToFitWidth = true
        view.addSubview(titulo); view.addSubview(mini); mini.layer.shadowOpacity = 0
        rolo.showsHorizontalScrollIndicator = false; rolo.clipsToBounds = false; rolo.alwaysBounceHorizontal = true
        rolo.addSubview(vizinhas); rolo.addSubview(principal); principal.addSubview(visto); view.addSubview(rolo)
        fechar.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.5, weight: .medium)), for: .normal)
        fechar.tintColor = .label; fechar.addTarget(self, action: #selector(sair), for: .touchUpInside)
    }
    @objc private func sair() { presentingViewController?.dismiss(animated: true) }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let k = self.k, W = view.bounds.width
        func q(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * k, y: y * k, width: w * k, height: h * k) }
        // contatos começam em 384,7 a partir do topo da folha
        let topo = 377 * k
        caixa.frame = CGRect(x: 0, y: topo, width: W, height: max(0, view.bounds.height - topo))
        real.view.frame = CGRect(x: 0, y: -Self.topoReal, width: W, height: caixa.bounds.height + Self.topoReal)
        if montada { return }
        montada = true
        quadro(mini, imagem, q(31.3, 31.3, 64, 64), 14 * k)
        titulo.frame = q(110.8, 32, 220, 22)
        pilula = vidro(q(110.3, 65.6, 107, 40)); view.addSubview(pilula)
        opcoes.text = "Opções"; opcoes.font = .systemFont(ofSize: 17 * k); opcoes.textColor = .label
        opcoes.frame = q(12.5, 9, 72, 22); pilula.contentView.addSubview(opcoes)
        seta.image = UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13 * k, weight: .semibold))
        seta.tintColor = .secondaryLabel; seta.contentMode = .center; seta.frame = q(82, 10, 14, 20); pilula.contentView.addSubview(seta)
        redondo = vidro(q(341.5, 15.5, 45, 45)); view.addSubview(redondo)
        fechar.frame = redondo.bounds; redondo.contentView.addSubview(fechar)
        titulo.font = .systemFont(ofSize: 17 * k, weight: .semibold)
        // fileira: a foto no meio, as anteriores à esquerda, nada à direita
        let w = 185 * k, h = 247 * k, vao = 8 * k, n = CGFloat(antigas.count), lado = (W - w) / 2
        rolo.frame = CGRect(x: 0, y: 121.7 * k, width: W, height: h)
        rolo.contentSize = CGSize(width: n * (w + vao) + w, height: h)
        rolo.contentInset = UIEdgeInsets(top: 0, left: n > 0 ? 16 * k : lado, bottom: 0, right: lado)
        rolo.contentOffset = CGPoint(x: n * (w + vao) - lado, y: 0)
        vizinhas.frame = CGRect(x: 0, y: 0, width: n * (w + vao), height: h)
        func marca(_ v: UIImageView, _ sim: Bool) { v.image = bolinha(sim); v.frame = CGRect(x: w - 33 * k, y: h - 33 * k, width: 24 * k, height: 24 * k) }
        for (i, im) in antigas.enumerated() {
            let v = UIImageView(); quadro(v, im, CGRect(x: (n - 1 - CGFloat(i)) * (w + vao), y: 0, width: w, height: h), 20 * k)
            let b = UIImageView(); marca(b, false); v.addSubview(b); vizinhas.addSubview(v)
        }
        quadro(principal, imagem, CGRect(x: n * (w + vao), y: 0, width: w, height: h), 20 * k)
        marca(visto, true)
    }

    /// Sobe a folha com a foto voando de `de` (no espaço da janela) até a fileira. `atras` esconde/mostra a foto da tela de trás.
    func abrir(em tela: UIViewController, de: CGRect, atras: @escaping (Bool) -> Void) {
        let voo = UIImageView(); quadro(voo, imagem, de, 0)
        tela.present(self, animated: true)
        guard let tc = transitionCoordinator ?? tela.transitionCoordinator, let folha = presentationController else { return }
        let palco = tc.containerView
        view.layoutIfNeeded()
        let fim = folha.frameOfPresentedViewInContainerView, k = palco.bounds.width / 402
        let alvo = CGRect(x: fim.minX + fim.width / 2 - 92.5 * k, y: fim.minY + 121.7 * k, width: 185 * k, height: 247 * k)
        voo.frame = palco.convert(de, from: nil)
        palco.addSubview(voo)
        principal.isHidden = true; visto.alpha = 0
        vizinhas.transform = CGAffineTransform(translationX: -520 * k, y: 0)
        atras(true)
        let pousou = { [weak self] in
            guard voo.superview != nil else { return }
            self?.principal.isHidden = false; voo.removeFromSuperview(); atras(false)
        }
        tc.animate(alongsideTransition: { _ in
            palco.bringSubviewToFront(voo)
            voo.frame = alvo; voo.layer.cornerRadius = 20 * k
            self.vizinhas.transform = .identity
        }, completion: { _ in pousou() })
        // o ✓ entra no fim do voo, já na foto pousada
        let marca = UIImageView(image: visto.image); marca.alpha = 0
        marca.frame = CGRect(x: 185 * k - 33 * k, y: 247 * k - 33 * k, width: 24 * k, height: 24 * k); voo.addSubview(marca)
        UIView.animate(withDuration: 0.2, delay: 0.28, options: []) { marca.alpha = 1 }
        UIView.animate(withDuration: 0.2, delay: 0.28, options: []) { self.visto.alpha = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { pousou() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let s = self, s.presentingViewController != nil, s.real.view.subviews.isEmpty else { return }
            s.presentingViewController?.dismiss(animated: false) { s.falhou?() }
        }
    }
    #if targetEnvironment(simulator)
    func raioX() { print(real.view.perform(NSSelectorFromString("recursiveDescription")).takeUnretainedValue()) }
    #endif
}
