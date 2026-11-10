# Relatório de Impacto à Proteção de Dados (RIPD), rascunho

Rascunho técnico de 10/11/2026 para ser revisado por quem responde juridicamente pelo app. A ANPD pode pedir o RIPD quando há dado sensível (art. 38). Aqui há dois tipos: dados do app Saúde e lesões no perfil.

## 1. Descrição do tratamento
Um app de iPhone monta o calendário de treinos e o envia ao Apple Watch. Com conta, o calendário fica num servidor na Cloudflare e pode ser visto e editado por professores. O Claude (Anthropic) pode ser conectado pelo próprio usuário. Os dados de saúde vêm do app Saúde (somente leitura) e do perfil (lesões). As operações estão no [registro de operações](registro-de-operacoes.md).

## 2. Necessidade e proporcionalidade
- **Minimização:**
  - O servidor só recebe dados do Saúde com consentimento, e só um resumo: km, duração, ritmo, FC média e situação. Nada de série de batimentos, GPS ou sono.
  - O app funciona por inteiro sem conta.
- **Finalidade:** os dados de saúde servem só para mostrar o que foi feito ao próprio atleta e a quem ele autorizar. Não há publicidade, venda nem rastreamento.
- **Retenção:** há prazos para cada dado, com limpeza automática diária (`cleanup` no Worker). Revogar o consentimento apaga os dados do Saúde na hora.

## 3. Riscos e medidas

| Risco | Prob. | Impacto | Medidas existentes | Risco residual |
|---|---|---|---|---|
| Professor vê dado de saúde sem o aluno querer | baixa | alto | consentimento separado (professores / Claude) e conferido no servidor; lesões ocultas sem consentimento; registro de acesso visível ao aluno | baixo |
| Vazamento do banco | baixa | alto | tokens e sessões só em hash; acesso à Cloudflare restrito; dados mínimos | médio (dados de saúde em texto no D1) |
| Sessão roubada no iPhone | baixa | médio | Keychain `ThisDeviceOnly`; sem endereço alternativo de servidor em produção | baixo |
| Phishing pelo conector OAuth | média | alto | aviso quando o destino não é claude.ai/claude.com; PKCE; revogação no painel | baixo |
| Instruções maliciosas em notas de treino lidas pelo Claude | média | médio | notas marcadas como dado; manual do Claude manda ignorar e confirmar antes de alterar | médio |
| Endereço pessoal antigo do conector vazado | média | alto | desligado em contas novas; validade de 90 dias; corte geral em 31/01/2027 | baixo |
| Menor de idade sem autorização | média | alto | declaração de idade obrigatória com registro | médio (autodeclaração) |
| Transferência internacional | certa | médio | só operadores necessários; consentimento para dados de saúde ao Claude | baixo |

## 4. Pendências para fechar o RIPD
1. ~~Confirmar o controlador~~: SportOS (CNPJ 51.490.729/0001-24). Falta só um e-mail da SportOS para o canal do titular (`CONTATO_PRIVACIDADE`).
2. Avaliar a criptografia, em nível de aplicação, dos campos de saúde no D1 (`realizado`, `historico`, `perfis.restricoes`). A chave ficaria em segredo do Worker.
3. Revisão jurídica da política e deste relatório.
