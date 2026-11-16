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
