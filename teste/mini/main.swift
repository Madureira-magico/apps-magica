import UIKit
setvbuf(stdout, nil, _IONBF, 0)
final class Tela: UIViewController {
    let foto = UIImageView()
    let im = UIImage(contentsOfFile: Bundle.main.path(forResource: "p-10", ofType: "jpg")!)!
    let ant = ["p0", "p32", "p-26"].map { UIImage(contentsOfFile: Bundle.main.path(forResource: $0, ofType: "jpg")!)! }
    var url: URL!
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemBackground
        foto.image = im; foto.contentMode = .scaleAspectFill; foto.clipsToBounds = true; view.addSubview(foto)
        url = FileManager.default.temporaryDirectory.appendingPathComponent("IMG_4321.jpg"); try! im.jpegData(compressionQuality: 0.9)!.write(to: url)
        for p in ProcessInfo.processInfo.environment["ROTEIRO"]!.split(separator: ",") {
            let v = p.split(separator: ":"); DispatchQueue.main.asyncAfter(deadline: .now() + Double(v[0])!) { self.passo(String(v[1])) }
        }
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); let w = view.bounds.width; foto.frame = CGRect(x: 0, y: (view.bounds.height - w * 4 / 3) / 2, width: w, height: w * 4 / 3) }
    func passo(_ s: String) {
        print("PASSO", s, Date())
        switch s {
        case "comum": present(UIActivityViewController(activityItems: [url!], applicationActivities: nil), animated: true)
        case "sair": dismiss(animated: true)
        case "raiox": if let f = presentedViewController as? FolhaFotos { f.raioX() } else if let v = presentedViewController?.view { print(v.perform(NSSelectorFromString("recursiveDescription")).takeUnretainedValue()) }
        default:
            FolhaFotos.topoReal = s == "folhb" ? 107 : 107
            let f = FolhaFotos(im, antigas: ant, arquivo: url); f.falhou = { print("FALHOU") }
            f.abrir(em: self, de: foto.convert(foto.bounds, to: nil)) { self.foto.isHidden = $0; print("atras", $0) }
        }
    }
}
final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds); window!.rootViewController = Tela(); window!.makeKeyAndVisible(); return true
    }
}
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(App.self))
