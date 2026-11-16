# Plano de ajustes de interface e usabilidade (16/11/2026)

Revisão feita pelo Fable lendo o código de todas as telas na `main` (commit `3eaec91`) e medindo o contraste das cores.
O objetivo deste documento é que outro modelo (Opus ou Sonnet) execute os ajustes **uma tarefa por vez**, sem precisar
redescobrir o contexto. Não foi possível ver o app rodando (este Mac não tem Simulador de iPhone): o que depende de
olhar a tela está marcado como "conferir no aparelho".

Referências usadas na avaliação:
- **Nielsen**: as 10 heurísticas de usabilidade (citadas como N1 a N10).
- **WCAG 2.2 nível AA**: contraste de texto 4,5:1 (3:1 para texto grande, a partir de 18 pt ou 14 pt em negrito) e 3:1
  para elementos gráficos; 1.4.1 (não usar só a cor); 2.5.8 e Apple HIG (alvo de toque de 44 × 44 pt); 1.4.4 (texto
  redimensionável, Dynamic Type).
- **Apple Human Interface Guidelines**: Dynamic Type, VoiceOver, modo escuro, feedback tátil, barras e folhas.
- **Lei de Fitts** (alvos maiores e mais próximos para uso em movimento) e **lei de Hick** (menos opções por tela).

---

## 0. Regras para quem executa (leia antes de qualquer tarefa)

1. **Uma tarefa por sessão**, na ordem da seção 3. Cada tarefa vira um commit próprio. Não junte tarefas.
2. Antes de começar: `git checkout main && git pull`, depois `git checkout -b ux/<id-da-tarefa>` (ex.: `ux/A1`).
3. **Ache o trecho pelo texto citado, não pelo número da linha.** As linhas deste documento são do commit `3eaec91` e
   mudam a cada tarefa. Use `grep -n "<trecho>" "Treino Watch/<Arquivo>.swift"`.
4. Leia o arquivo inteiro antes de editar. Mude **só** o que a tarefa pede. Não refatore, não renomeie, não "aproveite".
5. **Nunca** altere: `DEVELOPMENT_TEAM`, o bundle id, a pasta `local/`, as decisões numeradas do `CLAUDE.md`, valores
   gravados (`ActivityKind`, `StepKind`, `SyncStatus.code`), nem o formato do servidor.
6. Textos de tela: português do Brasil, com inglês no catálogo. Depois de criar ou mudar textos:
   ```bash
   xcodebuild -project "Treino Watch.xcodeproj" -scheme "Treino Watch" -configuration Debug -destination "generic/platform=iOS Simulator" -derivedDataPath "$TMPDIR/tw-build" CODE_SIGNING_ALLOWED=NO SWIFT_EMIT_LOC_STRINGS=YES ARCHS=arm64 ONLY_ACTIVE_ARCH=NO build
   ```
   Depois rode `xcrun xcstringstool sync "Treino Watch/Localizable.xcstrings" --stringsdata <pasta Objects-normal/arm64>/*.stringsdata`,
   preencha o inglês das chaves novas, apague as chaves `stale` e regrave o arquivo com
   `json.dumps(d, indent=2, ensure_ascii=False)` **sem** quebra de linha no fim (senão o diff fica enorme).
7. Conferência obrigatória antes do commit (as três precisam passar):
   ```bash
   sh scripts/testar-app.sh
   ```
   ```bash
   xcodebuild -project "Treino Watch.xcodeproj" -scheme "Treino Watch" -configuration Debug -destination "generic/platform=iOS Simulator" -derivedDataPath "$TMPDIR/tw-build" CODE_SIGNING_ALLOWED=NO build
   ```
   ```bash
   cd server && npm test
   ```
   (o teste do servidor só é obrigatório se a tarefa mexer em `server/`).
8. Se a compilação falhar e você não entender o erro em duas tentativas, **pare**, desfaça com `git checkout .` e
   relate o erro. Não contorne com `// swiftlint:disable`, `try!`, `fatalError` nem apagando código.
9. No fim da tarefa: acrescente 5 a 10 linhas em `docs/LOG-AJUSTES-UX.md` (crie na primeira vez) com: id da tarefa, o
   que mudou, o que não foi conferido no aparelho. Marque o `[ ]` da tarefa neste documento como `[x]`.
10. Não faça merge na `main` nem publique o servidor: abra um PR e pare. O Helbert decide.

---

## 1. Diagnóstico: o que foi encontrado

Gravidade: **Crítico** = impede ou engana; **Alto** = atrapalha muita gente; **Médio** = atrito; **Baixo** = acabamento.

### 1.1 Contraste e cor (WCAG 1.4.3, 1.4.11, 1.4.1; N4, N8)

Medido com a fórmula de luminância relativa da WCAG.

| # | Achado | Onde | Contraste | Gravidade |
|---|---|---|---|---|
| C1 | No modo escuro a cor de destaque (`AccentColor`) é o verde-limão. O dia selecionado na faixa da semana põe **texto branco sobre limão** | `TodayView.swift` (`.foregroundStyle(isSelected ? Color.white : Color.primary)`) | 1,29:1 | Crítico |
| C2 | Botões `.borderedProminent` usam a cor de destaque como fundo; no modo escuro o rótulo fica claro sobre limão | `PeopleView.swift` ("Enviar convite", "Enviar"), `PrivacyViews.swift` ("Continuar") | conferir no aparelho | Alto |
| C3 | Situação do treino em verde e laranja do sistema sobre fundo claro | `Components.swift` (`SyncStatus.color`, `StatusBadge`, `DoneSummary`), `PeopleView.swift` (calendário do aluno), `DashboardViews.swift` (`RaceSection`), `ImportReviewView.swift` | verde 2,22:1; laranja 2,20:1 | Alto |
| C4 | Etiquetas de alerta dos alunos: laranja sobre laranja claro, em `caption2` | `DashboardViews.swift` (`FlowChips`) | 1,95:1 | Alto |
| C5 | Texto na cor do desafio ou da marca sobre fundo claro | `MedalViews.swift` ("faltam X" em `item.tint`; linha "O treino de hoje…" em `Brand.sky`) | dourado 1,62; ciano 2,10; chama 2,60; céu 3,16 | Alto |
| C6 | `Brand.mintText` (verde-escuro fixo) usado como texto no modo escuro | `MedalViews.swift` ("Concluído"), `TurmaViews.swift` ("em dia"), `InviteView.swift` ("Pronto!") | 2,05:1 no cartão escuro | Alto |
| C7 | Cartões pastel fixos (`Brand.peach`, `Brand.amber`, `Brand.mint`) não mudam no modo escuro: viram blocos claros e ofuscantes numa tela escura | `TodayDashboard.swift` (sugestão e chip da sequência), `WorkoutDoneView.swift` | legível, mas quebra o modo escuro | Médio |
| C8 | Botão "Terminar": branco sobre `Brand.orange` | `RecordingView.swift` | 3,06:1 (passa só como texto grande) | Médio |
| C9 | Ritmo dentro ou fora da faixa durante a gravação é indicado **só pela cor** (limão × laranja) | `RecordingView.swift` (`paceColor`) | viola 1.4.1 | Alto |
| C10 | Corrida × musculação diferenciadas só pela cor do ponto (destaque × roxo) na faixa da semana | `TodayView.swift` (`dotColor`) | viola 1.4.1 | Baixo |
| C11 | Cabeçalho do convite usa texto branco sobre a cor da assessoria, que pode ser clara (amarelo, limão) | `InviteView.swift` | depende da cor | Médio |

### 1.2 Toque e uso em movimento (HIG 44 pt, WCAG 2.5.8, Fitts)

| # | Achado | Onde | Gravidade |
|---|---|---|---|
| T1 | Botão "Hoje" com `.controlSize(.mini)` (cerca de 22 pt de altura) | `TodayView.swift`, `WeekView.swift` | Médio |
| T2 | "Ver" (desafios) e "Detalhes do treino" (`minHeight: 32`) abaixo de 44 pt | `MedalViews.swift`, `Components.swift` | Médio |
| T3 | "Próxima etapa", durante a corrida, é um rótulo em `caption`: alvo minúsculo para quem está correndo, e a ação não tem volta | `RecordingView.swift` (`stepCard`) | Alto |
| T4 | Números de distância e ritmo em `title2` (22 pt) na tela de gravação: pequenos para leitura de relance correndo | `RecordingView.swift` (`tile`) | Alto |
| T5 | Não há resposta tátil em nenhum lugar do app (começar, pausar, etapa, aplauso, salvar) | todo o app (`grep sensoryFeedback` = 0) | Médio |
| T6 | Botões "Recado" e "Semana que vem" com `.controlSize(.small)` dentro da linha do aluno | `PeopleView.swift` | Baixo |

### 1.3 Leitor de tela e Dynamic Type (WCAG 4.1.2, 1.4.4; HIG)

| # | Achado | Onde | Gravidade |
|---|---|---|---|
| A1 | Áreas tocáveis feitas com `.onTapGesture`: o VoiceOver não anuncia como botão nem diz o que está selecionado | `TodayView.swift` (dia da faixa), `WeekView.swift` (linha do dia), `YouView.swift` (treinos recentes) | Alto |
| A2 | Em "Treinos recentes", só corridas respondem ao toque; as outras linhas não fazem nada e nenhuma mostra que é tocável | `YouView.swift` | Médio |
| A3 | Telas sem rolagem que estouram com letra grande ou em iPhone pequeno | `OnboardingView.swift` (VStack com 4 opções), `RecordingView.swift` (estado "pronto": ícone, seletor, 3 chaves, botão) | Alto |
| A4 | Tamanhos fixos que não acompanham o Dynamic Type | `RecordingView.swift` (`RecordTabButton`, texto de 10 pt), `TodayView.swift` (✓ de 8 pt), anéis com `size * 0.22` | Baixo |
| A5 | O app não consulta "Reduzir movimento" | todo o app | Baixo |
| A6 | Gráfico de 12 semanas sem resumo falado | `DashboardViews.swift` (`PlannedVsDoneChart`) | Baixo |

### 1.4 Prevenção de erro e recuperação (N3, N5, N9)

| # | Achado | Onde | Gravidade |
|---|---|---|---|
| E1 | **Professor perde a edição quando o servidor falha**: o editor fecha na hora (`dismiss()`), o envio acontece depois, e o erro aparece em texto no fim da lista | `WorkoutEditorView.swift` (`save`), `PeopleView.swift` (`StudentCalendarView.save`) | Crítico |
| E2 | "Cancelar" e arrastar para baixo descartam um treino editado sem perguntar | `WorkoutEditorView.swift` | Alto |
| E3 | "Salvar" fica desabilitado sem dizer o que falta (nome vazio ou bloco sem etapa) | `WorkoutEditorView.swift` (`isValid`) | Médio |
| E4 | "Remover bloco" apaga na hora, sem desfazer, e fica colado em "Adicionar etapa a este bloco" | `WorkoutEditorView.swift` | Alto |
| E5 | Campos numéricos (`decimalPad`, `numberPad`) não têm como fechar o teclado | `WorkoutEditorView.swift` (`GoalEditor`), `AccountViews.swift` (perfil) | Alto |
| E6 | A sugestão "Encurtar …" muda o treino com um toque e some; não há como desfazer | `TodayDashboard.swift`, `Insights.swift` (`shortenAction`) | Alto |
| E7 | Erros aparecem como texto vermelho solto, em 13 lugares, muitas vezes fora da área visível | ver `grep -n "foregroundStyle(.red)"` | Médio |
| E8 | Na revisão de importação, "Agora não" e "Descartar esta importação" parecem iguais, mas não são (o primeiro deixa o envio na caixa de entrada; para planilha, perde tudo) | `ImportReviewView.swift` | Médio |

### 1.5 Consistência e clareza (N2, N4, N6)

| # | Achado | Onde | Gravidade |
|---|---|---|---|
| K1 | Texto antigo: "Dá para mudar depois em Perfil." (a aba se chama Você) | `OnboardingView.swift` | Médio |
| K2 | Na tela do treino, o botão da barra diz "Editar" mas abre um menu (Editar, Duplicar) | `WorkoutDetailView.swift` | Baixo |
| K3 | A tela do treino mostra "Abrir no relógio agora" para quem disse que treina só com o celular, e não oferece "Gravar com o iPhone" | `WorkoutDetailView.swift` | Alto |
| K4 | A linha "Próximo treino" mostra o ícone de arrastar (`line.3.horizontal`), mas ali nada arrasta | `Components.swift` (`WorkoutRow`) | Baixo |
| K5 | Na aba Plano, tocar num dia troca para a aba Hoje sem aviso, e só dá para trocar de semana por uma seta pequena no topo | `WeekView.swift` | Alto (tarefas D2 e D5) |
| K6 | Na primeira abertura, uma opção já vem marcada ("Quero melhorar meu tempo"), e quem escolhe assessoria ou professor pula a pergunta "Como você treina?" | `OnboardingView.swift` | Médio |
| K7 | O ritmo padrão de uma etapa nova é sempre 6:15/km (`375`), mesmo quando o app já conhece o ritmo leve da pessoa (`AutoProfile`) | `WorkoutEditorView.swift`, `WorkoutTemplates.swift` | Baixo |
| K8 | Comentários antigos no código ("2 = Turma", "aba Turma") | `OnboardingView.swift`, `DashboardViews.swift`, `TurmaViews.swift` | Baixo |

### 1.6 O que está bom e não deve ser mexido

- Confirmação em dois passos para terminar ou descartar uma gravação, e `interactiveDismissDisabled` durante a corrida.
- Faixa da semana com setas de 44 pt e ✓ para treino feito.
- Convite com o que a outra pessoa "vai poder" e o que é "só se você deixar".
- Estados vazios da Equipe com explicação e ação.
- Consentimentos separados e reversíveis, com o efeito de desligar explicado antes.
- Um botão principal por cartão de treino, conforme o aparelho.

---

## 2. Ordem e dependências

```
A1 (cores semânticas) ──► A2, A3, A4, A5  (todas dependem de A1)
B1, B2, B3, B4, B5      (independentes entre si; depois de A1)
C1 ──► C2               (C2 usa o editor que C1 muda)
C3, C4, C5              (independentes)
D1 ──► D2 ──► D5        (a tela do treino, depois o toque no Plano, depois a rolagem contínua)
D3, D4                  (independentes)
```

Faça nesta ordem: **A1, A2, A3, C2, C1, D1, D2, D5, B1, B3, A4, A5, B2, B4, C3, C4, C5, B5, D3, D4**. As primeiras cinco
resolvem os achados críticos e altos de maior alcance.

---

## 3. Tarefas

### [x] A1. Cores semânticas que mudam com o modo claro e escuro

**Resolve:** base para C3, C4, C5, C6, C7 (seção 1.1). **Heurística:** WCAG 1.4.3; N4.

**Arquivos:** novo `Treino Watch/BrandPalette.swift`; `Treino Watch/Theme.swift`; `Tests/LogicaDoApp/main.swift`;
`scripts/testar-app.sh`.

**Passos:**
1. Crie `Treino Watch/BrandPalette.swift` **só com `import Foundation`** (para poder ser testado no Mac):
   ```swift
   import Foundation

   /// Cores semânticas do app em RGB (0…1), para o modo claro e o escuro. Fica sem SwiftUI para o teste de
   /// contraste rodar no Mac (`scripts/testar-app.sh`). `Theme.swift` transforma em `Color`.
   enum BrandPalette {
       struct RGB { let r: Double, g: Double, b: Double }
       struct Pair { let light: RGB, dark: RGB }

       static func hex(_ value: Int) -> RGB {
           RGB(r: Double((value >> 16) & 255) / 255, g: Double((value >> 8) & 255) / 255, b: Double(value & 255) / 255)
       }

       // Texto sobre o fundo padrão dos cartões.
       static let successText = Pair(light: hex(0x0E5A34), dark: hex(0x5FDD8A))
       static let warningText = Pair(light: hex(0x8A4300), dark: hex(0xFFB14A))
       static let dangerText = Pair(light: hex(0xB3261E), dark: hex(0xFF8A80))
       static let infoText = Pair(light: hex(0x2450B8), dark: hex(0x8FB0FF))
       static let strengthText = Pair(light: hex(0x6B35B8), dark: hex(0xC9A6FF))

       // Fundos suaves (cartões e etiquetas) e o texto que vai sobre cada um.
       static let successSoft = Pair(light: hex(0xDDF5E6), dark: hex(0x163A27))
       static let warningSoft = Pair(light: hex(0xFFF4D6), dark: hex(0x3D2B0A))
       static let onWarningSoft = Pair(light: hex(0x4A2E00), dark: hex(0xFFD98A))
       static let accentSoft = Pair(light: hex(0xFFE9DB), dark: hex(0x40210F))
       static let onAccentSoft = Pair(light: hex(0x5C2605), dark: hex(0xFFC9A3))
       static let dangerSoft = Pair(light: hex(0xFDE7E5), dark: hex(0x3F1513))

       // Fundos de referência do sistema, para o teste.
       static let cardLight = hex(0xFFFFFF), groupedLight = hex(0xF2F2F7)
       static let cardDark = hex(0x1C1C1E), groupedDark = hex(0x000000)

       /// Contraste WCAG entre duas cores (1 a 21).
       static func contrast(_ a: RGB, _ b: RGB) -> Double {
           func channel(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
           func luminance(_ c: RGB) -> Double { 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b) }
           let (la, lb) = (luminance(a), luminance(b))
           return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
       }
   }
   ```
2. Em `Theme.swift`, dentro de `enum Brand`, logo depois de `static let gold`, acrescente:
   ```swift
   // Cores semânticas (mudam com o modo claro/escuro; valores e contraste em BrandPalette).
   static let successText = Color(BrandPalette.successText)
   static let warningText = Color(BrandPalette.warningText)
   static let dangerText = Color(BrandPalette.dangerText)
   static let infoText = Color(BrandPalette.infoText)
   static let strengthText = Color(BrandPalette.strengthText)
   static let successSoft = Color(BrandPalette.successSoft)
   static let warningSoft = Color(BrandPalette.warningSoft)
   static let onWarningSoft = Color(BrandPalette.onWarningSoft)
   static let accentSoft = Color(BrandPalette.accentSoft)
   static let onAccentSoft = Color(BrandPalette.onAccentSoft)
   static let dangerSoft = Color(BrandPalette.dangerSoft)
   /// Texto sobre a cor de destaque (`Color.accentColor`): branco no claro (fundo azul-marinho), azul-marinho no
   /// escuro (fundo verde-limão).
   static let onAccent = Color(BrandPalette.Pair(light: BrandPalette.hex(0xFFFFFF), dark: BrandPalette.hex(0x1B2556)))
   ```
   e, no fim do arquivo, dentro de `extension Color`:
   ```swift
   /// Cor que muda com o modo claro/escuro.
   init(_ pair: BrandPalette.Pair) {
       self.init(uiColor: UIColor { traits in
           let c = traits.userInterfaceStyle == .dark ? pair.dark : pair.light
           return UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
       })
   }
   ```
3. Em `scripts/testar-app.sh`, acrescente `"$APP/BrandPalette.swift"` na lista de arquivos compilados (ao lado de
   `"$APP/ShareLayout.swift"`).
4. Em `Tests/LogicaDoApp/main.swift`, antes da linha `print("\n\(total - falhas) de \(total) verificações passaram.")`:
   ```swift
   // MARK: - Contraste das cores semânticas (WCAG AA: 4,5:1 para texto)
   do {
       let p = BrandPalette.self
       let textos: [(String, BrandPalette.Pair)] = [("sucesso", p.successText), ("aviso", p.warningText),
           ("erro", p.dangerText), ("informação", p.infoText), ("força", p.strengthText)]
       for (nome, cor) in textos {
           confere(p.contrast(cor.light, p.cardLight) >= 4.5 && p.contrast(cor.light, p.groupedLight) >= 4.5,
                   "cores: texto de \(nome) legível no modo claro")
           confere(p.contrast(cor.dark, p.cardDark) >= 4.5 && p.contrast(cor.dark, p.groupedDark) >= 4.5,
                   "cores: texto de \(nome) legível no modo escuro")
       }
       let pares: [(String, BrandPalette.Pair, BrandPalette.Pair)] = [("sucesso", p.successText, p.successSoft),
           ("aviso", p.onWarningSoft, p.warningSoft), ("destaque", p.onAccentSoft, p.accentSoft), ("erro", p.dangerText, p.dangerSoft)]
       for (nome, texto, fundo) in pares {
           confere(p.contrast(texto.light, fundo.light) >= 4.5 && p.contrast(texto.dark, fundo.dark) >= 4.5,
                   "cores: etiqueta de \(nome) legível nos dois modos")
       }
   }
   ```

**Não faça:** não troque nenhuma cor em uso nesta tarefa (isso é A2 a A5); não apague `Brand.peach`, `amber`, `mint`.

**Pronto quando:** `sh scripts/testar-app.sh` mostra 14 verificações novas passando (10 de texto e 4 de etiqueta) e o
app compila.

---

### [x] A2. Texto legível sobre a cor de destaque (dia selecionado e botões cheios)

**Resolve:** C1, C2. **Depende de:** A1.

**Passos:**
1. `TodayView.swift`, em `DayCell`: troque `.foregroundStyle(isSelected ? Color.white : Color.primary)` por
   `.foregroundStyle(isSelected ? Brand.onAccent : Color.primary)`.
2. Troque os três `.buttonStyle(.borderedProminent)` (rode `grep -n "borderedProminent" "Treino Watch"/*.swift`):
   - `PeopleView.swift`, "Enviar convite" (`ShareLink` em `InviteSheet`): use `.buttonStyle(LimeButtonStyle())` e tire o
     `.frame(maxWidth: .infinity, minHeight: 44)` do rótulo (o estilo já dá a largura e 52 pt).
   - `PeopleView.swift`, botão "Enviar" de `SendToPersonSheet`: mantenha o estilo do sistema, mas acrescente logo depois
     `.foregroundStyle(Brand.onAccent)`.
   - `PrivacyViews.swift`, "Continuar": use `.buttonStyle(LimeButtonStyle())` e tire o `.frame(...)` do rótulo.
3. Rode `grep -n "Color.white\|foregroundStyle(.white)" "Treino Watch"/*.swift`. Para cada resultado, olhe o fundo:
   se for `Color.accentColor` ou `.tint`, troque por `Brand.onAccent`. Se o fundo for `Brand.navy`, `Brand.navySoft`,
   uma foto ou vermelho, **deixe como está**.

**Pronto quando:** não existe mais `.borderedProminent` sem `Brand.onAccent` ao lado, e o app compila.
**Conferir no aparelho:** modo escuro, aba Hoje (número do dia selecionado legível) e folha de convite.

---

### [x] A3. Situação do treino, alertas e textos coloridos com contraste suficiente

**Resolve:** C3, C4, C5, C6. **Depende de:** A1.

**Passos (cada linha é uma troca exata):**

| Arquivo | Trecho atual | Trocar por |
|---|---|---|
| `Components.swift`, `SyncStatus.color` | `case .done: return .green` | `case .done: return Brand.successText` |
| idem | `case .onWatch: return .blue` | `case .onWatch: return Brand.infoText` |
| idem | `case .pending: return .orange` | `case .pending: return Brand.warningText` |
| idem | `case .missed: return .red` | `case .missed: return Brand.dangerText` |
| `Components.swift`, `DoneSummary` | `.foregroundStyle(.green)` | `.foregroundStyle(Brand.successText)` |
| `DashboardViews.swift`, `RaceSection` | `race.weeksWithoutPlan == 0 ? Color.green : Color.orange` | `race.weeksWithoutPlan == 0 ? Brand.successText : Brand.warningText` |
| `DashboardViews.swift`, `FlowChips` | `.background(Color.orange.opacity(0.15), in: Capsule())` e `.foregroundStyle(.orange)` | `.background(Brand.warningSoft, in: Capsule())` e `.foregroundStyle(Brand.onWarningSoft)`; troque também `.font(.caption2.weight(.semibold))` por `.font(.caption.weight(.semibold))` |
| `PeopleView.swift`, calendário do aluno | `situacao == "Feito" ? Color.green : situacao == "Não registrado" ? Color.red : Color.secondary` | `situacao == "Feito" ? Brand.successText : situacao == "Não registrado" ? Brand.dangerText : Color.secondary` |
| `PeopleView.swift` (3 lugares) | `.foregroundStyle(.green)` | `.foregroundStyle(Brand.successText)` |
| `ImportReviewView.swift` | `.foregroundStyle(.red)` e `.foregroundStyle(.green)` | `Brand.dangerText` e `Brand.successText` |
| `MedalViews.swift`, linha "O treino de hoje…" | `.foregroundStyle(Brand.sky)` | `.foregroundStyle(Brand.infoText)` |
| `MedalViews.swift`, "Concluído"/"faltam" | `.foregroundStyle(item.isDone ? Brand.mintText : item.tint)` | `.foregroundStyle(item.isDone ? Brand.successText : Color.primary)` |
| `MedalViews.swift`, `MedalBadge` | `.foregroundStyle(item.unlocked ? Color.secondary : item.tint)` | `.foregroundStyle(Color.secondary)` |
| `TurmaViews.swift` | `tile(onTrack, String(localized: "em dia"), Brand.mintText)` | `tile(onTrack, String(localized: "em dia"), Brand.successText)` |
| idem | `Brand.orange` e `.red` nas outras duas | `Brand.warningText` e `Brand.dangerText` |
| `InviteView.swift` | `.foregroundStyle(Brand.mintText)` ("Pronto!") e `.foregroundStyle(.orange)` | `Brand.successText` e `Brand.warningText` |
| `SettingsView.swift`, `WeekView.swift`, `AccountViews.swift` | `.foregroundStyle(.orange)` em **texto** | `.foregroundStyle(Brand.warningText)` |
| todos | `.foregroundStyle(.red)` em **texto** de erro | `.foregroundStyle(Brand.dangerText)` |
| `Components.swift`, `WeekView.swift`, `PeopleView.swift`, `TodayView.swift` | `Color.purple` / `.purple` (musculação) | `Brand.strengthText` |

**Não faça:** não troque a cor dos **anéis e medalhas** (`ChallengeRing`, `MedalBadge` círculos): ali a cor é gráfica e o
número já vai em texto. Não mexa em `SettingsView.row(... tint:)` (é fundo de ícone com símbolo branco).

**Pronto quando:** `grep -n "foregroundStyle(.green)\|foregroundStyle(.orange)\|foregroundStyle(.red)\|Color.green\|Color.purple" "Treino Watch"/*.swift`
não devolve nada fora de `ShareCard.swift` e `RouteLoader.swift` (o mapa usa cores próprias).

---

### [x] A4. Cartões e etiquetas pastel que respeitam o modo escuro

**Resolve:** C7. **Depende de:** A1.

**Passos:**
1. `TodayDashboard.swift`: no chip da sequência, troque `foreground: Brand.peachText, background: Brand.peach` por
   `foreground: Brand.onAccentSoft, background: Brand.accentSoft`. No cartão da sugestão, troque `Brand.amberText` (3
   ocorrências) por `Brand.onWarningSoft`, `.brandCard(Brand.amber)` por `.brandCard(Brand.warningSoft)` e
   `Color.orange.opacity(0.25)` por `Brand.onWarningSoft.opacity(0.15)`.
2. `WorkoutDoneView.swift`: em `background(of:)`, `Brand.mint` → `Brand.successSoft` e `Brand.peach` → `Brand.accentSoft`;
   em `foreground(of:)`, `Brand.mintText` → `Brand.successText` e `Brand.peachText` → `Brand.onAccentSoft`; no cartão da
   sequência, `.foregroundStyle(Brand.peachText)` → `Brand.onAccentSoft` e `.brandCard(Brand.peach)` → `.brandCard(Brand.accentSoft)`.
3. `AccountViews.swift`, `NoticesCard`: `Color.orange.opacity(0.12)` → `Brand.warningSoft`; `Color.blue.opacity(0.1)` → `Color(.secondarySystemGroupedBackground)`.
4. `NavyButtonStyle` dentro do cartão de sugestão continua igual (azul-marinho com texto branco funciona nos dois modos).

**Não faça:** não mexa em `RecordingView.swift` (a tela inteira é azul-marinho fixa e usa `Brand.peach` como texto claro,
o que está certo).

**Conferir no aparelho:** modo escuro, aba Hoje com sugestão e resumo do treino.

---

### [x] A5. Convite: texto do cabeçalho legível sobre qualquer cor de assessoria

**Resolve:** C11. **Depende de:** A1.

**Passos:** em `InviteView.swift`, acrescente a propriedade
```swift
/// Texto do cabeçalho: escuro quando a cor da assessoria é clara.
private var headerInk: Color {
    guard let hex = info?.marca?.cor, hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return .white }
    let fundo = BrandPalette.hex(value)
    return BrandPalette.contrast(fundo, BrandPalette.hex(0xFFFFFF)) >= 3 ? .white : Brand.navy
}
```
e troque, no `header`, `.foregroundStyle(.white)` do nome por `.foregroundStyle(headerInk)`.
Faça o mesmo em `ShareCard.swift` **não** (lá o texto fica sobre um escurecimento próprio).

**Teste a acrescentar** em `Tests/LogicaDoApp/main.swift`: `confere(BrandPalette.contrast(BrandPalette.hex(0xFFE600), BrandPalette.hex(0xFFFFFF)) < 3, "convite: amarelo pede texto escuro")`.

---

### [x] B1. Áreas tocáveis viram botões de verdade

**Resolve:** A1, A2 da seção 1.3; K4. **Heurística:** WCAG 4.1.2; N6.

**Passos:**
1. `TodayView.swift`, `WeekStrip`: troque
   ```swift
   DayCell(day: day, isSelected: ..., workouts: ...)
       .onTapGesture { withAnimation(.snappy) { selectedDay = day } }
   ```
   por um `Button { withAnimation(.snappy) { selectedDay = day } } label: { DayCell(...) }.buttonStyle(.plain)` e, em
   `DayCell`, acrescente depois de `.accessibilityLabel(...)`: `.accessibilityAddTraits(isSelected ? .isSelected : [])`.
2. `WeekView.swift`, `WeekDayRow` (se D2 ainda não foi feita, faça D2 antes): tire `.onTapGesture(perform: onOpen)` e `.contentShape(Rectangle())` do fim e envolva
   **só a coluna da data** (o `VStack` com dia da semana e número) num `Button(action: onOpen)` com `.buttonStyle(.plain)`
   e `.accessibilityLabel(String(localized: "Abrir \(Fmt.dayTitle(day)) na aba Hoje"))`. As linhas dos treinos continuam
   arrastáveis e com menu de contexto. (Se a tarefa D2 já foi feita, siga o que ela definiu.)
3. `YouView.swift`, "Treinos recentes": troque `.contentShape(Rectangle()).onTapGesture { if entry.activity == .running { analyzing = entry } }`
   por: quando `entry.activity == .running`, envolver a linha em `Button { analyzing = entry } label: { ... }` com
   `.buttonStyle(.plain)` e um `Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)`
   no fim; as outras atividades ficam sem botão e sem seta. Extraia a linha para uma função `recentRow(_ entry:)` para
   não duplicar o desenho.
4. `Components.swift`, `WorkoutRow`: acrescente o parâmetro `var showsDragHandle = true` e só mostre o
   `Image(systemName: "line.3.horizontal")` quando ele for `true`. Em `TodayView.swift` (`DayFooter`, "Próximo treino"),
   passe `showsDragHandle: false` e ponha uma seta `chevron.right` no lugar.

**Pronto quando:** `grep -n "onTapGesture" "Treino Watch"/*.swift` não devolve nada.

---

### [ ] B2. Alvos de toque de pelo menos 44 pt

**Resolve:** T1, T2, T6.

**Passos:**
1. `TodayView.swift` e `WeekView.swift`, botão "Hoje": tire `.controlSize(.mini)` e `.buttonStyle(.bordered)`; use
   ```swift
   .font(.caption.weight(.heavy))
   .padding(.horizontal, 12)
   .frame(minHeight: 44)
   .contentShape(Rectangle())
   ```
   e desenhe a cápsula com `.background(Color(.tertiarySystemFill), in: Capsule())` **antes** do `.frame(minHeight: 44)`
   aplicado num `padding(.vertical, 6)` interno, para a cápsula continuar pequena e a área de toque ficar com 44 pt.
2. `MedalViews.swift`, botão "Ver": no rótulo, acrescente `.frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())`.
3. `Components.swift`, "Detalhes do treino": troque `.frame(minHeight: 32)` por `.frame(minHeight: 44)`.
4. `PeopleView.swift`, botões "Recado" e "Semana que vem" na linha do aluno: troque `.controlSize(.small)` por
   `.controlSize(.regular)`.

**Conferir no aparelho:** a faixa da semana não pode crescer de altura por causa do botão "Hoje".

---

### [x] B3. Telas que não cortam com letra grande ou iPhone pequeno

**Resolve:** A3, A4 da seção 1.3; K1; K8.

**Passos:**
1. `OnboardingView.swift`, `body`: deixe a barra de progresso e os dois botões de baixo fixos e ponha **só** o
   `switch step { ... }` dentro de `ScrollView { ... }.scrollBounceBehavior(.basedOnSize)`. Tire o `Spacer(minLength: 0)`.
2. No mesmo arquivo, troque o texto `"O app se ajusta ao que você usa. Dá para mudar depois em Perfil."` por
   `"O app se ajusta ao que você usa. Dá para mudar depois em Você → Ajustes → Treino."` e o comentário `2 = Turma` por
   `2 = Equipe`.
3. `RecordingView.swift`, propriedade `ready`: envolva o `VStack(spacing: 18)` em
   `ScrollView { ... }.scrollBounceBehavior(.basedOnSize)` e troque os dois `Spacer(minLength: 0)` por
   `Spacer(minLength: 12)`. O botão "Começar" deve continuar dentro do conteúdo (não fixe embaixo nesta tarefa).
4. `RecordingView.swift`, `RecordTabButton`: troque `.font(.system(size: 10, weight: .black, design: .rounded))` por
   `.font(.caption2.weight(.black))` e acrescente ao `VStack` `.dynamicTypeSize(...DynamicTypeSize.xLarge)` (o botão tem
   tamanho fixo de 66 pt; o texto não pode crescer além disso).
5. `RecordingView.swift`, no `body`, acrescente ao `VStack` principal `.dynamicTypeSize(...DynamicTypeSize.accessibility1)`
   (a tela de gravação tem números já grandes; acima disso o layout quebra).

**Conferir no aparelho:** Ajustes do iPhone → Tela e Brilho → Tamanho do Texto no máximo; abrir a primeira abertura
(apagar e reinstalar o app de desenvolvimento) e Gravar → Corrida livre.

---

### [ ] B4. Gravação legível de relance e sem depender da cor

**Resolve:** C8, C9, T3, T4. **Heurística:** Fitts; WCAG 1.4.1; N1.

**Passos, todos em `RecordingView.swift`:**
1. Em `tile(_:_:color:)`, troque `.font(.title2.weight(.black))` por `.font(.system(.largeTitle, design: .rounded).weight(.black))`
   e `.font(.caption2.weight(.heavy))` por `.font(.caption.weight(.heavy))`.
2. Ritmo fora da faixa: crie
   ```swift
   /// Fora da faixa da etapa: seta e palavra, além da cor.
   private func paceHint(_ pace: Double?) -> (icon: String, text: String)? {
       guard let pace, let limits = recorder.tracker.currentStep?.limits else { return nil }
       if let fast = limits.fastSecondsPerKm, pace < fast { return ("arrow.down", String(localized: "segure")) }
       if let slow = limits.slowSecondsPerKm, pace > slow { return ("arrow.up", String(localized: "acelere")) }
       return ("checkmark", String(localized: "na faixa"))
   }
   ```
   e, no bloco `numbers`, no lugar de `String(localized: "ritmo atual")`, use
   `paceHint(pace).map { String(localized: "ritmo · \($0.text)") } ?? String(localized: "ritmo atual")`.
3. Botão "Próxima etapa" (`stepCard`): troque o rótulo por
   ```swift
   Label("Próxima etapa", systemImage: "forward.end.fill")
       .font(.subheadline.weight(.heavy))
       .padding(.horizontal, 12)
       .frame(minHeight: 44)
       .background(Brand.navyTrack, in: Capsule())
   ```
4. Botão "Terminar": troque `Brand.orange` do fundo por `Color(red: 0.710, green: 0.212, blue: 0.102)` (contraste 5,99:1
   com branco) e acrescente um comentário com esse número.
5. Botão "Pausar": troque `.buttonStyle(LimeButtonStyle())` por uma versão mais alta, acrescentando ao rótulo
   `.frame(maxWidth: .infinity, minHeight: 64)`.

**Não faça:** não mude `RecordingMath.swift` nem `RunRecorder.swift`.

**Conferir no aparelho:** uma corrida guiada curta: o texto "segure"/"acelere" aparece junto com a mudança de cor.

---

### [ ] B5. Resposta tátil e "Reduzir movimento"

**Resolve:** T5; A5 da seção 1.3. **Heurística:** N1 (visibilidade do estado); HIG (Playing haptics).

**Passos:**
1. `RecordingView.swift`, no `body`: acrescente
   `.sensoryFeedback(.impact(weight: .heavy), trigger: recorder.phase)` e
   `.sensoryFeedback(.impact(weight: .medium), trigger: recorder.tracker.stepIndex)` e
   `.sensoryFeedback(.selection, trigger: countdown)`.
2. `TeamViews.swift`, `FeedRow`: `.sensoryFeedback(.success, trigger: post.aplaudi)` no botão de aplauso.
3. `WorkoutEditorView.swift`: crie `@State private var saved = false`, mude para `true` em `save()` antes do `dismiss()`
   e acrescente `.sensoryFeedback(.success, trigger: saved)` ao `NavigationStack`.
4. Onde houver `withAnimation(.snappy)` ou `withAnimation {` ligado a **troca de tela ou de semana** (`TodayView.swift`,
   `OnboardingView.swift`), leia `@Environment(\.accessibilityReduceMotion) private var reduceMotion` e use
   `withAnimation(reduceMotion ? nil : .snappy) { ... }`.

**Não faça:** não acrescente som.

---

### [x] C1. Editor de treinos: não perder trabalho e dizer o que falta

**Resolve:** E2, E3, E4, E5. **Heurística:** N3, N5, N9.

**Passos, em `WorkoutEditorView.swift`:**
1. Guarde o original: acrescente `private let original: WorkoutSpec` e, no `init`, `original = spec`. Crie
   ```swift
   /// Mudou alguma coisa desde que o editor abriu?
   private var isDirty: Bool { PlanExporter.csv(for: [draft]) != PlanExporter.csv(for: [original]) || isNew }
   ```
   Conferido em 16/11: `PlanExporter.csv(for:)` existe e `WorkoutSpec` **não** é `Equatable` (só `Identifiable, Codable`),
   por isso a comparação é pelo CSV. Não acrescente `Equatable` aos modelos nesta tarefa.
2. Acrescente `@State private var confirmDiscard = false`. No botão "Cancelar": `if isDirty { confirmDiscard = true } else { dismiss() }`.
   No `NavigationStack`: `.interactiveDismissDisabled(isDirty)` e
   ```swift
   .confirmationDialog("Descartar as mudanças?", isPresented: $confirmDiscard, titleVisibility: .visible) {
       Button("Descartar", role: .destructive) { dismiss() }
       Button("Continuar editando", role: .cancel) {}
   }
   ```
3. Diga o que falta: crie
   ```swift
   private var missing: String? {
       if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { return String(localized: "Dê um nome ao treino para salvar.") }
       if draft.activity == .running, draft.blocks.isEmpty { return String(localized: "Adicione pelo menos um bloco para salvar.") }
       if draft.activity == .running, draft.blocks.contains(where: { $0.steps.isEmpty }) { return String(localized: "Há um bloco sem etapas: adicione uma etapa ou remova o bloco.") }
       return nil
   }
   ```
   e, como **última** `Section` do `Form`: `if let missing { Section { Label(missing, systemImage: "exclamationmark.circle").foregroundStyle(Brand.warningText) } }`
   (se A1 ainda não foi feita, use `.foregroundStyle(.secondary)`).
4. "Remover bloco": acrescente `@State private var removingBlock: UUID?`; o botão passa a fazer `removingBlock = block.id`;
   no `Form`:
   ```swift
   .confirmationDialog("Remover este bloco e as etapas dele?", isPresented: Binding(get: { removingBlock != nil }, set: { if !$0 { removingBlock = nil } }), titleVisibility: .visible) {
       Button("Remover bloco", role: .destructive) {
           if let id = removingBlock { draft.blocks.removeAll { $0.id == id } }
           removingBlock = nil
       }
   }
   ```
5. Teclado: no `Form`, acrescente `.scrollDismissesKeyboard(.interactively)` e
   ```swift
   .toolbar {
       ToolbarItemGroup(placement: .keyboard) {
           Spacer()
           Button("OK") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
       }
   }
   ```
   Faça o mesmo (`scrollDismissesKeyboard` e a barra do teclado) no `Form` de `AthleteProfileView` em `AccountViews.swift`.

**Pronto quando:** editar o nome e tocar em "Cancelar" pergunta antes; "Salvar" desabilitado sempre vem com a frase
do que falta.

---

### [x] C2. Professor não perde a edição quando o servidor falha

**Resolve:** E1 (crítico). **Depende de:** C1.

**Passos:**
1. `WorkoutEditorView.swift`: mude o tipo de `onSave` de `((WorkoutSpec) -> Void)?` para `((WorkoutSpec) async throws -> Void)?`
   (na propriedade e no `init`). Acrescente `@State private var isSaving = false` e `@State private var saveError: String?`.
2. Em `save()`, troque o fim por:
   ```swift
   if let onSave {
       isSaving = true
       saveError = nil
       Task {
           do {
               try await onSave(spec)
               dismiss()
           } catch {
               saveError = String(localized: "Não salvei: \(error.localizedDescription) Suas mudanças continuam aqui; tente de novo.")
           }
           isSaving = false
       }
   } else {
       store.upsert(spec)
       dismiss()
   }
   ```
3. Botão "Salvar": `if isSaving { ProgressView() } else { Button("Salvar") { save() }.disabled(!isValid) }`.
4. Mostre o erro: `.alert("Não foi possível salvar", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) { Button("OK", role: .cancel) {} } message: { Text(saveError ?? "") }`.
5. `PeopleView.swift`, `StudentCalendarView`: no `.sheet(item: $editor)`, troque `{ spec in Task { await save(spec) } }` por
   `{ spec in try await ServerClient.putWorkout(spec, for: student.id); await load() }` e apague a função `save(_:)`, que
   fica sem uso.

**Pronto quando:** `grep -n "onSave" "Treino Watch"/*.swift` mostra só os usos acima e o app compila.
**Conferir no aparelho:** modo avião, editar um treino de aluno e salvar: o editor continua aberto com o aviso.

---

### [ ] C3. Desfazer a sugestão "Encurtar"

**Resolve:** E6. **Heurística:** N3 (controle e liberdade).

**Passos:**
1. `Insights.swift`: em `InsightAction`, acrescente `var undo: (() -> Void)? = nil` **entre** `label` e `perform` (a
   ordem importa: `perform` precisa continuar sendo o último, porque é passado como bloco no fim da chamada). Em
   `shortenAction`, a criação passa a ser
   `InsightAction(label: ..., undo: { store.upsert(target) }) { store.upsert(shorter) }`
   (o `target` é o treino original, já capturado ali).
2. `TodayDashboard.swift`: acrescente `@State private var undoAction: (label: String, run: () -> Void)?`. No botão da
   ação, depois de `action.perform()`: `if let undo = action.undo { undoAction = (String(localized: "Treino encurtado."), undo) }`.
3. Logo abaixo do `ChipFlow`, mostre, enquanto `undoAction != nil`:
   ```swift
   HStack {
       Label(undoAction.label, systemImage: "checkmark.circle.fill")
       Spacer()
       Button("Desfazer") { undoAction.run(); self.undoAction = nil }.font(.subheadline.weight(.heavy))
   }
   .font(.subheadline.weight(.semibold))
   .brandCard()
   ```
   e esconda sozinho depois de 8 segundos com `.task(id: undoAction?.label) { try? await Task.sleep(for: .seconds(8)); undoAction = nil }`.

---

### [ ] C4. Um jeito só de mostrar erro

**Resolve:** E7. **Heurística:** N9, N4.

**Passos:**
1. Em `Theme.swift`, acrescente:
   ```swift
   /// Erro de uma ação, sempre do mesmo jeito: ícone, texto legível e fundo suave.
   struct ErrorNote: View {
       let text: String
       var body: some View {
           Label(text, systemImage: "exclamationmark.triangle.fill")
               .font(.footnote.weight(.semibold))
               .foregroundStyle(Brand.dangerText)
               .padding(12)
               .frame(maxWidth: .infinity, alignment: .leading)
               .background(Brand.dangerSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
               .accessibilityLabel(String(localized: "Erro: \(text)"))
       }
   }
   ```
2. Rode `grep -n "foregroundStyle(.red)\|foregroundStyle(Brand.dangerText)" "Treino Watch"/*.swift`. Em cada lugar onde o
   texto é uma **mensagem de erro** (variáveis `errorText`, `error`, `linkError`, `webCodeError`), troque
   `Text(x)...foregroundStyle(...)` por `ErrorNote(text: x)`. Dentro de `Section { }` de lista, acrescente
   `.listRowInsets(EdgeInsets())` e `.listRowBackground(Color.clear)`.
3. Em cada tela trocada, garanta que o erro apareça **acima** do botão que o causou (mova a `Section` do erro para antes
   da seção do botão quando ela estiver no fim da lista).

**Não faça:** não troque os rótulos coloridos que não são erro (ex.: `- nome do treino` na revisão de importação).

---

### [ ] C5. Revisão de importação: saídas com nomes claros

**Resolve:** E8.

**Passos, em `ImportReviewView.swift`:**
1. Botão da barra: troque `Button("Agora não") { dismiss() }` por `Button("Decidir depois") { dismiss() }` **só quando**
   `!pending.inboxIDs.isEmpty` (veio de uma pessoa ou do Claude, e volta a aparecer). Quando `pending.inboxIDs.isEmpty`
   (planilha ou link), não mostre esse botão e acrescente `.interactiveDismissDisabled()`, para a pessoa escolher entre
   importar e descartar.
2. No rodapé da última seção, acrescente, quando `!pending.inboxIDs.isEmpty`:
   `Text("“Decidir depois” guarda o envio: ele volta a aparecer na próxima vez que o app abrir.")`.

Confirme antes com `grep -n "inboxIDs" "Treino Watch/PlanStore.swift"` que o campo existe em `PendingImport`.

---

### [x] D1. Tela do treino coerente com "Como você treina"

**Resolve:** K2, K3.

**Passos, em `WorkoutDetailView.swift`:**
1. Acrescente `@AppStorage(TrainingDevice.key) private var trainingDevice = ""` e `@Environment(RunRecorder.self) private var recorder`.
2. Na seção do botão "Abrir no relógio agora": calcule
   `let usesPhone = TrainingDevice(rawValue: trainingDevice)?.usesPhone ?? false` e
   `let canRecord = spec.activity == .running && !spec.isIndoor && health.match(for: spec) == nil`.
   - Se `!usesPhone`: mantenha o botão e o rodapé atuais.
   - Se `canRecord`: mostre também (ou, com `usesPhone`, no lugar) um botão
     `Button { recorder.prepare(spec) } label: { Label("Gravar com o iPhone", systemImage: "iphone.radiowaves.left.and.right") }`.
   - Se `usesPhone && !canRecord`: não mostre a seção.
3. Barra: troque o `Menu { ... } label: { Text("Editar") }` por dois itens: `Button("Editar") { editor = .edit(spec) }`
   em `.primaryAction` e, em `.secondaryAction`, `Button { editor = .duplicate(spec) } label: { Label("Duplicar", systemImage: "plus.square.on.square") }`.

---

### [x] D2. Aba Plano: tocar no treino abre o treino, com iniciar no relógio ou no celular

**Resolve:** K5. **Decidido pelo Helbert em 16/11:** tocar num treino abre o detalhe dele, com a opção de iniciá-lo no
relógio ou no próprio celular. **Depende de:** D1 (é ela que põe "Gravar com o iPhone" na tela do treino).

**Passos:**
1. `WeekView.swift`, em `WeekDayRow`: a linha de cada treino passa a ser
   ```swift
   NavigationLink {
       WorkoutDetailView(id: spec.id)
   } label: {
       line(spec)
   }
   .buttonStyle(.plain)
   ```
   mantendo, no `NavigationLink`, o `.draggable(...)` e o `.contextMenu { ... }` que hoje estão em `line(spec)`.
2. Em `line(spec)`, acrescente no fim do `HStack` (depois do ícone da situação) uma seta:
   `Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true)`.
3. A coluna da data continua levando à aba Hoje (tarefa B1, passo 2). Um dia sem treino ("Descanso") não abre nada.
4. `WorkoutDetailView.swift`: os dois botões de iniciar ficam na **primeira** seção da lista, antes de "Atividade":
   "Abrir no relógio" e "Gravar com o iPhone", cada um só quando faz sentido (regras da tarefa D1). Para quem não
   respondeu "Como você treina" (`trainingDevice == ""`), mostre os dois.

**Pronto quando:** tocar num treino na aba Plano abre a tela dele sem trocar de aba, e a tela tem pelo menos um botão
de iniciar para treino de corrida ainda não feito.

---

### [x] D5. Aba Plano com as semanas em rolagem contínua

**Resolve:** pedido do Helbert em 16/11 ("o layout está engessado; só dá para trocar de semana por uma setinha").
**Heurística:** N3 (controle), N7 (eficiência), Fitts. **Depende de:** D2.

**Por que rolagem vertical, e não deslizar para o lado:** deslizar para o lado disputa o gesto com arrastar um treino
para outro dia e com o gesto de voltar da borda da tela; a rolagem vertical não disputa com nada, deixa arrastar um
treino de uma semana para outra e mostra o plano como um bloco (várias semanas de uma vez), que é o que quem treina
para uma prova quer ver.

**Arquivo:** `Treino Watch/WeekView.swift`. Leia o arquivo inteiro antes; `WeekDayRow`, `UndatedSheet`, `MoveSheet` e
`IssuesBox` **não mudam**.

**Passos:**
1. Semanas mostradas: crie em `WeekView`
   ```swift
   /// Da semana mais antiga com treino (no máximo 8 para trás) até 16 semanas à frente ou a última com treino.
   private var weekStarts: [Date] {
       let current = Week.start(of: Date())
       let dated = store.workouts.compactMap(\.fullDate).map { Week.start(of: $0) }
       let calendar = Calendar.current
       let earliest = max(dated.min() ?? current, calendar.date(byAdding: .day, value: -56, to: current) ?? current)
       let latest = max(dated.max() ?? current, calendar.date(byAdding: .day, value: 112, to: current) ?? current)
       var list: [Date] = []
       var week = min(earliest, current)
       while week <= latest, list.count < 80 {
           list.append(week)
           week = calendar.date(byAdding: .day, value: 7, to: week) ?? latest.addingTimeInterval(1)
       }
       return list
   }
   ```
2. Corpo: troque o `ScrollView { VStack(spacing: 6) { header ... ForEach(days) ... } }` por
   ```swift
   ScrollViewReader { proxy in
       ScrollView {
           LazyVStack(spacing: 6, pinnedViews: [.sectionHeaders]) {
               if !store.issues.isEmpty { IssuesBox(issues: store.issues) }
               ForEach(weekStarts, id: \.self) { start in
                   Section {
                       ForEach(Week.days(from: start), id: \.self) { day in
                           // a mesma WeekDayRow de hoje, com o mesmo .dropDestination
                       }
                   } header: {
                       weekHeader(start)
                   }
                   .id(start)
               }
               // "N treino(s) sem data" e a mensagem de situação continuam aqui, no fim
           }
           .padding(.horizontal)
       }
       .onAppear { proxy.scrollTo(Week.start(of: selectedDay), anchor: .top) }
       .onChange(of: selectedDay) { _, day in
           withAnimation { proxy.scrollTo(Week.start(of: day), anchor: .top) }
       }
       .onChange(of: scrollToToday) { _, _ in
           withAnimation { proxy.scrollTo(Week.start(of: Date()), anchor: .top) }
       }
   }
   ```
   com `@State private var scrollToToday = 0`. Tire `.scrollBounceBehavior(.basedOnSize)`.
3. Cabeçalho de cada semana: transforme a propriedade `header` na função `weekHeader(_ start: Date) -> some View`:
   - **sem** as setas e sem o botão "Hoje" de dentro dela;
   - primeira linha: `Week.rangeText(from: start)` em `.headline.weight(.heavy)` e, quando `Week.contains(Date(), weekStart: start)`,
     a etiqueta "Esta semana" (`.font(.caption.weight(.heavy))`, fundo `Brand.lime`, texto `Brand.navy`, em cápsula);
   - segunda linha: o mesmo resumo de hoje ("32 km planejados · 18 km feitos · 4 corridas · 1 força"), calculado com os
     treinos **daquela** semana (passe `start` para o cálculo; hoje ele usa `weekWorkouts`);
   - `.frame(maxWidth: .infinity, alignment: .leading)`, `.padding(.vertical, 8)` e
     `.background(Color(.systemGroupedBackground))` (o cabeçalho fica preso no topo e precisa de fundo opaco).
4. Apague o que deixa de existir: `@State private var weekStart`, `days`, `weekWorkouts`, `isCurrentWeek`,
   `shiftWeek`, e o `.onChange(of: weekStart)`. Onde o código usava `isCurrentWeek ? Date() : weekStart` (menu "Novo
   treino"), use `Date()`.
5. Barra de cima: acrescente um botão "Hoje" em `.topBarLeading`:
   `Button("Hoje") { scrollToToday += 1 }`. O "Compartilhar semana" passa a ser um item do menu de cada cabeçalho? **Não**:
   para não complicar, o arquivo de compartilhar (`shareURL`, `updateShareFile`) passa a ser sempre o da semana atual
   (`Week.start(of: Date())`); troque o rótulo para "Compartilhar esta semana".
6. Semanas passadas: as linhas de dias anteriores a hoje já ficam com `opacity(0.7)` (`isPast`); não mude.
7. `selectedDay` continua sendo atualizado quando a pessoa toca na coluna da data (vai para a aba Hoje).

**Como ficou (16/11):** sem cabeçalho preso. Cada semana é um bloco único (`VStack` com o cabeçalho e os 7 dias)
dentro do `LazyVStack`, porque `scrollTo` só acha com segurança o id de um item do `ForEach` que gera uma view só; com
`Section` + `pinnedViews` a abertura na semana atual não era garantida e não havia como conferir sem aparelho. A
rolagem inicial acontece uma vez (`didInitialScroll`), para voltar da tela do treino não mudar a semana. A coluna da
data já virou botão (passo 2 da tarefa B1).

**Não faça:** não crie paginação horizontal (`TabView` com `.page`), não mude `Week`, não mexa em `PlanStore`.

**Pronto quando:** o app compila, `grep -n "chevron.left\|chevron.right" "Treino Watch/WeekView.swift"` só devolve a
seta das linhas de treino (D2), e a aba Plano abre na semana atual com as outras acima e abaixo.
**Conferir no aparelho:** arrastar um treino de uma semana para a seguinte (a lista deve rolar sozinha ao chegar na
borda); o cabeçalho preso não pode cobrir a primeira linha; voltar da aba Hoje mantém a semana.

---

### [ ] D3. Primeira abertura sem opção marcada e sem pular "Como você treina"

**Resolve:** K6.

**Passos, em `OnboardingView.swift`:**
1. `@State private var profile: Profile = .improving` vira `@State private var profile: Profile?`; o botão "Continuar"
   ganha `.disabled(step == 0 && profile == nil)` e `.opacity(step == 0 && profile == nil ? 0.5 : 1)`.
   Ajuste `option(... selected: profile == item)` e `finish` (`profile?.rawValue ?? ""`).
2. Em `advance()`, para `.coached` e `.coach`: em vez de `finish(tab: 2)` no passo 0, vá para o passo 2 (`step = 2`),
   pulando só o passo 1 (escolher treino), e no fim chame `finish(tab: 2)` sem criar o treino de amanhã. Para isso,
   troque a última parte de `advance()` por:
   ```swift
   let viaTeam = profile == .coached || profile == .coach
   if step == 0, viaTeam { withAnimation { step = 2 }; return }
   if step < 2 { withAnimation { step += 1 }; return }
   if viaTeam { finish(tab: 2); return }
   ```
   seguido do código atual que cria o treino. O botão "Voltar" no passo 2 deve voltar ao passo 0 quando `viaTeam`.

---

### [ ] D4. Ritmo padrão de etapa nova a partir do ritmo leve da pessoa

**Resolve:** K7. **Heurística:** N7 (eficiência), N6.

**Passos:**
1. `grep -n "easyPace" "Treino Watch"/*.swift` para achar onde `AutoProfile.snapshot` calcula o ritmo leve.
2. Em `WorkoutTemplates.swift`, dentro de `enum WorkoutTemplate`, crie `static var defaultEasyPace: Double` que lê `UserDefaults.standard.double(forKey: "ritmoLevePadrao")`
   e devolve `375` quando o valor for 0.
3. Em `AutoProfile.swift`, logo depois da linha que calcula `easyPace = paces[...]...paces[...]`, grave
   `UserDefaults.standard.set(paces[paces.count / 4], forKey: "ritmoLevePadrao")`.
4. Troque os `375` fixos de `WorkoutEditorView.swift` (aquecimento, desaquecimento, "Corrida contínua",
   `PaceRangeEditor`) por `WorkoutTemplate.defaultEasyPace`. **Não** troque os `290`/`300` do tiro.
5. Acrescente um teste em `Tests/LogicaDoApp/main.swift` só se `WorkoutTemplates.swift` já for compilado pelo
   `scripts/testar-app.sh`; se não for, não acrescente.

---

## 4. Decisões que só o Helbert pode tomar

1. ~~Aba Plano (D2)~~ **Decidido em 16/11:** tocar num treino abre o detalhe, com iniciar no relógio ou no celular; e as
   semanas passam a rolar na vertical (D5).
2. **Gravação (B4):** os números maiores (distância e ritmo em `largeTitle`) podem deixar os três blocos apertados em
   iPhones pequenos. Se ficar ruim no aparelho, a alternativa é mostrar dois blocos grandes (distância e ritmo atual) e
   levar o ritmo médio para a linha de baixo.
3. **Trava de toque na gravação:** apps de corrida costumam ter um cadeado para o suor e o bolso não pausarem a corrida.
   Vale uma tarefa nova?
4. **Rodapés longos:** muitas telas explicam em 3 ou 4 linhas (privacidade, notificações, conector). Encurtar exige
   reescrever textos que foram escritos com cuidado para a LGPD. Fica para uma revisão de texto à parte?

---

## 5. Fora deste plano (registrado para não se perder)

- Live Activity da gravação (precisa de alvo novo no Xcode).
- Editor de treinos com a identidade nova e blocos reordenáveis.
- Resumo falado do gráfico de 12 semanas (`accessibilityChartDescriptor`).
- Teste de usabilidade com 5 pessoas (Nielsen): depois do TestFlight externo, observar a primeira abertura, criar um
  treino, gravar e compartilhar. Medir tempo até o primeiro treino criado e erros por tarefa.
