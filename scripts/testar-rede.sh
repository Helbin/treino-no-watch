#!/bin/sh
# Compila e roda o teste de rede do app (Tests/RedeDoApp) no Mac: o cliente de verdade contra um SportOS rodando.
# Padrão: SportOS local (http://localhost:3350). Outro servidor: SERVIDOR=https://… scripts/testar-rede.sh
# Cria duas contas descartáveis e apaga as duas no fim. O servidor limita cadastros por IP (5 por hora).
set -eu
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/treino-testes-rede"
mkdir -p "$OUT"
APP="Treino Watch"
if ! swiftc -O -D DEBUG -D TESTING -o "$OUT/testes" \
  "$APP/Models.swift" "$APP/PlanParser.swift" "$APP/TreinoDTO.swift" "$APP/PlanExporter.swift" \
  "$APP/Formatting.swift" "$APP/Units.swift" "$APP/WorkoutBuilder.swift" "$APP/Compat.swift" "$APP/WorkoutWire.swift" "$APP/WorkoutDetailMath.swift" "$APP/ServerClient.swift" "$APP/WorkoutSkip.swift" "$APP/Shoes.swift" \
  Tests/RedeDoApp/main.swift > "$OUT/compilacao.log" 2>&1; then
  grep -A 3 "error:" "$OUT/compilacao.log"
  exit 1
fi
"$OUT/testes"
