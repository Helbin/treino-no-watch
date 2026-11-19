# Ícone do app

## Ícone atual: SportOS Training (19/11/2026)

Com a troca de nome, o ícone passou a usar a marca da SportOS. Arquivos em `sportos-training/`:

- `marca-sportos.png`: a marca reduzida da SportOS ("OS" em ciano e "S" em branco), a mesma do portal (`packages/web/public/logo-reduced-light.png` no repositório do SportOS).
- `gerar-icone.swift`: monta o ícone. Fundo escuro da marca com um degradê leve, a marca em cima e, embaixo, três barras subindo em verde-limão (`#C0F43F`), inclinadas como as letras. As barras vêm do ícone anterior e dizem "treino"; o verde-limão é a cor de destaque do app.
- `icone-1024.png`: o resultado.

Para gerar de novo: `swiftc -O -o /tmp/icone docs/design/icone/sportos-training/gerar-icone.swift && /tmp/icone docs/design/icone/sportos-training/marca-sportos.png saida.png` (acrescente `gray` no fim para a versão monocromática).

Instalado em `Treino Watch/Assets.xcassets/AppIcon.appiconset`, com os mesmos nomes de arquivo: `AppIcon-1024.png` (claro) e `AppIcon-1024 1.png` (escuro) são a mesma imagem, porque o fundo já é escuro; `AppIcon-1024 2.png` (tinted) é a versão em tons de cinza. Sem transparência, sem cantos arredondados e sem réplica de produto da Apple, que era a ressalva do ícone anterior.

O que vem abaixo é o histórico do ícone anterior (o relógio com as barras).

## Referência
- `referencia/treinowatch_ico.jpeg`: 1024×1024. Visualmente igual ao ícone que está hoje no app (`Treino Watch/Assets.xcassets/AppIcon.appiconset`). Mostra um relógio com 3 barras verde-limão subindo, sobre um degradê de azul-marinho para azul-petróleo.

## Variações geradas no Buzzy (10/11/2026)
Projeto no Buzzy: `6af30ecd4d087bdfd96cb867`. Direção escolhida: **refinar o mesmo conceito** (mais profundidade, luz e acabamento, mesma composição).

| Arquivo | Modelo | Observações |
|---|---|---|
| `buzzy/v1-nano-banana-pro.png` | Nano Banana Pro, 2K, 1:1 | Relógio fotorrealista, degradê diagonal fiel à referência, barras com brilho. O relógio ocupa menos da tela, então as barras ficam pequenas em tamanhos reduzidos. |
| `buzzy/v2-gpt-image-2.png` | gpt-image-2, 2k, 1:1 | Relógio maior e fosco, barras mais legíveis, degradê mais vertical e escuro. |

Prompt usado nas duas (o mesmo):

> iOS app icon artwork, square full-bleed 1:1 canvas, NO rounded corners, NO border, NO text. Use the reference image as the exact concept and composition: a front-facing Apple-Watch-style smartwatch centered, light silver band at top and bottom, digital crown on the right side, black screen showing three ascending rounded bars in vivid lime green (#C0F43F), like a training progress chart. Background: smooth diagonal gradient from deep navy (#1B2556, top-right) to teal blue (#0F4F66, bottom-left), filling the entire canvas edge to edge. Refine it into a premium, polished iOS icon: subtle soft lighting and depth on the watch case (gentle highlights, light brushed-aluminum finish), a faint glossy reflection on the glass screen, a soft glow emanating from the lime bars, a soft ambient shadow beneath the watch. Clean, modern Apple Human Interface Guidelines style, bold simple shapes that stay readable at small sizes, watch centered with comfortable padding. No extra elements, no letters, no logos, no watermark.

## Requisitos do ícone no iOS
- Quadrado de 1024×1024 em PNG, sem transparência e sem cantos arredondados (o iOS aplica a máscara).
- O catálogo do app tem três versões: clara, escura e "tinted" (monocromática).
- As diretrizes da Apple (Human Interface Guidelines) pedem para **não usar réplicas de produtos Apple** no ícone. Um relógio fotorrealista com a pulseira esportiva e a coroa digital fica perto demais de um Apple Watch. A referência atual, mais estilizada e plana, corre menos esse risco.

## Situação
**Aprovada a v1 (Nano Banana Pro)** pelo Fábio em 10/11/2026, ciente da observação sobre réplica de produto Apple. Instalada em `Treino Watch/Assets.xcassets/AppIcon.appiconset` (os nomes dos arquivos e o `Contents.json` não mudaram):
- `AppIcon-1024.png` (claro): v1 reduzida para 1024×1024 (LANCZOS), RGB, sem transparência.
- `AppIcon-1024 1.png` (escuro): a mesma imagem, porque o fundo já é escuro. O ícone anterior também usava a mesma imagem nas três versões.
- `AppIcon-1024 2.png` (tinted): a v1 em tons de cinza; o iOS aplica a cor escolhida pela pessoa.

O app compilou com o ícone novo (`BUILD SUCCEEDED`). O ícone anterior continua no histórico do git e, em JPEG, em `referencia/`.
