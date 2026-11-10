# Instalar o Treino no Watch no iPhone de outras pessoas (TestFlight)

Requer a conta Apple Developer paga (você já tem).

1. **Criar o app no App Store Connect** (appstoreconnect.apple.com → Apps → + → Novo app)
   - Plataforma: iOS · Nome: Treino no Watch · Idioma: Português (Brasil)
   - Bundle ID: `com.helbertkreitlow.treinonowatch` · SKU: `treinonowatch`
2. **Gerar a versão no Xcode**: escolha **Any iOS Device (arm64)** como destino → menu **Product → Archive** → na janela Organizer, **Distribute App → App Store Connect → Upload**.
3. **No App Store Connect → TestFlight**:
   - Responda a pergunta de criptografia (o app não usa criptografia própria: "Nenhum dos algoritmos mencionados").
   - **Testadores internos** (até 100, precisam ser usuários da sua conta no App Store Connect): instalam na hora.
   - **Testadores externos** (até 10.000, qualquer pessoa): crie um grupo, adicione a versão e envie para a revisão beta da Apple (geralmente 1 dia). Depois ative o **link público** do grupo e use esse link no `TESTFLIGHT_URL` do servidor.
4. Cada pessoa instala o app **TestFlight** da App Store e abre o seu link.

Observações:
- Cada versão do TestFlight vale por 90 dias; envie uma nova antes de expirar.
- Para revisão externa, a Apple pede uma descrição do que testar e um e-mail de contato.
