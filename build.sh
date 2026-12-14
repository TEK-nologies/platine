#!/bin/zsh
# Compile Platine en Release (binaire universel Apple Silicon + Intel) et place Platine.app à côté de ce script.
#   ./build.sh            → signe avec votre certificat « Apple Development » s'il existe, sinon signature ad hoc
#   ./build.sh --adhoc    → force la signature ad hoc (pour une version à partager)
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null; then
  echo "XcodeGen manque : brew install xcodegen" >&2; exit 1
fi
if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode manque (l'app complète, pas seulement les outils en ligne de commande)." >&2; exit 1
fi

SIGN=(CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=)
if [[ "${1:-}" != "--adhoc" ]]; then
  # Premier certificat « Apple Development » du trousseau : même signature d'une version à l'autre,
  # donc macOS garde les autorisations (Accessibilité, caméra…) après une mise à jour.
  IDENTITY_LINE=$(security find-identity -v -p codesigning 2>/dev/null | grep "Apple Development" | head -1 || true)
  if [[ -n "$IDENTITY_LINE" ]]; then
    HASH=$(echo "$IDENTITY_LINE" | awk '{print $2}')
    SIGN=(CODE_SIGN_IDENTITY="$HASH" DEVELOPMENT_TEAM=)
    echo "Signature : certificat Apple Development"
  else
    echo "Signature : ad hoc (aucun certificat Apple Development trouvé)"
  fi
else
  echo "Signature : ad hoc"
fi

xcodegen generate --quiet
# PLATINE_DEMO=1 ./build.sh : ajoute l'outil de tournage (platine://record), jamais dans une version publiée.
[[ -n "${PLATINE_DEMO:-}" ]] && SIGN+=(SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) PLATINE_DEMO')
xcodebuild -project Platine.xcodeproj -scheme Platine -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath build -quiet build "${SIGN[@]}"

rm -rf Platine.app
cp -R build/Build/Products/Release/Platine.app .
echo "OK : $(pwd)/Platine.app"
echo "Pour l'installer : cp -R Platine.app /Applications/ && open /Applications/Platine.app"
