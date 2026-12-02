# Monta www/ do app "Relógio Fossil" (APK do Android do Rafa):
#   index.html        o app (teclado, assistente, Post-It), Bluetooth da Fossil
#   disfarce.html     tela bloqueada do Samsung (a mesma do Invasão), com as letras embutidas
#   papel.jpg         papel de parede do Rafa
#   ponte-android.js  Bluetooth feito pelo Android (o app injeta no começo da página)
import base64, os, shutil
aqui = os.path.dirname(os.path.abspath(__file__))
raiz = os.path.dirname(aqui)
www = os.path.join(aqui, 'www')
os.makedirs(www, exist_ok=True)
F = os.path.join(raiz, 'invasao', 'android', 'fontes')
s = open(os.path.join(aqui, 'disfarce.html'), encoding='utf-8').read()
for p in ('400', '500', '600'):
    s = s.replace('__F%s__' % p, base64.b64encode(open(os.path.join(F, 'sam-%s.woff2' % p), 'rb').read()).decode())
open(os.path.join(www, 'disfarce.html'), 'w', encoding='utf-8').write(s)
shutil.copy(os.path.join(aqui, 'index.html'), os.path.join(www, 'index.html'))
shutil.copy(os.path.join(aqui, 'ponte-android.js'), os.path.join(www, 'ponte-android.js'))
shutil.copy(os.path.join(raiz, 'invasao', 'android', 'papel.jpg'), os.path.join(www, 'papel.jpg'))
shutil.copy(os.path.join(raiz, 'relogio', 'www', 'ably.min.js'), os.path.join(www, 'ably.min.js'))
print('ok', sorted(os.listdir(www)))
