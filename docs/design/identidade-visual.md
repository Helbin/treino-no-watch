# Identidade visual do SportOS Training

Desde 19/11/2026 o app usa a identidade do SportOS. Não havia um guia de marca em arquivo: os valores abaixo
foram tirados do portal (`packages/web` do repositório do SportOS) e dos arquivos de logo publicados nele. Se
existir um guia formal, ele vale mais que este documento: ajuste aqui e em `Theme.swift` / `BrandPalette.swift`.

## De onde vem cada coisa

| Elemento | Valor | Origem no portal |
|---|---|---|
| Cor da marca | `#00CFFA` (pressionado: `#00B8E0`) | Botão principal (`Button.tsx`) e o "OS" do logo |
| Texto sobre a cor da marca | `#060B12` | Fundo escuro do favicon. No portal o texto do botão é branco; no app ele é escuro, para dar contraste (11:1 contra 1,9:1) |
| Cor de destaque no modo claro | `#0E7490` | `cyan-700`, a cor dos links do portal sobre branco. O ciano da marca não dá contraste para texto em fundo claro |
| Superfície escura da marca | `#0F1923`, `#1A2A3A`, `#24384D` | Barra lateral e cartões do portal no modo escuro |
| Fundo e cartão (modo escuro) | `#060B12` e `#111B27` | Fundo e cartões do portal no modo escuro |
| Fundo e cartão (modo claro) | `#F8FAFC` e `#FFFFFF` | `slate-50` e branco |
| Linhas e preenchimentos | `#E2E8F0` / `#1A2A3A`, `#F1F5F9` / `#1A2A3A` | `slate-200`, `slate-100` |
| Sucesso, aviso, erro, informação | esmeralda, âmbar, vermelho, ciano | As mesmas escalas do portal |
| Cantos | 16 pt nos cartões, 14 pt nos botões | `rounded-2xl` e `rounded-xl` |
| Logo | Marca reduzida ("OS" ciano + "S") | `logo-reduced-dark.png` e `logo-reduced-light.png` |

## Onde está no código

- `BrandPalette.swift`: os valores, sem SwiftUI, com o teste de contraste (`scripts/testar-app.sh`).
- `Theme.swift`: `Brand.primary`, `Brand.ink…`, `Brand.background`, `Brand.surface`, `Brand.fill`, os botões
  (`PrimaryButtonStyle`, `CompactPrimaryButtonStyle`, `InkButtonStyle`) e o campo de texto (`BrandFieldStyle`).
- Listas e formulários: cada `List`/`Form` leva `.listRowBackground(Brand.surface)` no conteúdo e
  `.scrollContentBackground(.hidden)` com `.background(Brand.background)`. Sem isso o iOS desenha o cinza do
  sistema, que destoa no modo escuro. **Lista nova: copie o padrão de uma existente.**
- `Assets.xcassets`: `AccentColor` (ciano escurecido no claro, ciano da marca no escuro), `SportOSMark` (muda
  com o modo) e `SportOSMarkOnDark` (sempre a versão para fundo escuro).

## O que saiu

O azul-marinho (`#1B2556`) e o verde-limão (`#C0F43F`) do Treino no Watch. O limão continua só nas três barras
do ícone do app, que é o que o diferencia do ícone do SportOS na tela de início.

## Regras de uso

- O ciano da marca vai em fundo de botão, barra de progresso e destaque sobre superfície escura. Como cor de
  texto sobre fundo claro, use `Color.accentColor`.
- Texto sobre o ciano da marca é sempre `Brand.onPrimary`.
- Laranja e âmbar são só para atenção (ritmo fora da faixa, GPS fraco, pausa). Não são cores da marca.
- As cores das medalhas (céu, água, chama, bronze, prata, ouro) ficam restritas a medalhas e desafios.

## Tipografia

A fonte é a do sistema (San Francisco), sem o desenho arredondado que o app usava antes: é a mais próxima da
fonte do portal. Títulos em negrito; o itálico fica só no "Training" ao lado da marca.

## Como revisar as telas

No Simulador, com o build Debug: `-abaInicial N` abre uma aba e `-telaCaptura
ajustes|privacidade|claude|gravar|boasvindas|treino|relogio` abre uma tela interna por cima (ver
`docs/app/README.md` para os outros argumentos). Revisadas em 19/11/2026, nos modos claro e escuro: Hoje, Plano,
Equipe (sem conta), Você (Evolução, Medalhas, Recordes), Ajustes, Privacidade, Usar com o Claude, escolha do que
gravar, boas-vindas, detalhe do treino e conexão do relógio. **Não revisadas:** gravação em andamento, resumo
do treino feito, cartão de compartilhar, editor de treino, análise do treino e as telas de quem tem conta
(equipe, alunos, convites).
