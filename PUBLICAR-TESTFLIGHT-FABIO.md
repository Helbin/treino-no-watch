# SportOS Training no TestFlight — configuração única (Fábio)

A sua conta é **Individual**, então só você consegue assinar e publicar. Para não precisar enviar cada versão à mão, a ideia é ligar o **Xcode Cloud** uma vez. Depois disso, cada `git push` do Helbert na `main` gera a versão e manda para o TestFlight sozinho.

O Xcode Cloud vem com 25 horas de build por mês grátis na sua conta de desenvolvedor. Cada build deste app leva poucos minutos.

## 1. App no App Store Connect (uma vez)

Apps → **+** → Novo app:
- Plataforma iOS · Nome **SportOS Training** (se estiver ocupado, "SportOS Training Corrida") · Idioma Português (Brasil).
- Bundle ID: `com.treinonowatch.app` (já registrado na conta do Fábio, com HealthKit). O `com.helbertkreitlow.treinonowatch` ficou preso ao time pessoal do Helbert.
- SKU: `treinonowatch` · Acesso: completo.

## 2. Projeto apontando para a sua equipe (uma vez)

1. Clone o repositório `Helbin/treino-no-watch` (o Helbert te adiciona como colaborador) e abra `Treino Watch.xcodeproj` no **Xcode 27**.
2. Target **Treino Watch** → **Signing & Capabilities** → **Team: Fabio Vasconcelos**, com assinatura automática.
   - Se você usou o bundle ID alternativo no passo 1, troque aqui também.
   - Não adicione Sign in with Apple por enquanto.
3. Faça commit e push dessa mudança na `main`.

## 3. Ligar o Xcode Cloud (uma vez)

1. No Xcode: **Report navigator** (último ícone da barra lateral) → **Cloud** → **Get Started**. Escolha o produto Treino Watch.
2. Workflow (pode editar o padrão):
   - **Start Condition:** Branch Changes → `main`.
   - **Action:** Archive → iOS → Deployment Preparation: **TestFlight (Internal Testing Only)**.
   - **Post-Action:** TestFlight Internal Testing → grupo com o Helbert.
3. Quando pedir acesso ao GitHub, o Xcode abre um link para instalar o app do Xcode Cloud no repositório. Como o repositório é do Helbert, **ele** aprova a instalação. Mande o link para ele.
4. Clique em **Start Build** para a primeira versão.

O número do build é ajustado sozinho pelo Xcode Cloud. A pergunta de criptografia já vem respondida pelo app (`ITSAppUsesNonExemptEncryption = NO`).

## 4. Testadores externos (quando quiserem abrir para mais gente)

App Store Connect → TestFlight → crie um grupo externo e adicione a versão. Preencha:
- O que testar: "Importar planilha de treinos, enviar treinos ao Apple Watch, conta opcional com Google, conector do Claude."
- Política de privacidade: https://treino-no-watch.helbert-kreitlow.workers.dev/privacidade
- Nota para a revisão: "O app funciona sem conta. Login com Google é opcional. Precisa de Apple Watch para enviar treinos."

Depois da revisão beta (em geral 1 dia), ative o **link público** do grupo e mande para o Helbert. Dá para incluir o grupo externo na Post-Action do workflow, para cada versão nova ir para lá também.

## Se o Xcode Cloud não der certo

Plano B: você mesmo publica cada versão no Xcode (Any iOS Device → **Product → Archive** → **Distribute App → App Store Connect → Upload**).

Para resolver de vez, converta a conta para **Organization** (precisa de CNPJ com D-U-N-S). Aí o Helbert, como Admin, passa a publicar do Xcode dele.
