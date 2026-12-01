# Monta firmware/pagina.h: a página do Invasão (www/index.html) adaptada para abrir no navegador,
# direto da placa (192.168.4.1), mais o papel de parede e o ícone — tudo compactado (gzip).
import gzip, os, re
aqui = os.path.dirname(os.path.abspath(__file__))
www = os.path.join(aqui, '..', 'www')
VERSAO = open(os.path.join(aqui, 'VERSAO')).read().strip()
html = open(os.path.join(www, 'index.html'), encoding='utf-8').read()
cabeca = ('<meta name="apple-mobile-web-app-capable" content="yes">\n'
          '<meta name="mobile-web-app-capable" content="yes">\n'
          '<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">\n'
          '<meta name="apple-mobile-web-app-title" content="Wi-Fi">\n'
          '<meta name="theme-color" content="#000000">\n'
          '<link rel="apple-touch-icon" href="icone.png">\n'
          '<link rel="icon" href="icone.png">\n'
          '<script>window.NA_PLACA=true;window.VERSAO_PLACA=' + repr(VERSAO) + ';</script>\n')
assert '<title>Invasão</title>' in html
html = html.replace('<title>Invasão</title>', '<title>Wi-Fi</title>\n' + cabeca, 1)
arquivos = [('PAG_INDEX', html.encode('utf-8'), 'text/html; charset=utf-8'),
            ('PAG_PAPEL', open(os.path.join(www, 'ini', 'papel.jpg'), 'rb').read(), 'image/jpeg'),
            ('PAG_ICONE', open(os.path.join(www, 'icone.png'), 'rb').read(), 'image/png')]
out = ['// Gerado por montar_pagina.py — não editar à mão', '#pragma once', '#include <Arduino.h>',
       '#define VERSAO_PLACA "' + VERSAO + '"']
for nome, dados, tipo in arquivos:
    gz = gzip.compress(dados, 9, mtime=0)
    corpo = ','.join(str(b) for b in gz)
    out.append('const uint8_t %s[] PROGMEM = {%s};' % (nome, corpo))
    out.append('const size_t %s_TAM = %d;' % (nome, len(gz)))
    out.append('const char %s_TIPO[] = "%s";' % (nome, tipo))
    print(nome, len(dados), '->', len(gz))
open(os.path.join(aqui, 'firmware', 'pagina.h'), 'w').write('\n'.join(out) + '\n')
# cópia da página para testar no computador
open(os.path.join(aqui, 'teste-pagina.html'), 'w', encoding='utf-8').write(html)
