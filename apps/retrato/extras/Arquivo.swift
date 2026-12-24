import UIKit
import Photos
import ImageIO
import UniformTypeIdentifiers

/// RETRATO — ajustes, fotos guardadas e galeria do iPhone.
enum Arquivo {
    // MARK: ajustes (os mesmos da página)
    static var ajustes: [String: Any] {
        get {
            var a: [String: Any] = ["carta": "9S", "fav": ["9S", "10H", "2D", "AS"], "fantasma": 0.3, "tamanho": 0.2, "ultimo": 0.2,
                                    "lembrar": true, "dobras": true, "inclinar": true, "desfocar": true, "treino": false, "tinta": 0.5, "folha": true,
                                    "grupo": true, "pausaG": 0.5, "tamanhoG": 0.1, "ultimoG": 0.1,
                                    "zapVia": "business", "zapTexto": true, "zapMsg": Zap.original]
            for (k, v) in UserDefaults.standard.dictionary(forKey: "retrato") ?? [:] { a[k] = v }
            return a
        }
        set { UserDefaults.standard.set(newValue, forKey: "retrato") }
    }
    static func num(_ k: String) -> CGFloat { CGFloat((ajustes[k] as? NSNumber)?.doubleValue ?? 0) }
    static func sim(_ k: String) -> Bool { (ajustes[k] as? NSNumber)?.boolValue ?? false }
    static func por(_ k: String, _ v: Any) { var a = ajustes; a[k] = v; ajustes = a }

    static func carta(_ n: String) -> UIImage? {
        guard let u = Bundle.main.url(forResource: n, withExtension: "png", subdirectory: "www/cartas") else { return nil }
        return UIImage(contentsOfFile: u.path)
    }

    // MARK: foto em pé, com as informações dela
    static func abrir(_ d: Data) -> (CGImage, [CFString: Any])? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let im = UIImage(data: d) else { return nil }
        let info = (CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any]) ?? [:]
        guard let c = emPe(im) else { return nil }
        return (c, info)
    }
    static func emPe(_ im: UIImage) -> CGImage? {
        if im.imageOrientation == .up, let c = im.cgImage { return c }
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; f.preferredRange = .standard
        let t = CGSize(width: im.size.width * im.scale, height: im.size.height * im.scale)
        return UIGraphicsImageRenderer(size: t, format: f).image { _ in im.draw(in: CGRect(origin: .zero, size: t)) }.cgImage
    }
    static func jpeg(_ c: CGImage, _ info: [CFString: Any], _ q: Double = 0.95) -> Data? {
        let d = NSMutableData()
        guard let o = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        var i = info
        i[kCGImagePropertyOrientation] = 1
        i[kCGImagePropertyPixelWidth] = nil; i[kCGImagePropertyPixelHeight] = nil
        i[kCGImagePropertyMakerAppleDictionary] = nil
        if var t = i[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { t[kCGImagePropertyTIFFOrientation] = 1; i[kCGImagePropertyTIFFDictionary] = t }
        i[kCGImageDestinationLossyCompressionQuality] = q
        CGImageDestinationAddImage(o, c, i as CFDictionary)
        return CGImageDestinationFinalize(o) ? d as Data : nil
    }

    // MARK: galeria do iPhone
    static func permissao(_ f: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in DispatchQueue.main.async { f(s == .authorized || s == .limited) } }
    }
    static func salvar(_ d: Data, quando: Date, _ f: @escaping (Bool) -> Void) {
        permissao { ok in
            guard ok else { return f(false) }
            PHPhotoLibrary.shared().performChanges({
                let r = PHAssetCreationRequest.forAsset()
                r.creationDate = quando
                r.addResource(with: .photo, data: d, options: nil)
            }) { ok, _ in DispatchQueue.main.async { f(ok) } }
        }
    }
    static func ultimas(_ n: Int, _ lado: CGFloat, _ f: @escaping ([UIImage]) -> Void) {
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard s == .authorized || s == .limited else { return f([]) }
        DispatchQueue.global(qos: .userInitiated).async {
            let o = PHFetchOptions()
            o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]; o.fetchLimit = n
            let r = PHAsset.fetchAssets(with: .image, options: o)
            let q = PHImageRequestOptions(); q.isSynchronous = true; q.deliveryMode = .highQualityFormat; q.resizeMode = .fast; q.isNetworkAccessAllowed = false
            var v = [UIImage]()
            r.enumerateObjects { a, _, _ in
                PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: lado, height: lado), contentMode: .aspectFill, options: q) { im, _ in if let im = im { v.append(im) } }
            }
            DispatchQueue.main.async { f(v) }
        }
    }

    // MARK: últimas 10 (com e sem carta), só dentro do app
    static let pasta: URL = {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("ultimas")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static func guardar(antes: Data, depois: Data?, _ dados: [String: Any]) {
        let id = String(Int(Date().timeIntervalSince1970 * 1000)), u = pasta.appendingPathComponent(id)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        try? antes.write(to: u.appendingPathComponent("antes.jpg"))
        try? depois?.write(to: u.appendingPathComponent("depois.jpg"))
        if let j = try? JSONSerialization.data(withJSONObject: dados) { try? j.write(to: u.appendingPathComponent("dados.json")) }
        for v in lista().dropFirst(10) { try? FileManager.default.removeItem(at: pasta.appendingPathComponent(v)) }
    }
    static func lista() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []).filter { Int($0) != nil }.sorted(by: >)
    }
    static func dados(_ id: String) -> [String: Any] {
        guard Int(id) != nil, let d = try? Data(contentsOf: pasta.appendingPathComponent(id).appendingPathComponent("dados.json")) else { return [:] }
        return ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]) ?? [:]
    }
    static func gravarDados(_ id: String, _ d: [String: Any]) {
        guard Int(id) != nil, let j = try? JSONSerialization.data(withJSONObject: d) else { return }
        try? j.write(to: pasta.appendingPathComponent(id).appendingPathComponent("dados.json"))
    }
    static func ler(_ id: String, _ nome: String) -> Data? {
        guard Int(id) != nil else { return nil }
        return try? Data(contentsOf: pasta.appendingPathComponent(id).appendingPathComponent(nome + ".jpg"))
    }
    static func mini(_ d: Data, _ lado: CGFloat) -> UIImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: lado, kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
