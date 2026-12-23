# Gera www/cartas/*.png (52 cartas sem fundo) a partir dos desenhos em vetor.
# Uso: python3 cartas.py <pasta dos SVG do Chris Aguilar (Vectorized Playing Cards, LGPL 3)> <AS.svg do Byron Knoll (domínio público)>
# O Ás de Espadas usa os cantos da 1ª coleção e o naipe grande do meio da 2ª.
import sys, os, subprocess, numpy as np
from PIL import Image
A, AS2 = sys.argv[1], sys.argv[2]
saida = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'www', 'cartas')
def raster(svg, w):
    subprocess.run(['rsvg-convert', '-w', str(w), '-b', 'white', svg, '-o', '/tmp/c.png'], check=True)
    a = np.asarray(Image.open('/tmp/c.png').convert('RGB')).copy(); h = a.shape[0]
    b = int(w * .014); a[:b] = 255; a[-b:] = 255; a[:, :b] = 255; a[:, -b:] = 255   # sem a borda da carta
    y, x = np.mgrid[0:h, 0:w]; k = w * .045
    for m in (x + y, (w - 1 - x) + y, x + (h - 1 - y), (w - 1 - x) + (h - 1 - y)): a[m < k] = 255
    return a
for n in 'A 2 3 4 5 6 7 8 9 10 J Q K'.split():
    for s in 'SHCD':
        a = raster(os.path.join(A, n + s + '.svg'), 1000); h, w = a.shape[:2]
        if n + s == 'AS':
            a[int(h * .25):int(h * .75), int(w * .22):int(w * .78)] = 255
            g = raster(AS2, 1000); gh = g.shape[0]
            c = g[int(gh * .15):int(gh * .85), int(1000 * .21):int(1000 * .79)]
            ys, xs = np.where(c.min(2) < 128); c = c[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
            y0, x0 = (h - c.shape[0]) // 2, (w - c.shape[1]) // 2; a[y0:y0 + c.shape[0], x0:x0 + c.shape[1]] = c
        f = a.astype(np.float32) / 255; al = 1 - f.min(2); cor = np.where(al[..., None] > 0, (f - (1 - al[..., None])) / np.maximum(al[..., None], 1e-4), 0)
        im = Image.fromarray(np.dstack([cor.clip(0, 1) * 255, al * 255]).round().astype(np.uint8), 'RGBA')
        im.save(os.path.join(saida, n + s + '.png'), optimize=False)
print('ok')
