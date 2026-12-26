#!/bin/bash
# Установка FnTap: сборка, ~/Applications, LaunchAgent, снимок настройки.
#   ./install.sh              установить и запустить
#   ./install.sh --no-build   взять готовый FnTap.app
set -euo pipefail

cd "$(dirname "$0")"
LABEL="dev.nysalabs.fntap"
BUNDLE_ID="$LABEL"
DEST="${HOME}/Applications/FnTap.app"
PLIST="${HOME}/Library/LaunchAgents/${LABEL}.plist"
LOGDIR="${HOME}/Library/Logs/FnTap"
LOG="${LOGDIR}/agent.log"
SNAPDIR="${HOME}/Library/Application Support/FnTap"
SNAP="${SNAPDIR}/fn-usage-before"
LINK="${HOME}/.local/bin/fntap"
TARGET="${DEST}/Contents/MacOS/fntap"

BUILD=1
for arg in "$@"; do
  case "$arg" in
    --no-build) BUILD=0 ;;
    *) echo "install.sh: неизвестный аргумент: ${arg}" >&2; exit 1 ;;
  esac
done

read_fn_usage() {
  local v
  v="$(defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null || true)"
  if printf '%s' "${v}" | grep -Eq '^-?[0-9]+$'; then
    printf '%s' "${v}"
  else
    printf 'unset'
  fi
}

bundle_id_of() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}

# Сборка или проверка готового бандла. Падение сборки — до любых правок
# установленного агента.
if [ "${BUILD}" = 1 ]; then
  ./build.sh
else
  APP_ID="$(bundle_id_of "FnTap.app")"
  if [ "${APP_ID}" != "${BUNDLE_ID}" ]; then
    echo "install.sh: FnTap.app собран с id '${APP_ID}', а нужен '${BUNDLE_ID}'. Соберите ./build.sh." >&2
    exit 1
  fi
fi

# Битый существующий plist — ошибка до правок (IT-5).
if [ -e "${PLIST}" ]; then
  if ! plutil -lint "${PLIST}" >/dev/null 2>&1; then
    echo "install.sh: plist не проходит plutil -lint: ${PLIST}" >&2
    exit 1
  fi
fi

# Чужие приложение и симлинк не трогаем.
if [ -e "${DEST}" ]; then
  DEST_ID="$(bundle_id_of "${DEST}")"
  if [ "${DEST_ID}" != "${BUNDLE_ID}" ]; then
    echo "install.sh: по пути ${DEST} лежит чужое приложение (${DEST_ID}), не заменяю" >&2
    exit 1
  fi
fi
if [ -L "${LINK}" ]; then
  LINK_TARGET="$(readlink "${LINK}")"
  if [ "${LINK_TARGET}" != "${TARGET}" ]; then
    echo "install.sh: ${LINK} указывает не на FnTap (${LINK_TARGET}), не заменяю" >&2
    exit 1
  fi
elif [ -e "${LINK}" ]; then
  echo "install.sh: ${LINK} не симлинк, не заменяю" >&2
  exit 1
fi

# Снимок настройки один раз: повторный install его не перезаписывает.
mkdir -p "${SNAPDIR}"
if [ ! -e "${SNAP}" ]; then
  CURRENT="$(read_fn_usage)"
  printf '%s\n' "${CURRENT}" > "${SNAP}.tmp.$$"
  mv "${SNAP}.tmp.$$" "${SNAP}"
fi

# Снять старый экземпляр агента до замены файлов.
if [ -e "${PLIST}" ]; then
  launchctl bootout "gui/$(id -u)" "${PLIST}" >/dev/null 2>&1 || true
fi
launchctl bootout "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 || true

mkdir -p "${HOME}/Applications" "${HOME}/Library/LaunchAgents" "${LOGDIR}" "${HOME}/.local/bin"
: >> "${LOG}"

STAGE="${HOME}/Applications/.FnTap.app.new.$$"
rm -rf "${STAGE}"
cp -R "FnTap.app" "${STAGE}"
OLD="${HOME}/Applications/.FnTap.app.old.$$"
rm -rf "${OLD}"
if [ -e "${DEST}" ]; then mv "${DEST}" "${OLD}"; fi
if ! mv "${STAGE}" "${DEST}"; then
  if [ -e "${OLD}" ]; then mv "${OLD}" "${DEST}"; fi
  echo "install.sh: не удалось заменить ${DEST}" >&2
  exit 1
fi
rm -rf "${OLD}"

PLIST_TMP="${PLIST}.tmp.$$"
cat > "${PLIST_TMP}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>${LABEL}</string>
  <key>ProgramArguments</key>
  <array><string>${TARGET}</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>${LOG}</string>
  <key>StandardErrorPath</key><string>${LOG}</string>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
mv "${PLIST_TMP}" "${PLIST}"

if ! plutil -lint "${PLIST}" >/dev/null 2>&1; then
  echo "install.sh: новый plist не проходит plutil -lint: ${PLIST}" >&2
  exit 1
fi

BOOTSTRAPPED=0
for attempt in 1 2; do
  if launchctl bootstrap "gui/$(id -u)" "${PLIST}" >/dev/null 2>"${HOME}/.local/fntap-bootstrap.$$"; then
    BOOTSTRAPPED=1
    rm -f "${HOME}/.local/fntap-bootstrap.$$"
    break
  fi
  launchctl bootout "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 || true
  sleep 1
done
if [ "${BOOTSTRAPPED}" != 1 ]; then
  cat "${HOME}/.local/fntap-bootstrap.$$" >&2 2>/dev/null || true
  rm -f "${HOME}/.local/fntap-bootstrap.$$"
  echo "install.sh: launchctl bootstrap не удался, plist остался: ${PLIST}" >&2
  exit 1
fi

ln -sfn "${TARGET}" "${LINK}"

echo "установлено: ${DEST}"
echo "LaunchAgent: ${PLIST}"
echo "симлинк: ${LINK}"
echo "лог: ${LOG}"
CURRENT="$(read_fn_usage)"
if [ "${CURRENT}" != "3" ]; then
  echo "подсказка: AppleFnUsageType=${CURRENT}, нужно 3 — System Settings → Keyboard → Press 🌐 key to → Start Dictation (Press 🌐 Twice); проверка: fntap --check"
fi
