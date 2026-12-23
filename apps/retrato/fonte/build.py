# Monta www/index.html juntando app.html + a peça pronta da tela de ícones do Mosaic (comum/telas).
import os, re
aqui = os.path.dirname(os.path.abspath(__file__))
telas = os.path.join(aqui, '..', '..', '..', 'comum', 'telas')
ler = lambda n, d: open(os.path.join(d, n), encoding='utf-8').read()
html = ler('app.html', aqui)
for peca in ('tela-inicio.css', 'tela-inicio.js'):
    html = html.replace('/*PECA:' + peca + '*/', ler(peca, telas))
assert '/*PECA:' not in html, 'faltou peça'
html = html.replace('__VERSAO__', re.search(r'VERSAO="([^"]+)"', ler('app.conf', os.path.join(aqui, '..'))).group(1))
open(os.path.join(aqui, '..', 'www', 'index.html'), 'w', encoding='utf-8').write(html)
print('ok', len(html) // 1024, 'KB')
