# App no Simulador

## Capturas
- `capturas/2026-11-10-permissao-saude.png`: primeira abertura. O app pede acesso ao Saúde logo de cara, sem explicar antes.
- `capturas/2026-11-10-aba-hoje.png`: aba Hoje com o calendário de exemplo. "Enviando…" é o esperado no Simulador, porque o WorkoutKit não agenda no relógio a partir dele.

- `capturas/2026-11-10-historico-esta-semana.png`: aba Histórico com "Esta semana" e o gráfico planejado × feito (sem o app Saúde no Simulador, só o planejado).

## Dados de exemplo
`dados-exemplo/calendario.json` tem 8 treinos entre 9 e 21/11/2026: leve, intervalado, limiar, longão, progressivo e musculação. Ele foi gerado por `gerar-calendario.swift` com os próprios modelos do app.

Para gerar de novo, troque `<pasta-temporária>` por uma pasta fora do repositório:
```sh
cp docs/app/dados-exemplo/gerar-calendario.swift <pasta-temporária>/main.swift
swiftc -o <pasta-temporária>/gerar "Treino Watch/Models.swift" <pasta-temporária>/main.swift
<pasta-temporária>/gerar > calendario.json
```

Para carregar no Simulador (com o app instalado):
```sh
SIM=<id do simulador>   # xcrun simctl list devices
DATA=$(xcrun simctl get_app_container $SIM com.treinonowatch.app data)
mkdir -p "$DATA/Library/Application Support"
xcrun simctl terminate $SIM com.treinonowatch.app
cp docs/app/dados-exemplo/calendario.json "$DATA/Library/Application Support/"
xcrun simctl launch $SIM com.treinonowatch.app
```

No Xcode 27, o Simulador abre pelo app **DeviceHub** (`Xcode.app/Contents/Applications/DeviceHub.app`).

## Telas da loja (`loja/`)
5 telas por idioma (pt e en), em 1320×2868 (iPhone 6,9"), na ordem da loja: Hoje, Plano, Você → Evolução, Medalhas e Recordes. Refeitas em 15/11/2026 com a navegação nova (Hoje · Plano · Gravar · Equipe · Você) e enviadas ao App Store Connect (versão 1.0.1, conjunto `APP_IPHONE_67`). Capturadas no Simulador do iPhone 17 Pro Max (iOS 26.5) com o build Debug e estes dados de exemplo:
- `dados-exemplo/calendario-loja.json` e `calendario-loja-en.json`: semana de 9 a 15/11 e a seguinte. Para gerar de novo, use `gerar-calendario-loja.swift` (com `en` como argumento, sai em inglês), compilado junto com `Treino Watch/Models.swift`, do mesmo jeito que o `gerar-calendario.swift` acima.
- `dados-exemplo/recordes-loja.json`: recordes pessoais (o Simulador não tem a linha do tempo do app Saúde para calcular).
- O histórico do app Saúde vem do próprio app no modo de captura (`HealthStore.loadCaptureDemo`): um ano de treinos na mesma rotina do calendário, com duas semanas de férias em julho. Nada é gravado no Saúde.

As datas dos exemplos são fixas: refazer em outro dia muda o que aparece como "hoje". Ajuste as datas no gerador e deixe o treino do dia num horário depois da captura (senão ele aparece como feito).

Para refazer (o app instalado, `<id>` do Simulador):
```sh
DATA=$(xcrun simctl get_app_container <id> com.treinonowatch.app data)
mkdir -p "$DATA/Library/Application Support"
cp docs/app/dados-exemplo/calendario-loja.json "$DATA/Library/Application Support/calendario.json"   # en: calendario-loja-en.json
cp docs/app/dados-exemplo/recordes-loja.json "$DATA/Library/Application Support/recordes.json"
xcrun simctl status_bar <id> override --time "18:50" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
xcrun simctl launch <id> com.treinonowatch.app -AppleLanguages "(pt-BR)" -AppleLocale pt_BR \
  -abaInicial 0 -modoCaptura YES -saudeLiberado YES -saudeExplicacaoDispensada YES
xcrun simctl io <id> screenshot tela.png
```
Em inglês: `-AppleLanguages "(en)" -AppleLocale en_US -unidades metrico` (em km, como os nomes dos treinos).

Opções de captura (só em build Debug):
- `-abaInicial N`: abre na aba N (0 Hoje, 1 Plano, 2 Equipe, 3 Você → Evolução, 4 Você).
- `-secaoVoce medals|records`: abre a aba Você em Medalhas ou Recordes.
- `-modoCaptura YES`: mostra os treinos como "No relógio" sem pedir acesso ao Watch, usa o histórico de exemplo no lugar do app Saúde e não pede permissão de notificações.
- `-saudeLiberado YES`: trata o app Saúde como liberado, sem a explicação nem o pedido do sistema.

A saudação ("Boa noite") segue o relógio do Mac: deixe a hora da barra de status perto da hora real.

## Incidentes
- [2026-11-10 — crash ao abrir no iOS 27.2 beta](incidentes/2026-11-10-crash-ios-27-2-beta.md)
