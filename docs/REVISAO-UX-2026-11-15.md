# Revisão de UX, aba Turma e modelos de negócio (15/11/2026)

Pedido do Helbert (14/11, noite): revisão profunda dos layouts do app, oportunidades de melhoria da experiência e
um plano, alinhado ao modelo de negócio mas aberto a modelos novos, com atenção especial à aba **Turma**, que ele
acha pouco efetiva. Feita lendo o código das telas (ramo `expansao-celular`, commit `f0627b6`), os documentos de
`docs/` e o servidor (`server/src/worker.js`). Não foi possível ver o app rodando (sem Simulador neste Mac), então
o que depende de toque e de tamanho real na tela está marcado como hipótese a conferir no aparelho.

Protótipo da Turma nova: ver a seção 6 (link no fim do documento).

## 1. Resumo executivo

1. **O app tem duas caras.** Hoje, Gravar, resumo do treino e Medalhas usam a identidade nova (cartões azul-marinho
   e lima, fonte arredondada); Turma, Plano, Ajustes, calendário do aluno e as folhas de editar usam listas padrão
   do iOS. A pessoa sente que entrou em outro app ao trocar de aba.
2. **Na aba Hoje, o treino do dia fica embaixo de quatro cartões** (saudação, meta da semana, sono, sugestão e
   avisos). A coisa mais importante da tela, o que fazer hoje, aparece por último.
3. **A Turma é uma agenda de contatos, não um lugar.** Ela lista vínculos (alunos, professores, amigos) e não mostra
   nada que aconteceu. Para quem não é professor, que é a maioria, a primeira coisa na tela é "Nenhum aluno".
   Não há motivo para voltar a ela todos os dias.
4. **O ativo mais raro do app é o vínculo entre professor e aluno com o plano e o feito lado a lado.** A Turma
   deveria ser construída em cima disso: para o atleta, o espaço da equipe (assessoria); para o professor, uma fila
   de trabalho ("quem precisa de mim hoje").
5. **Recomendação:** criar uma peça única no servidor, o **grupo** (assessoria, turma de alunos, grupo de amigos ou
   empresa), e montar sobre ela a Turma do atleta, o painel do professor e o produto de empresas que já está no
   plano de expansão. É uma construção que serve três públicos que pagam.
6. **Modelo de negócio:** a assessoria é o canal mais barato de crescimento (cada professor traz 20 a 200
   atletas). Sugestão: plano para assessorias por aluno ativo, que dá o Pro aos alunos dela, mais o Pro do atleta
   avulso e, depois, empresas e desafios patrocinados.
7. **Primeiros cinco passos** (seção 7, onda 0): treino do dia no topo da aba Hoje; Turma separando atleta e
   professor (sem seções vazias); mural da equipe com os avisos que já existem; cartões da identidade nova nas
   listas; Ajustes reagrupados.

## 2. Diagnóstico geral

### 2.1 Navegação e arquitetura

| Achado | Onde | Efeito |
|---|---|---|
| Três lugares mostram a semana: faixa da aba Hoje, aba Plano e "Esta semana" em Você → Evolução | `TodayView.WeekStrip`, `WeekView`, `YouView.evolution` | A pessoa não sabe qual é "a" semana; a meta da semana aparece em dois lugares com desenhos diferentes |
| Tocar num dia da aba Plano leva para a aba Hoje | `WeekView` (`onOpen` muda `tab = 0`) | Pular de aba sem pedir desorienta; o botão Voltar não existe entre abas |
| A aba Turma tem login, convites, alunos, marca da assessoria, professores e amigos numa lista só | `PeopleView.peopleList` | Mistura funções de quem treina com as de quem dá aula |
| Ajustes têm 11 seções numa lista (unidades, como treina, alertas, Apple Watch, notificações, Calendário do iPhone, calendário, conta, Saúde, Avançado…) | `SettingsView` | Conta e privacidade, o que mais se procura, fica no meio |
| "Gravar" é botão no centro e também está no cartão do treino ("Gravar com o iPhone") | `RecordTabButton`, `WorkoutFullCard` | Está bom: duas portas para a mesma coisa, ambas óbvias. Manter |

### 2.2 Aba Hoje

O que aparece, de cima para baixo: faixa da semana; saudação e sequência; meta da semana (cartão azul grande);
sono; sugestão (cartão âmbar com dois botões); avisos do professor; **o treino do dia**; próximo treino; desafios
do mês.

Propostas:
- **Treino do dia logo abaixo da faixa da semana**, como cartão principal, com um botão só conforme o aparelho
  (`TrainingDevice`): "Abrir no relógio" ou "Gravar com o iPhone". Editar, mover, duplicar e enviar vão para o
  menu "…".
- **Meta da semana e sequência numa linha só**, de chips (ex.: "🔥 6 semanas · 2/4 treinos · 18 de 32 km"), que
  abre o detalhe em Você → Evolução. O anel grande pode ficar só lá.
- **Sono vira chip** junto da meta enquanto não houver sugestão de ajuste por sono (fases 3 a 6 da prontidão). Hoje
  é um cartão inteiro para uma frase.
- **Sugestão só quando tem ação.** A sugestão sem botão de ação pode ficar em Evolução; na aba Hoje, só o que muda o
  treino de hoje ou da semana.
- **Avisos do professor acima do treino** quando mudam o treino de hoje; os demais vão para a Turma (mural).
- Dia de descanso: hoje mostra "Dia de descanso" e "Descansar também é treino". Bom; vale somar o próximo treino em
  destaque e, se houver desafio do mês perto de fechar, a frase "falta 1 caminhada para a prata".

### 2.3 Aba Plano

- É uma lista de 7 linhas que cabe na tela, com arrastar para mover. Funciona bem para a semana, mas o plano de quem
  se prepara para uma prova é de 8 a 16 semanas e **não existe visão do bloco**: volume por semana, fase (base,
  construção, polimento), semanas até a prova. O gráfico de 12 semanas planejado × feito está em Você → Evolução,
  longe de onde se planeja.
- **Proposta:** no topo do Plano, um seletor "Semana | Mês | Até a prova". "Até a prova" mostra barras de volume
  semanal planejado (e feito), a fase e a prova do perfil (`RaceCountdown`).
- Importar planilha e compartilhar a semana são ícones no topo, sem rótulo, e o compartilhar aparece e some. Juntar
  num menu "…" com rótulos ("Importar planilha", "Compartilhar a semana", "Pedir plano ao Claude", "Pedir ao
  professor").
- O editor de treinos (`WorkoutEditorView`, 521 linhas) ainda usa o visual antigo (o próprio `ROTEIRO.md` registra
  isso). Merece uma sessão própria: etapas como blocos arrastáveis, prévia do que vai ao relógio.

### 2.4 Gravar e depois do treino

- A folha "O que vamos gravar?" e o resumo comemorativo estão no nível dos apps grandes. Pontos: o resumo abre
  sozinho ao voltar ao app (`celebrateIfNew`), o que é ótimo; o botão Compartilhar agora abre o editor de cartão
  novo (foto, mapa, lugar dos números).
- Falta o **fechamento social**: depois do treino, "Mandar para a equipe" ou "Avisar o professor" (com um
  comentário: "senti a panturrilha"). Hoje o professor só vê o feito se abrir o calendário do aluno. Isso liga o
  pós-treino à Turma (seção 3) e cria o hábito de abrir as duas.
- A tela bloqueada sem Live Activity continua o maior buraco da gravação (C1 no plano de expansão).

### 2.5 Aba Você

- Bom: junta perfil, evolução, medalhas e recordes, como o Strava.
- O seletor Evolução | Medalhas | Recordes fica dentro de uma lista, abaixo do cabeçalho; ao rolar, some. Fixar
  no topo ao rolar, ou trocar por três cartões de entrada no topo (nível, medalhas do mês, último recorde).
- "Conta, privacidade e ajustes" no fim da lista e a engrenagem no topo levam ao mesmo lugar. Manter só a engrenagem
  e reagrupar Ajustes em quatro grupos: **Treino** (como treina, relógio, alertas de ritmo, unidades),
  **Integrações** (Calendário do iPhone, Claude, painel web), **Conta e privacidade** (conta, Saúde, consentimentos,
  baixar dados, atividade da conta, apagar conta) e **Avançado**.

### 2.6 Consistência visual e acessibilidade

- **Duas linguagens.** Proposta: um componente `BrandSection` (cartão branco/cinza com título forte, cantos de
  20 pt) para substituir as `Section` de `List` nas telas de conteúdo (Turma, Plano, calendário do aluno). Ajustes
  podem continuar com listas do iOS; o que é "conteúdo" ganha cartões.
- **Texto explicativo demais.** Muitas telas têm rodapés de 2 a 4 linhas (ex.: privacidade, conector do Claude,
  convites). São corretos e necessários para a LGPD, mas competem com a ação. Regra: uma frase visível e "Saiba
  mais" para o resto.
- **Dynamic Type:** o anel da meta (88 pt fixos) e os círculos da faixa (34 pt) não crescem; com texto grande os
  números podem estourar. Conferir no aparelho em "Texto maior". O cartão de compartilhar usa tamanhos fixos de
  propósito (é imagem).
- **Cor como único sinal:** pontos verdes/roxos na faixa da semana e o "Feito" verde no calendário do aluno. Somar
  forma (✓ no ponto feito) ajuda daltônicos.
- **Alvos de toque:** setas da semana com 32 × 28 pt (abaixo dos 44 pt recomendados).
- **Estados vazios e de erro:** erros da Turma aparecem como texto vermelho no fim da lista, fora da vista. Usar um
  aviso no topo ou um alerta.

### 2.7 Primeiro uso

- A chegada tem três passos e pergunta "Como você treina?". A conta só é pedida na Turma ou em Ajustes. Para quem
  chega por convite de professor (o caminho que mais vai crescer, seção 5), o fluxo deveria ser: abrir o link →
  ver a marca da assessoria e o nome do professor → entrar com Apple → aceitar → ver o plano da semana já no
  calendário. Hoje o convite pede login numa tela de lista e depois um alerta com o texto do convite.
- **Proposta:** tela de convite própria (logo, cor e nome da assessoria; "Fábio quer ser seu professor"; o que ele
  verá e o que não verá; botão único "Entrar e aceitar").

## 3. Aba Turma em profundidade

### 3.1 O que ela é hoje

- **Sem conta:** um texto e o botão de login.
- **Com conta:** "Meus alunos" (com contadores em dia / pedem atenção / sem treinar e o filtro "Precisam de você"),
  "Marca da assessoria" (formulário inline), "Meus professores", "Amigos" e um menu "Convidar" com quatro opções.
- **No servidor:** `vinculos` (professor ↔ aluno), `amizades`, `envios` (caixa de entrada), `avisos` (um aviso por
  pessoa), `marcas` (uma por professor). Não existe grupo, equipe, mural, reação nem evento.

### 3.2 Por que é pouco efetiva

1. **Ela responde "com quem estou ligado", e ninguém abre um app para isso.** Uma aba precisa responder uma pergunta
   que muda todo dia.
2. **A ordem serve ao professor**, mas a maioria é atleta: o atleta abre e vê "Nenhum aluno. Convide pelo botão no
   canto superior" e, para piorar, o menu oferece "Convidar aluno(a)" a ele.
3. **Amigos só "trocam treinos".** Não se vê o que o amigo fez, não dá para reagir nem desafiar. Trocar treino é raro.
4. **A assessoria não existe como lugar.** No Brasil a energia da corrida está na assessoria: o treino coletivo de
   sábado, a prova em grupo, o grupo de WhatsApp, a camiseta. O app tem a marca da assessoria, mas só no cartão de
   compartilhar.
5. **O painel do professor está espremido numa lista**, sem ações rápidas: para ajustar o treino de um aluno são
   quatro toques, e não há como falar com a turma toda nem aplicar o mesmo treino a vários alunos.

### 3.3 Para quem, e que pergunta responde em 5 segundos

| Quem | Pergunta do dia | Ação que puxa |
|---|---|---|
| Atleta de assessoria | "O que a equipe está fazendo e o que o professor falou?" | Aplaudir, comentar, confirmar presença no treino coletivo, ver o desafio da equipe |
| Atleta sem professor | "Meus amigos estão treinando? Estou à frente no desafio?" | Aplaudir, chamar para um desafio, mandar um treino |
| Professor | "Quem precisa de mim hoje?" | Ajustar o treino, mandar um recado, aplaudir, agendar a próxima semana para um grupo |
| Empresa (futuro) | "Como está o desafio da empresa?" | Registrar atividade, ver equipe e ranking |

### 3.4 Três conceitos

**A. Equipe (a assessoria como comunidade), para o atleta.**
O topo tem a marca da assessoria (logo, cor, nome). Abaixo:
- o **mural**, com recados do professor (fixados) e treinos feitos pelos colegas;
- o **desafio da equipe**, que reaproveita o motor dos desafios do mês, com meta coletiva e a sua parte nela;
- os **próximos encontros**, como treino coletivo e provas, com "vou";
- os **colegas**.

Atleta sem assessoria vê o mesmo com o grupo de amigos.
- Prós: dá motivo diário, fortalece a assessoria (que paga) e é diferente do Strava, porque é o grupo fechado com
  o professor e não o mundo.
- Contras: depende de a assessoria ter vários alunos no app; o mural vazio é pior que nada. Moderação mínima
  (apagar, denunciar) e o consentimento de mostrar treinos aos colegas.
- Servidor: tabelas `grupos` (tipo: assessoria, amigos, empresa), `membros` (papel: dono, professor, atleta),
  `publicacoes` (recado, treino feito, marco), `reacoes`, `eventos` (+ `presencas`), consentimento "mostrar meus
  treinos à equipe".

**B. Painel do professor (fila de trabalho).**
Para quem tem alunos, a Turma abre num modo "Professor":
- o cartão "**Hoje**" (quem treinou, quem faltou, quem bateu recorde);
- a "**Fila**" ("sem plano na semana que vem: 4", "faltou 2 treinos seguidos: 2", "disse que sentiu dor: 1"),
  com ação em cada linha ("Agendar semana", "Mandar recado", "Ajustar");
- os **grupos de alunos** (Iniciantes, Meia de abril), para aplicar um modelo de semana a todos de uma vez;
- o **recado para a turma** (um aviso para todos ou para um grupo);
- a **marca da assessoria** e os convites, numa tela "Minha assessoria".

Quem é atleta e professor alterna pelo seletor "Treino | Turma" no topo.
- Prós: é o que faz o professor ficar (economiza horas por semana), é o que se vende no plano para assessorias e
  aproveita o que já existe (`/api/alunos/resumo`, `atencao`, agendar para alunos).
- Contras: a parte mais valiosa (agendar para grupos) exige cuidado com conflito de importação (decisão 5 do
  `CLAUDE.md`) e com a sincronização do relógio dos alunos.
- Servidor: `grupos` + `membros` (os mesmos da A), `POST /api/grupos/:id/agendar` (aplica um modelo de semana com
  data de início a cada aluno, gravando direto como o "Agendar" atual), recado em lote (reaproveita `avisos`),
  sinais novos na `atencao` (dor relatada, recorde).

**C. Social leve (amigos e desafios), sem professor.**
Um feed só de amigos, com aplausos, e **desafios entre amigos** (quem fecha mais dias ativos no mês, meta conjunta de
km) usando o motor de `Challenges.swift`.
- Prós: serve à maioria sem professor; desafio entre amigos é o que mais traz convite novo (crescimento orgânico).
- Contras: concorre de frente com Strava e Nike Run Club, que têm a rede pronta; sozinho não se sustenta.
- Servidor: igual à A com grupo do tipo "amigos" + `desafios` de grupo.

### 3.5 Recomendação

**Um grupo para tudo; Turma com dois modos.**
1. No servidor, a peça `grupo` (A) serve à assessoria, aos amigos e às empresas. O plano de expansão (seção 4.5,
   E1 a E4) já previa organizações, membros, equipes e desafios: é a mesma construção. Fazer uma vez.
2. No app, a aba se chama **Equipe** para o atleta (conceito A, que vira C quando não há assessoria) e mostra o
   modo **Professor** (conceito B) para quem tem alunos. O nome "Turma" pode continuar para o modo professor.
3. Antes de construir o mural, validar com uma assessoria (a do Fábio?) se os alunos postariam e reagiriam. O
   painel do professor (B) pode vir primeiro, porque não depende da adesão dos alunos e é o que se vende.

### 3.6 Privacidade (decide se dá para lançar)

- Treino feito que vem do app Saúde é dado de saúde (decisões 8 e 15 do `CLAUDE.md`). Mostrar aos colegas exige
  um consentimento novo e separado ("mostrar meus treinos à equipe"), desligado por padrão, com escolha do que
  aparece (só "treinou hoje", ou distância e tempo; nunca FC, sono, lesões ou percurso). Subir `PRIVACY_VERSION`.
- Recados e comentários são texto de usuário: moderação (apagar o próprio, o professor apaga no grupo dele,
  denunciar) e o cuidado já existente de marcá-los como "texto do usuário" para o Claude (decisão 18).
- Registro em `auditoria` quando um professor ou o Claude lê dados de alunos pelo grupo (decisão 17).
- Menores de idade: a declaração de idade já existe; grupos com menores precisam de regra (sem mural aberto, por
  exemplo).

## 4. Outras oportunidades de experiência

- **Recado do aluno para o professor depois do treino** ("como foi?", com 1 a 5 e um texto). Alimenta a fila do
  professor e o manual do Claude. É pequeno e muda a relação.
- **Treino coletivo como evento**: data, local e treino; quem vai confirma, e o treino entra no calendário de quem
  confirmou.
- **Prova como objeto**: "Meia do Rio, 21/06". Planos de preparação, contagem regressiva e "quem da equipe vai".
  Abre portas para organizadores de prova (seção 5).
- **Widget na tela inicial** com o treino do dia e a meta da semana. Pequeno e reforça o hábito.
- **Celebração ao fechar desafio do mês** (prancheta 3 do protótipo de conquistas, ainda não feita).

## 5. Modelos de negócio

O plano atual (`ROTEIRO.md`, etapa 6) é **Pro em compra única** para o atleta, e o `PLANO-EXPANSAO.md` acrescenta
**empresas** (por funcionário/mês). Abaixo, o que esta revisão sugere manter, ajustar e abrir.

| Modelo | Quem paga | O que muda no app | Risco | LGPD e lojas | Primeira prova barata |
|---|---|---|---|---|---|
| **1. Plano para assessorias** (por aluno ativo/mês, ex.: R$ 5 a 8; mínimo R$ 49) | A assessoria | Modo professor completo (fila, grupos, agendar em lote, recado para a turma), marca da assessoria no app do aluno, mural, e o **Pro liberado para os alunos dela** | Professor pequeno não pagar; concorrer com planilha + WhatsApp, que é grátis | Venda B2B fora do app (sem comissão da Apple, por ser serviço para empresa; conferir regra 3.1.3 da App Store) | Oferecer à assessoria do Fábio e a mais 2: 60 dias grátis em troca de medir quantas horas por semana economizam |
| **2. Pro do atleta** (assinatura anual ~R$ 89 ou vitalício ~R$ 199; mensal opcional) | Atleta avulso | Análise completa, tendências, prontidão, desafios avançados, cartão sem marca | Compra única não paga custo recorrente (IA, servidor, suporte); por isso a sugestão de assinatura com opção vitalícia | StoreKit 2, App Store Small Business (15%) | Paywall "fantasma" em TestFlight medindo toques em "Assinar" |
| **3. Empresas** (já planejado: R$ 6/funcionário/mês, mínimo R$ 600) | Empresa (RH) | Mesmo grupo e desafios da Turma, painel do RH agregado | Dependência do Android; ciclo de venda longo | O empregador nunca vê dado individual (seção 4.3 do plano de expansão) | Piloto de 60 dias com uma empresa pequena |
| **4. Desafios patrocinados e provas virtuais** | Marca esportiva ou organizador; ou o atleta (inscrição com medalha física) | Desafio com marca, regras, medalha física pelo correio | Logística da medalha; antifraude (só treino gravado ou de relógio) | Patrocinador só vê números agregados; dados de entrega com consentimento | Um desafio "Novembro Azul 50 km" com medalha física, inscrição de R$ 49, numa assessoria parceira |
| **5. Organizadores de prova** | Organizador | "Plano oficial de preparação" da prova, contagem regressiva, kit, ranking da prova entre equipes | Mercado fragmentado; cada prova é uma venda | Lista de inscritos é dado do organizador: contrato de operador | Uma prova regional, plano gratuito com a marca da prova, em troca de divulgação no e-mail dos inscritos |
| **6. Marketplace de planos** (backlog) | Atleta compra; professor recebe; app fica com 15 a 20% | Vitrine, compra, plano aplicado ao calendário | Curadoria, repasse, suporte | Compra de conteúdo digital no iPhone passa pela Apple (30%/15%) | Vender 3 planos do Fábio por link (Pix) e aplicar pelo link de importação que já existe |
| **7. Treinador de IA no app** (backlog) | Atleta (dentro do Pro) | Plano montado e ajustado no app, sem conta no Claude | Custo por usuário; qualidade e segurança das recomendações | Dado de saúde enviado a um provedor de IA: consentimento já existe para o Claude, ampliar | Limitar a "ajustar a semana" com cota mensal no Pro |

**Como os modelos se reforçam:** a assessoria (1) traz atletas a custo zero de aquisição, e o atleta ligado a
uma assessoria pagante já recebe o Pro. Quem sai da assessoria pode continuar no Pro (2). A peça de grupo e
desafios que serve à assessoria serve às empresas (3) e aos desafios patrocinados (4). As provas (5) e o
marketplace (6) usam o mesmo calendário e o mesmo link de importação.

**Ordem sugerida:** 1 → 2 → 4 → 3 (quando houver Android) → 5 → 6 → 7.

## 6. Protótipo

Protótipo navegável: https://claude.ai/artifact/2FaooiYyK45PiyPG25juQi (privado; para mostrar a alguém,
compartilhar pelo menu Share da página). Nomes e números são fictícios. Seis telas, ligadas entre si:

1. **Hoje revisado**: treino do dia logo abaixo da semana, botão único conforme o aparelho (há um ajuste para
   "tem Apple Watch"), meta, sequência e sono em chips, recado do professor e desafios do mês.
2. **Equipe (atleta)**: marca da assessoria, recado fixado, treino coletivo com "Vou", desafio da equipe e mural
   com aplausos.
3. **Turma (professor)**: "Hoje na turma", fila "Precisam de você" com ação em cada linha, grupos de alunos e
   "Minha assessoria".
4. **Agendar semana para um grupo**: modelo da semana, ritmos de cada aluno e aviso de conflito por aluno.
5. **Convite da assessoria**: marca, o que o professor vai poder fazer e o que depende de consentimento, e um botão
   só para entrar e aceitar.
6. **Depois do treino, "Como foi?"**: nota de 1 a 5, texto e marcadores (dor, calor, dormi mal) indo para o
   professor, e "Mostrar no mural da equipe".

## 7. Plano priorizado

Esforço: P = até meia sessão, M = 1 sessão, G = 2 ou mais sessões. Impacto: ★ a ★★★.

### Onda 0 — agora (só app, sem servidor novo)

| # | Melhoria | Impacto | Esforço | Arquivos |
|---|---|---|---|---|
| 0.1 | Hoje: treino do dia logo abaixo da faixa; meta, sequência e sono viram chips; sugestão só com ação | ★★★ | M | `TodayView`, `TodayDashboard`, `Components.WorkoutFullCard` |
| 0.2 | Turma por papel: atleta não vê "Meus alunos" vazio nem "Convidar aluno"; professores primeiro para o atleta; estado vazio com valor ("Peça o código ao seu professor" / "Chame um amigo") | ★★★ | P | `PeopleView` |
| 0.3 | "Minha assessoria" numa tela própria (marca, convites, código), fora da lista | ★★ | P | `TurmaViews.BrandEditorSection`, `PeopleView` |
| 0.4 | Linhas dos alunos com ações por gesto: "Agendar semana", "Mandar recado" (aviso), "Ver perfil" | ★★ | M | `PeopleView`, `AccountStore`; servidor: rota pequena `POST /api/avisos` do professor para o aluno (hoje os avisos só nascem de mudanças no calendário) |
| 0.5 | Ajustes em 4 grupos; tirar o link repetido de Você | ★★ | P | `SettingsView`, `YouView` |
| 0.6 | Cartões da identidade nova nas listas de conteúdo (`BrandSection`) | ★★ | M | `Theme.swift`, `PeopleView`, `WeekView`, `StudentCalendarView` |
| 0.7 | Acessibilidade: setas com 44 pt, ✓ no ponto feito, conferir Dynamic Type nos anéis | ★ | P | `TodayView`, `TodayDashboard` |
| 0.8 | Tela de convite com marca da assessoria e "Entrar e aceitar" | ★★★ | M | `PeopleView`, `OnboardingView`, servidor `GET /api/convites/:codigo` (já existe a prévia) |

### Onda 1 — próximo mês (servidor + app)

| # | Melhoria | Impacto | Esforço |
|---|---|---|---|
| 1.1 | Peça `grupo` no servidor (`grupos`, `membros`, papéis) com testes, migrando `vinculos` e `marcas` sem quebrar o que existe | ★★★ | G |
| 1.2 | Modo Professor: fila de trabalho, grupos de alunos, agendar modelo de semana para um grupo, recado para a turma | ★★★ | G |
| 1.3 | "Como foi?" depois do treino (nota e texto) indo ao professor e ao Claude | ★★ | M |
| 1.4 | Plano: seletor Semana · Mês · Até a prova com volume por semana e fase | ★★ | M |
| 1.5 | Monetização: StoreKit 2, Pro do atleta e o "Pro pela assessoria" (flag no grupo) | ★★★ | G |
| 1.6 | Live Activity da gravação (C1) | ★★ | M (+ alvo novo no Xcode) |

### Onda 2 — depois (com validação da onda 1)

| # | Melhoria | Impacto | Esforço |
|---|---|---|---|
| 2.1 | Mural da equipe com consentimento próprio, aplausos e moderação | ★★★ | G |
| 2.2 | Desafio da equipe e entre amigos (motor de `Challenges.swift` no servidor) | ★★ | G |
| 2.3 | Treino coletivo e provas como eventos (confirmação de presença, treino no calendário) | ★★ | M |
| 2.4 | Empresas (E1 a E5) sobre a mesma peça de grupo | ★★★ | G |
| 2.5 | Desafio patrocinado com medalha física (piloto) | ★★ | M + operação |
| 2.6 | Editor de treinos com a identidade nova | ★★ | G |

## 8. Perguntas que só o Helbert pode responder

1. **Quem é o cliente número um nos próximos 6 meses:** assessorias ou atletas avulsos? A ordem da seção 7 assume
   assessorias.
2. A aba pode se chamar **Equipe** para o atleta (e Turma no modo professor)?
3. **Compra única ou assinatura** para o Pro? Esta revisão recomenda assinatura anual com opção vitalícia.
4. Há uma assessoria (a do Fábio?) disposta a usar o modo professor e o mural por 60 dias e medir o resultado?
5. O mural deve mostrar distância e tempo dos colegas, ou só "treinou hoje"? (decide o tamanho do consentimento)
6. Interesse em provas virtuais com medalha física? Exige operação (estoque, envio).

## 9. Respostas do Helbert (15/11) e o que muda no plano

| # | Pergunta | Resposta | Consequência |
|---|---|---|---|
| 1 | Cliente número um | **Atletas avulsos**, para distribuir a amigos e colher opinião | A onda 0 prioriza a experiência do atleta; o grupo de **amigos** vem antes do modo professor |
| 2 | Nome da aba | **Equipe** (pode) | Atleta vê "Equipe"; o modo professor continua "Turma" |
| 3 | Pro | Atleta avulso compra **uma vez**; professores e assessorias pagam **assinatura**; aluno de assessoria assinante tem o Pro liberado; quem comprou o Pro usa tudo sem equipe | Ver 9.1 |
| 4 | Assessoria para piloto | Ainda não; depois que o app estiver utilizável. Precisa de um **portal web**, de preferência com a marca SportOS | Portal SportOS entra no plano (9.3) |
| 5 | Mural | Prefere só "treinou hoje" | Ver 9.2 |
| 6 | Provas virtuais | Sim: só **assessorias pagantes** criam (inclusive com inscrição paga para quem não é aluno, ex.: "super treino"); o **administrador** cria provas para todos os usuários; a prova gera **medalha virtual** em Conquistas | Ver 9.4 |

### 9.1 O modelo de cobrança funciona? Sim, com quatro cuidados

1. **Compra única só para o que não tem custo por uso.** Calendário, relógio, gravação, análise, desafios e cartão
   rodam no iPhone e no plano gratuito da Cloudflare: cabem numa compra única. O que tem custo por uso (IA dentro
   do app, item 7 da seção 5) fica fora do Pro vitalício, como um extra à parte ou só para assinantes da assessoria.
2. **Assinatura da assessoria vendida fora do app, no portal SportOS.** O app não mostra preço nem link de compra
   desse plano; o aluno só percebe que está "liberado pela Equipe Ventania". Venda de serviço a empresas por fora é o
   caminho que a Apple costuma aceitar, mas a regra 3.1.3 das diretrizes da App Store precisa ser conferida antes
   de lançar (risco de rejeição).
3. **Aluno que sai da assessoria.** Mantém tudo o que já conquistou (medalhas, recordes, histórico) e o Pro por mais
   30 dias; depois volta ao grátis, com um convite para comprar o Pro (talvez com desconto).
4. **Professor também é atleta.** A assinatura do professor inclui o Pro dele.

Para o teste com amigos (agora): **sem paywall**. Tudo liberado no TestFlight, com a divisão grátis × Pro decidida
depois do que os amigos usarem de fato. Ponto de partida para essa decisão:

| Grátis (o que faz o app se espalhar) | Pro (aprofundamento) |
|---|---|
| Calendário, editor, envio ao relógio, importar planilha | Análise completa (parciais, zonas, planejado × feito de todo o histórico) |
| Gravar pelo iPhone (corrida, caminhada, guiado por voz) | Oportunidades de ajuste, tendências e prontidão (sono) |
| Resumo do treino, desafios do mês, medalhas, recordes | Calendário do iPhone, conector do Claude |
| Cartão de compartilhar (com a marca do app) | Cartão sem marca, mapa satélite, layouts extras |
| Equipe com amigos, provas virtuais gratuitas | Desafios entre amigos personalizados |

### 9.2 Mural: "treinou hoje" automático e o resto por escolha, post a post

- **Automático:** quem liga "Aparecer no mural da equipe" aparece só com "treinou hoje" e o **nome do treino
  planejado**. O nome vem do calendário, não do app Saúde, então não é dado de saúde.
- **Por escolha, a cada vez:** na tela "Treino feito!" um botão "Mostrar no mural", com o que vai junto
  (distância e tempo, recorde, medalha). Cada publicação é um ato explícito da pessoa, o que resolve o
  consentimento sem expor nada por padrão.
- Frequência cardíaca, sono, lesões e percurso nunca vão ao mural.

### 9.3 Portal web SportOS

O servidor atual já tem o painel (`/painel`, `painel.html`). O portal SportOS seria a evolução dele num domínio da
SportOS, com três áreas:
- **Assessoria:** assinatura e cobrança, alunos, grupos, marca, provas virtuais e inscrições.
- **Atleta:** o painel de hoje.
- **Administrador (SportOS):** provas para todos, assessorias, suporte.

Mesmo servidor e banco (Cloudflare Workers e D1). A cobrança pede um provedor de pagamento (Pix e cartão, com
repasse à assessoria nas inscrições pagas). Escolher entre Mercado Pago, Stripe ou Asaas na hora de construir.

### 9.4 Provas virtuais

- **Prova:** nome, período, regra (distância única, como "10 km de uma vez", ou acumulado, como "50 km em
  novembro"), modalidade (corrida ou caminhada), arte da medalha e quem pode entrar: todos, alunos da assessoria ou
  inscritos.
- **Quem cria:** a assessoria pagante, pelo portal (inclusive "super treino" com inscrição paga para quem não é
  aluno), e o administrador, para todos os usuários.
- **No app:** a prova aparece em Equipe (e em Hoje enquanto estiver aberta), conta só treinos gravados no app ou
  vindos de relógio pelo app Saúde (antifraude da seção 4.3 do plano de expansão), e ao concluir gera a **medalha
  virtual** em Você → Medalhas, numa linha "Provas", ao lado das medalhas do mês e dos marcos.
- **Inscrição paga:** vendida no portal, nunca dentro do app, pelo mesmo motivo do 9.1.2. O app só mostra
  "Inscrito".
- **Servidor:** tabelas `provas`, `inscricoes` e `resultados`, mais um papel `admin` na conta.

### 9.5 Plano ajustado

| Onda | O que entra |
|---|---|
| **0 — app para amigos testarem (agora)** | 0.1 Hoje com o treino no topo; 0.5 Ajustes em 4 grupos; 0.6 cartões da identidade nova; 0.7 acessibilidade; acabamento da gravação (corrida real, Live Activity); TestFlight com link público para os amigos e um jeito simples de mandar opinião (o próprio TestFlight já recebe print com comentário) |
| **1 — Equipe com amigos** | Peça `grupo` no servidor (tipo amigos primeiro); aba Equipe com amigos, "treinou hoje" e "Mostrar no mural"; 0.2 e 0.8 (convite com marca) |
| **2 — Provas virtuais e conquistas** | Provas do administrador (sem pagamento) com medalha em Conquistas; papel `admin` |
| **3 — Assessorias** | Portal SportOS (assinatura, grupos, provas da assessoria, inscrições pagas); modo professor (fila, agendar para grupo, recado); Pro liberado pela assessoria |
| **4 — Pro do atleta** | StoreKit 2, compra única, divisão grátis × Pro decidida com os dados do teste |
