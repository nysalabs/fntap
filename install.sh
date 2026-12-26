#!/bin/bash
# Установка FnTap: сборка, ~/Applications, LaunchAgent, снимок и запись настройки.
#   ./install.sh              установить и запустить
#   ./install.sh --no-build   взять готовый FnTap.app
set -euo pipefail

cd "$(dirname "$0")"
# FNTAP_LABEL — только для изолированных IT: домен launchd gui/<uid> общий
# на пользователя и HOME его не изолирует, поэтому тестам нужен свой label.
LABEL="${FNTAP_LABEL:-dev.nysalabs.fntap}"
BUNDLE_ID="$LABEL"
DEST="${HOME}/Applications/FnTap.app"
PLIST="${HOME}/Library/LaunchAgents/${LABEL}.plist"
LOGDIR="${HOME}/Library/Logs/FnTap"
LOG="${LOGDIR}/agent.log"
SNAPDIR="${HOME}/Library/Application Support/FnTap"
SNAP="${SNAPDIR}/fn-usage-before"
LINK="${HOME}/.local/bin/fntap"
TARGET="${DEST}/Contents/MacOS/fntap"
HELPER="${FNTAP_FNUSAGE_HELPER:-FnTap.app/Contents/Helpers/fntap-fnusage}"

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
  BUNDLE_ID="${BUNDLE_ID}" ./build.sh
else
  APP_ID="$(bundle_id_of "FnTap.app")"
  if [ "${APP_ID}" != "${BUNDLE_ID}" ]; then
    echo "install.sh: FnTap.app собран с id '${APP_ID}', а нужен '${BUNDLE_ID}'. Соберите ./build.sh." >&2
    exit 1
  fi
  if [ ! -x "FnTap.app/Contents/MacOS/fntap" ]; then
    echo "install.sh: FnTap.app/Contents/MacOS/fntap не исполняемый. Соберите ./build.sh." >&2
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

# Helper системной настройки обязателен и проверяется до снимка и любых
# изменений: нет helper'а — ошибка, снимок не создаётся, ничего не тронуто.
# (Переменная FNTAP_FNUSAGE_HELPER — только для изолированных IT-тестов.)
if [ ! -x "${HELPER}" ]; then
  echo "install.sh: helper настройки не исполняемый: ${HELPER}. Соберите ./build.sh." >&2
  exit 1
fi

# Снимок настройки один раз: повторный install его не перезаписывает.
mkdir -p "${SNAPDIR}"
if [ ! -e "${SNAP}" ]; then
  CURRENT="$(read_fn_usage)"
  printf '%s\n' "${CURRENT}" > "${SNAP}.tmp.$$"
  mv "${SNAP}.tmp.$$" "${SNAP}"
fi

# Выставить AppleFnUsageType=3 системным вызовом настройки (как в System
# Settings) через helper и проверить чтением — до снятия старого агента и
# замены приложения: при ошибке старый агент и файлы не тронуты, уже
# созданный снимок остаётся (по нему --restore-fn вернёт прежнее значение).
HELPER_ERR="${SNAPDIR}/.fnusage-helper.$$"
if ! "${HELPER}" set 3 2>"${HELPER_ERR}"; then
  echo "install.sh: helper не выставил AppleFnUsageType=3: $(cat "${HELPER_ERR}")" >&2
  rm -f "${HELPER_ERR}"
  exit 1
fi
rm -f "${HELPER_ERR}"
VERIFY=""
for attempt in 1 2 3 4 5; do
  VERIFY="$(read_fn_usage)"
  if [ "${VERIFY}" = "3" ]; then
    break
  fi
  sleep 1
done
if [ "${VERIFY}" != "3" ]; then
  echo "install.sh: после helper AppleFnUsageType=${VERIFY}, ожидалось 3; агент не заменён" >&2
  exit 1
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

# Plist собирает PlistBuddy: пути со спецсимволами XML экранировать не нужно.
# Lint временного файла — до mv: битый plist не должен остаться в LaunchAgents.
PLIST_TMP="${PLIST}.tmp.$$"
rm -f "${PLIST_TMP}"
plutil -create xml1 "${PLIST_TMP}" >/dev/null
/usr/libexec/PlistBuddy \
  -c "Add :Label string ${LABEL}" \
  -c "Add :ProgramArguments array" \
  -c "Add :ProgramArguments:0 string ${TARGET}" \
  -c "Add :RunAtLoad bool true" \
  -c "Add :KeepAlive bool true" \
  -c "Add :StandardOutPath string ${LOG}" \
  -c "Add :StandardErrorPath string ${LOG}" \
  -c "Add :ProcessType string Interactive" \
  "${PLIST_TMP}"
if ! plutil -lint "${PLIST_TMP}" >/dev/null 2>&1; then
  echo "install.sh: новый plist не проходит plutil -lint, в LaunchAgents не ставлю: ${PLIST_TMP}" >&2
  rm -f "${PLIST_TMP}"
  exit 1
fi
mv "${PLIST_TMP}" "${PLIST}"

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
if [ "${CURRENT}" = "3" ]; then
  echo "AppleFnUsageType: 3"
else
  echo "подсказка: AppleFnUsageType=${CURRENT}, нужно 3 — System Settings → Keyboard → Press 🌐 key to → Start Dictation (Press 🌐 Twice); проверка: fntap --check"
fi
