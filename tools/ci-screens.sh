#!/usr/bin/env bash
# Снимки iOS-приложения в симуляторе (CI, .github/workflows/ios.yml): сайт — демо-сервер на этой машине
# (http://localhost:3000, сборка с CANASTA_BASE_URL на него), экраны: запуск и главная, «Más», ввод кода (в симуляторе
# системного сканера нет). Снимки — в $CC_OUT; итог — отметкой на странице прогона (видно без входа в GitHub).
set -uo pipefail
OUT=${CC_OUT:-ios-screens}
APP=${1:?путь к CanastaCerca.app}
mkdir -p "$OUT"
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
d = json.load(sys.stdin)["devices"]
phones = [x for k, v in d.items() if "iOS" in k for x in v if x["name"].startswith("iPhone")]
pref = [x for x in phones if x["name"] in ("iPhone 16", "iPhone 15", "iPhone 16 Pro", "iPhone 17")]
print((pref or phones)[0]["udid"] if phones else "")')
if [ -z "$UDID" ]; then echo "::error title=iOS снимки::нет симулятора iPhone"; exit 1; fi
NAME=$(xcrun simctl list devices -j | python3 -c "import json,sys; print(next(x['name'] for v in json.load(sys.stdin)['devices'].values() for x in v if x['udid']=='$UDID'))")
echo "== Симулятор: $NAME ($UDID)"
xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl install "$UDID" "$APP"
PKG=ar.canastacerca
shot() { xcrun simctl io "$UDID" screenshot --type=png "$OUT/$1.png" >/dev/null 2>&1 && echo "снимок $1"; }
run() { # $1 — имя снимка, $2 — сколько ждать, дальше — аргументы запуска
  local name=$1 wait=$2; shift 2
  xcrun simctl terminate "$UDID" "$PKG" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$PKG" "$@" >/dev/null
  sleep "$wait"
  shot "$name"
}
run 0-arranque 1 # заставка с Firu (T13): кадр через секунду после запуска
run 1-inicio 25
run 2-mas 15 -ccScreen more
run 3-codigo 15 -ccScreen scan
# Открылся ли сайт в приложении: WebController пишет «CC: loaded …» (только debug)
LOADED=$(xcrun simctl spawn "$UDID" log show --last 5m --style compact --predicate 'eventMessage CONTAINS "CC: loaded"' 2>/dev/null | grep -c "CC: loaded" || true)
ERR=$(xcrun simctl spawn "$UDID" log show --last 5m --style compact --predicate 'eventMessage CONTAINS "CC: error"' 2>/dev/null | grep "CC: error" | tail -n 3 | cut -c1-200 | tr '\n' ' ')
N=$(ls "$OUT"/*.png 2>/dev/null | wc -l | tr -d ' ')
MSG="$NAME: снимков $N (артефакт ios-screens), страниц сайта загружено — $LOADED${ERR:+; ошибки: $ERR}"
echo "$MSG"
echo "::notice title=iOS · симулятор::${MSG//%/%25}"
[ "$LOADED" -gt 0 ]
