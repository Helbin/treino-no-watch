# Treino no Watch — contexto do projeto

App iOS pessoal (SwiftUI, iOS 18+, só iPhone) que mantém um **calendário de treinos** (corrida e musculação) e o **sincroniza com o app Exercício do Apple Watch** via WorkoutKit. Lê o histórico no app Saúde (HealthKit, só leitura). Tem **contas** (Sign in with Apple; Google opcional) num servidor Cloudflare (pasta `server/`): calendário na nuvem, professor ↔ aluno, amigos, conector MCP do Claude por usuário, links públicos e painel web. Usuário: o próprio dono (conta Apple Developer paga). Interface em português do Brasil.

## Abas
1. **Hoje** (`TodayView`): faixa no topo com os 7 dias da semana (hoje selecionado ao abrir; setas/deslizar trocam de semana; ponto por treino, verde = feito, roxo = força). Abaixo, os detalhes do dia escolhido (`WorkoutFullCard`: situação, o que foi feito, descrição, Abrir no relógio, Editar, menu com Duplicar/Mover/Enviar para…/Apagar) e o próximo treino.
2. **Semana** (`WeekView`): resumo compacto, cabe na tela sem rolar (linhas de 7 dias, um treino por linha). Tocar no dia abre a aba Hoje nele. Arrastar treino para outro dia move e reenvia ao relógio. Importar, compartilhar e + na barra. Também guarda `MoveSheet` e `IssuesBox`.
3. **Pessoas** (`PeopleView.swift`): login; meus alunos (→ `StudentCalendarView`: semana do aluno, criar/editar/duplicar/apagar, copiar para o meu calendário), meus professores, amigos; convites (aluno/professor/amigo) e "Tenho um código".
4. **Histórico** (`HistoryView`): km por semana (Swift Charts) e treinos recentes do app Saúde.
5. **Ajustes** (`SettingsView`): alertas, relógio (janela de dias), notificações, Calendário do iPhone (`PhoneCalendarSection`), calendário, **Conta** (painel web por código, copiar endereço do conector do Claude, sair, apagar conta), app Saúde, Avançado (endereço alternativo do servidor).

## Editor de treinos (diferencial em relação ao Runna)
- `WorkoutEditorView.swift`: criar, editar e duplicar. `onSave` opcional manda o treino para outro destino (calendário de um aluno); sem ele, salva no calendário do app. `context` mostra de quem é o calendário.
- `WorkoutTemplates.swift`: modelos (leve, intervalado, limiar, progressivo, longão, musculação, em branco).
- `WorkoutBuilder.expandedBlocks`: com alerta pelo ritmo médio, etapas acima de 1,5 km com alerta vão ao relógio como repetições de 1 km; com o ritmo atual (padrão), vão como estão.

## Arquivos
- `Models.swift` — WorkoutSpec (Codable), BlockSpec, StepSpec, GoalSpec, PaceRange.
- `PlanStore.swift` — calendário (`Application Support/calendario.json`), importação com confirmação (`PendingImport`), edição, **relógio** (`syncWatch`), **caixa de entrada** (`pullInbox`: Claude e pessoas) e **nuvem** (`syncCloud`).
- `AccountStore.swift` — conta: login Google e **login Apple** (capability e entitlement ligados no time do Fábio). O botão da Apple só aparece quando o servidor lista o bundle do app em `/api/config` (`apple_bundles`) e `ServerSettings.appleSignInAllowed` é true; com o Personal Team (sem a capability), deixe a flag false e tire a chave `com.apple.developer.applesignin` do .entitlements só na pasta local. Também guarda a declaração de idade (`needsAgeConfirmation`). O servidor já aceita os dois logins, `/api/eu`, pessoas, convites, envio e agendamento para alunos. Sessão no Keychain (`ServerSettings.sessionKey`).
- `ServerClient.swift` — `ServerSettings` (endereço padrão `https://treino-no-watch.helbert-kreitlow.workers.dev`; o endereço alternativo `servidorURLv2` só vale em build Debug), `Keychain`, tipos e chamadas da API (inclusive `exportData`, `activity`).
- `PrivacyViews.swift` — `HealthIntroView` (explica o app Saúde antes do pedido do sistema), `ExportDataRow` ("Baixar meus dados"), `AccountActivityView` ("Atividade da conta").
- `PeopleView.swift` — `AccountSignInView`, `PeopleView`, `StudentCalendarView` (com perfil do aluno e aviso quando ele não compartilha o Saúde), `SendToPersonSheet`.
- `AccountViews.swift` — `PrivacySettingsView` (consentimento do Saúde; aparece uma vez depois do login), `AthleteProfileView` (seu perfil ou de um aluno), `ConnectClaudeView` (passo a passo do conector, pedidos de exemplo, texto modelo sem conector), `NoticesCard` (avisos do professor na aba Hoje), `DisclaimerText`.
- `HealthStore.swift` (só pede acesso depois da explicação: `allowed`, `allowAndLoad`, `checkPreviousRequest`), `WorkoutBuilder.swift`, `TreinoDTO.swift` (formato JSON do servidor; `spec(id:)` converte mantendo o id), `PlanParser.swift` (inclui `TextNorm`), `SpreadsheetReader.swift`, `PlanExporter.swift`, `Formatting.swift`, `Components.swift`, views.
- Projeto: `Treino-Watch-Info.plist` (documentos .xlsx/.csv, esquema `treinowatch`), `Treino-Watch.entitlements` (HealthKit e Sign in with Apple). Bundle `com.treinonowatch.app`, time `977NS3PN62` (Fábio).

## Links do app (`treinowatch://`)
- `importar?url=<url do .json>` — importa treinos de um link público.
- `convite?codigo=<código>` — abre a aba Pessoas com o convite para aceitar.
- `auth?token=…` — volta do login com Google (tratada pela janela de login).
- `treino?id=<uuid>` — abre o dia do treino na aba Hoje (link dos eventos do Calendário do iPhone).

## Formato da planilha (aba "Treinos")
Treino | Data | Hora | Atividade | Etapa | Meta | Ritmo rápido | Ritmo lento | Bloco | Repetições | Observações
- Nome na 1ª linha do treino; linhas seguintes em branco continuam. Mesmo nome com outra data = treino novo.
- Atividade: vazio/Corrida, ou Musculação (etapas opcionais).
- Prefixo de data no nome ("Ter 10/11 · …") vira a data se a coluna Data estiver vazia.

## Decisões tomadas de propósito (não reverter sem conversar)
1. **Alertas pelo RITMO ATUAL com folga** (desde 10/11; `AlertSettings`, Ajustes → Alertas de ritmo). Etapas de esforço levam a faixa inteira do plano mais a folga para cada lado (padrão 10 s/km; ex.: alvo 5:10–5:30 → alerta fora de 5:00–5:40). Ritmo médio da etapa continua como opção (`alertaMetrica = media`). Motivo: com ritmo médio + só o limite rápido, o treino de ritmo de 10/11 ficou sem referência do mínimo (o relógio mostrava 5:10–30:00).
2. **"Só rápido demais"** (`alertaSoRapidoDemais`, padrão ligado) vale só para aquecimento, desaquecimento e recuperação.
3. Trechos longos divididos em etapas de 1 km **só quando o alerta é pelo ritmo médio**. Com o ritmo atual, as etapas vão como estão no plano.
4. **Relógio**: a cada mudança e ao abrir o app, o relógio fica igual ao calendário na janela de N dias (padrão 14). Assinaturas em `assinaturasAgendadas`. Casamento por `plan.id` = id do treino. Limite 50.
5. **Importação que conflita** (mesmo dia + mesma modalidade) pede confirmação. Vale para planilha, link, Claude e envios de pessoas.
6. **Nuvem** (`syncCloud`): o app guarda em `nuvemConhecidos` a assinatura (CSV) de cada treino como está no servidor; o que difere sobe, o que sumiu é apagado lá; o servidor devolve o que mudou desde `nuvemCursor` (horário do servidor). Quem grava por último vence; o que mudar no iPhone durante a sincronização vence e sobe na rodada seguinte. Trocar de conta zera o estado e sobe tudo.
7. **Professor edita o calendário do aluno direto** (servidor). "Enviar para…" vai para a caixa de entrada (com confirmação); "Agendar" (só alunos) grava direto.
8. **Dados do app Saúde só com consentimento** (Ajustes → Conta → Privacidade; chaves `compartilharSaudeProfessores`/`compartilharSaudeClaude`, espelho da conta). Sem consentimento o app manda só situações que não vêm do Saúde (sem "Feito"/"Não registrado", sem resumo, sem histórico). O servidor também filtra por quem está vendo. Nada de Strava (termos da API).
10. **Conector do Claude com OAuth**: endereço único `…/mcp`; o endereço pessoal antigo fica em "Avançado" no painel. O servidor manda ao Claude um manual do treinador (consultar perfil e histórico, princípios de progressão, formato do app, pedir confirmação).
13. **Avisos de mudança no plano**: com o app aberto, cartão na aba Hoje (avisos do servidor quando professor/Claude mudam; senão, resumo `CloudChanges.summary` do que chegou pela nuvem, ex.: painel web). Com o app fechado: `BackgroundRefresh` (BGAppRefreshTask `com.helbertkreitlow.treinonowatch.atualizar`, `UIBackgroundModes = fetch` no Info.plist) sincroniza, atualiza o relógio e posta notificação local; ids já notificados em `notificacoesEnviadas`. O iOS decide quando roda (não é instantâneo). **Em espera:** push instantâneo pelo servidor (APNs) — exige time pago (Personal Team não tem Push Notifications) e chave .p8 da conta do Fábio.
12. **Ajustes pelo Claude**: `enviar_treinos` só adiciona (vai para a caixa de entrada, com revisão). Mover, trocar ou apagar treinos existentes é com `alterar_treino`/`apagar_treinos` pelo id (grava direto na nuvem; o app sincroniza e mostra aviso "Claude moveu…"). Na revisão de importação, treinos de outra modalidade nos dias que recebem treino novo aparecem em "Já estão nesses dias" para a pessoa escolher o que sai (`PendingImport.sameDay`). Motivo: em 9/11 o Claude tentou trocar longão e força de dia com `enviar_treinos` e o app duplicou.
11. **Avisos**: mudanças do professor no calendário ou perfil do aluno geram aviso (cartão na aba Hoje, "Entendi" marca como lido).
9. Swift 5 com isolamento padrão na MainActor; `isAuthorized` em PlanStore roda fora da MainActor.
15. **LGPD — dados de saúde** = o que vem do app Saúde + lesões e restrições do perfil (`restricoes`). Os dois seguem o mesmo consentimento; sem ele, professores e o Claude não veem nem alteram lesões (o servidor preserva o valor). Consentimentos e declaração de idade ficam em `consentimentos_log` com a versão do texto (`PRIVACY_VERSION`). Mudou a política ou o texto do consentimento → suba a versão.
16. **Retenção**: prazos em `RETENCAO` (worker.js), aplicados por `cleanup()` uma vez por dia e mostrados na política. Treino apagado fica 90 dias (para os aparelhos saberem) e some.
17. **Atividade da conta** (tabela `auditoria`): logins, privacidade, conexões, conector e acessos de professores e do Claude aos dados de outra pessoa; a pessoa vê no app e no painel. Ao criar uma leitura nova de dados de outra pessoa, registre com `audit(..., dedupe: true)`.
18. **Segurança web**: CSP com nonce em todas as páginas (`html()` põe o nonce em todo `<script>`); não usar `onclick=`/atributos de evento. Observações e nomes vão ao Claude marcados como "texto do usuário" (proteção contra instruções escondidas).
19. **Endereço pessoal antigo do conector** (`/mcp/<token>`): os existentes valem até 31/01/2027; contas novas começam sem; novo vale 90 dias.
20. **App Saúde**: o app explica o que lê antes do pedido do sistema (`HealthIntroView`); quem já tinha liberado não vê de novo.
14. **Calendário do iPhone** (`CalendarMirror`, Ajustes → Calendário do iPhone, desligado por padrão): espelho de mão única via EventKit (acesso total, `NSCalendarsFullAccessUsageDescription` no Info.plist). Cria o calendário "Treinos" no iCloud (ou local) ou usa um escolhido pela pessoa (inclusive Google/Outlook). Evento por treino dos últimos 30 dias em diante; sem hora = dia inteiro; feito ganha ✓; lembrete configurável (padrão 30 min, só para o que ainda vai acontecer). Mapa treino→evento em `calendarioEventos`; cada evento tem o link `treinowatch://treino?id=` (recupera o mapa e abre o dia do treino na aba Hoje). Roda junto com o relógio (`scheduleSync`, `refreshAll`, `BackgroundRefresh`). Editar o evento no Calendário não muda o treino e é desfeito na próxima sincronização.

## Servidor (`server/`)
- Fonte: `src/worker.js` + `src/painel.html`; `node build.mjs` gera `dist/worker.js` (arquivo único, painel embutido). Banco **D1** (binding `DB`), tabelas criadas sozinhas.
- Publicado em `https://treino-no-watch.helbert-kreitlow.workers.dev` (conta Cloudflare do usuário, plano gratuito). Painel: `/painel`. Página inicial `/` e política de privacidade `/privacidade` (exigidas pelo Google).
- Variáveis (não secretas): `APPLE_AUDIENCES` (padrão = bundle id), `GOOGLE_CLIENT_ID` (vazio = Google desligado), `TESTFLIGHT_URL`, e os dados da empresa para a política: `CONTROLADOR` (SportOS), `CONTROLADOR_CNPJ`, `CONTROLADOR_ENDERECO`, `RESPONSAVEIS`, `CONTATO_PRIVACIDADE`, `CONTATO_TELEFONES` (ver `docs/empresa/dados-cadastrais.md`).
- Detalhes, rotas e como republicar: `server/LEIA-ME.md`. TestFlight: `PUBLICAR-TESTFLIGHT-FABIO.md` (a equipe do Fábio é Individual: Admin não acessa certificados, então quem arquiva e envia é o Fábio; em 9/11 o Xcode mostrava X em Certificates, Identifiers & Profiles). `ITSAppUsesNonExemptEncryption = NO` no Info.plist. Versão antiga em `server/_antigo/`.

## Como trabalhar neste projeto
- **Testes**: servidor `cd server && npm ci && npm test` (15 cenários, servidor local); lógica do app `scripts/testar-app.sh` (planilha, TreinoDTO, CSV, WorkoutBuilder — roda no Mac). Mudou regra de negócio ou de privacidade → acrescente um teste.
- **Enviar ao TestFlight pela linha de comando** (Mac do Fábio): `ASC_KEY_ID=… ASC_ISSUER_ID=… scripts/enviar-testflight.sh` (build = AAMMDDHHMM UTC; `SO_GERAR=1` só gera). Publicar o **servidor antes** do app quando a versão do app depender de rota nova.
- **Servidor**: `.github/workflows/servidor.yml` testa e publica na `main` (precisa dos segredos da Cloudflare no repositório).
- **Documentos e referências** ficam em `docs/` por assunto (design, segurança, LGPD, capturas do app).
- Compilar e rodar no iPhone físico (WorkoutKit não envia ao relógio a partir do simulador).
- O Claude do chat edita os arquivos direto nesta pasta, mas não compila: erros de compilação voltam por print.
- **Repositório e TestFlight**: código em `github.com/Helbin/treino-no-watch` (privado; o Fábio é colaborador). A pasta do Mac é um clone git desse repositório (desde 10/11) e **o repositório é a fonte da verdade**: Helbert e Fábio commitam nele, então antes de começar uma etapa faça `git pull` e trabalhe em branch; push na `main` só quando combinado. O push na `main` gera a versão no TestFlight (Xcode Cloud ou `scripts/enviar-testflight.sh`, conta do Fábio). Não mudar a equipe (`DEVELOPMENT_TEAM = 977NS3PN62`) nem o bundle id (`com.treinonowatch.app`); com o Personal Team, mude só localmente e não commite. O Claude Code compila para conferir com `xcodebuild -scheme "Treino Watch" -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build`.
- **Idiomas (pt-BR base, inglês)**: textos de tela ficam em `Localizable.xcstrings` (e `InfoPlist.xcstrings`); a chave é o texto em português. Texto novo em `Text("…")` entra sozinho; em contexto de `String`, usar `String(localized: "…")`. Valores gravados (`ActivityKind`, `StepKind`, `SyncStatus.code`, planilha, servidor) continuam fixos em português: na tela use `.label`. Datas e números por `Fmt` (idioma do app + região do aparelho). Depois de criar textos, compilar com `SWIFT_EMIT_LOC_STRINGS=YES`, rodar `xcrun xcstringstool sync` com os `.stringsdata` e preencher o inglês no catálogo. O servidor ainda é só português (etapa 5b do `ROTEIRO.md`).
