#!/bin/bash
# Удаление FnTap: снять LaunchAgent, убрать plist, приложение, симлинк и снимок.
# Лог остаётся. Настройка не трогается без --restore-fn.
#   ./uninstall.sh               удалить без изменения настройки
#   ./uninstall.sh --restore-fn  вернуть значение из снимка установки
set -euo pipefail

cd "$(dirname "$0")"
# FNTAP_LABEL — только для изолированных IT (см. install.sh): обычный
# uninstall без переменной снимает прежний dev.nysalabs.fntap.
LABEL="${FNTAP_LABEL:-dev.nysalabs.fntap}"
BUNDLE_ID="$LABEL"
DEST="${HOME}/Applications/FnTap.app"
PLIST="${HOME}/Library/LaunchAgents/${LABEL}.plist"
SNAPDIR="${HOME}/Library/Application Support/FnTap"
SNAP="${SNAPDIR}/fn-usage-before"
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

read_fn_usage() {
  local v
  v="$(defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null || true)"
  if printf '%s' "${v}" | grep -Eq '^-?[0-9]+$'; then
    printf '%s' "${v}"
  else
    printf 'unset'
  fi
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

# Откат настройки по снимку — до bootout и любого удаления: ошибка helper'а
# или проверки оставляет и снимок, и файлы, и запущенного агента на месте.
# Helper берётся из установленного приложения, пока оно ещё не удалено.
if [ "${RESTORE}" = 1 ]; then
  if [ "${SNAP_VALUE}" = unset ]; then
    DEL_ERR="${SNAPDIR}/.fnusage-delete.$$"
    if ! defaults delete com.apple.HIToolbox AppleFnUsageType 2>"${DEL_ERR}"; then
      echo "uninstall.sh: defaults delete AppleFnUsageType не удался: $(cat "${DEL_ERR}"); снимок сохранён: ${SNAP}" >&2
      rm -f "${DEL_ERR}"
      exit 1
    fi
    rm -f "${DEL_ERR}"
    VERIFY="$(read_fn_usage)"
    if [ "${VERIFY}" != unset ]; then
      echo "uninstall.sh: после defaults delete AppleFnUsageType=${VERIFY}, ключа нет; снимок сохранён: ${SNAP}" >&2
      exit 1
    fi
  else
    HELPER="${FNTAP_FNUSAGE_HELPER:-${DEST}/Contents/Helpers/fntap-fnusage}"
    if [ ! -x "${HELPER}" ]; then
      echo "uninstall.sh: helper настройки не исполняемый: ${HELPER}; снимок и файлы сохранены" >&2
      exit 1
    fi
    HELPER_ERR="${SNAPDIR}/.fnusage-helper.$$"
    if ! "${HELPER}" set "${SNAP_VALUE}" 2>"${HELPER_ERR}"; then
      echo "uninstall.sh: helper не восстановил AppleFnUsageType=${SNAP_VALUE}: $(cat "${HELPER_ERR}"); снимок сохранён: ${SNAP}" >&2
      rm -f "${HELPER_ERR}"
      exit 1
    fi
    rm -f "${HELPER_ERR}"
    VERIFY="$(read_fn_usage)"
    if [ "${VERIFY}" != "${SNAP_VALUE}" ]; then
      echo "uninstall.sh: после helper AppleFnUsageType=${VERIFY}, ожидалось ${SNAP_VALUE}; снимок сохранён: ${SNAP}" >&2
      exit 1
    fi
  fi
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

rm -f "${PLIST}"
rm -rf "${DEST}"
if [ -L "${LINK}" ]; then rm -f "${LINK}"; fi
rm -f "${SNAP}"

echo "удалено: ${DEST}"
echo "удалён LaunchAgent: ${PLIST}"
if [ "${RESTORE}" = 1 ]; then
  echo "настройка AppleFnUsageType возвращена к снимку: ${SNAP_VALUE}"
fi
