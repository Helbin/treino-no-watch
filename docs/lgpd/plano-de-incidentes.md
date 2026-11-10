# Plano de resposta a incidentes de segurança (LGPD, art. 48)

Para quando houver suspeita de acesso indevido, vazamento ou perda de dados. A regra é **conter primeiro e comunicar no prazo**.

## 1. Conter (na primeira hora)
- **Derrubar todas as sessões e conexões do Claude.** No painel da Cloudflare: D1 → `treino-no-watch` → Console:
  ```sql
  DELETE FROM sessoes;
  DELETE FROM oauth_tokens;
  DELETE FROM oauth_codigos;
  UPDATE usuarios SET mcp_expira_em = 0;  -- desliga os endereços pessoais antigos do conector
  ```
  Todo mundo precisa entrar de novo no app, e o Claude precisa ser reconectado.
- **Código comprometido:** voltar o Worker para a versão anterior (Workers → treino-no-watch → Deployments → Rollback).
- **Chave ou token vazado** (Cloudflare, App Store Connect, Google): revogar no console de origem e criar outro.
- **Preservar evidências:** exportar a tabela `auditoria` e os logs do Worker antes de mexer em mais nada.

## 2. Avaliar (em até 24 h)
- Quais dados foram atingidos? Atenção maior a dados de saúde (app Saúde, lesões), que são dados sensíveis.
- Quantas pessoas, e quais (a tabela `auditoria` mostra quem acessou o quê)?
- Há **risco ou dano relevante** aos titulares? Dado sensível, volume grande ou possibilidade de uso indevido indicam que sim.

## 3. Comunicar (se houver risco ou dano relevante)
- **ANPD:** pelo formulário em gov.br/anpd, em até **3 dias úteis** do conhecimento do incidente (Resolução CD/ANPD nº 15/2024). Informar:
  - a natureza dos dados;
  - os titulares afetados;
  - as medidas de segurança que existiam;
  - os riscos;
  - as medidas tomadas;
  - se houve atraso, o motivo.
- **Titulares:** no mesmo prazo, em linguagem simples, por e-mail e por um aviso no app (tabela `avisos`, que aparece no cartão da aba Hoje).
- Registrar tudo (o que aconteceu, as decisões e as datas) em `docs/lgpd/incidentes/AAAA-MM-DD.md`.

## 4. Depois
- Corrigir a causa e criar um teste em `server/test/` que reproduza o problema.
- Revisar este plano e o [registro de operações](registro-de-operacoes.md).

**Responsáveis:** SportOS (controladora), representada por Helbert Kreitlow e Fábio Vasconcelos. Telefones: +55 27 99935-0312 · +55 27 99778-3189.
