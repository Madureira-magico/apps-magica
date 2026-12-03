# Monta www/index.html juntando app.html + a peça pronta da tela de início do Mosaico (comum/telas),
# e copia as imagens da tela (ini/) e o ably.min.js para dentro do app.
import os, shutil
aqui = os.path.dirname(os.path.abspath(__file__))
raiz = os.path.join(aqui, '..', '..', '..')
telas = os.path.join(raiz, 'comum', 'telas')
ler = lambda n, d: open(os.path.join(d, n), encoding='utf-8').read()
html = ler('app.html', aqui)
for peca in ('tela-inicio.css', 'tela-inicio.js'):
    html = html.replace('/*PECA:' + peca + '*/', ler(peca, telas))
assert '/*PECA:' not in html, 'faltou peça'
import re
versao = re.search(r'VERSAO="([^"]+)"', ler('app.conf', os.path.join(aqui, '..'))).group(1)
html = html.replace('__VERSAO__', versao)
www = os.path.join(aqui, '..', 'www')
os.makedirs(os.path.join(www, 'ini'), exist_ok=True)
open(os.path.join(www, 'index.html'), 'w', encoding='utf-8').write(html)
for f in ('pag1.webp', 'pag2.webp', 'dock.webp', 'papel.jpg'):
    shutil.copy(os.path.join(telas, 'ini', f), os.path.join(www, 'ini', f))
shutil.copy(os.path.join(raiz, 'apps', 'relogio', 'www', 'ably.min.js'), os.path.join(www, 'ably.min.js'))
print('ok', len(html)//1024, 'KB')
