#!/bin/sh
# Gera a versão de produção e envia ao TestFlight com a chave da API do App Store Connect (conta do Fábio).
# Numeração: versão = MARKETING_VERSION do projeto (ex.: 1.0.1); build = maior build já enviado dessa versão + 1
# (consulta a Apple). Versão nova recomeça no build 1. A Apple não aceita build menor que um já enviado na versão.
#
# Uso:
#   ASC_KEY_ID=XXXXXXXXXX ASC_ISSUER_ID=xxxxxxxx-xxxx-... scripts/enviar-testflight.sh
#   SO_GERAR=1 ...   gera e assina o .ipa sem enviar (para conferir)
# A chave .p8 fica fora do repositório: por padrão em ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8.
set -eu
cd "$(dirname "$0")/.."

: "${ASC_KEY_ID:?Defina ASC_KEY_ID (id da chave da API do App Store Connect)}"
: "${ASC_ISSUER_ID:?Defina ASC_ISSUER_ID (Issuer ID da chave)}"
ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
[ -f "$ASC_KEY_PATH" ] || { echo "Chave não encontrada: $ASC_KEY_PATH"; exit 1; }

TEAM_ID="977NS3PN62"
VERSAO="$(sed -n 's/.*"MARKETING_VERSION": "\([^"]*\)".*/\1/p' "Treino Watch.xcodeproj/project.xcproj" | head -1)"
[ -n "$VERSAO" ] || { echo "Não achei MARKETING_VERSION no projeto."; exit 1; }
BUILD="$(ASC_KEY_ID="$ASC_KEY_ID" ASC_ISSUER_ID="$ASC_ISSUER_ID" ASC_KEY_PATH="$ASC_KEY_PATH" node scripts/proximo-build.mjs "$VERSAO")"
OUT="${TMPDIR:-/tmp}/treino-testflight-$VERSAO-$BUILD"
mkdir -p "$OUT"
AUTH="-allowProvisioningUpdates -authenticationKeyPath $ASC_KEY_PATH -authenticationKeyID $ASC_KEY_ID -authenticationKeyIssuerID $ASC_ISSUER_ID"

echo "Versão $VERSAO, build $BUILD → $OUT"
# shellcheck disable=SC2086
xcodebuild archive -project "Treino Watch.xcodeproj" -scheme "Treino Watch" -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$OUT/TreinoWatch.xcarchive" \
  CURRENT_PROJECT_VERSION="$BUILD" $AUTH > "$OUT/archive.log" 2>&1 \
  || { grep -E "error:" "$OUT/archive.log" | head -20; echo "Falhou: veja $OUT/archive.log"; exit 1; }

DESTINO="upload"
[ "${SO_GERAR:-0}" = "1" ] && DESTINO="export"
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DESTINO</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

# shellcheck disable=SC2086
xcodebuild -exportArchive -archivePath "$OUT/TreinoWatch.xcarchive" -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" $AUTH > "$OUT/export.log" 2>&1 \
  || { grep -E "error:|Error" "$OUT/export.log" | head -20; echo "Falhou: veja $OUT/export.log"; exit 1; }

if [ "$DESTINO" = "upload" ]; then
  echo "Enviado ao App Store Connect ($VERSAO, build $BUILD). Em alguns minutos aparece no TestFlight."
else
  echo "Gerado sem enviar: $OUT/export"
fi
