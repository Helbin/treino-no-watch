# Servidor do Treino no Watch (v2)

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
1. `node build.mjs` (gera `dist/worker.js` com o painel embutido).
2. Opção A, pelo painel da Cloudflare: Workers & Pages → treino-no-watch → Edit code → selecionar tudo → colar o conteúdo de `dist/worker.js` → Deploy.
3. Opção B, pela linha de comando: preencha `database_id` em `wrangler.toml` (`0b88b77e-bc8f-4c4f-b5c0-bd01bff38b39`) e rode `npx wrangler login` e `npx wrangler deploy`.

## Login com Google (ligado)
- Projeto no Google Cloud: **Treino no Watch** (`treino-no-watch`), Google Auth Platform, público **Externo**.
- Cliente OAuth "Treino no Watch (servidor)", tipo Aplicativo da Web. Client ID (público, não é segredo) na variável `GOOGLE_CLIENT_ID` do Worker.
  - Origem JavaScript autorizada: `https://treino-no-watch.helbert-kreitlow.workers.dev` (painel).
  - URI de redirecionamento: `https://treino-no-watch.helbert-kreitlow.workers.dev/auth/google/retorno` (login do app, modo redirect, sem pop-up).
  - A chave secreta do cliente não é usada (o servidor só valida o token de identidade).
- Branding preenchido (página inicial `/`, política `/privacidade`, domínio `helbert-kreitlow.workers.dev`, sem logotipo para não exigir verificação). Usuário de teste: helbert.kreitlow@gmail.com.
- Enquanto estiver em "Testando", só entram usuários de teste (até 100). Para abrir a qualquer conta Google: Público-alvo → Publicar app → Confirmar. Escopos usados (openid, e-mail, perfil) não exigem verificação do Google.

## Testes
`src/` é testado localmente com `wrangler dev` (104 verificações em dois roteiros) (modo de teste só funciona em localhost com `TEST_MODE=1`, que nunca vai para produção): login Apple/Google com tokens assinados (inclusive rejeição de token de outro app, expirado e forjado), sync, convites, permissões professor/aluno/amigo, caixa de entrada, MCP, links, código do painel, CSRF, exclusão de conta, fluxo OAuth completo (descoberta, registro, login, permissão, PKCE, troca e rotação de tokens, revogação), consentimento do Saúde, perfil, histórico e avisos.
