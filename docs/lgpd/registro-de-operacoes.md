# Registro das operações de tratamento (LGPD, art. 37)

Versão de 12/11/2026. É mantido junto com o código: se uma mudança no app ou no servidor criar um dado novo, uma finalidade nova ou um destinatário novo, atualize esta tabela, a política (`server/src/worker.js` → `privacyPage`) e a `PRIVACY_VERSION`.

**Controlador:** SportOS, CNPJ 51.490.729/0001-24, Serra – ES ([dados cadastrais](../empresa/dados-cadastrais.md)). Responsáveis: Helbert Kreitlow e Fábio Vasconcelos. Canal do titular: e-mail e telefones das variáveis `CONTATO_PRIVACIDADE` e `CONTATO_TELEFONES` do Worker.
**Operadores:** Cloudflare (Workers e D1: hospedagem e banco), Google (login, opcional) e Apple (login e distribuição do app).
**Terceiro escolhido pelo titular:** Anthropic (Claude), só quando a própria pessoa (ou o professor dela) conecta o conector.

| # | Operação | Dados | Titulares | Finalidade | Base legal | Onde fica | Quem acessa | Retenção |
|---|---|---|---|---|---|---|---|---|
| 1 | Conta | identificador Apple/Google, nome, e-mail | usuários | criar e manter a conta, login | execução de contrato (art. 7º, V) | D1 `usuarios`, `sessoes` (hash) | o titular | enquanto a conta existir |
| 2 | Calendário | treinos (nome, data, etapas, ritmos, observações) | usuários | guardar e sincronizar o plano | execução de contrato | D1 `treinos` | titular, professores, Claude conectado | enquanto a conta existir; apagados: 90 dias |
| 3 | Perfil de atleta (geral) | objetivo, prova, disponibilidade, nível, volume, ritmos, observações | usuários | montar planos | execução de contrato | D1 `perfis` | titular, professores, Claude | enquanto a conta existir |
| 4 | **Dado de saúde: lesões e restrições** | texto livre do perfil | usuários | adaptar o plano | **consentimento específico (art. 11, I)** | D1 `perfis` (campo `restricoes`) | titular; professores e Claude só com consentimento | enquanto a conta existir |
| 5 | **Dado de saúde: app Saúde** | situação "Feito/Não registrado", resumo (km, duração, ritmo, FC média), histórico semanal | usuários | mostrar o que foi feito a professores/Claude | **consentimento específico (art. 11, I)** | D1 `treinos.situacao/realizado`, `historico` | só quem foi autorizado | até revogar (apaga na hora) |
| 5b | **Dado de saúde: medidas do corpo** | idade, sexo, altura, peso, percentual de gordura, massa magra (texto calculado pelo app) | usuários que ligam "Incluir no perfil de atleta" | dosar a carga do plano | **consentimento específico (art. 11, I)**: opção própria no perfil, desligada por padrão, além do consentimento do app Saúde | D1 `perfis` (campo `corpo_saude`) | titular; professores e Claude só com consentimento | até desligar a opção ou revogar o consentimento (apaga na hora) |
| 6 | Consentimentos | escolhas, versão do texto, origem, data | usuários | provar o consentimento (art. 8º, §2º) | cumprimento de obrigação legal (art. 7º, II) | D1 `consentimentos`, `consentimentos_log` | titular | enquanto a conta existir |
| 7 | Declaração de idade | data da declaração | usuários | art. 14 | obrigação legal | D1 `usuarios.maioridade_em`, `consentimentos_log` | titular | enquanto a conta existir |
| 8 | Conexões | professor↔aluno, amizades, convites | usuários | o serviço | execução de contrato | D1 `vinculos`, `amizades`, `codigos` | as duas pontas | enquanto existir; códigos: até 1 dia após vencer |
| 9 | Envios e avisos | treinos enviados, textos de aviso | usuários | o serviço | execução de contrato | D1 `envios`, `avisos` | destinatário | envios: 30 dias após recebidos (90 se não); avisos: 30/180 dias |
| 10 | Links públicos | treinos escolhidos pelo titular | usuários | compartilhar | execução de contrato | D1 `links` | qualquer um com o endereço | até o titular apagar |
| 11 | Conector do Claude | clientes OAuth, tokens (hash) | usuários | dar acesso ao Claude escolhido | execução de contrato | D1 `oauth_*` | o titular e o cliente autorizado | tokens: 1 h / 60 dias; clientes sem uso: 30 dias |
| 12 | Registro de atividade | quem fez o quê nos dados de quem, quando | usuários | segurança e transparência (art. 18, VII) | legítimo interesse (art. 7º, IX) | D1 `auditoria` | titular | 365 dias |
| 13 | Limite de tentativas | endereço IP ou id, contagem | qualquer visitante | evitar abuso | legítimo interesse | D1 `tentativas` | ninguém (automático) | 1 dia |

**Transferência internacional (art. 33):** Cloudflare, Google, Apple e Anthropic tratam dados fora do Brasil. A base é a execução do contrato (art. 33, IX) e, para dados de saúde, o consentimento específico (art. 33, VIII).

**No iPhone (fora do servidor):** o calendário local, a leitura do app Saúde (HealthKit, só leitura) e a sessão (Keychain, `ThisDeviceOnly`). Nada disso sai do aparelho sem conta, e os dados de saúde só saem com consentimento.
