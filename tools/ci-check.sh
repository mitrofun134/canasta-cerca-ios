#!/usr/bin/env bash
# Проверка iOS-приложения в симуляторе (CI, .github/workflows/ios.yml; как тест оболочки Android, T7): debug-сборка,
# запущенная с -ccCheck, сама проходит путь человека по сайту (CanastaCerca/SelfCheck.swift) и пишет в журнал
# «CC: check ok|FAIL …». Здесь — чистая установка (как первый запуск), запуск, снимки, когда приложение просит
# («CC: check shot <имя>»), итог отметкой на странице прогона (видно без входа в GitHub). Есть FAIL или приложение не
# дошло до конца за 4 минуты (упало, зависло) — прогон красный.
#   bash tools/ci-check.sh build/Build/Products/Debug-iphonesimulator/CanastaCerca.app     снимки и журнал — в $CC_OUT
set -uo pipefail
OUT=${CC_OUT:-ios-check}
APP=${1:?путь к CanastaCerca.app}
PKG=ar.canastacerca
mkdir -p "$OUT"
note() { echo "::$1 title=iOS · проверка в симуляторе::$(printf '%s' "$2" | sed 's/%/%25/g' | awk '{printf "%s%%0A", $0}' | sed 's/::/: /g')"; }

# Симулятор: уже запущенный iPhone (после tools/ci-screens.sh) или первый подходящий
UDID=$(xcrun simctl list devices booted -j | python3 -c '
import json, sys
d = json.load(sys.stdin)["devices"]
print(next((x["udid"] for k, v in d.items() if "iOS" in k for x in v if x["name"].startswith("iPhone")), ""))')
if [ -z "$UDID" ]; then
  UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
d = json.load(sys.stdin)["devices"]
phones = [x for k, v in d.items() if "iOS" in k for x in v if x["name"].startswith("iPhone")]
pref = [x for x in phones if x["name"] in ("iPhone 16", "iPhone 15", "iPhone 16 Pro", "iPhone 17")]
print((pref or phones)[0]["udid"] if phones else "")')
  [ -n "$UDID" ] || { note error "нет симулятора iPhone"; exit 1; }
  xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
fi
xcrun simctl bootstatus "$UDID" -b >/dev/null
echo "== Симулятор: $UDID"

# Первый запуск: без сохранённого сайта (корзина, приветствие) — переустановка стирает данные приложения
xcrun simctl terminate "$UDID" "$PKG" >/dev/null 2>&1 || true
xcrun simctl uninstall "$UDID" "$PKG" >/dev/null 2>&1 || true
xcrun simctl install "$UDID" "$APP" || { note error "не установилось: $APP"; exit 1; }

STREAM="$OUT/stream.log"
: > "$STREAM"
xcrun simctl spawn "$UDID" log stream --style compact --level debug --predicate 'eventMessage CONTAINS "CC: "' >> "$STREAM" 2>&1 &
LP=$!
trap 'kill $LP 2>/dev/null' EXIT
sleep 3
xcrun simctl launch "$UDID" "$PKG" -ccCheck 1 >/dev/null || { note error "приложение не запустилось"; exit 1; }

END=$((SECONDS + 240))
while [ $SECONDS -lt $END ]; do
  for n in $(grep -o "CC: check shot [A-Za-z0-9_-]*" "$STREAM" | awk '{print $4}'); do
    [ -f "$OUT/$n.png" ] || { xcrun simctl io "$UDID" screenshot --type=png "$OUT/$n.png" >/dev/null 2>&1 && echo "снимок $n"; }
  done
  grep -q "CC: check done" "$STREAM" && break
  sleep 0.5
done
sleep 1
xcrun simctl io "$UDID" screenshot --type=png "$OUT/z-end.png" >/dev/null 2>&1 || true
kill $LP 2>/dev/null

LOG="$OUT/check.log"
grep -o "CC: check .*" "$STREAM" | sed 's/^CC: check //' > "$LOG"
cat "$LOG"
OK=$(grep -c "^ok " "$LOG" || true)
FAILS=$(grep "^FAIL " "$LOG" | sed 's/^FAIL //')
DONE=$(grep -o "^done .*" "$LOG" | tail -n 1 | sed 's/^done //')
if [ -z "$DONE" ]; then
  CRASH=$(ls -t ~/Library/Logs/DiagnosticReports/CanastaCerca* 2>/dev/null | head -n 1)
  note error "не дошла до конца за 4 минуты (прошло $OK)${CRASH:+, приложение упало: $(basename "$CRASH")}${FAILS:+
$FAILS}
последнее: $(tail -n 3 "$LOG")"
  [ -n "$CRASH" ] && cp "$CRASH" "$OUT/" 2>/dev/null
  exit 1
fi
if [ -n "$FAILS" ]; then
  note error "$DONE прошло. Не прошло:
$FAILS"
  exit 1
fi
note notice "все $DONE прошли ($(grep -o '^info .*' "$LOG" | sed 's/^info //' | head -n 1))"
