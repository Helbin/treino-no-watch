#!/bin/sh
# Compila e roda os testes da lógica do app (Tests/LogicaDoApp) no Mac, sem simulador.
set -eu
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/treino-testes-app"
mkdir -p "$OUT"
APP="Treino Watch"
if ! swiftc -O -o "$OUT/testes" \
  "$APP/Models.swift" "$APP/PlanParser.swift" "$APP/TreinoDTO.swift" "$APP/PlanExporter.swift" \
  "$APP/Formatting.swift" "$APP/Units.swift" "$APP/WorkoutBuilder.swift" "$APP/PlanProgress.swift" "$APP/Compat.swift" "$APP/SleepMath.swift" "$APP/ReadinessMath.swift" "$APP/BodyMeasures.swift" "$APP/RecordingMath.swift" "$APP/Challenges.swift" "$APP/ShareLayout.swift" "$APP/BrandPalette.swift" "$APP/WorkoutOverlap.swift" "$APP/WorkoutWire.swift" "$APP/WorkoutDetailMath.swift" "$APP/WorkoutSkip.swift" "$APP/Shoes.swift" \
  Tests/LogicaDoApp/main.swift > "$OUT/compilacao.log" 2>&1; then
  grep -A 3 "error:" "$OUT/compilacao.log"
  exit 1
fi
"$OUT/testes"
