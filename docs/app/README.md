# App no Simulador

## Capturas
- `capturas/2026-11-10-permissao-saude.png`: primeira abertura. O app pede acesso ao Saúde logo de cara, sem explicar antes.
- `capturas/2026-11-10-aba-hoje.png`: aba Hoje com o calendário de exemplo. "Enviando…" é o esperado no Simulador, porque o WorkoutKit não agenda no relógio a partir dele.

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
