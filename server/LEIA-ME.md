# Servidor do Treino no Watch (v2.2)

Cloudflare Worker + banco D1, no plano gratuito (100 mil requisições/dia, 5 GB de banco). Sem cartão, sem senha guardada em lugar nenhum.

- Endereço: https://treino-no-watch.helbert-kreitlow.workers.dev
- Painel web: https://treino-no-watch.helbert-kreitlow.workers.dev/painel
- Banco D1: `treino-no-watch` (binding `DB`). As tabelas são criadas sozinhas na primeira requisição.

## O que ele faz
- **Contas**: login com Apple no app (o servidor confere o token nas chaves públicas da Apple, só aceita o bundle id do app). Google opcional (ver abaixo). No painel, quem usa Apple entra com um código de 8 letras gerado no app (Ajustes → Conta → Entrar no painel web), válido por 10 minutos e uma vez.
- **Calendário na nuvem**: o app sincroniza sozinho (`POST /api/sync`).
- **Professor ↔ aluno**: convite de aluno ou de professor (código de 8 letras, 7 dias, uso único). O professor vê o calendário do aluno com a situação e o que foi feito, e cria/edita/apaga treinos dele (app ou painel). Chega ao relógio do aluno na próxima sincronização do app dele.
- **Amigos**: trocam treinos pela caixa de entrada (o app de quem recebe pede confirmação).
- **Conector do Claude com login (OAuth 2.1)**: todo mundo usa o mesmo endereço `https://treino-no-watch.helbert-kreitlow.workers.dev/mcp`. O Claude se registra sozinho (registro dinâmico), abre a tela de login (Google ou código do app) e pede permissão; PKCE obrigatório; token de acesso de 1 h e de renovação de 60 dias (rotativo). Revogar no painel: Conta → Conexões do Claude. O endereço pessoal antigo (`/mcp/mcp_…`) continua funcionando.
- **Ferramentas do conector**: `enviar_treinos` (só adiciona; para você ou para um aluno pelo nome), `alterar_treino` e `apagar_treinos` (mexem em treinos existentes pelo id, gravam direto e geram aviso), `ver_calendario` (mostra os ids), `ver_perfil`, `atualizar_perfil`, `ver_historico`, `listar_alunos`, `listar_envios`, `criar_link_compartilhamento`. O `initialize` manda o "manual do treinador" (perfil e histórico antes de planejar, 80/20, +10%/semana, semana leve, formato do app, pedir confirmação, aviso de que não substitui profissional).
- **Perfil de atleta** (`/api/usuarios/:uid/perfil`): objetivo, prova e data, disponibilidade, nível, volume, ritmos, restrições. O atleta e os professores dele editam.
- **Consentimento do app Saúde**: duas chaves por atleta — "professores" (inclui o Claude deles) e "meu Claude". Sem nenhuma, o servidor não guarda situação "Feito/Não registrado", resumo do que foi feito nem histórico; desligar tudo apaga esses dados na hora. Mesmo guardados, só aparecem para quem foi autorizado.
- **Avisos**: quando o professor cria, altera ou apaga treino, ou muda o perfil do aluno (app, painel ou Claude), o aluno recebe um aviso no app.
- **Páginas**: `/` (início), `/claude` (como conectar, pedidos de exemplo e texto modelo para usar sem conector), `/privacidade`.
- **Links públicos** de treino: `/t/<id>` (página), `.json`, `.csv`. Convites: `/c/<código>`.
- Apagar a conta (app ou painel) remove tudo do servidor.

## Republicar depois de mudar o código
1. `cd server && npm ci` (uma vez) e `npm test` (sobe o Worker localmente e roda os testes).
2. **Pelo GitHub (recomendado):** push na `main` com mudança em `server/` → `.github/workflows/servidor.yml` roda os testes e publica. Precisa dos segredos `CLOUDFLARE_API_TOKEN` e `CLOUDFLARE_ACCOUNT_ID` no repositório.
3. **Pela linha de comando:** `npx wrangler login` e `npm run deploy`. Usa o `wrangler.toml`: variáveis, banco e Cron Trigger.
4. **Pelo painel da Cloudflare (antigo):** `node build.mjs`, depois Workers & Pages → treino-no-watch → Edit code → colar `dist/worker.js` → Deploy. Neste caminho é preciso copiar as variáveis do `wrangler.toml` em Settings → Variables e criar o Cron Trigger diário (`0 6 * * *`) em Settings → Triggers. Sem o Cron, a limpeza roda na 1ª requisição do dia.

## Login com Google (ligado)
- Projeto no Google Cloud: **Treino no Watch** (`treino-no-watch`), Google Auth Platform, público **Externo**.
- Cliente OAuth "Treino no Watch (servidor)", tipo Aplicativo da Web. Client ID (público, não é segredo) na variável `GOOGLE_CLIENT_ID` do Worker.
  - Origem JavaScript autorizada: `https://treino-no-watch.helbert-kreitlow.workers.dev` (painel).
  - URI de redirecionamento: `https://treino-no-watch.helbert-kreitlow.workers.dev/auth/google/retorno` (login do app, modo redirect, sem pop-up).
  - A chave secreta do cliente não é usada (o servidor só valida o token de identidade).
- Branding preenchido (página inicial `/`, política `/privacidade`, domínio `helbert-kreitlow.workers.dev`, sem logotipo para não exigir verificação). Usuário de teste: helbert.kreitlow@gmail.com.
- Enquanto estiver em "Testando", só entram usuários de teste (até 100). Para abrir a qualquer conta Google: Público-alvo → Publicar app → Confirmar. Escopos usados (openid, e-mail, perfil) não exigem verificação do Google.

## Testes
`npm test` em `server/`: gera `dist/worker.js`, sobe `wrangler dev` com banco D1 temporário e `TEST_MODE=1` (só em localhost, nunca em produção) e roda `test/servidor.test.mjs` com 15 cenários:
- CSP com nonce;
- política de privacidade;
- conta nova sem endereço pessoal do conector;
- histórico de consentimentos, idade e exportação;
- lesões ocultas para professor e para o Claude dele sem consentimento;
- links públicos (listar e apagar);
- limites de tamanho e de quantidade;
- endereço pessoal com validade e desligamento;
- observações marcadas como dado para o Claude;
- aviso de phishing no OAuth;
- nonce obrigatório no login Google (com tokens assinados por uma chave de teste);
- retenção (`/auth/teste/limpeza`);
- exclusão completa da conta.

## Visão geral dos alunos (professor)
`GET /api/alunos/resumo`: uma linha por aluno com a semana (treinos e km planejados, feitos até hoje, km corridos), quantos treinos há na próxima semana e alertas como códigos (`sem_treinos_semana`, `sem_plano_proxima_semana`, `nao_registrados` com `n`, `salto_volume` com `pct` quando o plano da semana passa de +10% sobre a média planejada das 4 anteriores). O que vem do app Saúde (feitos, não registrados, km corridos) só aparece de quem autorizou professores; sem isso, vem `null`. Cada acesso entra na atividade do aluno. Usada pelo painel (aba Alunos), pelo app (aba Pessoas) e pelo Claude do professor (`listar_alunos`).

## LGPD e segurança (v2.2.0)
- **Dados de saúde** = o que vem do app Saúde + lesões e restrições do perfil (`PERFIL_SAUDE`). Os dois seguem o mesmo consentimento (`canSeeHealth`). Quem não pode ver também não altera.
- **Consentimentos com prova**: cada escolha e a declaração de idade vão para `consentimentos_log`, com `PRIVACY_VERSION` e a origem (app ou painel).
- **Atividade** (`auditoria`): logins, consentimentos, conexões, conector, exportações e acessos de professores e do Claude. A pessoa vê em `GET /api/eu/atividade` (app: Ajustes → Conta → Atividade da conta).
- **Exportação**: `GET /api/eu/exportar` devolve tudo da conta em JSON.
- **Retenção**: `cleanup()` com os prazos de `RETENCAO`, os mesmos mostrados na política.
- **Links públicos**: `GET /api/links` e `DELETE /api/links/:id`.
- **Endereço pessoal antigo do conector** (`/mcp/<token>`): os existentes valem até `LEGACY_MCP_CUTOFF` (31/01/2027). Contas novas começam sem ele. Um novo vale 90 dias. `DELETE /api/eu/mcp` desliga.
- **Variáveis novas**: `CONTROLADOR`, `CONTROLADOR_CNPJ`, `CONTROLADOR_ENDERECO`, `RESPONSAVEIS`, `CONTATO_PRIVACIDADE` e `CONTATO_TELEFONES` (política e rodapé; padrão SportOS). `APPLE_AUDIENCES` agora aceita `com.treinonowatch.app` (TestFlight do Fábio) e o bundle antigo.
- **CSP** com nonce por resposta: todo `<script>` do HTML recebe o nonce automaticamente em `html()`. Não use `onclick=` nem outros atributos de evento, porque são bloqueados.
- Documentos: `docs/lgpd/` (registro de operações, plano de incidentes, RIPD) e `docs/seguranca/`.
