# Log dos ajustes de interface (plano de 16/11/2026)

## D1, D2 e D5 — aba Plano e tela do treino (16/11, Fable)

- **D1** (`WorkoutDetailView.swift`): os botões de iniciar foram para a primeira seção. "Abrir no relógio" aparece para
  quem usa Apple Watch ou ainda não respondeu "Como você treina"; "Gravar com o iPhone" aparece para corrida ao ar
  livre ainda não feita (botão principal para quem treina sem Apple Watch). Na barra, "Editar" é um botão direto e
  "Duplicar" fica no menu "…".
- **D2** (`WeekView.swift`, `WeekDayRow`): a linha do treino é um `NavigationLink` para a tela do treino, com seta;
  arrastar e o menu de toque longo continuam. A coluna da data virou botão (44 pt) que abre o dia na aba Hoje; tocar
  em "Descanso" não faz mais nada.
- **D5** (`WeekView.swift`): semanas em rolagem vertical contínua (8 para trás, 16 para a frente ou até o último
  treino, teto de 80), cabeçalho por semana com resumo e etiqueta "Esta semana", botão "Hoje" na barra. As setas
  saíram. "Compartilhar esta semana" vale sempre para a semana atual. Diferença em relação ao plano: o cabeçalho não
  fica preso no topo (motivo na tarefa D5 do plano).
- Textos novos com inglês no catálogo; 3 chaves antigas removidas.
- Conferido: compila, `scripts/testar-app.sh` 119/119.
- **Não conferido no aparelho:** a aba abrir na semana atual; "Hoje" voltar para ela; arrastar um treino de uma semana
  para outra (a lista deve rolar sozinha na borda); toque longo (menu) e arrastar na mesma linha que agora é link;
  "Gravar com o iPhone" a partir de um treino aberto pela folha "Sem data" (a gravação abre por cima da tela
  principal e pode não aparecer com a folha aberta).

## A1, A2 e A3 — cores com contraste suficiente (16/11, Fable)

- **A1**: `BrandPalette.swift` (só Foundation) com as cores semânticas em pares claro/escuro e o cálculo de contraste
  da WCAG; `Theme.swift` ganhou `Brand.successText`, `warningText`, `dangerText`, `infoText`, `strengthText`, os
  fundos suaves e `Brand.onAccent`. 15 verificações novas em `scripts/testar-app.sh` (10 de texto, 4 de etiqueta e 1
  a mais que o plano: texto sobre a cor de destaque nos dois modos).
- **A2**: número do dia selecionado na aba Hoje usa `Brand.onAccent` (era branco sobre verde-limão no modo escuro,
  1,29:1). "Enviar convite" e "Continuar" (explicação do app Saúde) usam `LimeButtonStyle`; "Enviar" em "Enviar
  para…" ganhou `Brand.onAccent`. Os outros textos brancos ficam sobre azul-marinho ou foto e não mudaram.
- **A3**: situação do treino, textos de erro e aviso, musculação, "em dia / pedem atenção / sem treinar", desafios e
  convite usam as cores semânticas. Além da tabela do plano, entraram `Insight.Tone.color` e as cores do veredito em
  `WorkoutAnalysisView` (eram verde, laranja e azul do sistema em texto).
- Não mudou (fica para A4): fundos pastel (`Color.orange.opacity`, `Brand.peach/amber/mint`) e `WorkoutDoneView`.
- Conferido: compila, 134/134 verificações.
- **Não conferido no aparelho:** modo escuro na aba Hoje (dia selecionado), folha de convite, botão "Enviar" de
  "Enviar para…" (o sistema pode ignorar a cor do texto no estilo `borderedProminent`) e a etiqueta de situação.

## C1 e C2 — editor de treinos (16/11, Fable)

- **C1** (`WorkoutEditorView.swift`): "Cancelar" e o gesto de fechar a folha perguntam "Descartar as mudanças?" quando
  algo mudou; "Salvar" desabilitado vem com a frase do que falta; "Remover bloco" pede confirmação; o teclado ganhou
  o botão "OK" e some ao rolar (também no perfil de atleta, `AthleteProfileView`).
- Diferença em relação ao plano: treino novo **não** conta como alterado só por ser novo (cancelar um modelo sem
  mexer em nada fecha direto), e a comparação inclui dia e hora, que ficam fora do `draft`.
- **C2**: `onSave` virou `async throws`. No calendário do aluno, o editor só fecha depois de o servidor confirmar; se
  falhar, fica aberto com o alerta "Não foi possível salvar" e as mudanças preservadas. `StudentCalendarView.save`
  saiu.
- Conferido: compila, `scripts/testar-app.sh`.
- **Não conferido no aparelho:** modo avião ao salvar treino de aluno; a pergunta ao deslizar a folha para baixo (o
  gesto fica só bloqueado, a pergunta aparece em "Cancelar"); o botão "OK" acima do teclado numérico.

## B1 e B3 — botões de verdade e telas com letra grande (16/11, Fable)

- **B1**: os dias da faixa da aba Hoje são `Button` (o VoiceOver anuncia "selecionado"); em Você → "Treinos
  recentes", só a corrida é botão e ganhou seta (as outras atividades não abrem nada); "Próximo treino" na aba Hoje
  mostra seta no lugar das três barras de arrastar (`WorkoutRow(showsDragHandle:)`). A linha do Plano já tinha sido
  resolvida em D2. Não existe mais `onTapGesture` no app.
- **B3**: primeira abertura e a tela de preparar a gravação usam `ViewThatFits`: quando o conteúdo cabe, o desenho é
  o de antes; quando não cabe (letra grande, iPhone pequeno), rola. Diferença em relação ao plano, que pedia
  `ScrollView` direto: dentro de um `ScrollView` os espaçadores encolhem e a tela perderia a centralização no caso
  comum. Texto "em Perfil" virou "em Você → Ajustes → Treino". O rótulo do botão Gravar usa `caption2` com teto de
  tamanho; a tela de gravação tem teto em `accessibility1`.
- Conferido: compila, `scripts/testar-app.sh`.
- **Não conferido no aparelho:** Tamanho do Texto no máximo na primeira abertura e em Gravar → Corrida livre; o
  toque nos dias da faixa junto com o deslizar para trocar de semana.

## A4 e A5 — cartões pastel e convite (16/11, Fable)

- **A4**: o chip da sequência e o cartão de sugestão da aba Hoje, as etiquetas de etapa e o cartão da sequência no
  resumo do treino, e o cartão de avisos usam os fundos suaves que mudam com o modo (`accentSoft`, `warningSoft`,
  `successSoft`) e o texto próprio de cada um. No modo escuro eles eram creme e pêssego claros no meio da tela
  escura. O cartão "mudanças vindas da nuvem" usa o fundo padrão dos cartões.
- **A5**: no convite, o nome da assessoria fica azul-marinho quando a cor dela é clara (contraste com branco abaixo
  de 3:1) e branco nos outros casos. 2 verificações novas.
- Conferido: compila, `scripts/testar-app.sh` 136/136.
- **Não conferido no aparelho:** modo escuro na aba Hoje com sugestão, resumo do treino e convite de uma assessoria
  com cor clara (ex.: amarelo).

## B2 e B4 — alvos de toque e gravação legível de relance (16/11, Fable)

- **B2**: "Hoje" na faixa da aba Hoje (cápsula pequena, toque de 44 pt), "Ver" nos desafios, "Detalhes do treino" no
  cartão e "Recado"/"Semana que vem" na linha do aluno têm pelo menos 44 pt de área de toque. O "Hoje" da aba Plano
  já é um botão da barra desde D5.
- **B4** (`RecordingView.swift`): distância, ritmo atual e ritmo médio em `largeTitle` (encolhem até 60% se faltar
  largura); com faixa de ritmo na etapa, o rótulo vira "ritmo · segure", "ritmo · acelere" ou "ritmo · na faixa",
  além da cor; "Próxima etapa" virou uma cápsula de 44 pt; "Terminar" usa vermelho-tijolo (5,99:1 com branco, era
  3,06:1); "Pausar" tem 64 pt de altura.
- Conferido: compila, `scripts/testar-app.sh`.
- **Não conferido no aparelho (o mais importante desta etapa):** uma corrida guiada curta na rua; os três números
  grandes num iPhone pequeno (decisão 2 da seção 4 do plano: se apertar, passar para dois blocos grandes); a altura
  da faixa da aba Hoje com o botão "Hoje" aparecendo.

## C3, C4 e C5 — desfazer, erros e revisão de importação (16/11, Fable)

- **C3**: `InsightAction.undo` (antes de `perform`). Depois de "Encurtar…" na aba Hoje aparece o cartão "Treino
  encurtado." com "Desfazer" por 8 segundos; desfazer regrava o treino original.
- **C4**: `ErrorNote` em `Theme.swift` (ícone, texto e fundo suave; `.errorRow()` para linha de lista). Trocados os
  textos de erro soltos em Equipe, convite, login, recado, enviar para…, grupos, mural, painel web, link do treino,
  baixar dados e atividade da conta. Não fiz o passo 3 do plano (mover o erro para cima do botão): em todos os
  casos o erro já fica na mesma seção do botão ou logo depois dela.
- **C5**: na revisão de importação, envio de pessoa ou do Claude mostra "Decidir depois" (com a explicação de que
  volta a aparecer); planilha e link não têm mais esse botão nem fecham por gesto: a saída é importar ou descartar.
- Conferido: compila, `scripts/testar-app.sh`.
- **Não conferido no aparelho:** o cartão de desfazer (depende de haver uma sugestão "Encurtar" na semana), a nota
  de erro dentro das listas e a revisão de uma planilha que conflita.

## B5, D3 e D4 — resposta tátil, primeira abertura e ritmo padrão (16/11, Fable)

- **B5**: vibração na gravação (começar, pausar, retomar, troca de etapa e contagem regressiva), ao aplaudir no
  mural e ao salvar um treino. Trocas de dia e de semana na aba Hoje e os passos da primeira abertura não animam com
  "Reduzir movimento" ligado. Sem som.
- **D3** (`OnboardingView.swift`): nenhuma opção vem marcada e "Continuar" fica desabilitado até a pessoa escolher.
  Quem tem assessoria ou é professor pula só a escolha do primeiro treino e responde "Como você treina" antes de ir
  para a aba Equipe (antes saía direto e a pergunta nunca era feita). "Voltar" nesse caso volta ao passo 1. Quem
  toca em "Pular por agora" grava o perfil vazio.
- **D4**: `WorkoutTemplate.defaultEasyPace` (chave `ritmoLevePadrao`, gravada por `AutoProfile.snapshot` com o
  limite rápido do ritmo leve da pessoa, arredondado para 5 s; 6:15/km enquanto não houver dado). Vale para o
  editor (aquecimento, desaquecimento, corrida contínua, faixa de ritmo nova) e, além do plano, para os modelos de
  treino. Os tiros (4:50–5:00) não mudaram. Sem teste novo: `WorkoutTemplates.swift` não é compilado pelo
  `scripts/testar-app.sh`.
- Conferido: compila, `scripts/testar-app.sh`. Sem textos novos.
- **Não conferido no aparelho:** as vibrações (só existem no iPhone físico); a primeira abertura (precisa apagar e
  reinstalar o app de desenvolvimento); o ritmo padrão depois de o perfil automático ser calculado.

**Todas as 20 tarefas do plano de 16/11 estão feitas.** As decisões da seção 4 do plano (dois blocos grandes na
gravação, trava de toque) continuam abertas.

## Distância do iPhone, treinos repetidos e lista de atividades (17/11, Opus 5.5)

Corrida de 17/11 gravada no Apple Watch e no iPhone ao mesmo tempo: relógio 8,13 km, iPhone 9,10 km (+12%). Os pontos
do relógio (Strava, 1 por segundo) somam 7,97 km: o excesso veio do iPhone.

- **Distância** (`RecordingMath.swift`, `RunTracker.unbiased`): a velocidade do GPS tem ruído que só aumenta o tamanho
  medido (|medida|² ≈ v² + erro²). Simulado: ruído de 1,1 m/s a 7:13/km dá +12,2% (o que aconteceu); com a correção
  `√(medida² − erro²)`, −1,3%. Teste novo (sorteio fixo: +10,8% cru, −3,1% corrigido).
- **Treinos repetidos** (`WorkoutOverlap.swift`, testado): mesma modalidade com sobreposição de pelo menos metade do
  mais curto conta uma vez, ficando o do relógio. Volume da semana, desafios, medalhas, mural e Claude deixam de
  somar em dobro. O repetido continua em `HealthStore.allEntries` e `duplicateIDs`.
- **Parciais**: a análise lê a distância só do aparelho que gravou o treino (antes o treino do iPhone mostrava as
  parciais do relógio).
- **Você → Todas as atividades** (`ActivitiesView.swift`, pedido do Helbert): último ano do app Saúde por mês, com
  data, tipo, distância, duração, origem e a etiqueta "Repetida · não conta". Deslizar apaga o que foi gravado pelo
  iPhone neste app (treino, rota e amostras do app no horário). O iOS não deixa apagar o que outro app gravou.
- **Aviso** na preparação da gravação para quem usa Apple Watch; **rota no Saúde** passa a guardar o erro da
  velocidade; em Debug, cópia da última gravação em Documentos e "Exportar percurso da última gravação pelo iPhone"
  em Você → Ajustes → Avançado.
- **Não conferido no aparelho:** a próxima corrida nos dois aparelhos (a diferença deve cair para poucos %); apagar
  a corrida de hoje do iPhone pela lista nova; a análise do treino do iPhone com parciais próprias. A corrida de 17/11
  foi gravada sem o erro da velocidade na rota, então a exportação dela não permite refazer a conta exata.
