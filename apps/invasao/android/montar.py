# Monta www/android.html: a tela falsa de Android com as letras (fontes) embutidas.
import base64, os
aqui = os.path.dirname(os.path.abspath(__file__))
F = os.path.join(aqui, 'fontes')
s = open(os.path.join(aqui, 'android.html'), encoding='utf-8').read()
for p in ('400', '500', '600'):
    s = s.replace('__F%s__' % p, base64.b64encode(open(os.path.join(F, 'sam-%s.woff2' % p), 'rb').read()).decode())
os.makedirs(os.path.join(aqui, 'www', 'android'), exist_ok=True)
open(os.path.join(aqui, 'www', 'android.html'), 'w', encoding='utf-8').write(s)
import shutil; shutil.copy(os.path.join(aqui, 'papel.jpg'), os.path.join(aqui, 'www', 'android', 'papel.jpg'))
print('ok', len(s) // 1024, 'KB')
