#!/bin/zsh
# Compila e installa TapTranslate in ~/Applications.
# Per mantenere il permesso Accessibilità tra una build e l'altra, firma con un
# certificato stabile:  SIGN_ID="Apple Development: Nome (TEAMID)" ./build.sh
# (elenco: security find-identity -v -p codesigning). Senza, usa la firma ad-hoc.
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/TapTranslate.app"
pkill -x TapTranslate 2>/dev/null || true
mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/TapTranslate"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep -s "${SIGN_ID:--}" "$APP"
echo "Installata in $APP"
