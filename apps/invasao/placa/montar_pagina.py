# Monta firmware/pagina.h: a página do Invasão (www/index.html) adaptada para abrir no navegador,
# direto da placa (192.168.4.1), mais o papel de parede e o ícone — tudo compactado (gzip).
import gzip, os, re, subprocess, sys
aqui = os.path.dirname(os.path.abspath(__file__))
www = os.path.join(aqui, '..', 'www')
VERSAO = open(os.path.join(aqui, 'VERSAO')).read().strip()
html = open(os.path.join(www, 'index.html'), encoding='utf-8').read()
cabeca = ('<meta name="apple-mobile-web-app-capable" content="yes">\n'
          '<meta name="mobile-web-app-capable" content="yes">\n'
          '<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">\n'
          '<meta name="apple-mobile-web-app-title" content="Wi-Fi">\n'
          '<link rel="apple-touch-icon" href="icone.png">\n'
          '<link rel="icon" href="icone.png">\n'
          '<script>window.NA_PLACA=true;window.VERSAO_PLACA=' + repr(VERSAO) + ';</script>\n')
assert '<title>Invasão</title>' in html
# celular Android vai direto para a tela da Samsung (o iPhone continua nesta)
desvio = "<script>if(/Android/i.test(navigator.userAgent)&&!/[?&]iphone/.test(location.search))location.replace('/android');</script>\n"
html = html.replace('<title>Invasão</title>', desvio + '<title>Wi-Fi</title>\n' + cabeca, 1)
# tela falsa de Android (Samsung): monta com as letras embutidas
andr = os.path.join(aqui, '..', 'android')
subprocess.check_call([sys.executable, os.path.join(andr, 'montar.py')])
html_and = open(os.path.join(andr, 'www', 'android.html'), encoding='utf-8').read()
html_and = html_and.replace('<title>Bloqueio</title>', '<title>Bloqueio</title>\n<script>window.VERSAO_PLACA=' + repr(VERSAO) + ';</script>', 1)
arquivos = [('PAG_INDEX', html.encode('utf-8'), 'text/html; charset=utf-8'),
            ('PAG_PAPEL', open(os.path.join(www, 'ini', 'papel.jpg'), 'rb').read(), 'image/jpeg'),
            ('PAG_ICONE', open(os.path.join(www, 'icone.png'), 'rb').read(), 'image/png'),
            ('PAG_ANDROID', html_and.encode('utf-8'), 'text/html; charset=utf-8'),
            ('PAG_APAPEL', open(os.path.join(andr, 'papel.jpg'), 'rb').read(), 'image/jpeg')]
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
open(os.path.join(aqui, 'teste-android.html'), 'w', encoding='utf-8').write(html_and)
