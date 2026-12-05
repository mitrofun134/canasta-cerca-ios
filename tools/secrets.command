#!/bin/bash
# Ключ закрытого режима сайта для iOS-сборки: из ~/.gradle/gradle.properties (canasta.accessKey, как у Android) —
# в Config/Secrets.xcconfig (в .gitignore: репозиторий публичный). Двойной клик в Finder или bash из Терминала.
cd "$(dirname "$0")/.." || exit 1
KEY=$(grep -E '^[[:space:]]*canasta\.accessKey[[:space:]]*=' ~/.gradle/gradle.properties 2>/dev/null | head -n 1 | cut -d= -f2- | tr -d '[:space:]')
TEAM=""
[ -f Config/Secrets.xcconfig ] && TEAM=$(grep -E '^DEVELOPMENT_TEAM' Config/Secrets.xcconfig | cut -d= -f2- | tr -d '[:space:]')
cat > Config/Secrets.xcconfig <<CFG
// Создано tools/secrets.command — не в git. Ключ закрытого режима сайта (тот же, что у Android)
CANASTA_ACCESS_KEY = $KEY
DEVELOPMENT_TEAM = $TEAM
CFG
if [ -n "$KEY" ]; then
  echo "Готово: Config/Secrets.xcconfig — ключ есть (${#KEY} знаков)."
else
  echo "Ключа в ~/.gradle/gradle.properties нет — впишите его в Config/Secrets.xcconfig руками (CANASTA_ACCESS_KEY = …)."
fi
