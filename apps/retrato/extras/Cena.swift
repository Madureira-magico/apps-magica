import UIKit
import WebKit

/// RETRATO — junta tudo: abre a câmera a partir do ícone, bate a foto ao soltar a carta, mostra o guardanapo vazio,
/// imprime a carta quando a tela vira para baixo, salva no Fotos e volta.
final class Cena: UIView, UIGestureRecognizerDelegate {
    weak var web: WKWebView?
    weak var tela: UIViewController?
    var fechada: (() -> Void)?
    let motor = Motor()
    private lazy var camera = TelaCamera(motor)
    private let foto = TelaFoto()
    private let janela = Janela()
    private let virada = Virada()
    private let fila = DispatchQueue(label: "retrato.tinta", qos: .userInitiated)
    private let trava = UIView()     // segura os toques durante a virada

    private struct Trabalho {        // a foto da vez
        let id = UUID()
        var vazia: Data, info: [CFString: Any], quando: Date
        var lugar: TelaCamera.Carta, carta: String, tinta: Double
        var pronta: UIImage?, dados: Data?, mini: UIImage?, giro = 0.0
        var revelada = false
    }
    private var vez: Trabalho?
    private var ultimaMini: UIImage?
    private var ultimaFoto: (UIImage, Data, Date)?
    private var anteriores = [UIImage](), vizinhas = [UIImage]()   // fotos de antes da que está aberta, para a fileira do compartilhar
    private var ocupada = false
    private var virou = false
    private(set) var aberta = false
    private var fechando = false

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear; isHidden = true
        addSubview(janela)
        janela.dentro.addSubview(camera); janela.dentro.addSubview(foto); foto.isHidden = true
        trava.isHidden = true; addSubview(trava)
        camera.soltou = { [weak self] c in self?.bater(c) }
        camera.bateu = { [weak self] in self?.bater(nil) }
        camera.abrirMini = { [weak self] in self?.abrirUltima() }
        let p = UIPanGestureRecognizer(target: self, action: #selector(puxarParaCima)); p.delegate = self; p.name = "cima"; p.maximumNumberOfTouches = 1
        janela.dentro.addGestureRecognizer(p)
        foto.fechou = { [weak self] in self?.voltarCamera() }
        foto.compartilhar = { [weak self] b in self?.compartilhar(b) }
        foto.telefone = { [weak self] in self?.pedirTelefone() }
        foto.barra = { [weak self] e, l in self?.barra(e, l) }
        virada.mudou = { [weak self] z in self?.girou(z) }
        virada.inclinou = { [weak self] x, y in self?.inclinou(x, y) }
        let n = NotificationCenter.default
        n.addObserver(self, selector: #selector(saiu), name: UIApplication.didEnterBackgroundNotification, object: nil)
        n.addObserver(self, selector: #selector(voltou), name: UIApplication.willEnterForegroundNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        janela.frame = bounds; trava.frame = bounds
        camera.frame = janela.dentro.bounds; deitarFoto(ladoFoto)
    }
    @objc private func saiu() { if aberta { motor.desligar() } }
    @objc private func voltou() { if aberta { motor.ligar { _ in } } }

    // MARK: em pé ou deitado
    private var lado = 0, ladoFoto = 0
    private var novoLado = 0, desde: CFTimeInterval = 0
    /// Chega umas 40 vezes por segundo. O lado novo precisa durar um tiquinho para valer.
    private func inclinou(_ x: Double, _ y: Double) {
        let l = Giro.lado(x, y, atual: lado), agora = CACurrentMediaTime()
        if l != novoLado { novoLado = l; desde = agora }
        if l != lado, agora - desde > 0.08 { lado = l }
        acertarLado()
    }
    private func acertarLado() {
        if camera.lado != lado, camera.livre { camera.girar(lado) }
        guard !foto.isHidden, ladoFoto != lado, !ocupada, !fechando, !janela.andando, !foto.arrastando, tela?.presentedViewController == nil else { return }
        // a tela da foto acompanha, como no app Fotos
        let l = lado
        UIView.animate(withDuration: 0.32, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) { self.deitarFoto(l); self.foto.layoutIfNeeded() }
        foto.acertarBarra()
    }
    private func deitarFoto(_ l: Int) {
        ladoFoto = l
        let b = janela.dentro.bounds
        foto.bounds = CGRect(x: 0, y: 0, width: l == 0 ? b.width : b.height, height: l == 0 ? b.height : b.width)
        foto.center = CGPoint(x: b.midX, y: b.midY)
        foto.transform = CGAffineTransform(rotationAngle: Giro.angulo(l))
    }

    private func barra(_ esconder: Bool, _ letrasEscuras: Bool) {
        web?.evaluateJavaScript("try{webkit.messageHandlers.estilo.postMessage('\(letrasEscuras ? "escuro" : "claro")');webkit.messageHandlers.barra.postMessage(\(esconder));}catch(_){}", completionHandler: nil)
    }

    // MARK: abrir e fechar como no iPhone
    private lazy var iconeCamera: UIImage? = {
        guard let u = Bundle.main.url(forResource: "pag1", withExtension: "webp", subdirectory: "www/ini"),
              let c = UIImage(contentsOfFile: u.path)?.cgImage else { return nil }
        let W = CGFloat(c.width), H = CGFloat(c.height), s = 0.1588 * W
        return c.cropping(to: CGRect(x: 0.8445 * W - s / 2, y: 0.7115 * H - s / 2, width: s, height: s)).map { UIImage(cgImage: $0) }
    }()

    func abrir(_ r: CGRect, direto: Bool = false) {
        guard !aberta, let w = web else { return }
        aberta = true; fechando = false
        frame = w.bounds; autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let f = w.snapshotView(afterScreenUpdates: false)
        if superview == nil { w.addSubview(self) }
        w.bringSubviewToFront(self)
        layoutIfNeeded()
        descartar()
        foto.isHidden = true
        deitarFoto(0); virada.sensor(true)
        janela.icone = r
        janela.preparar(fundo: f, icone: iconeCamera)
        camera.vaiAbrir(Arquivo.carta((Arquivo.ajustes["carta"] as? String) ?? "9S"))
        setNeedsLayout(); layoutIfNeeded()
        isHidden = false
        motor.ligar { [weak self] ok in
            guard let s = self else { return }
            #if !targetEnvironment(simulator)
            if !ok { s.camera.semPermissao(); s.avisar("Libere a câmera em Ajustes do iPhone › Retrato › Câmera.") }
            #endif
        }
        barra(true, false)
        if direto { janela.abrirDireto(); DispatchQueue.main.async { Atalhos.destampar() }; Arquivo.permissao { [weak self] _ in self?.miniaturas() }; return }
        janela.abrir { [weak self] in
            Arquivo.permissao { _ in self?.miniaturas() }
        }
    }
    /// Favorita escolhida no ícone do iPhone com a câmera já aberta: troca a carta e volta para a câmera.
    func trocarCarta(_ n: String) { tela?.presentedViewController?.dismiss(animated: false); camera.carta(Arquivo.carta(n)); if !foto.isHidden { voltarCamera() } }

    func fechar() {
        guard aberta, !fechando else { return }
        fechando = true
        virada.desligar(); trava.isHidden = true
        barra(false, false)
        janela.fechar { [weak self] in
            guard let s = self else { return }
            s.isHidden = true; s.aberta = false; s.fechando = false
            s.descartar(); s.foto.isHidden = true
            s.motor.desligar(); s.virada.sensor(false)
            s.fechada?()
        }
    }
    /// de baixo para cima = voltar para a tela de ícones, como no iPhone
    @objc private func puxarParaCima(_ g: UIPanGestureRecognizer) { puxar(g.state, g.translation(in: self), g.velocity(in: self)) }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g.name == "cima", let p = g as? UIPanGestureRecognizer else { return true }
        if !foto.isHidden && foto.ampliada { return false }   // com zoom, o dedo passeia pela foto
        let v = p.velocity(in: self), l = p.location(in: self), t = p.translation(in: self)
        // começa no meio da última fileira (VÍDEO / FOTO / SIRI) e vai até o fim da tela;
        // a miniatura, o botão de virar, o botão branco e a fileira do zoom ficam de fora
        let k = bounds.width / 402, x = l.x - t.x, y = l.y - t.y
        return y > bounds.height * 784 / 874 && abs(x - bounds.midX) < 116 * k && v.y < 0 && abs(v.y) > abs(v.x)
    }
    private func puxar(_ e: UIGestureRecognizer.State, _ t: CGPoint, _ v: CGPoint) {
        guard aberta, !fechando, !ocupada, !janela.andando || e != .began else { return }
        switch e {
        case .began, .changed: janela.puxar(t.x, t.y)
        case .ended: if -t.y > 45 || v.y < -300 { fechar() } else { janela.devolver() }
        case .cancelled, .failed: janela.devolver()
        default: break
        }
    }
    private func avisar(_ t: String) {
        let a = UIAlertController(title: nil, message: t, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        tela?.present(a, animated: true)
    }

    // MARK: miniaturas
    private var antigas = [UIImage]()
    private func miniaturas() {
        Arquivo.ultimas(9, 180) { [weak self] v in
            guard let s = self else { return }
            s.antigas = v
            // a foto montada fica na miniatura enquanto o app estiver aberto (até bater outra)
            if s.ultimaFoto != nil, let m = s.ultimaMini { s.camera.miniatura(m) }
            else if let u = v.first { s.ultimaMini = u; s.camera.miniatura(u) }
        }
    }
    private var lugarMini: CGRect { camera.mini.convert(camera.mini.bounds, to: foto) }

    // MARK: bater a foto
    private func bater(_ c: TelaCamera.Carta?) {
        guard !ocupada, foto.isHidden, aberta, !fechando else { camera.apagarFantasma(); camera.afastar(); return }
        ocupada = true
        if c != nil { camera.apagarFantasma() }
        let quando = Date()
        Arquivo.ultimas(6, 620) { [weak self] v in self?.anteriores = v }   // antes de salvar a nova
        let chegou: (Data?) -> Void = { [weak self] d in
            guard let s = self else { return }
            guard s.aberta, !s.fechando, let d = d else { s.ocupada = false; return }
            if let c = c { s.comCarta(d, c, quando) } else { s.semCarta(d, quando) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.camera.piscar() }
        #if targetEnvironment(simulator)
        let l = c?.lado ?? camera.lado
        let im = camera.quadro.image.map { l == 0 ? $0 : UIImage(cgImage: $0.cgImage!, scale: 1, orientation: l == 1 ? .left : .right) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { chegou(im?.jpegData(compressionQuality: 0.95)) }
        #else
        motor.bater(lado: c?.lado ?? camera.lado, chegou)
        #endif
    }

    /// Foto comum, pelo botão branco: vai para o Fotos como em qualquer câmera.
    private func semCarta(_ d: Data, _ quando: Date) {
        ocupada = false
        fila.async {
            let m = Arquivo.mini(d, 200), im = UIImage(data: d)
            DispatchQueue.main.async {
                self.camera.miniatura(m)
                if let m = m { self.antigas.insert(m, at: 0); self.ultimaMini = m }
                if let im = im { self.ultimaFoto = (im, d, quando); self.vizinhas = self.anteriores }
            }
        }
        if !Arquivo.sim("treino") { Arquivo.salvar(d, quando: quando) { [weak self] ok in if !ok { self?.semGaleria() } } }
    }
    private func semGaleria() { avisar("Não consegui salvar no Fotos. Libere em Ajustes do iPhone › Retrato › Fotos › Acesso total.") }

    private func comCarta(_ d: Data, _ c0: TelaCamera.Carta, _ quando: Date) {
        var c = c0
        // a frontal grava a foto sem espelho: a carta troca de lado junto
        if motor.frontal { c.centro.x = 1 - c.centro.x; c.angulo = -c.angulo; c.lado = -c.lado }
        // da tela (sempre em pé) para a foto deitada
        (c.centro, c.largura, c.angulo) = Giro.naFoto(c.centro, c.largura, c.angulo, lado: c.lado)
        let nome = (Arquivo.ajustes["carta"] as? String) ?? "9S"
        let t = Trabalho(vazia: d, info: [:], quando: quando, lugar: c, carta: nome, tinta: Double(Arquivo.num("tinta")))
        vez = t; virou = false
        let tinta = t.tinta
        let dobras = Arquivo.sim("dobras"), inclinar = Arquivo.sim("inclinar"), desfocar = Arquivo.sim("desfocar")
        fila.async { [weak self] in
            guard let (cg, info) = Arquivo.abrir(d) else { return DispatchQueue.main.async { self?.ocupada = false; self?.vez = nil } }
            let vazia = UIImage(cgImage: cg)
            _ = vazia.cgImage?.dataProvider   // já decodificada
            DispatchQueue.main.async { self?.abrirVazia(vazia, t.id) }
            // já prepara a versão com a carta enquanto ele faz a piada
            guard let carta = Arquivo.carta(nome)?.cgImage else { return }
            let W = CGFloat(cg.width), H = CGFloat(cg.height)
            let p = PedidoImpressao(centro: CGPoint(x: c.centro.x * W, y: c.centro.y * H), largura: c.largura * W, angulo: c.angulo,
                                    girou: c.girou, dobras: dobras, inclinar: inclinar, desfocar: desfocar, tinta: tinta)
            guard let (r, giro) = Impressora.imprimir(cg, carta: carta, p), let j = Arquivo.jpeg(r, info) else { return }
            let mini = Arquivo.mini(j, 200)
            DispatchQueue.main.async {
                guard let s = self, s.vez?.id == t.id else { return }
                s.vez?.pronta = UIImage(cgImage: r); s.vez?.dados = j; s.vez?.info = info; s.vez?.mini = mini; s.vez?.giro = giro
                if s.virou { s.revelar(devagar: false) }
            }
        }
    }
    private func abrirVazia(_ im: UIImage, _ id: UUID) {
        guard vez?.id == id, aberta, !fechando else { ocupada = false; return }
        let mini = Arquivo.mini(vez!.vazia, 200)
        foto.podeCompartilhar = false
        deitarFoto(lado)
        foto.isHidden = false
        foto.mostrar(im, quando: vez!.quando)
        foto.tirinha(antigas, mini)
        foto.entrar(de: lugarMini) { [weak self] in
            guard let s = self else { return }
            s.ocupada = false
            if s.vez?.id == id { s.virada.ligar() }
        }
        barra(false, traitCollection.userInterfaceStyle != .dark)
    }

    // MARK: virou para baixo
    private func girou(_ z: Double) {
        guard let v = vez, !foto.isHidden else { return }
        trava.isHidden = z < 0.45          // a mão segura a tela na virada: não conta como toque
        if v.revelada { return }
        if z > 0.86 { virou = true; revelar(devagar: false) } else if z < 0.6 { virou = false }
    }
    func revelar(devagar: Bool) {
        guard var v = vez, !v.revelada, !foto.isHidden, let im = v.pronta, let d = v.dados else { return }
        v.revelada = true; vez = v
        foto.trocar(im, mini: v.mini, devagar: devagar)
        foto.podeCompartilhar = true
        ultimaFoto = (im, d, v.quando); ultimaMini = v.mini; vizinhas = anteriores
        if let m = v.mini { antigas.insert(m, at: 0); camera.miniatura(m) }
        let c = v.lugar
        let dados: [String: Any] = ["x": Double(c.centro.x), "y": Double(c.centro.y), "l": Double(c.largura), "a": Double(c.angulo),
                                    "g": c.girou, "r": v.giro, "tinta": v.tinta, "carta": v.carta, "quando": v.quando.timeIntervalSince1970]
        let vazia = v.vazia
        fila.async {
            // guarda em pé e leve, para ajustar depois no menu
            if let (cg, info) = Arquivo.abrir(vazia), let j = Arquivo.jpeg(cg, info) { Arquivo.guardar(antes: j, depois: d, dados) }
        }
        if !Arquivo.sim("treino") { Arquivo.salvar(d, quando: v.quando) { [weak self] ok in if !ok { self?.semGaleria() } } }
    }

    // MARK: voltar para a câmera / abrir pela miniatura
    private func descartar() { vez = nil; virou = false; ocupada = false; virada.desligar(); trava.isHidden = true }
    private func voltarCamera() {
        guard !ocupada, !foto.isHidden else { return }
        ocupada = true
        virada.desligar(); trava.isHidden = true
        barra(true, false)
        foto.sair(para: lugarMini) { [weak self] in
            guard let s = self else { return }
            s.foto.isHidden = true
            s.vez = nil; s.virou = false; s.ocupada = false
        }
    }
    private func abrirUltima() {
        guard !ocupada, foto.isHidden, aberta, !fechando else { return }
        let abre: (UIImage, Date) -> Void = { [weak self] im, q in
            guard let s = self, s.foto.isHidden else { return }
            s.ocupada = true; s.vez = nil
            s.foto.podeCompartilhar = s.ultimaFoto != nil
            s.deitarFoto(s.lado)
            s.foto.isHidden = false
            s.foto.mostrar(im, quando: q)
            s.foto.tirinha(Array(s.antigas.dropFirst()), s.ultimaMini ?? s.antigas.first)
            s.foto.entrar(de: s.lugarMini) { s.ocupada = false }
            s.barra(false, s.traitCollection.userInterfaceStyle != .dark)
        }
        if let (im, _, q) = ultimaFoto { return abre(im, q) }
        Arquivo.ultimas(1, 1600) { v in if let im = v.first { abre(im, Date()) } }
    }

    // MARK: compartilhar (folha de verdade do iPhone)
    private func compartilhar(_ b: UIView) {
        guard let (im, d, q) = ultimaFoto, vez == nil || vez!.revelada, let t = tela, t.presentedViewController == nil else { return }
        let n = 1000 + Int(q.timeIntervalSince1970) % 9000
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("IMG_\(n).jpg")
        try? d.write(to: u)
        let comum = { [weak t] in
            let f = UIActivityViewController(activityItems: [u], applicationActivities: nil)
            f.popoverPresentationController?.sourceView = b
            t?.present(f, animated: true)
        }
        if !Arquivo.sim("folha") { return comum() }
        let f = FolhaFotos(im, antigas: vizinhas, arquivo: u)
        f.falhou = comum
        // com o iPhone deitado a foto sai girada da tela e endireita no caminho
        let r = foto.lugarDaFoto, m = foto.convert(CGPoint(x: r.midX, y: r.midY), to: nil)
        f.abrir(em: t, de: CGRect(x: m.x - r.width / 2, y: m.y - r.height / 2, width: r.width, height: r.height), giro: Giro.angulo(ladoFoto)) { [weak self] v in self?.foto.esconderFoto(v) }
    }

    // MARK: segurar o compartilhar = abrir o WhatsApp pelo número (sem salvar contato)
    private weak var janelaZap: UIAlertController?
    private func pedirTelefone() {
        guard ultimaFoto != nil, vez == nil || vez!.revelada, tela?.presentedViewController == nil else { return }
        let a = UIAlertController(title: "WhatsApp", message: "Telefone com DDD", preferredStyle: .alert)
        a.addTextField { c in
            c.keyboardType = .phonePad; c.placeholder = "11 98765-4321"
            c.font = .systemFont(ofSize: 20, weight: .medium); c.clearButtonMode = .whileEditing
            // +55 já desenhado; some se o número começar com + (estrangeiro)
            let r = UILabel(); r.text = "+55 "; r.font = c.font; r.textColor = .secondaryLabel; r.sizeToFit()
            c.leftView = r; c.leftViewMode = .always
            c.addTarget(self, action: #selector(self.mudouTelefone), for: .editingChanged)
        }
        a.addTextField { c in
            c.placeholder = "Nome (opcional)"; c.font = .systemFont(ofSize: 20)
            c.autocapitalizationType = .words; c.autocorrectionType = .no; c.clearButtonMode = .whileEditing; c.returnKeyType = .done
        }
        a.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        let abrir = UIAlertAction(title: "Abrir WhatsApp", style: .default) { [weak a] _ in
            guard let n = Zap.numero(a?.textFields?.first?.text ?? "") else { return }
            Zap.abrir(n, nome: a?.textFields?.last?.text ?? "")
        }
        abrir.isEnabled = false
        a.addAction(abrir); a.preferredAction = abrir
        janelaZap = a
        tela?.present(a, animated: true)
    }
    @objc private func mudouTelefone(_ c: UITextField) {
        let t = c.text ?? "", n = Zap.numero(t)
        c.leftViewMode = t.trimmingCharacters(in: .whitespaces).hasPrefix("+") ? .never : .always
        janelaZap?.message = n.map { Zap.bonito($0) } ?? "Telefone com DDD"
        janelaZap?.actions.last?.isEnabled = n != nil
    }

    #if targetEnvironment(simulator)
    /// Só no teste automático: percorre o efeito inteiro sem ninguém tocando.
    func ensaio(_ passo: String) {
        switch passo {
        case "imagem":
            if let u = Bundle.main.url(forResource: "teste", withExtension: "jpg", subdirectory: "www") { camera.quadro.image = UIImage(contentsOfFile: u.path) }
        case "fantasma": camera.fantasma(.init(centro: CGPoint(x: 0.62, y: 0.5), largura: 0.3, angulo: 0, girou: false))
        case "soltar": bater(.init(centro: CGPoint(x: 0.62, y: 0.5), largura: 0.3, angulo: 0, girou: false))
        case "abrir": abrir(CGRect(x: 307, y: 590, width: 64, height: 64))
        case "deitar1": lado = 1; acertarLado()
        case "deitar2": lado = -1; acertarLado()
        case "empe": lado = 0; acertarLado()
        case let q where q.hasPrefix("dedo "):      // "dedo por 0.5 0.95"
            let v = q.split(separator: " "), t = camera.toques
            t.ensaiar(String(v[1]), CGPoint(x: Double(v[2])! * t.bounds.width, y: Double(v[3])! * t.bounds.height)); print("DEDO", t.ensaioTexto)
        case "comum": bater(nil)
        case "virar": girou(0.95)
        case "desvirar": girou(-0.8)
        case "voltar": voltarCamera()
        case "mini": abrirUltima()
        case "fechar": fechar()
        case "share": compartilhar(self)
        case "comumshare": Arquivo.por("folha", false); compartilhar(self); Arquivo.por("folha", true)
        case "sair": tela?.presentedViewController?.dismiss(animated: true)
        case "raiox": (tela?.presentedViewController as? FolhaFotos)?.raioX()
        default: break
        }
        print("ENSAIO \(passo) foto=\(!foto.isHidden) pronta=\(vez?.pronta != nil) revelada=\(vez?.revelada ?? false) ocupada=\(ocupada) aberta=\(aberta)")
    }
    #endif
}
