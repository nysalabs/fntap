---
title: "FnTap: план путей README и GitHub Wiki"
summary: "Матрица путей задачи fntap-readme-wiki: короткий README не длиннее 120 строк, страницы вики Home/How-it-works/CLI/Troubleshooting/Migration/Differences/Building/Russian/_Sidebar, метаданные репозитория, регресс tests/run.sh; гейт шага 0 и чек-лист шага 2"
topic: fntap
kind: notes
created: 2026-12-26
updated: 2026-12-26
---

# План путей: FnTap README и вики (fntap-readme-wiki)

Вход для шагов 3–5. Задача — только документация и метаданные GitHub;
поведение, код и CLI не меняются. Поведение человека не меняется, поэтому
пути ниже — чтение и установка по документации, а не нажатия 🌐.

## Шаг 0: факты сверены с диском и GitHub (2026-12-26)

| Проверка | Факт |
|---|---|
| `wc -l README.md` | 243 строки — как в постановке |
| Разделы старого README | Requirements (15), Install (21) + детали `start`/`--check` (37–62), Stop and uninstall (64), What it does (84), CLI (107), Migrating (126), How it works (170), Differences (189), Limitations (201), Development (211), License (241) |
| `gh api repos/nysalabs/fntap` | `has_wiki: true`, `description` уже задан («FnTap: switch keyboard layouts with a single tap of the Globe key»), `topics: []`, `homepage: null` — расходится с постановкой «описания нет»: описание есть, нет топиков и homepage |
| Вики инициализирована? | Нет: `git ls-remote https://github.com/nysalabs/fntap.wiki.git` → `Repository not found`, код 128. `has_wiki: true` означает лишь включённую функцию |
| Ловушка HTTP 200 | `curl -L https://github.com/nysalabs/fntap/wiki` → 200, но финальный URL — корень репозитория: неинициализированная вики редиректит на главную. Одного «200» мало, нужна проверка финального URL `/wiki/<Страница>` и содержимого |
| Базовый прогон | `./tests/run.sh` → `ok=29 err=0`, rc 0, 17,97 с; записи в журнале прогонов для текущего дерева нет, поэтому гонялся сам |
| Команды README ↔ `src/` | `src/main.swift:23-31` (usage) и `:233-238` (разбор): `start`, `stop`, `--help/-h`, `--version`, `--check`, `--debug`; версия `0.1.0` — `src/main.swift:11`; неизвестный аргумент — код 2 |
| Команды brew | В `src/` нет и быть не должно: это формула и Homebrew. Шаблон формулы — `scripts/release.sh:42-57` (`bin.install`/`libexec.install`); живой `brew tap`/`trust`/`install` подтверждён PUB-3 в TESTING.md (26.12). `brew trust` ни один тест не утверждает — строку в блоке установки надо сохранить явно |
| Скрипты и тесты на README | `tests/run.sh` ST-3 (строки 379–387): требует в README дословно `brew tap nysalabs/tap`, `brew install nysalabs/tap/fntap`, `brew uninstall fntap`, `fntap start`, `fntap stop`, `--check` **и** `migrat*`, `QuietGlobe`, `Globe Switcher`. Последние три — скрытая связка: перенос разделов Migration/Differences в вики без этих литералов в коротком README краснит ST-3. Либо одна строка-ссылка с этими словами в README, либо правка ST-3 и TESTING.md тем же коммитом (граница задачи «тесты не меняются» — решение main/dev, на шаге 5 фиксируется как факт). ST-2 сканирует README и `tests/plans/` на личные пути; ST-1 разрешает литерал SPI только в белом списке файлов, включая README |
| `scenarios.md:25` | Строка GitHub: «README на английском» — после русского раздела станет неточностью; в задаче помечена условно («только если потребуется по факту») |
| `terms-check.sh` (база) | По всему `~/ai-agent` уже rc=1, 24 новых находки в чужих файлах (`work/…`); по `apps/fntap` — 0. Шаг 5 считает дельту по изменённым файлам задачи, а не весь репозиторий |
| Пороги `code-practices` | Новых `src/`-файлов и модулей нет, README только уменьшается: пороги не задеты. `TESTING.md` есть, пути описаны там и здесь |

## Пути пользователя

| Путь | Что должно произойти | Чем проверяется | Статус |
|---|---|---|---|
| D1. Нашёл по проблеме | Поиск находит `nysalabs/fntap` по Globe/HUD/первому символу; в первых абзацах README названы проблема и результат | D-чеклист: фразы проблемы EN/RU в README (критерий 1) | ждёт dev |
| D2. Поставил по README | Блок установки дословно: `brew tap`, `brew trust`, `brew install nysalabs/tap/fntap`, `fntap start`, `fntap --check`; требования macOS 13+, Homebrew, ≥ 2 раскладок | grep блока; сверка с `src/main.swift` и PUB-3 | ждёт dev |
| D3. Остановил и удалил | `fntap stop` возвращает настройку по снимку; `brew uninstall fntap` отдельно; `stop` ≠ удаление пакета | grep; сверка с S7 в `scenarios.md` | ждёт dev |
| D4. Русскоязычный вход | Короткий блок «По-русски» и страница Russian: «плашка переключения раскладки по Globe», «убрать плашку», «без Accessibility и Input Monitoring» | grep трёх фраз дословно (критерий 1) | ждёт dev |
| D5. Ушёл в подробности | How it works, CLI, Migration, Differences, Building открываются из README ссылками на вики; ни одна ссылка не редиректит на корень репозитория | Извлечь все wiki-ссылки из README; `curl -L -w %{url_effective}` по каждой: финальный URL содержит `/wiki/<Страница>`, код 200 | ждёт dev |
| D6. Миграция со старых скриптов | Порядок из старого раздела перенесён без потери шагов и команд | Сверка по токенам (ниже) со старым README в git-истории | ждёт dev |
| D7. Сравнение с конкурентами | Differences: QuietGlobe и Globe Switcher с теми же утверждениями, без новых непроверенных | Сверка по токенам; ST-3 литералы | ждёт dev |
| D8. Сборка из исходников | Building: `./build.sh`, `./tests/run.sh`, `./scripts/release.sh`, состав архива | Сверка с `build.sh`/`scripts/release.sh` | ждёт dev |
| D9. Проблемы и ограничения | Troubleshooting собран из Limitations и граничных случаев старого README; ничего не выдумано сверх источника | Построчная сверка с Limitations/What it does | ждёт dev |
| D10. Метаданные репозитория | `description` непустое, `homepage` — URL вики, `topics` содержит все 9 из задачи, включая `globe-key`, `keyboard-layout`, `input-source` | `gh api repos/nysalabs/fntap --jq '{has_wiki,description,topics,homepage}'` | ждёт dev |

Окон на просмотр под замком нет: экрана нет, документация не меняет
поведение. Живых нажатий 🌐 шаг 5 не требует.

## Перенос фактов: токены старого README → вики

Каждый токен обязан встретиться в вики (в той же формулировке или
ближайшей), ни одного нового утверждения без источника в старом README,
`scenarios.md` или коде:

- CLI: `start`/`stop`/`--check`/`--version`/`--help`/`--debug`, коды 0/1/2,
  «unknown option»/«unexpected argument», одна foreground-копия запрещена
  при загруженном LaunchAgent.
- Тайминги: двойной тап 0,40 с, удержание дольше 0,65 с — не тап,
  Caps Lock не отменяет, модификатор/клавиша/мышь отменяют.
- Настройка: `AppleFnUsageType` = 3, снимок `unset` или число, helper
  `fntap-fnusage`, каталоги `libexec`/`Helpers`, значение 3 не пишет агент.
- Файлы: `~/Library/LaunchAgents/dev.nysalabs.fntap.plist`,
  `~/Library/Application Support/FnTap/fn-usage-before`,
  `~/Library/Logs/FnTap/agent.log` (домашние пути с `~` — не личные).
- Установка: `brew tap nysalabs/tap`, `brew trust nysalabs/tap`,
  `brew install nysalabs/tap/fntap`, `brew uninstall fntap`, бинарь в `bin`,
  helper в `libexec`, версия `0.1.0`, macOS 13+, arm64+x86_64.
- Миграция: `~/Applications/FnTap.app`, `~/.local/bin/fntap`, полный путь
  `"$(brew --prefix)/bin/fntap" stop`, удаление старых копий до первого
  `start`.
- Границы: только раскладки, не методы ввода; secure input и экран входа
  могут скрывать события; без диктовки двойной тап всё равно возвращает
  раскладку; проверено на macOS 27.0 Apple Silicon.

## Чек-лист шага 5 (по критерию готовности)

1. `wc -l README.md` ≤ 120; первый экран: проблема и результат (одиночный
   тап Globe/Fn, без плашки и HUD, первый символ остаётся, Fn-сочетания и
   диктовка работают), установка, `start`/`stop`, требования, ограничения,
   лицензия MIT, русский блок с тремя фразами дословно.
2. ST-3 из `tests/run.sh`: все литералы на месте (включая решение по
   `migrat*`/`QuietGlobe`/`Globe Switcher`) и `./tests/run.sh` →
   `ok=N err=0` (база шага 0: `ok=29 err=0`).
3. Вики: `git ls-remote` вики-репозитория отдаёт HEAD; клон в `$TMPDIR/opencode/`
   содержит ровно страницы Home, How-it-works, CLI, Troubleshooting,
   Migration, Differences, Building, Russian, `_Sidebar` (имена файлов
   `*.md`); каждая страница открывается по URL с финальным адресом
   `/wiki/<Страница>` (не редирект на корень), код 200, заголовок совпадает.
4. Ссылки из нового README: все извлечены, дубли убраны, каждая проверена
   как в п. 3; битых якорей на удалённые заголовки README в репозитории нет
   (`rg` по `README.md#` и именам старых заголовков в `*.md` проекта).
5. Факты: токены из таблицы выше найдены поиском по клону вики; новые
   утверждения сверены с источником.
6. Метаданные: `gh api repos/nysalabs/fntap --jq '{has_wiki,description,topics,homepage}'`
   — `has_wiki: true`, `description` непустой, `homepage` равен URL вики,
   `topics` ⊇ {macos, keyboard-layout, input-source, globe-key, fn-key,
   keyboard-switcher, macos-app, swift, homebrew}.
7. Секреты и личные пути: ST-2 зелёный; `rg` по новому README и клону вики
   на абсолютный личный путь домашнего каталога и на
   `token|secret|password|api[_-]?key` — пусто (кроме
   честных упоминаний отсутствия сети/ключей, если будут, — разбор по месту).
8. `bash scripts/terms-check.sh`: находок по изменённым файлам задачи нет;
   общий фон репозитория (24 чужие находки на шаге 0) в вердикт не идёт,
   дельта «до/после» — да.
9. Документы рядом: `scenarios.md:25` и формулировки ST-3/P19 в
   `TESTING.md` не противоречат новому README (русский раздел, вики) —
   либо поправлены, либо оставленная формулировка обоснована строкой в
   отчёте шага 5.
10. Порядок публикации: вердикт `reviewer` по внешнему тексту (шаг 6а)
    получен до пуша вики и README; пустой/черновой вариант вики не
    публикуется.
