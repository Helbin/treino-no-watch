# Treino no Watch no TestFlight — passo a passo para o Fábio

## Por que precisa ser você

A sua equipe aparece no Xcode do Helbert como "Fabio Vasconcelos", e o acesso dele a **Certificates, Identifiers & Profiles** está bloqueado (X vermelho), mesmo como Admin. É o comportamento da Apple para equipes **Individual**: só o titular (você) assina e publica; Admin no App Store Connect só vê o conteúdo.

Para confirmar: developer.apple.com/account → **Membership details** → campo **Enrolled as**. Se estiver "Individual", siga o caminho A abaixo.

## Caminho A — você gera e envia a versão (cerca de 20 min na primeira vez)

1. Descompacte `TreinoNoWatch-projeto.zip` e abra `Treino Watch.xcodeproj` no **Xcode 27** (a mesma versão do Helbert; o projeto usa o formato novo). O pacote CoreXLSX baixa sozinho.
2. Target **Treino Watch** → **Signing & Capabilities** → **Team: Fabio Vasconcelos** (assinatura automática ligada).
   - Bundle Identifier: `com.helbertkreitlow.treinonowatch`.
   - Se o Xcode disser que o identificador não está disponível (ele foi usado pelo time pessoal do Helbert), troque para `com.fabiovasconcelos.treinonowatch` e avise o Helbert.
   - Capabilities que já estão no projeto: HealthKit e Background Modes (Background fetch). **Não** adicione Sign in with Apple agora; ela está desligada no código e será ligada numa próxima versão.
3. **App Store Connect** → Apps → **+** → Novo app:
   - Plataforma iOS · Nome **Treino no Watch** (se estiver ocupado, "Treino no Watch Corrida") · Idioma Português (Brasil).
   - Bundle ID: o do passo 2 · SKU: `treinonowatch` · Acesso: completo.
4. No Xcode: destino **Any iOS Device (arm64)** → **Product → Archive** → na janela Organizer, **Distribute App → App Store Connect → Upload**.
5. **App Store Connect → TestFlight**: a versão processa em uns 15 minutos.
   - A pergunta de criptografia já vem respondida pelo app (`ITSAppUsesNonExemptEncryption = NO`).
   - **Testadores internos**: adicione o Helbert (ele já é usuário da conta). Ele instala pelo app TestFlight, sem revisão.
   - **Testadores externos** (qualquer pessoa, por link): crie um grupo, adicione a versão e preencha:
     - O que testar: "Importar planilha de treinos, enviar treinos ao Apple Watch, conta opcional com Google, conector do Claude."
     - Política de privacidade: https://treino-no-watch.helbert-kreitlow.workers.dev/privacidade
     - Nota para a revisão: "O app funciona sem conta. Login com Google é opcional. Precisa de Apple Watch para enviar treinos."
     - Envie para a revisão beta (em geral 1 dia) e depois ative o **link público** do grupo. Mande esse link para o Helbert.

**Versões seguintes:** o Helbert manda o projeto atualizado. Aumente o **Build** em General → Identity (2, 3, 4…) e repita o passo 4.

## Caminho B — o Helbert publica sozinho daqui para a frente

Você exporta o certificado **Apple Distribution** (Acesso às Chaves → exportar .p12 com senha) e cria um perfil **App Store** para o App ID do app. Depois manda os dois arquivos para ele, e a senha por outro canal.

Atenção: esse certificado assina qualquer app da sua conta. Só vale se você estiver confortável com isso.

## Caminho C — resolve de vez

Converter a conta para **Organization**. Precisa de empresa com D-U-N-S, e a Apple leva alguns dias para aprovar. A partir daí, o Admin (Helbert) passa a ver certificados e publica do Xcode dele.
