# Backlog do SportOS Training

Ideias aprovadas em princípio, mas fora do roteiro atual. Cada item diz por que ficou para depois e o que
precisa acontecer antes. As etapas em andamento ficam no [ROTEIRO.md](ROTEIRO.md).

## Em espera

> Celular sem relógio, outros relógios (Coros, Amazfit, Huawei, Xiaomi), empresas, ciclismo e Android têm plano
> próprio em [PLANO-EXPANSAO.md](PLANO-EXPANSAO.md) (12/11/2026).

### Planos prontos vendidos por treinadores (10/11/2026)
Treinadores publicam planos (ex.: "10 km em 8 semanas") e atletas compram dentro do app.
- **Por que espera:** só faz sentido com base de usuários; exige vitrine, pagamento com repasse ao treinador e
  curadoria.
- **Antes:** monetização básica no ar (etapa 6) e assessorias usando a visão de turma.

### Musculação com séries e cargas (10/11/2026)
Hoje o treino de força é nome e observações. A ideia é registrar exercícios, séries, repetições e cargas, com
histórico e progressão.
- **Por que espera:** é um produto inteiro (catálogo de exercícios, registro durante o treino, relógio);
  o foco agora é corrida e assessorias.
- **Antes:** decidir se o registro acontece no iPhone, no relógio ou nos dois.

### Outros relógios além do Apple Watch (10/11/2026)
A maioria dos corredores de assessoria usa Garmin. Caminhos levantados em 10/11/2026 (conferir de novo antes de
começar, porque os programas mudam):
- **Garmin:** a Training API do Garmin Connect Developer Program publica treinos estruturados no calendário do
  Garmin Connect, que sincroniza com o relógio. É só para empresas e passa por aprovação. A cobertura de
  outubro de 2026 descreve um nível inicial gratuito até 1.000 usuários e um nível pago acima disso; confirmar
  valores no portal da Garmin.
- **COROS:** existe uma Training API usada por plataformas parceiras; acesso por solicitação.
- **Suunto e Polar:** envio de treinos parece restrito a parceiros (ex.: TrainingPeaks); a API pública da Polar
  é de leitura.
- **O que muda no app:** o servidor passa a enviar os treinos (hoje é o iPhone, pelo WorkoutKit) e a receber o
  treino feito pela API de atividades de cada marca, no lugar do app Saúde. Com isso o aluno nem precisa de
  iPhone, o que abre caminho para Android.
- **Antes:** conta de desenvolvedor empresarial na Garmin (a SportOS tem CNPJ) e definição de prioridade
  frente à visão de turma.

### Plano montado por IA dentro do app (10/11/2026)
Gerar o plano com IA sem a pessoa precisar ter conta no Claude.
- **Por que espera:** o custo de uso da IA ficaria com o app. O conector atual não tem esse custo: cada pessoa
  usa a própria conta do Claude.
- **Antes:** receita recorrente que cubra o custo por usuário.

### Divisão grátis × Pro da prontidão (12/11/2026)
Decidir o que da prontidão (sono, sugestões de alívio, registro, `ver_prontidao`) é grátis e o que entra no Pro.
- **Por que espera:** o Helbert quer desenvolver tudo primeiro e pensar na divisão depois.
- **Ponto de partida:** leitura do sono grátis; sugestões e registro como candidatos ao Pro.
- **Antes:** fases 3 a 6 do [PLANO-PRONTIDAO.md](PLANO-PRONTIDAO.md) e a etapa 6 (monetização) do roteiro.
