#!/bin/bash
# Installe la dernière version de Platine dans /Applications.
#   curl -fsSL https://raw.githubusercontent.com/TEK-nologies/platine/main/install.sh | bash
# Le zip est téléchargé par curl (pas par un navigateur) : macOS ne pose donc pas d'avertissement « app téléchargée ».
# Le zip est vérifié avec son empreinte SHA-256 publiée dans la même version.
set -euo pipefail

REPO="TEK-nologies/platine"
BASE="https://github.com/$REPO/releases/latest/download"
APP="/Applications/Platine.app"

[[ "$(uname)" == "Darwin" ]] || { echo "Platine ne fonctionne que sur Mac."; exit 1; }
major=$(sw_vers -productVersion | cut -d. -f1); minor=$(sw_vers -productVersion | cut -d. -f2)
if (( major < 14 )) || (( major == 14 && minor < 2 )); then
  echo "Platine demande macOS 14.2 ou plus (ce Mac : $(sw_vers -productVersion))."; exit 1
fi

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
echo "Téléchargement de Platine…"
curl -fsSL -o "$tmp/Platine.zip" "$BASE/Platine.zip"
curl -fsSL -o "$tmp/Platine.zip.sha256" "$BASE/Platine.zip.sha256"
expected=$(cut -d' ' -f1 "$tmp/Platine.zip.sha256")
actual=$(shasum -a 256 "$tmp/Platine.zip" | cut -d' ' -f1)
[[ "$expected" == "$actual" ]] || { echo "Empreinte incorrecte : téléchargement abandonné."; exit 1; }

ditto -x -k "$tmp/Platine.zip" "$tmp/out"
[[ -d "$tmp/out/Platine.app" ]] || { echo "Archive inattendue."; exit 1; }

if pgrep -x Platine >/dev/null; then
  echo "Fermeture de la version en cours…"
  osascript -e 'tell application "Platine" to quit' 2>/dev/null || pkill -x Platine || true
  sleep 1
fi
rm -rf "$APP"
ditto "$tmp/out/Platine.app" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
echo "Platine est installée. Ouverture…"
open "$APP"
