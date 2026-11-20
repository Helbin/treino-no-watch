# Plano de expansão: celular, outros relógios, empresas e ciclismo

Escrito em 12/11/2026, a pedido do Helbert. Objetivo: o app servir à maior base possível de praticantes no
Brasil, e não só a quem tem Apple Watch. Este documento traz o diagnóstico, o que já foi desenvolvido, o plano por
frente (celular, relógios, empresas, ciclismo), o modelo de negócio, o layout das telas e a ordem sugerida.
A situação de cada parte fica na seção [Situação](#situação), no fim.

Telas desenhadas: protótipo "SportOS Training — Expansão" (https://claude.ai/artifact/T18ze7k7iDn9kdCQmh7nHm; privado, só o Helbert abre até compartilhar).

## 1. Diagnóstico

Os números que o Helbert trouxe (relatório do Strava citado pelo O Globo e participação de mercado de relógios no
2º trimestre de 2026) dizem três coisas:

1. **89% dos brasileiros no Strava gravam a atividade pelo celular.** Hoje o app só é útil para quem tem Apple
   Watch. Gravar pelo celular é, de longe, a mudança que mais amplia a base.
2. **Entre os relógios, Apple tem 46%**, Garmin e Samsung 15% cada, Huawei 7% e o grupo Xiaomi, Amazfit e Coros
   17%. Somando Huawei, Xiaomi, Amazfit e Coros, são cerca de 24% dos relógios, mais que Garmin ou Samsung
   sozinhas.
3. **O que os números não mostram: o sistema do celular.** O app existe só para iPhone, e a maioria dos celulares
   no Brasil é Android (conferir o número atual antes de decidir; a ordem de grandeza conhecida é de quatro em
   cada cinco). "Gravar pelo celular" só alcança a maior base quando existir o app Android. Por isso o Android
   entra neste plano como frente própria (seção 7), mesmo estando adiado no roteiro.

Consequência para a ordem do trabalho: primeiro o iPhone sem relógio (feito nesta etapa), depois o acabamento
dessa gravação e os relógios que já chegam ao app pelo app Saúde, e o Android assim que houver fôlego, porque é
ele que multiplica o alcance das outras frentes.

## 2. Gravar pelo celular

### 2.1 O que já está desenvolvido (ramo `expansao-celular`)

- **Corrida livre**: botão "Gravar corrida" na aba Hoje. O iPhone grava tempo, distância, ritmo atual e médio,
  parciais por km (ou milha) e o percurso, com a tela bloqueada.
- **Treino guiado**: no cartão de um treino de corrida do plano, "Gravar com o iPhone". O app segue as etapas
  (aquecimento, tiros, recuperação, desaquecimento), mostra quanto falta e a faixa de ritmo, e **avisa por voz**
  cada etapa e quando o ritmo sai da faixa. Usa as mesmas regras de alerta do relógio (decisões 1 e 2 do
  `CLAUDE.md`: ritmo atual com folga, "só rápido demais" nas etapas leves).
- **Voz por cima da música**: o aviso abaixa a música, fala e devolve o volume. Dá para desligar na tela.
- **Salva no app Saúde** como um treino normal (distância em pedaços de 10 s, pausas, subida acumulada, rota e
  calorias estimadas quando o peso é conhecido). Com isso tudo o que o app já faz com treinos do relógio funciona
  igual: marca o treino do plano como feito, resumo comemorativo, análise com parciais, mapa, cartão de
  compartilhamento, recordes, sequência e perfil automático.
- **Segurança da gravação**: a corrida é guardada no iPhone a cada minuto; se o sistema fechar o app, ela é
  recuperada e salva na próxima abertura. Leituras ruins do GPS, saltos e o tremor de quando a pessoa está parada
  não entram na distância.
- **Arquivos**: `RecordingMath.swift` (contas, sem depender do iPhone, com 17 verificações em
  `scripts/testar-app.sh`), `RunRecorder.swift` (GPS, voz, app Saúde), `RecordingView.swift` (tela).
  O `Info.plist` ganhou a permissão de localização durante o uso e os modos de segundo plano `location` e `audio`.

**Não testado em corrida real.** Compila e os testes de lógica passam, mas GPS, voz com tela bloqueada e a
gravação no app Saúde só se confirmam correndo com o iPhone. Roteiro de teste: uma corrida livre de 2 km com
música; um treino guiado curto (ex.: 5 min leve + 3 × 1 min forte); conferir depois distância contra outro app,
o mapa e as parciais na análise.

### 2.2 O que falta para ficar no nível dos apps de corrida

| # | Item | Por quê | Tamanho |
|---|---|---|---|
| C1 | Tela bloqueada e Ilha Dinâmica (Live Activity) com tempo, distância e pausar | É como a pessoa acompanha sem desbloquear. Exige um alvo novo no projeto (extensão de widget) | 1 sessão |
| C2 | Pausa automática (parou no semáforo) e contagem regressiva 3-2-1 | Padrão dos apps de corrida | meia sessão |
| C3 | Cadência pelo sensor de movimento do iPhone (pedômetro) | Dado útil que não precisa de relógio | meia sessão |
| C4 | Frequência cardíaca por Bluetooth (cinta ou relógio em modo "transmitir FC") | Zonas e esforço sem Apple Watch. Coros, Garmin e parte dos Amazfit e Huawei transmitem FC no padrão Bluetooth | 1 sessão |
| C5 | Esteira sem GPS (distância pelo pedômetro, com ajuste no fim) | Hoje o botão não aparece em treino de esteira | meia sessão |
| C6 | Pergunta na chegada: "Como você treina?" (Apple Watch, só o celular, outro relógio) | Mostra o botão certo para cada pessoa e esconde "Abrir no relógio" de quem não tem | meia sessão |
| C7 | Caminhada como atividade | Base muito maior que a corrida; essencial para empresas | meia sessão |
| C8 | Mapa ao vivo na tela de gravação e opção de manter a tela acesa | Conforto | meia sessão |

Ordem sugerida: C6, C2, C1, C7, C4, C3, C5, C8.

## 3. Outros relógios: Coros, Amazfit, Huawei e Xiaomi

Samsung e Garmin ficam para depois (Garmin já está descrito no [BACKLOG.md](BACKLOG.md)).

Pesquisa feita em 12/11/2026; os programas mudam, então conferir de novo antes de cada integração. Suporte a um
relógio tem três níveis, do mais barato ao mais caro:

- **Nível 1, ler o que foi feito.** O treino gravado no relógio aparece no app (feito, análise, recordes).
- **Nível 2, mandar o treino ao relógio.** O treino estruturado do plano aparece no relógio com as etapas.
- **Nível 3, celular como guia.** Quando a marca não aceita treino de fora: o relógio só grava (ou transmite a
  frequência cardíaca) e o celular guia por voz. Já existe com a gravação da seção 2.

| Marca | Nível 1 (ler) | Nível 2 (mandar o treino) | Caminho recomendado |
|---|---|---|---|
| **Coros** | No iPhone, pelo app Saúde (o app da Coros grava lá). Direto, pela API de parceiro | **Existe**: a API de parceiro publica treinos e planos no relógio. Acesso por solicitação, para plataformas estabelecidas; há uma porta menor de autoatendimento (MCP com OAuth) para começar | Pedir acesso já, em nome da SportOS. Enquanto não sai, nível 1 pelo app Saúde |
| **Amazfit (Zepp)** | No iPhone, pelo app Saúde (o Zepp grava lá) | Sem API pública. Desde o fim de 2025 o Zepp recebe planos do TrainingPeaks (via Terra) e do Intervals.icu; quem acompanha diz que a Zepp está abrindo a API aos poucos | (a) contato com a Zepp pedindo parceria; (b) ponte pelo Intervals.icu (ver abaixo); (c) nível 3 |
| **Huawei** | No iPhone, pelo app Saúde (o Huawei Health grava lá). No Android, só pelo Health Kit da Huawei (conta de desenvolvedor, aprovação por app, um ano de histórico) | Não encontrei forma de publicar treino estruturado | Nível 1 + nível 3. O Health Kit entra junto com o app Android |
| **Xiaomi** | O Mi Fitness sincroniza com o Strava (documentado) e, segundo integradores, com o app Saúde e o Health Connect; sem API pública | Não existe | Nível 1 (confirmar com um aparelho) + nível 3 |

Pontos que valem para todas:

1. **O nível 1 já funciona no iPhone sem código novo**: o app lê qualquer treino do app Saúde, venha de onde
   vier. O trabalho é de produto: um guia por marca ("abra o Zepp → Perfil → Adicionar contas → Apple Saúde"),
   mostrar a origem do treino, tratar duplicados (mesmo treino gravado pelo relógio e pelo celular) e testar com
   aparelhos reais. Sugestão: pedir a amigos da assessoria com Coros, Amazfit, Huawei e Xiaomi que liguem a
   sincronização e mandem um print do treino no app Saúde.
2. **A "ponte" do Intervals.icu**: é uma plataforma de treino com API aberta que já entrega treinos planejados
   a Zepp, Coros, Garmin e outras, e recentemente passou a ler Huawei. O servidor do SportOS Training publicaria o
   calendário do atleta no Intervals.icu (o atleta liga a conta dele uma vez) e o Intervals entrega ao relógio.
   Resolve Amazfit e Coros de uma vez sem esperar parceria. Riscos: depender de um terceiro, um passo a mais para
   o atleta e as condições de uso comercial da API, que precisam ser lidas antes.
3. **Agregadores pagos** (Terra, Thryve, Spike) leem várias marcas por uma API só, e a Terra anuncia envio de
   treino planejado para algumas. Custam por usuário; só fazem sentido com receita de empresas ou assessorias.
4. **O servidor passa a ser o centro.** Hoje quem manda o treino ao relógio é o iPhone (WorkoutKit). Nas outras
   marcas quem manda é o servidor, pela API de cada uma, e o treino feito volta por ela. É a mesma mudança que o
   backlog descreve para a Garmin, e ela dispensa o iPhone, o que serve ao Android.

Etapas:

| # | Etapa | Depende de | Tamanho |
|---|---|---|---|
| R1 | Guia "Conecte seu relógio" por marca, origem do treino na tela e duplicados | Nada | 1 sessão + testes com aparelhos |
| R2 | Solicitar: API de parceiro da Coros, contato com a Zepp, conta de desenvolvedor Huawei | Helbert e Fábio (CNPJ da SportOS) | papelada; começar já, a resposta leva semanas |
| R3 | Servidor: tabela de conexões por marca, fila de envio de treinos e recebimento de atividades | R2 ou decisão pela ponte | 2 sessões |
| R4 | Coros pela API de parceiro (enviar treinos, receber atividades) | R2 aprovado, R3 | 2 sessões |
| R5 | Ponte Intervals.icu (Amazfit e Coros) | Ler os termos da API | 2 sessões |
| R6 | Huawei Health Kit e Health Connect | App Android | junto com a seção 7 |

## 4. Empresas: o app com a cara da empresa

### 4.1 A oferta

Um programa de atividade física para funcionários, com a marca da empresa: cada pessoa grava caminhadas,
corridas e pedaladas (pelo celular ou pelo relógio que tiver), participa de desafios entre colegas e equipes, e
o RH acompanha a adesão por números agregados. Nome de trabalho: **SportOS Training Empresas** (vale pensar num
nome que não cite "Watch", já que a maioria vai usar só o celular).

O que a empresa compra:
- **Identidade**: logo, cores e nome do programa dentro do app, no cartão de compartilhamento e no painel web.
  A base técnica já existe (marca da assessoria: tabela `marcas`, cor e logo no app e no painel).
- **Desafios**: metas coletivas ("a empresa dá a volta ao Brasil em 60 dias"), disputas entre equipes e áreas,
  desafios individuais com medalhas. Ranking ao vivo.
- **Painel do RH**: convites, criação de desafios, adesão e atividade **só em números agregados**, relatório
  mensal para exportar.
- **Opcional**: treinador. Uma assessoria parceira atende os funcionários pelo que o app já tem (professor ↔
  aluno, visão de turma). É um canal de venda nos dois sentidos: a assessoria leva o app à empresa e a empresa
  contrata a assessoria.

### 4.2 Duas formas de entregar a marca

| | A. Espaço da empresa no app SportOS Training | B. App próprio da empresa nas lojas |
|---|---|---|
| Como é | O funcionário baixa o SportOS Training, entra com o código (ou e-mail corporativo) e o app assume cores, logo e desafios da empresa | Um app com nome e ícone da empresa |
| Prazo por cliente | Minutos (cadastro no painel) | Semanas (build, revisão das lojas, manutenção a cada versão) |
| Regras das lojas | Sem obstáculo | A regra 4.2.6 da App Store rejeita apps feitos de um modelo, a menos que sejam enviados pelo dono do conteúdo: cada empresa precisa da própria conta de desenvolvedor, ou da distribuição privada do Apple Business Manager (confirmar no site da Apple). No Android há o equivalente em app privado |
| Custo para nós | Baixo | Alto (uma esteira de build por cliente) |

**Recomendação: vender A como padrão** e oferecer B só a clientes grandes, com taxa de implantação e manutenção.
A opção A entrega o que a empresa quer ver (a marca dela na tela do funcionário) sem o custo da B.

### 4.3 Regras de justiça e de privacidade (decidem se o produto é vendável)

- **Competição que inclui todo mundo.** Ranking só por km favorece quem já corre e desanima o resto. O padrão dos
  desafios deve ser **minutos ativos ou dias com atividade**, caminhada vale, e equipes são comparadas pela média
  por participante. Km fica como modalidade opcional.
- **O empregador não vê dado de saúde individual.** O RH vê adesão, totais e médias, e só para grupos de pelo
  menos 5 pessoas. O ranking com nomes é visível entre os participantes, e cada um escolhe aparecer com nome,
  apelido ou ficar fora do ranking. Frequência cardíaca, peso, sono, lesões e percurso nunca vão para a empresa.
- **Participar é opcional** e sair não tem consequência; o contrato com a empresa proíbe usar os dados para
  avaliar funcionário. Isso protege o funcionário, a empresa e a SportOS (LGPD: dado de saúde, consentimento
  livre é difícil de sustentar numa relação de trabalho se houver pressão).
- **Papéis na LGPD**: definir com um advogado quem é controlador (tendência: a SportOS, do dado do funcionário;
  a empresa recebe só o agregado). Atualizar política, `PRIVACY_VERSION` e o registro de operações.
- **Contra trapaça**: só atividades com origem confiável (gravadas no app ou vindas de relógio), limites de
  velocidade por modalidade, teto diário por pessoa e nada digitado à mão valendo para o ranking.

### 4.4 Modelo de negócio

Cobrança por funcionário habilitado por mês, com mínimo. Valores abaixo são **hipóteses para validar em piloto**,
não tabela fechada. Referência de mercado: benefícios como o Wellhub cobram por funcionário e incluem academias;
uma fonte de terceiros cita planos a partir de cerca de US$ 12 por funcionário por mês (não confirmado na página
oficial, e é outro tipo de produto, bem mais caro de entregar). Um programa só de app e desafios precisa custar
uma fração disso.

| Plano | Para quem | Preço (hipótese) | Inclui |
|---|---|---|---|
| **Equipe** | até 50 pessoas | R$ 349/mês fixo | Espaço da empresa (opção A), desafios, ranking, painel do RH |
| **Empresa** | 51 a 500 | R$ 6 por funcionário/mês (mínimo R$ 600) | Tudo do Equipe + equipes por área, relatório mensal, suporte |
| **Corporativo** | acima de 500 | R$ 3 a R$ 5 por funcionário/mês, por negociação | Tudo + integração com e-mail corporativo, gerente de conta |
| **App próprio** (opção B) | adicional | Implantação R$ 15 mil a R$ 30 mil + R$ 1.500/mês | App com nome e ícone da empresa |
| **Treinador** | adicional | Repasse à assessoria parceira (ex.: R$ 25 a R$ 40 por funcionário atendido) com comissão de 15% a 20% | Planilha e acompanhamento por professor |

Conta de exemplo (plano Empresa): 200 funcionários × R$ 6 = R$ 1.200/mês, R$ 14.400/ano. Dez clientes desse
porte pagam R$ 144 mil/ano. O custo de servidor por usuário é de centavos (Cloudflare); o custo real é venda,
implantação e suporte, por isso o mínimo mensal e a opção A como padrão.

Como isso se encaixa nas outras receitas (etapa 6 do roteiro, ainda por fazer): **atleta** (grátis e Pro),
**assessoria** (por aluno, com a marca dela) e **empresa** (por funcionário). São três públicos com o mesmo
produto por baixo; a empresa é a que tem o maior valor por contrato e a que menos depende de relógio.

Como começar a vender:
1. **Piloto gratuito de 60 dias** com 2 ou 3 empresas conhecidas (30 a 200 pessoas), em troca de depoimento e de
   deixar medir adesão. Meta: 30% dos convidados com pelo menos uma atividade por semana no segundo mês.
2. Material de venda: uma página, o protótipo das telas e o relatório do piloto.
3. Canais: assessorias que já atendem grupos de empresas, corretoras de benefícios, organizadores de corridas
   corporativas, e RH direto no LinkedIn.
4. Datas que vendem sozinhas: SIPAT, Outubro Rosa, Novembro Azul, corrida da empresa.

### 4.5 O que precisa ser desenvolvido

| # | Etapa | Tamanho |
|---|---|---|
| E1 | Servidor: organizações (`empresas`), membros, equipes, convite por código ou domínio de e-mail, marca da empresa (reaproveita `marcas`) | 2 sessões |
| E2 | Registro de atividades para desafio (data, modalidade, minutos, distância, origem), com consentimento próprio e regras contra trapaça | 1 a 2 sessões |
| E3 | Desafios e ranking (individual, equipes, meta coletiva) no servidor, com testes das regras de privacidade (grupo mínimo de 5) | 2 sessões |
| E4 | App: aba Turma vira "Empresa" para quem é membro (desafio em destaque, ranking, minha equipe), tema com a cor da empresa | 2 sessões |
| E5 | Painel web do RH: convites, desafios, números agregados, exportar relatório | 2 sessões |
| E6 | Política, contrato-modelo e registro de operações (com advogado) | fora do código |
| E7 | Opção B (app próprio): esteira de build por cliente | só com cliente pagante |

Pré-requisitos de produto: caminhada (C7) e a pergunta "Como você treina?" (C6). Android pesa muito aqui: numa
empresa, a maioria dos funcionários tem Android, então **o piloto com empresa grande depende do app Android**;
com iPhone só, o piloto precisa ser numa empresa pequena ou assumir que só parte do time participa.

## 5. Ciclismo

Hoje o app conhece corrida e musculação. Ciclismo mexe em cada camada:

| Camada | O que muda |
|---|---|
| Modelo (`Models.swift`) | `ActivityKind.cycling = "Ciclismo"`. Etapas com alvo por **velocidade (km/h)**, **potência (watts ou % do FTP)** ou **frequência cardíaca**, além de distância e tempo. No perfil: FTP e, se quiser, peso (já vem das medidas do corpo) |
| Relógio (WorkoutKit) | O app Exercício aceita treino personalizado de ciclismo ao ar livre e indoor, com alertas de velocidade, potência, cadência e FC. `WorkoutBuilder` ganha o ramo de ciclismo |
| Gravação pelo celular | `RunTracker` já aceita outro limite de velocidade (25 m/s) e parcial maior (5 km). A tela mostra km/h em vez de ritmo. Salva como `HKWorkoutActivityType.cycling` com `distanceCycling`. Suporte de guidão: tela sempre acesa e números maiores |
| Sensores | Depois: cadência e velocidade (Bluetooth CSC), medidor de potência e rolo de treino (FTMS) |
| App Saúde (leitura) | `distanceCycling`, `cyclingSpeed`, `cyclingPower`, `cyclingCadence`, `cyclingFunctionalThresholdPower`. Análise: velocidade média, potência normalizada quando houver, zonas de potência, subida |
| Editor e modelos | Modelos de pedal: giro leve, tiros de VO2 (5 × 4 min), sweet spot (3 × 12 min), longo de fim de semana, subidas |
| Planilha e servidor | Atividade "Ciclismo" na coluna Atividade; colunas de velocidade e potência; `atividade: "ciclismo"` no `TreinoDTO`, validação no `worker.js` |
| Claude | Manual do treinador com princípios de ciclismo (zonas por FTP, carga semanal em horas, sem saltos de volume), atalho "Montar meu plano de pedal" |
| Evolução | Recordes de pedal (maior distância, 20 km e 40 km mais rápidos, melhor potência de 20 min), meta semanal em horas, cartão de compartilhamento |

Etapas:

| # | Etapa | Tamanho |
|---|---|---|
| B1 | Modelo, editor, planilha e servidor aceitam ciclismo (alvo por velocidade e FC); aparece no calendário e nas telas | 2 sessões |
| B2 | Envio ao Apple Watch pelo WorkoutKit | 1 sessão |
| B3 | Gravação pelo celular para pedal (velocidade, tela de guidão) | 1 sessão |
| B4 | Leitura do app Saúde e análise de pedal; recordes e evolução | 2 sessões |
| B5 | Potência: FTP no perfil, alvo em % do FTP, zonas de potência | 1 a 2 sessões |
| B6 | Manual do treinador e atalhos do Claude para ciclismo | meia sessão |
| B7 | Sensores Bluetooth e rolo | depois |

Cuidado de escopo: triatlo e natação ficam fora. Ciclismo entra como segunda modalidade completa, não como
"corrida com outro nome": quem pedala pensa em km/h, horas e watts.

## 6. Layout das telas

Protótipo com as telas novas: https://claude.ai/artifact/T18ze7k7iDn9kdCQmh7nHm (privado até o Helbert compartilhar pelo menu Share). Segue a identidade
atual (azul-marinho `#1B2556`, lima `#C0F43F`, fonte arredondada). Estão desenhadas as telas 1 a 4, 7 a 10 e 12;
a 5 (pausado) já existe no app, e a 6 (tela bloqueada) e a 11 (cartão de pedal) ficam para quando as etapas C1 e
B1 começarem. Telas:

1. **Como você treina?** (chegada): três cartões grandes, "Apple Watch", "Só o celular", "Outro relógio"
   (abre a lista de marcas). Define os botões que a pessoa vê.
2. **Hoje, sem relógio**: o cartão do treino com o botão principal "Gravar com o iPhone" e, na barra, "Gravar
   corrida" para a corrida livre.
3. **Antes de começar**: nome do treino, resumo, sinal do GPS, botão "Começar", aviso de que salva no app Saúde.
4. **Gravando (treino guiado)**: tempo em destaque; distância, ritmo atual (verde na faixa, laranja fora) e
   ritmo médio; cartão da etapa com quanto falta, barra de progresso, faixa de ritmo e a próxima etapa; "Pausar".
5. **Pausado**: "Terminar" e "Retomar".
6. **Tela bloqueada** (C1): tempo, distância, etapa e botão de pausa.
7. **Conecte seu relógio**: lista de marcas com a situação de cada uma (lê treinos / recebe treinos / celular
   como guia) e o passo a passo.
8. **Empresa, aba do funcionário**: cabeçalho com logo e cor da empresa, desafio em destaque com progresso
   coletivo, minha posição, ranking de equipes.
9. **Desafio**: regras em uma linha, ranking (equipes e pessoas), minha contribuição, prêmio.
10. **Painel do RH (web)**: adesão, minutos ativos, desafios em andamento, convites; tudo agregado.
11. **Treino de pedal**: cartão com etapas por tempo e alvo em km/h ou watts.
12. **Gravando pedal**: velocidade grande, distância, tempo, subida; números legíveis no guidão.

## 7. Android

É a frente que mais amplia o alcance das outras três. Recomendação mantida: **app Android nativo (Kotlin e
Jetpack Compose)**, com o iPhone continuando nativo. O servidor, o conector do Claude e o painel já servem aos
dois. O que foi escrito sem depender do iPhone (`RecordingMath`, `PlanParser`, `TreinoDTO`, `WorkoutAnalysis` em
parte) é traduzido para Kotlin com os mesmos testes.

No Android: gravação pelo celular (serviço em primeiro plano com localização), Health Connect para ler e gravar
treinos (Zepp, Mi Fitness, Coros, Samsung Health e Garmin Connect escrevem nele), Huawei Health Kit para Huawei,
login com Google (o servidor já aceita) e notificações. Não há equivalente ao WorkoutKit: o envio de treino ao
relógio no Android acontece pelo servidor (seção 3).

Primeira versão Android enxuta: login, calendário, gravação pelo celular com treino guiado, feito × planejado,
empresa e desafios. Tamanho: 8 a 12 sessões, mais conta de desenvolvedor no Google Play (taxa única).

## 8. Ordem sugerida

| Onda | O que entra | Resultado |
|---|---|---|
| **1 (agora)** | Testar a gravação pelo iPhone em corrida real; C6, C2, C7; R1; R2 (papelada) | iPhone sem relógio redondo; outros relógios lendo pelo app Saúde; pedidos de API em andamento |
| **2** | C1, C4; E1 a E5 (empresas, opção A); piloto com empresa pequena | Produto de empresas vendável no iPhone |
| **3** | Android (primeira versão) | Alcance de verdade para empresas e para a base geral |
| **4** | B1 a B4 (ciclismo); R3 a R5 conforme as aprovações | Segunda modalidade; treinos chegando a Coros e Amazfit |
| **5** | B5 a B7, Huawei Health Kit, opção B para cliente grande, Garmin e Samsung | Acabamento |

A ordem que o Helbert pediu (celular, relógios, empresas, ciclismo) foi mantida. A diferença é o Android
puxado para antes do ciclismo, porque empresas dependem dele, e a papelada dos relógios começando já, porque as
aprovações demoram e não custam sessão de desenvolvimento.

## 9. Decisões que dependem do Helbert

1. **Android antes do ciclismo?** Recomendo que sim, pelo motivo acima.
2. **Ponte Intervals.icu** para Amazfit e Coros, ou esperar as parcerias diretas? Recomendo pedir as parcerias e,
   se em 30 dias não houver resposta, fazer a ponte.
3. **Empresas: opção A como padrão** e B só sob demanda? Recomendo que sim.
4. **Preços**: as hipóteses da seção 4.4 servem para o piloto?
5. **Nome do produto de empresas** (sem "Watch"?).
6. **Publicação na App Store**: a gravação pelo celular usa localização em segundo plano e áudio; a revisão da
   Apple pede justificativa no envio. Combinar com o Fábio no próximo build.

## Fontes

- Coros, API de parceiro: https://support.coros.com/hc/en-us/articles/53181766856724 (resumo da busca; a página
  não abriu direto) e relato de parceiro: https://www.tredict.com/blog/coros_training_sync
- Zepp/Amazfit com TrainingPeaks e Intervals.icu: https://os.zepp.com/news/train-smarter-with-trainingpeaks-and-intervalsicu
  e https://help.trainingpeaks.com/hc/en-us/articles/36978259417101-Amazfit-Zepp-Sync
- Intervals.icu, suporte a Zepp, Coros e Huawei: https://forum.intervals.icu/t/amazfit-zepp-support-available/107652 ,
  https://forum.intervals.icu/t/huawei-support-available/120529
- Huawei Health Kit: https://developer.huawei.com/consumer/en/doc/HMSCore-Guides/overview-0000001177423513
- Xiaomi, acesso de terceiros: https://www.mi.com/global/support/faq/details/KA-517372/
- Terra, envio de treino planejado: https://docs.tryterra.co/faq/help-topics/data-api-sdk/extra-features-scores-graphs-teams-nutrition-cgm/planned-workout-push-to-watch
- App Store, regra 4.2.6 (discussão): https://developer.apple.com/forums/thread/743316
- Wellhub, modelo de cobrança: https://support.gympass.com/hc/pt-pt/articles/34165282769299-Como-a-Wellhub-funciona-para-as-empresas
  e preços de terceiros: https://subger.com/pt/service/wellhub

## 10. Achados do primeiro teste real (13/11)

Teste do Helbert: corrida curta (sexta, 13/11, ~500 m) com o app Saúde, o Apple Watch (pelo Strava) e o PowerBeats
Pro ligados ao mesmo tempo. **Só anotação por enquanto — nada corrigido ainda.** Comparação com o Strava (que leu
o treino do Apple Watch):

| | SportOS Training (app) | Strava (Apple Watch) |
|---|---|---|
| Distância | 0,62 km | 0,48 km |
| Tempo | 3:11 | 2:59 (tempo de movimentação) |
| Ritmo médio mostrado | 5:07/km | 6:09/km |
| Ganho de elevação | 24 m | 0 m |
| Parcial do 1º km (parcial) | 511 m a 6:15/km, elevação "-1 m" | — |

### 1. Distância 29% maior que a real
Hipótese mais provável: o filtro de ruído do GPS em `RunTracker.accept` (`RecordingMath.swift`) deixa passar
deslocamento demais em baixa velocidade. `minStep` é fixo em 2 m e não cresce com `point.accuracy`; num trecho
urbano, erro horizontal de 10–15 m pode gerar "andada" de alguns metros a cada ponto, que se acumula. Também vale
conferir se o próprio comprimento do teste (500 m) é curto demais para a primeira leitura de GPS (que demora a
estabilizar) pesar proporcionalmente mais.
**Para a próxima sessão:** revisar `minStep`/`maxAccuracy`, considerar `minStep` proporcional à `accuracy` (ex.:
`max(2, accuracy * 0.5)`), e registrar testes de campo reais (não só sintéticos) comparando a rota ponto a ponto
com o Strava/Apple Watch do mesmo treino, se o Helbert conseguir exportar o GPX de um dos dois.

### 2. Tempo de movimento maior que o do Strava (3:11 vs 2:59)
O "tempo de movimentação" do Strava exclui paradas; o nosso `elapsed` não distingue — ou a pausa automática
(`AutoPause`, limiar de 10 s parado) não disparou a tempo num treino tão curto. Com `minStep` subindo (item 1), o
`AutoPause` também usa `RunTracker.distance`/`moveMeters`, então os dois problemas podem ter a mesma causa raiz.
**Para a próxima sessão:** decidir se o "tempo" mostrado no app deve ser tempo total (como hoje) ou tempo em
movimento (como o Strava), e documentar a escolha — hoje não está decidido, só herdado do código existente.

### 3. Ritmo mostrado mais rápido que o real
Consequência aritmética dos itens 1 e 2: distância inflada mais que o tempo inflado faz o ritmo (tempo/distância)
sair mais rápido que o real. Resolver 1 e 2 deve resolver este também; não é um terceiro bug independente.

### 4. Ganho de elevação de 24 m num teste de 500 m, contra 0 m do Strava
`RunTracker` usa `point.altitude`, que no `CLLocation` vem do GPS (não do barômetro), muito mais ruidoso.
`elevationGain` soma qualquer "degrau" de 3 m (`RecordingMath.swift`, bloco de `altitudeReference`), e isso é
pouco para filtrar ruído de altitude por GPS num trajeto plano.
**Para a próxima sessão:** usar `CMAltimeter.startRelativeAltitudeUpdates` (barométrico, bem mais estável) no
lugar da altitude do GPS, ou subir bastante o limiar de degrau e/ou médias de vários pontos antes de contar.

### 5. Parcial "511 m a 6:15/km, elevação -1 m" na análise
Elevação negativa num pedaço de parcial sugere um sinal trocado ou um corte de intervalo errado ao montar os
pedaços de 10 s/as parciais para a análise — fora do raciocínio dos itens 1 e 4 (esses são sobre o total do
treino; aqui é sobre como a análise fatia os pedaços). Investigar `WorkoutAnalysis` e como ele soma elevação por
trecho a partir das amostras de distância que `RunRecorder.distanceChunks()` grava.

### 6. Frequência cardíaca do Apple Watch não chegou ao app
O `HeartRateMonitor` (`HeartRateMonitor.swift`) só escuta o perfil Bluetooth padrão de FC (serviço `180D`) como
central — ou seja, só pega um sensor que **anuncia** FC por Bluetooth clássico (cinta, ou um relógio com
"transmitir FC" ligado). O Apple Watch não funciona assim: ele manda FC para o iPhone pelo HealthKit, não por
anúncio Bluetooth GATT para apps de terceiros. Por isso, mesmo com o Watch no pulso, nosso sensor "não achou
nada". Sobre o fone: confirmado pelo Helbert (13/11) que é o **Powerbeats Pro 2** (tem sensor de FC) e que a opção
"Sensor de frequência cardíaca" **estava ligada** no teste. Ou seja, o `HeartRateMonitor` procurou e não achou o
fone pelo perfil Bluetooth padrão (`180D`). Hipótese a pesquisar na próxima sessão (não verificada): no iPhone o
fone entrega a FC aos apps por uma sessão de treino do HealthKit no próprio iPhone, e só anuncia o perfil
Bluetooth padrão quando é posto à mão no modo de conexão com aparelhos de academia. Se for isso, a correção para
o fone e para o Apple Watch é a mesma: ler a FC pelo HealthKit durante a gravação.
**Para a próxima sessão:** para ler a FC do Apple Watch durante a gravação pelo iPhone, o caminho é o HealthKit
(ex.: `HKAnchoredObjectQuery`/observador de `heartRate` com entrega em segundo plano durante o treino), não o
`CoreBluetooth`. Isso é uma segunda fonte de FC, em paralelo ao `HeartRateMonitor` (que continua servindo a quem
tem cinta ou um relógio de outra marca transmitindo por Bluetooth). Precisa decidir prioridade entre as duas e
testar o atraso real do HealthKit (pode não ser "ao vivo").

### 7. Tela bloqueada sem nenhuma interface de acompanhamento
Esperado: é o item **C1** (Live Activity/Ilha Dinâmica), que a seção 2.2 já lista como não feito e que depende de
criar um novo alvo (extensão de widget) no Xcode antes de qualquer código. Não é bug novo — mas o teste mostrou
que, sem isso, o app fica sem nenhuma informação com a tela bloqueada (nem notificação, nem widget), o que é pior
do que o esperado: pelo menos uma notificação fixa simples (sem Live Activity) poderia aparecer enquanto o C1 não
sai. Considerar essa opção mais simples como ponte.

### Prioridade sugerida para a próxima sessão
1. Itens 1–3 (distância, tempo, ritmo): são a credibilidade do produto; resolver juntos.
2. Item 6 (FC do Watch via HealthKit): é o caminho mais comum de sensor que a maioria das pessoas já tem.
3. Item 4–5 (elevação): cosmético perto dos outros, mas rápido de ajustar junto do item 1.
4. Item 7: notificação simples como ponte, C1 completo fica para quando o alvo novo for criado no Xcode.

Nada disto foi corrigido ainda — só diagnosticado a partir do código e dos números do teste. Antes de prosseguir,
vale um segundo teste mais longo (uns 10 min) exportando o GPX do Strava/Apple Watch do mesmo trajeto, para
comparar ponto a ponto com a rota que o nosso app gravou.

## Situação

Atualizar ao fim de cada sessão.

- [x] Pesquisa das marcas (12/11)
- [x] Documento do plano (12/11)
- [x] Gravação pelo iPhone: corrida livre e treino guiado por voz, salvando no app Saúde (12/11, ramo
      `expansao-celular`; compila, 77 verificações de lógica passam; **falta testar em corrida real**)
- [x] Telas no protótipo (12/11): 9 telas em https://claude.ai/artifact/T18ze7k7iDn9kdCQmh7nHm
- [x] Política de privacidade (`worker.js`, `PRIVACY_VERSION` 2026-11-15.2, servidor v2.11.0): quadro "O que o app usa
      só no seu iPhone" (localização só durante a gravação, movimento, Bluetooth, áudio, app Saúde, câmera e fotos,
      Calendário, atualização em segundo plano). Notas para a revisão da Apple e rótulo de privacidade em
      `docs/app/loja/REVISAO-APPLE.md` (15/11)
- [x] C6 "Como você treina?" (chegada e Perfil), C2 pausa automática e contagem 3-2-1, C7 caminhada na gravação
      livre, R1 tela "Conecte seu relógio" e origem do treino no resumo (13/11; compila, 81 verificações passam;
      **sem teste no aparelho**; os caminhos de menu dos apps Coros, Zepp, Huawei Health e Mi Fitness precisam ser
      conferidos com quem tem o relógio; falta tratar treino duplicado, relógio + iPhone)
- [x] C4 frequência cardíaca por Bluetooth (cinta ou relógio transmitindo; vai para o app Saúde), C3 cadência ao
      vivo pelo sensor do iPhone, C8 em parte (opção de manter a tela acesa; mapa ao vivo não) (13/11; compila,
      85 verificações passam; **sem teste com sensor de verdade**)
- [x] Achados do teste de 13/11 (seção 10), pelo Opus em 14/11, detalhes em `docs/LOG-OPUS-2026-11-14.md`:
      distância pela velocidade do GPS, pedaços sem atravessar pausas, subida pelo barômetro, rota suavizada,
      sessão de treino do iPhone (FC do Powerbeats Pro 2), FC do Apple Watch pelo app Saúde, aviso na tela
      bloqueada como ponte (compila, 99 verificações passam; **falta corrida real**)
- [ ] C1 tela bloqueada (Live Activity): precisa de um alvo novo no projeto, criado no Xcode (File → New → Target →
      Widget Extension, com "Include Live Activity"); depois disso o código é uma sessão
- [ ] C5, mapa ao vivo, R2 a R6, E1 a E7, B1 a B7 e Android: não começados
