#!/bin/bash
# Удаление FnTap: снять LaunchAgent, убрать plist, приложение, симлинк и снимок.
# Лог остаётся. Настройка не трогается без --restore-fn.
#   ./uninstall.sh               удалить без изменения настройки
#   ./uninstall.sh --restore-fn  вернуть значение из снимка установки
set -euo pipefail

cd "$(dirname "$0")"
LABEL="dev.nysalabs.fntap"
BUNDLE_ID="$LABEL"
DEST="${HOME}/Applications/FnTap.app"
PLIST="${HOME}/Library/LaunchAgents/${LABEL}.plist"
SNAP="${HOME}/Library/Application Support/FnTap/fn-usage-before"
LINK="${HOME}/.local/bin/fntap"
TARGET="${DEST}/Contents/MacOS/fntap"

RESTORE=0
for arg in "$@"; do
  case "$arg" in
    --restore-fn) RESTORE=1 ;;
    *) echo "uninstall.sh: неизвестный аргумент: ${arg}" >&2; exit 1 ;;
  esac
done

bundle_id_of() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}

# --restore-fn без снимка: код 1, ничего не удалено.
SNAP_VALUE=""
if [ "${RESTORE}" = 1 ]; then
  if [ ! -f "${SNAP}" ]; then
    echo "uninstall.sh: нет снимка ${SNAP}, настройку восстановить не с чего; ничего не удалено" >&2
    exit 1
  fi
  SNAP_VALUE="$(head -n 1 "${SNAP}" | tr -d ' \r')"
  if [ "${SNAP_VALUE}" != unset ] && ! printf '%s' "${SNAP_VALUE}" | grep -Eq '^-?[0-9]+$'; then
    echo "uninstall.sh: снимок повреждён (${SNAP_VALUE}), ничего не удалено" >&2
    exit 1
  fi
fi

# Чужие приложение и симлинк не сносятся.
if [ -e "${DEST}" ]; then
  DEST_ID="$(bundle_id_of "${DEST}")"
  if [ "${DEST_ID}" != "${BUNDLE_ID}" ]; then
    echo "uninstall.sh: по пути ${DEST} чужое приложение (${DEST_ID}), не удаляю" >&2
    exit 1
  fi
fi
if [ -L "${LINK}" ]; then
  LINK_TARGET="$(readlink "${LINK}")"
  if [ "${LINK_TARGET}" != "${TARGET}" ]; then
    echo "uninstall.sh: ${LINK} указывает не на FnTap (${LINK_TARGET}), не удаляю" >&2
    exit 1
  fi
elif [ -e "${LINK}" ]; then
  echo "uninstall.sh: ${LINK} не симлинк, не удаляю" >&2
  exit 1
fi

ANYTHING=0
for p in "${PLIST}" "${DEST}" "${LINK}" "${SNAP}"; do
  if [ -e "${p}" ] || [ -L "${p}" ]; then
    ANYTHING=1
  fi
done
if [ "${ANYTHING}" = 0 ]; then
  echo "нечего удалять"
  exit 0
fi

# Снять агента, затем добить только свой процесс, если bootout его не дождался.
# bootout первым: иначе KeepAlive поднимет убитый процесс снова. Файлы ниже
# удаляются сразу после этого цикла, окна респавна не остаётся.
if [ -e "${PLIST}" ]; then
  launchctl bootout "gui/$(id -u)" "${PLIST}" >/dev/null 2>&1 || true
fi
launchctl bootout "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 || true
for attempt in 1 2 3 4 5; do
  OWN_PIDS=""
  for pid in $(pgrep -f "${TARGET}" 2>/dev/null || true); do
    # Чужой процесс под тот же шаблон не трогаем: путь исполняемого файла
    # обязан совпасть с TARGET целиком (первый токен ps command=).
    CMD="$(/bin/ps -p "${pid}" -o command= 2>/dev/null || true)"
    EXE="$(printf '%s' "${CMD}" | awk '{print $1}')"
    if [ "${EXE}" = "${TARGET}" ]; then
      OWN_PIDS="${OWN_PIDS} ${pid}"
    fi
  done
  if [ -z "${OWN_PIDS}" ]; then
    break
  fi
  # shellcheck disable=SC2086
  kill ${OWN_PIDS} >/dev/null 2>&1 || true
  sleep 1
done

# Откат настройки по снимку — до удаления снимка; ошибка defaults оставляет
# снимок на месте для повтора.
if [ "${RESTORE}" = 1 ]; then
  if [ "${SNAP_VALUE}" = unset ]; then
    defaults delete com.apple.HIToolbox AppleFnUsageType >/dev/null 2>&1 || true
  else
    if ! defaults write com.apple.HIToolbox AppleFnUsageType "${SNAP_VALUE}"; then
      echo "uninstall.sh: defaults write не удался, снимок сохранён: ${SNAP}" >&2
      exit 1
    fi
  fi
fi

rm -f "${PLIST}"
rm -rf "${DEST}"
if [ -L "${LINK}" ]; then rm -f "${LINK}"; fi
rm -f "${SNAP}"

echo "удалено: ${DEST}"
echo "удалён LaunchAgent: ${PLIST}"
if [ "${RESTORE}" = 1 ]; then
  echo "настройка AppleFnUsageType возвращена к снимку: ${SNAP_VALUE}"
fi
