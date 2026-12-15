#!/bin/zsh
# Publie Platine sur GitHub (dépôt public) avec une version téléchargeable.
# À lancer une fois : ./publier.sh   (la connexion GitHub se fait dans le navigateur)
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Platine.app/Contents/Info.plist 2>/dev/null || echo "1.2")

command -v gh >/dev/null || brew install gh
gh auth status >/dev/null 2>&1 || gh auth login --web --git-protocol https

# Les commits publics utilisent l'adresse « noreply » de GitHub : votre e-mail personnel reste privé.
LOGIN=$(gh api user -q .login)
ID=$(gh api user -q .id)
git config user.name "$LOGIN"
git config user.email "$ID+$LOGIN@users.noreply.github.com"
if ! git rev-parse --verify -q "origin/main" >/dev/null; then
  # Rien n'est encore publié : les commits prennent votre compte GitHub comme auteur.
  git rebase -q --root --exec "git commit --amend --reset-author --no-edit -q"
fi

if ! git remote get-url origin >/dev/null 2>&1; then
  gh repo create platine --public --source . --push \
    --description "Votre musique dans l'encoche, sur le bureau et sur l'écran verrouillé du Mac. Open source, en Swift."
else
  git push -u origin main
fi

# Version à télécharger : signature ad hoc (aucune information de compte développeur dans l'app).
./build.sh --adhoc
rm -f Platine.zip Platine.zip.sha256 && ditto -c -k --keepParent Platine.app Platine.zip
shasum -a 256 Platine.zip > Platine.zip.sha256
gh release create "v$VERSION" Platine.zip Platine.zip.sha256 --title "Platine $VERSION" --notes "Décompressez, glissez Platine.app dans Applications. Premier lancement : Réglages Système › Confidentialité et sécurité › Ouvrir quand même (app non notarisée). Binaire universel Apple Silicon + Intel, macOS 14.2 ou plus."

# Recompiler la version de ce Mac avec votre certificat (autorisations conservées).
./build.sh
echo "Publié : https://github.com/$LOGIN/platine"
