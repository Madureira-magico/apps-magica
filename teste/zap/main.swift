import Foundation
var ruim = 0
func ok(_ a: String?, _ b: String?, _ n: String) { if a != b { ruim += 1; print("ZAP FALHOU", n, a ?? "nil", "esperado", b ?? "nil") } }
let o = Zap.original
ok(String(Zap.mensagem(o, nome: " João ").prefix(28)), String("Olá, João! Aqui é o Ricardo Madureira".prefix(28)), "com nome")
ok(String(Zap.mensagem(o, nome: "").prefix(24)), String("Olá! Aqui é o Ricardo Madureira".prefix(24)), "sem nome")
ok(Zap.mensagem("{nome}, tudo bem?", nome: ""), "Tudo bem?", "comeco"); ok(Zap.mensagem("{Nome}, tudo bem?", nome: "Ana"), "Ana, tudo bem?", "maiuscula")
ok(Zap.mensagem("Oi {nome}\n...veja", nome: ""), "Oi\n...veja", "pontos"); ok(Zap.mensagem("Oi, foto!", nome: "Ana"), "Oi, foto!", "sem codigo")
ok(Zap.mensagem("Oi {nome}", nome: "$1 & \\0"), "Oi $1 & \\0", "estranho")
for (a, b) in [("11987654321","5511987654321"),("21 98765-4321","5521987654321"),("98765-4321","5511987654321"),("5521987654321","5521987654321"),("+1 305 555 1234","13055551234"),("+351912345678","351912345678"),("021987654321","5521987654321"),("119876",nil)] as [(String,String?)] { ok(Zap.numero(a), b, a) }
let u = Zap.enderecos("5511987654321", via: "business", texto: Zap.mensagem(o, nome: "João & Zé #1"))
ok(u.first?.scheme, "whatsapp-smb", "business"); ok("\(u.count)", "3", "reservas"); ok(Zap.enderecos("1", via: "perguntar", texto: "").first?.absoluteString, "whatsapp://send?phone=1", "perguntar"); ok(Zap.enderecos("1", via: "pessoal", texto: "").first?.scheme, "whatsapp-consumer", "pessoal")
let q = URLComponents(string: u[0].absoluteString)?.queryItems
ok(q?.first { $0.name == "text" }?.value, Zap.mensagem(o, nome: "João & Zé #1"), "texto inteiro"); ok(q?.first { $0.name == "phone" }?.value, "5511987654321", "telefone")
print(u[0]); print("ZAP", ruim == 0 ? "TUDO OK" : "\(ruim) erros")
