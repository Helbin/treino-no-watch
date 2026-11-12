# Roteiro — dados completos do treino, mapa, compartilhamento e monetização

Cada etapa cabe em uma sessão curta do Claude, compila sozinha e entrega algo visível.
Para executar: abra uma sessão nesta pasta e peça **"faça a etapa N do ROTEIRO.md"**.
Ao terminar uma etapa, marque `[x]` e anote em uma linha o que ficou pendente.

## Diagnóstico (10/11/2026)

O app não depende do Strava e nunca dependeu: `HealthStore.swift` pede ao app Saúde só
três tipos (treino, distância, frequência cardíaca) e guarda só distância total, duração
e FC média. Tudo o que o Strava mostra sai do mesmo lugar (HealthKit) e o app pode ler
direto, bastando pedir as permissões e fazer as consultas. A decisão 8 do `CLAUDE.md`
(nada de Strava) continua valendo.

## Etapas

- [ ] **0. Versionar a pasta** (5 min, sem Claude se preferir)
  A pasta local não é um repositório git; o GitHub `Helbin/treino-no-watch` existe.
  Ligar os dois (`git init`, `remote add`, conferir diferenças antes de qualquer push)
  para que cada etapa vire um commit e possa ser desfeita.

- [x] **1. Permissões e resumo completo do treino** — feito em 10/11; compila no simulador
  (`xcodebuild … -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build`).
  Falta conferir no iPhone quais campos aparecem de fato e o valor da umidade.
  `HealthStore.metrics(for:)` devolve `WorkoutMetrics`; o `HKWorkout` fica em `HealthStore.workouts`.
  Arquivos: `HealthStore.swift`, novo `WorkoutMetrics.swift`, `Components.swift` (`DoneSummary`).
  - Ampliar `readTypes`: `HKSeriesType.workoutRoute()`, `activeEnergyBurned`, `runningPower`,
    `runningSpeed`, `runningStrideLength`, `runningVerticalOscillation`,
    `runningGroundContactTime`, `stepCount` (cadência), `vo2Max`, `heartRateRecoveryOneMinute`.
    O iOS mostra a folha de permissão de novo só para os tipos novos.
  - `WorkoutMetrics` carregado sob demanda (ao abrir o treino, não na lista): calorias,
    FC média/máxima, cadência, potência, passada, oscilação, tempo de contato, ganho de
    elevação (`HKMetadataKeyElevationAscended`), temperatura/umidade (metadados), indoor.
  - Guardar o `HKWorkout` (ou buscar por UUID) para as consultas das etapas seguintes.
  - Pronto quando: o cartão "o que foi feito" mostra todos os campos que existirem.

- [x] **2. Parciais e gráficos** — feito em 10/11; compila, sem teste no iPhone.
  `WorkoutAnalysis.swift` (trechos de 10 s, parciais, zonas, `stepResults(for:)`) e
  `WorkoutAnalysisView.swift` (abre por "Ver análise" no cartão do treino feito e ao tocar numa
  corrida do Histórico). Pendências: conferir no aparelho se o planejado × feito sai como
  "gravado pelo relógio" ou "estimado"; zonas usam a maior FC das últimas 12 semanas (falta um
  campo de FC máxima no perfil); parciais ainda sem elevação (depende da rota, etapa 3).
  Arquivos: `WorkoutMetrics.swift`, nova `WorkoutAnalysisView.swift`, `WorkoutDetailView.swift`.
  - Parciais por km (ritmo, FC, cadência, elevação) a partir das amostras de distância.
  - Séries de FC e ritmo ao longo do treino (Swift Charts) e tempo em cada zona de FC.
  - **Planejado × feito por etapa**: comparar cada etapa do `WorkoutSpec` com o trecho
    correspondente. Verificar no aparelho se o treino personalizado grava as etapas como
    `HKWorkoutEvent` (`.segment`/`.lap`) ou `workoutActivities`; usar o que vier.
  - Pronto quando: um intervalado mostra, tiro a tiro, ritmo alvo e ritmo feito.

- [x] **3. Rota no mapa** — feito em 10/11 (`RouteLoader.swift`); compila, sem teste no iPhone.
  Arquivos: novo `RouteLoader.swift`, nova `RouteMapView.swift`.
  - `HKWorkoutRouteQuery` (via `HKSampleQuery` de `workoutRoute` com predicado do treino)
    → `[CLLocation]`; desenhar com `Map` + `MapPolyline`, cor por ritmo.
  - A rota fica só no iPhone (não sobe para o servidor): custo zero e menos risco de privacidade.
  - Treino em esteira não tem rota: mostrar o resumo sem mapa.

- [x] **4. Cartão para redes sociais** — feito em 10/11 (`ShareCard.swift`); compila, sem teste no iPhone.
  Arquivos: novo `ShareCard.swift`.
  - `MKMapSnapshotter` para o mapa (o `ImageRenderer` não desenha `Map`) + traçado por cima,
    com distância, tempo, ritmo e nome do treino. Formatos 9:16 (stories) e 1:1.
  - Opção de fundo transparente (só traçado e números) para colar sobre uma foto.
  - Opção "esconder início e fim" (corta ~200 m das pontas) ligada por padrão.
  - `ShareLink` com a imagem.

- [x] **Extra: esteira e unidades** — feito em 10/11. `WorkoutSpec.indoor`, campo `local` no servidor
  e no painel, `indoor` no histórico; `Units.swift` (automático pela região, km ou milhas).
  **Pendente:** publicar o servidor (`server/`) para o campo `local` valer na nuvem.

- [x] **Junção do ramo `alertas-ritmo`** (10/11): alerta pelo RITMO ATUAL com folga e faixa
  completa nas etapas de esforço (decisões 1 a 3 do `CLAUDE.md`). Efeitos no roteiro:
  - Planejado × feito: as etapas só viram trechos de 1 km quando o alerta é pelo ritmo médio
    (`WorkoutBuilder.flatSteps` já segue isso). O veredito compara com o alvo do plano, sem a folga.
  - Etapa 5: com faixa completa, "lento demais" passa a ter sentido nas sugestões; usar o alvo do
    plano e citar a folga quando o treino ficou dentro do alerta mas fora do alvo.
  - Etapa 5b: o manual do Claude e os textos do servidor mudaram (v2.2.0); traduzir a versão nova.
  - Unidades: a folga do alerta é mostrada em s/km mesmo com milhas (ajustar junto da etapa 5).
  - Esteira: o suporte ao alerta por ritmo médio ainda é testado como corrida ao ar livre.

- [x] **5. Análise e oportunidades de ajuste** — feito em 10/11; compila, sem teste no iPhone.
  `Insights.swift` (seção "Oportunidades de ajuste" no Histórico): volume, semana planejada, peso
  do longão, aderência, eficiência, intensidade e VO2 máx. O histórico enviado ao servidor leva
  parciais por km e tempo por zona das 10 corridas mais recentes (`HealthStore.prefetchDetails`,
  coluna `historico.detalhes`), e o Claude vê isso em `ver_historico`. Pendências: padrão de
  "rápido demais" por etapa ao longo das semanas; campo de FC máxima no perfil; folga do alerta
  em s/mi.
  Arquivos: `HistoryView.swift`, novo `Insights.swift`; servidor: `worker.js` (tabela `historico`).
  - Tendências: ritmo na mesma FC, carga semanal e variação (regra dos 10%), distribuição
    leve × intenso (80/20), aderência ao plano, VO2 máx.
  - Frases prontas: "saiu rápido demais nos 2 primeiros tiros", "longão acima de 30% da semana".
  - Subir ao servidor só o resumo compacto (parciais e zonas, sem GPS), respeitando o
    consentimento existente, para o professor e o conector do Claude (`ver_historico`).

- [x] **Extra: dashboard (Fábio, 10/11)** — Histórico: "Esta semana" (planejado × feito, treinos
  cumpridos, próximo treino), "Rumo à prova" (perfil) e gráfico de 12 semanas planejado × feito
  (`PlanProgress.swift`, `DashboardViews.swift`). Professor: `GET /api/alunos/resumo` no painel (aba
  Alunos), no app (Pessoas) e no `listar_alunos` do Claude. Testes em `Tests/LogicaDoApp` e `server/test`.

- [x] **5b. Servidor em dois idiomas** — feito em 10/11 (servidor v2.3.0), **falta publicar**.
  Tradução na saída pelo `Accept-Language` (o app manda o idioma dele): erros da API, avisos,
  página inicial, política de privacidade, páginas de treino compartilhado e de convite. O manual
  do Claude manda responder no idioma da pessoa. Ficaram em português: painel web (`painel.html`),
  página `/claude`, telas de login/OAuth e as respostas das ferramentas do conector.
  O app já é pt/en (`Localizable.xcstrings`), mas o servidor só fala português: avisos gravados
  na tabela `avisos`, mensagens de erro, painel web, página inicial, política de privacidade e o
  manual do conector do Claude. Guardar o idioma do usuário na conta (o app manda o seu) e
  devolver textos nesse idioma; avisos novos como código + parâmetros em vez de frase pronta.
  Nomes de tabelas e colunas ficam em português: são internos e renomear só traz risco.
  Também fora do app por enquanto: unidades em milhas.

- [ ] **Nova interface (ramo `interface-nova`, protótipo aprovado em 10/11)**
  Protótipo: https://claude.ai/artifact/6MBzN4nypXnb5FQGgXXr4U (privado; compartilhar pela página).
  Feito em 10/11, compila, sem teste no iPhone:
  - Tema (`Theme.swift`: azul-marinho e verde-limão, fonte arredondada) e abas Hoje, Plano, Evolução, Turma, Perfil
    (as tags das abas não mudaram: 2 = Turma, 3 = Evolução).
  - Hoje (`TodayDashboard.swift`): saudação, sequência de semanas, meta da semana e sugestão com ação
    ("Encurtar … para X km", `Insights.shortenAction`).
  - Evolução (`EvolutionSections.swift`, `Journey.swift`): nível (100 km por nível no ano), recordes pessoais
    (`RecordsStore`, arquivo `recordes.json` no iPhone: 1 km, 5 km, 10 km, meia e mais longa) e conquistas.
  - Treino concluído (`WorkoutDoneView.swift`): abre sozinho ao voltar ao app depois de um treino; aviso pós-treino
    com o app fechado (`WorkoutNotifier`, entrega em segundo plano do app Saúde).
  - Primeira abertura (`OnboardingView.swift`): três passos; só para quem não tem treinos nem conta.
  - Cartão: destaque de recorde e nome da assessoria (professor) como marca.
  - O app passou a ler um ano de treinos do Saúde; para o servidor continuam indo só 12 semanas.
  - Turma (`TurmaViews.swift`): contadores (em dia, pedem atenção, sem treinar) e filtro "Precisam de você",
    sobre a visão geral dos alunos que o Fábio fez (`/api/alunos/resumo`).
  - Marca da assessoria: o professor grava nome e logo (aba Turma → Marca da assessoria; servidor v2.4.0,
    tabela `marcas`, rotas `/api/marca`); o aluno escolhe a marca no cartão e a logo aparece.
  - Painel web e páginas públicas com a identidade nova (azul-marinho, verde-limão, cantos arredondados). Quem tem
    professor com marca vê a logo, o nome e a cor da assessoria no painel (`applyBrand` em `painel.html`); a cor
    (`marcas.cor`, servidor v2.5.0) também pinta o traçado no cartão. O professor escolhe a cor em Turma → Marca.
  - Perfil de atleta automático (`AutoProfile.swift`): volume, corridas por semana, corrida mais longa e ritmo leve
    calculados do app Saúde; o retrato (com recordes, VO2 máx e sequência) sobe no campo `momento_saude` do perfil
    por `PATCH /api/usuarios/eu/perfil`, só com o Saúde compartilhado, e some ao desligar. O Claude lê em `ver_perfil`.
  Falta:
  - Editar a marca (nome, cor, logo) pelo painel web; hoje só pelo app.
  - O retrato `momento_saude` vai em português e km, mesmo para quem usa o app em inglês ou milhas.
  - **Publicar o servidor v2.4.0** (sai sozinho quando o ramo for para a `main`) e testar no iPhone.
  - **Regra de plano pago para a logo**: hoje qualquer professor pode gravar a marca (depende da etapa 6).
  - Alertas da turma que o servidor ainda não calcula: etapas acima do alvo e recordes dos alunos.
  - Política de privacidade ainda não cita a marca da assessoria (nome e logo do professor); ao incluir,
    subir `PRIVACY_VERSION`.
  - Aba Plano e editor ainda com o visual antigo; cartão do treino do dia com o botão único do protótipo.
  - Sequência, nível e recordes ficam só no iPhone (trocar de aparelho recalcula a partir do app Saúde).

- [ ] **Sono, prontidão e treinador padrão no Claude** — planejado em 11/11, em 6 fases:
  ver [PLANO-PRONTIDAO.md](PLANO-PRONTIDAO.md). Nada desenvolvido ainda.

- [ ] **6. Monetização (compra única, sem anúncios)**
  Arquivos: novo `ProStore.swift` (StoreKit 2), nova `PaywallView.swift`, pontos de bloqueio.
  - Antes: publicar com conta Apple Developer própria (a receita vai para o dono da conta)
    e inscrever no App Store Small Business Program (comissão de 15%).
  - Ver a divisão grátis × Pro na seção abaixo.

- [ ] **7. Android (futuro)**
  Não reescrever o iOS. Quando chegar a hora: app Android separado (Kotlin ou Flutter)
  usando Health Connect (leitura + treinos planejados) sobre o mesmo servidor e o mesmo
  formato `TreinoDTO`. Até lá, manter regra de negócio nova no servidor sempre que possível.

## Monetização — recomendação

Grátis com desbloqueio **Pro em compra única** (não consumível), sem anúncios e sem mensalidade.

| | Grátis | Pro (uma vez, ~R$ 39,90 a 49,90) |
|---|---|---|
| Calendário, editor, envio ao relógio | ✓ | ✓ |
| Importar planilha, alertas de ritmo | ✓ | ✓ |
| Resumo básico do treino feito | ✓ | ✓ |
| Parciais, zonas, planejado × feito | últimos 7 dias | ✓ |
| Mapa da rota | ✓ | ✓ |
| Cartão para redes sociais | com marca do app | sem marca, todos os formatos |
| Tendências e sugestões de ajuste | — | ✓ |
| Conector do Claude, Calendário do iPhone | — | ✓ |
| Professor | até 2 alunos | alunos ilimitados (ou pacote "Professor" à parte) |

Por quê:
- **App pago na loja**: sem período de teste, pouca gente compra sem experimentar.
- **Anúncios**: rendem centavos com poucos usuários, pioram a tela de treino e complicam
  a privacidade de um app que lê dados de saúde.
- **Compra única** só se sustenta se o custo por usuário for quase zero: por isso a rota
  e as séries ficam no aparelho e o servidor continua no plano gratuito da Cloudflare.
- O cartão grátis com a marca do app é a divulgação.
- Único ponto com custo recorrente real é professor com muitos alunos; se isso crescer,
  reavaliar um plano só para professores.
