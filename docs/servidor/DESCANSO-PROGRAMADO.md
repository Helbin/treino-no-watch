# Servidor: descanso programado (`activity: "REST"`)

Pedido para quem mexe no servidor do SportOS (`webyorke/sportos-saas`, `packages/api` e `packages/web`).
Os apps (iOS nativo e Flutter) já estão prontos, nos ramos `feat/descanso-programado` dos dois repositórios.

## Por quê

Hoje o app mostra "Dia de descanso" em todo dia sem treino. O aluno não sabe se o professor programou a folga
ou se esqueceu de mandar o plano. Agora o professor (ou o próprio atleta, ou o Claude) marca o dia como
**Descanso**, que é um item do calendário como um treino. Dia vazio passa a aparecer como "Sem treino programado"
para o aluno e "Sem plano" para o professor.

## O que os apps mandam

Um treino comum do contrato (`contracts/api.md`, seção 3), com:

```json
{ "name": "Descanso", "date": "2026-11-23", "activity": "REST", "notes": "Alongar 15 min", "steps": [] }
```

- `activity: "REST"`; `steps` vazio (ou ausente); `time` e `location` normalmente ausentes; `notes` opcional.
- Vem por `POST /me/training/sync` (calendário do próprio atleta) e pelas rotas do professor que gravam no
  calendário do aluno (criar, editar, duplicar, enviar/agendar).
- O app **não** manda situação (`statuses`) para descanso: ele não tem "Feito", "No relógio" nem "Pulado".

### Como os apps lidam com o servidor de hoje

O servidor recusa com `ACTIVITY_INVALID` (e `RUN_NEEDS_WORK_STEP` não se aplica, mas a recusa vem antes).
- No calendário do próprio atleta: o app deixa o descanso só no aparelho, sem mensagem de erro, e reenvia a
  cada sincronização. **Quando o servidor passar a aceitar, sobe sozinho**, sem atualizar o app.
- No calendário do aluno (professor): o editor mostra "o servidor ainda não aceita descanso programado no
  calendário de outra pessoa".

## O que mudar no servidor

### 1. Banco (migração nova; não editar a `109_training`, que já rodou)

`athlete_workouts.activity` é `ENUM('RUN','STRENGTH')`. Nova migração (próximo número livre, hoje depois da
`124`) com `ENUM('RUN','STRENGTH','REST')`, e o `down` voltando ao ENUM antigo (apagando ou convertendo antes as
linhas `REST`). `athlete_activities.activity` **não muda**: descanso nunca é atividade feita.

### 2. Validação (`modules/training/workout.go`)

- Constante `ActivityRest = "REST"` ao lado de `ActivityRun`/`ActivityStrength`.
- `validateWorkout`: aceitar `REST`. Para `REST`, recusar etapas (ex.: código novo `REST_HAS_STEPS`) ou
  simplesmente descartá-las; `location` deve ficar vazio. A regra `RUN_NEEDS_WORK_STEP` continua só para `RUN`.
- Mensagens novas em `messages.go` (pt-BR e en), inclusive `ACTIVITY_INVALID` passando a citar REST.

### 3. Contas que não podem contar o descanso como treino

Tudo que conta "treinos planejados", aderência, volume ou "não registrado" deve **ignorar `REST`**. Pontos que
achei (conferir se há outros):
- `modules/training/library.go` `plannedKmOf` e `goaltext.go` (já tratam só `RUN`, ok; conferir o texto da meta
  para REST).
- Visão geral do professor (resumo da semana do aluno, "x de y treinos feitos"): não contar `REST` em `y`.
- Situação calculada pelo servidor para o professor (ex.: `NOT_RECORDED` de treino passado sem registro):
  descanso não pode virar "não registrado".
- Casamento atividade feita × treino planejado (`workout_id` em `athlete_activities`, `detail.go`): nunca casar
  com `REST`.
- Avisos ao aluno quando o professor muda o plano: funcionam igual (é útil avisar "seu professor marcou
  descanso na quinta").

### 4. Conector do Claude (`modules/mcp`)

- `tools.go`: incluir `"REST"` no `enum` de `activity` (linha ~30) e aliases `DESCANSO`, `FOLGA`, `REST` → `REST`
  no mapa `aliases`.
- Texto do treino (`tools.go` ~291, onde escolhe `t("run")`/`t("strength")`): rótulo "descanso".
- `checkProgression` (~565): ignorar `REST` (hoje um `activity` vazio vira RUN).
- `texts.go`:
  - `mcp.param.w.activity`: "RUN (corrida, padrão), STRENGTH (musculação) ou REST (descanso programado, sem
    etapas)".
  - Manual do treinador (`coachManual`): ao montar uma semana, **mandar os dias de folga como `REST`**, para o
    atleta não confundir folga com plano faltando. Descanso ativo vai em `notes` ("alongar 15 min").
- `view_calendar`/`view_workout`: mostrar o descanso como "Descanso" (sem etapas, sem km).

### 5. Painel web (`packages/web`)

- `components/training/WorkoutEditor.tsx`: terceira opção "Descanso" (esconde etapas e local; só observação).
- `lib/trainingPlan.ts`, `services/trainingService.ts`, `services/trainingPublicService.ts`: aceitar `REST`.
- Calendário/semana: item "Descanso" com ícone de cama, cor neutra; dia sem nada como "Sem plano".
- Traduções em `i18n/training.*.ts` (pt-BR, en, es).

### 6. Documentação e testes

- `docs/specs/sportos-training/contracts/api.md` (tabela da linha ~109): `descanso` → `REST`.
- Testes: aceitar REST sem etapas; recusar REST com etapas (se for a escolha); REST fora das contas de aderência;
  alias `DESCANSO` no MCP.

## Ordem sugerida

1. Migração + validação + contas (itens 1 a 3) e publicar a API. Os apps passam a sincronizar o descanso sem
   nenhuma atualização.
2. Claude (item 4) e painel web (item 5).

## Como conferir

- Um descanso criado no app antes da mudança aparece no servidor depois da próxima sincronização do app.
- `POST /me/training/sync` com o JSON acima volta sem `rejected`.
- O professor marca descanso no calendário do aluno (app ou painel) e o aluno vê "Dia de descanso" com
  "Prescrito por …" na aba Hoje.
- A visão do professor não conta o descanso como treino nem como "não registrado".
