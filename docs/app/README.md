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
3 telas por idioma (pt e en), em 1320×2868 (iPhone 6,9"), capturadas no Simulador do iPhone 17 Pro Max com o calendário de exemplo (`dados-exemplo/calendario-loja.json` e `calendario-loja-en.json`). Para refazer:
```sh
xcrun simctl status_bar <id> override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
xcrun simctl launch <id> com.treinonowatch.app -AppleLanguages "(pt-BR)" -abaInicial 1 -saudeExplicacaoDispensada YES -modoCaptura YES
xcrun simctl io <id> screenshot tela.png
```
`-abaInicial N` abre direto na aba N. `-modoCaptura YES` mostra os treinos como "No relógio", sem pedir acesso ao Watch (o Simulador não envia treinos). As duas opções só existem em build Debug.

## Incidentes
- [2026-11-10 — crash ao abrir no iOS 27.2 beta](incidentes/2026-11-10-crash-ios-27-2-beta.md)
