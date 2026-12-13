# Mosaic — melhorias para o futuro (anotado em 13/12/2026)

Nada disto está feito no Mosaic ainda. São ideias que surgiram nos testes do Post-It no PeekMadu,
que usa a mesma limpeza da escrita (`escritaLimpa` em `fonte/app.js`).

## 1. Círculo em volta de uma palavra emendada (cursiva) não some

**O problema:** a limpeza primeiro calcula a altura de uma letra (`ref`), pela mediana da altura dos riscos.
Depois só considera "círculo/desenho" o que é bem maior que `ref` (`tam < ref * 2.4` é ignorado).

- Palavra com vários riscos separados (letra de forma, "teste"): a mediana sai do tamanho de uma letra → o círculo some.
- Palavra emendada com 1 ou 2 riscos ("ovo", "casa" em cursiva) + círculo: a mediana fica entre a palavra e
  o próprio círculo, `ref` vira o tamanho do círculo, e o círculo não parece grande → **não some**.
- Também falha a regra do "dentro": ela pede pelo menos 2 riscos dentro do círculo (`dentro >= max(2, ...)`),
  e a palavra emendada é 1 risco só.

**No Mosaic é raro** (nome e sobrenome, quase sempre em letra de forma, muitos riscos; e tem a rede de segurança
que lê de novo com os riscos descartados), mas pode acontecer com nome curto em cursiva e círculo em volta.

**A correção (a mesma feita no PeekMadu 2.1):** ANTES de medir as letras, procurar o risco que dá a volta em
torno dos outros e tirá-lo da conta:
- dá a volta: os pontos cobrem quase todos os ângulos em volta do centro da caixa dele (fechado ou com uma
  abertura pequena) e ficam perto da borda (em anel), não no meio — assim uma palavra cursiva comprida não é
  confundida com círculo;
- tem os outros riscos dentro (o centro deles dentro da caixa dele), e a escrita de dentro é bem menor que ele;
- vale com 1 risco só dentro.
Depois de tirar o círculo, medir `ref` só com o resto. Os pedacinhos da emenda do círculo (o "ganchinho" onde
a caneta fecha a volta) saem pela regra que já existe dos riscos em cima da borda do anel.
Se sobrar só o círculo (nada dentro), não apagar nada.

## 2. Círculo e riscos somem sozinhos com a pausa de 3 s (como no PeekMadu e na Iarvel)

Hoje no Mosaic a escrita vai se juntando até ele apertar o volume (e só zera quando começa uma escrita nova
DEPOIS da leitura). Assim, o círculo de checagem que o mágico desenha antes fica junto com o nome.

**Melhoria:** usar a regra do PeekMadu — 3 s sem a caneta encostar "fecha" aquela escrita; o próximo toque
de verdade da caneta (andando, não um sinal solto) apaga tudo e começa do zero. Assim o círculo de checagem
some antes de o espectador escrever, e a escrita do nome vem limpa. A eliminação do círculo (item 1) fica
como rede de segurança, para quando o espectador começa a escrever antes dos 3 s.
Cuidado: um nome escrito devagar (pausa maior que 3 s entre nome e sobrenome) não pode ser cortado —
talvez usar uma pausa maior no Mosaic (ex.: 5 s) ou só zerar se o círculo for reconhecido como círculo.

Ricardo pediu que esse tempo de pausa fique AJUSTÁVEL no menu (como o "Auto-cleanup countdown" da Iarvel,
uma roleta em segundos), para aumentar se alguém escrever devagar.

## 3. Outras ideias que apareceram

- Grossura do traço ajustável na escala da Iarvel (1 a 10; cada número ≈ 1 ponto da tela, ≈ 2,2 px no relógio),
  se um dia a escrita do Post-It aparecer na tela do Mosaic de forma maior (hoje aparece na "ilha" ao segurar o Instagram).
