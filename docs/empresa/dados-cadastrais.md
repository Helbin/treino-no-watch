# Dados cadastrais

Todo o lado burocrático do Treino no Watch aponta para a **SportOS**: política de privacidade, rodapé do site, App Store Connect e contratos.

| Campo | Valor |
|---|---|
| Razão / nome | SportOS |
| CNPJ | 51.490.729/0001-24 |
| Endereço | Av. Eldes Scherrer Souza, 2162, Cond. Complexo Montserrat, Sala 615 — Colina de Laranjeiras, Serra – ES, CEP 29167-080 |
| Telefones | +55 27 99935-0312 · +55 27 99778-3189 |
| Responsáveis | Helbert Kreitlow · Fábio Vasconcelos |
| E-mail do canal do titular (LGPD) | helbert.kreitlow@gmail.com (provisório: trocar por um e-mail da SportOS) |

## Onde esses dados aparecem
- **Servidor**: variáveis em `server/wrangler.toml` (`CONTROLADOR`, `CONTROLADOR_CNPJ`, `CONTROLADOR_ENDERECO`, `RESPONSAVEIS`, `CONTATO_PRIVACIDADE`, `CONTATO_TELEFONES`). Os mesmos valores são o padrão em `privacyContact()` (`server/src/worker.js`). Aparecem em `/privacidade` e no rodapé de `/`.
- **LGPD**: [registro de operações](../lgpd/registro-de-operacoes.md), [plano de incidentes](../lgpd/plano-de-incidentes.md) e [RIPD](../lgpd/ripd-rascunho.md).
- **App Store**: a conta de desenvolvedor hoje é **Individual** (Fábio), então a loja mostra "Fabio Vasconcelos" como vendedor. Para aparecer "SportOS", é preciso migrar a conta para **Organization**, o que exige o número D-U-N-S da SportOS (solicitado gratuitamente pela Apple). No cadastro do app, use "© 2026 SportOS" no campo Copyright.

## App Store Connect (criado em 10/11/2026)
- App **Treino no Watch**, Apple ID `6833029517`, SKU `treinonowatch`, bundle `com.treinonowatch.app`, idioma principal Português (Brasil), também com en-US.
- Categoria: Saúde e Fitness (secundária: Esportes). Copyright: "2026 SportOS". Política: `/privacidade` do servidor. Declaração de conteúdo: não usa conteúdo de terceiros.
- TestFlight: grupo interno **Equipe SportOS** (Fábio e Helbert, todos os builds); informações de teste em pt-BR e en-US, com o site da SportOS.
- **Loja (preenchido em 10/11/2026):**
  - subtítulo, texto promocional, descrição e palavras-chave em pt-BR e en-US;
  - URL de suporte (página do app) e de marketing (sportos.com.br);
  - notas para a revisão da Apple (o app funciona sem conta, então não há conta de demonstração);
  - 3 telas por idioma (iPhone 6,9", em `docs/app/loja/`);
  - classificação etária: sem anúncios, chat, apostas ou conteúdo adulto; tema de saúde e bem-estar = sim;
  - privacidade do app: nome, e-mail, saúde, fitness, outro conteúdo do usuário e ID de usuário, todos para funcionamento do app, ligados à identidade e sem rastreamento (publicado);
  - preço gratuito; disponível só no **Brasil** (evita, por ora, a declaração de "trader" do DSA na União Europeia e o GDPR); fora do Mac e do Vision Pro.
- Contato da revisão da Apple: Fábio Vasconcelos (preenchido). Falta: e-mail de feedback do TestFlight (só exigido para teste externo).
