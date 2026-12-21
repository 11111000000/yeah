# Глубокий анализ Emacs-агентов — этап 2

> **Дата:** 2026-12-11. Продолжение `docs/archive/EMACS-AGENTS-LIST.md` (этап 1).
> Метод: чтение исходников из клонов `../emacs-agents-research/`
> (обновлены 2026-12-11), README/DESIGN/SECURITY и структуры пакетов;
> структурный срез признаков (инструменты, разрешения, журнал,
> компакция, субагенты, MCP/ACP, песочница, тесты, CI). Ни один агент,
> кроме Yeah, не запускался — это анализ по исходникам, не по прогону.
> Числа звёзд и дат — GitHub API, 2026-12-11.

## 0. Сводная матрица

| Агент | Где цикл | Модель | Инструменты | Разрешения | История | Компакция | Субагенты | Протоколы | Тесты/CI |
|---|---|---|---|---|---|---|---|---|---|
| ellama | живой Emacs | `llm` (любой провайдер) | tools + DLP | policy + DLP + irreversible block | сессии, resume | авто перед выходом из окна | task tool | — | 56 тестов / CI |
| efrit | живой Emacs | Anthropic API | Elisp-исполнение + allowlist shell | allowlist команд; Elisp без валидации | session history | — | — | — | 45 / CI |
| gptel-agent | живой Emacs | gptel (любой) | Bash, Eval, файлы, веб, MCP | y/n-подтверждения | буфер gptel | деструктивная (замена буфера) | executor/researcher/introspector | MCP (через gptel) | 3 / CI |
| macher | живой Emacs | gptel | read/search/edit → патч | workspace-граница проекта, без per-call | патч в памяти | — | — | — | 8 / CI×3 |
| superchat | живой Emacs | свой bridge (pi-ai port, curl) | eval_elisp, буферы, grep, shell, describe, recall/note | 3 уровня: read-only/ask/auto | Tape: SQLite append-only (триггер запрещает UPDATE/DELETE) | якоря + view, recall | — | — | 23 / нет CI |
| magent | живой Emacs | gptel + Codex через ACP | tools + action-API | permission allow/deny/ask, eval всегда approval | session + audit | — | job'ы, child-циклы | ACP-сервер | 10 / CI×7 |
| greger | живой Emacs | Anthropic (только Claude) | правки, shell (safe-list), веб | safe-list без подтверждения, остальное — подтверждение | git-коммиты (lineage) + чат-файл | — | — | — | 7 / CI |
| macher-agent | живой Emacs, буферы | gptel | VFS + sandboxed Elisp (PTC) | tool-scoping per skill | VFS-контекст, диффы | очистка истории tool calls | sentinels, VFS-изоляция, слияние диффов | — | 1 / нет |
| devops.el | живой Emacs | ЛЛМ | org-babel блоки как tools (tools.org), TRAMP | org-исполнение, async | org-файл | — | — | — | 0 / CI×2 |
| gptel-agent-harness | живой Emacs | gptel | bounded Bash (timeout, truncation), enhanced tools | наследует gptel-agent | автосохранение сессий | авто по порогу 70% | на дешёвой модели | MCP | 26 / CI |
| lispm | живой Emacs («Emacs — харнесс») | OpenAI/Anthropic своё API | `lispm-deftool`, MCP | org TODO: WAITING→APPROVED/DENIED | org-транскрипт + git (каждый turn — коммит) | очистка → память → summary → новый файл | ask_agent/send_message | MCP | 0 / CI |
| i.ar | контейнер Podman | Ollama (локально) | файлы, processes, eval | контейнер = граница | personalization-репо: knowledge/tasks/audit | — | агенты (darwin, gardener), loop N циклов | — | 0 / нет |
| emacs-agent | живой Emacs | gptel | один unrestricted eval_elisp | честно: без границы | журнал, персистентность, recovery | с бюджетом | — | — | 37 / нет CI |
| scalpel | живой Emacs | своё (backend-детект) | deterministic locate: LSP/tree-sitter | boundary lock; shell всегда подтверждение | session recording + rollback | — | — | — | 0 / CI |
| emacs-copilot-agent | живой Emacs | Anthropic/Gemini/Qwen | read/shell/search/edit | базовые подтверждения | chat-буфер | — | — | — | 9 / CI |
| Yeah | отдельный чистый Emacs (`-Q --batch`) | gptel (адаптер) | типизированный реестр, валидация при регистрации | политика по риску, always→правило | append-only JSONL | pruning-события, ничего не стирает | bounded delegation (offline есть, live красный) | ACP + MCP (stdio+HTTP) | map green 2026-12-11 |

## 1. ellama — самый зрелый агентный клиент

**Суть.** LLM-клиент, выросший в агентную систему: agent loops
(plan-and-act), инструменты, субагенты через task tool, скиллы,
blueprints, чтение `AGENTS.md`. 42 файла, ~37,5 тыс. строк, GNU ELPA +
MELPA, 965★ — самый тиражный в списке.

**Модель.** Библиотека `llm` (ahyatt): Ollama по умолчанию, OpenAI,
Anthropic и другие.

**Безопасность — сильная сторона.** Политики инструментов:
filesystem-проверки, edit-хуки, **DLP-сканирование** (LLM-классификация
утечек в `ellama-tools-dlp.el`: инциденты, статистика, session-bypass),
блокировка irreversible-действий; SRT-политика снимает обычные
подтверждения, но не блокировки.

**Компакция.** Автоматическая перед выходом за контекстное окно.

**Против Yeah.** Работает в живом Emacs (однопоточный риск), история —
сессии, не append-only-события; зато DLP и массовость установки —
преимущества, которых у Yeah нет.

## 2. efrit — противоположный полюс доверия

**Суть.** Claude-агент от Steve Yegge, «Pure Executor»: все решения
принимает модель, клиент только исполняет Elisp в живом Emacs. 132
файла, ~41 тыс. строк, 462★, v0.4.1.

**Безопасность.** SECURITY.md честен до конца: «Efrit trusts Claude to
execute arbitrary Elisp code in your Emacs… This is fundamentally
remote code execution». Shell — allowlist команд разработки. API-ключи
не отправляются; контекст (пользователь, буферы, проект) — отправляется.

**Против Yeah.** Противоположность по оси доверия: у efrit модель —
исполнительный орган с полными правами, у Yeah каждый эффект —
пермиссионный инструмент. efrit тиражнее и проще в освоении; Yeah
безопаснее по построению. Пять месяцев без коммитов.

## 3. gptel-agent — пресет, ставший стандартом

**Суть.** Пресет gptel (~3,2 тыс. строк): системный промпт + инструменты
(Bash, Eval, файлы, веб, MCP) + субагенты из Markdown/Org-файлов
(executor/researcher/introspector) + скиллы agentskills.io.

**Разрешения.** y/n-подтверждение всего, кроме чтения/поиска/fetch.

**Компакция.** Деструктивная: `gptel-agent-compact` заменяет текст
буфера сводкой (с предупреждением). Именно её Yeah отверг.

**Против Yeah.** Простейший вход в агентность (пресет gptel), богатая
экосистема скиллов; но нет политики эффектов, нет журнала-источника
истины, компакция стирает. Наша архитектура §12 прямо называет его
источником идей: декларативные агенты, интероп-скиллы, сильный промпт
компакции — взято; деструктивная компакция — отвергнуто.

## 4. macher — патч вместо действия

**Суть.** Editing-инструментарий на gptel: LLM читает/ищет проект,
предлагает правки патчем по многим файлам; изменения в памяти, на диск —
только по явному apply. Workspace ограничен текущим `project.el`.

**Против Yeah.** Меньше агент, больше «ручной привод» — осознанная
позиция автора («stay nimble when a heavier agentic stack is
undesired»). Это третий ответ на вопрос безопасности: не политика и не
доверие, а **отложенный эффект** (патч до применения). Yeah ближе к
интерактивному агенту, macher — к диалоговому редактору.

## 5. superchat — ближайший родственник Yeah

**Суть.** Агент в живом Emacs со слоистой архитектурой L0–L5 и контрактом
в SPEC.md. **Tape** — SQLite-файл, только append: триггер БД запрещает
UPDATE и DELETE; разговор — view от последнего якоря; контекст каждого
запроса пересобирается из Tape.

**Инструменты.** `eval_elisp`, буферы/файлы, grep/find, shell,
`describe` (доки любого пакета), `recall`/`note` (память), read-only SQL
по Tape.

**Скиллы через `/learn`.** Удачный код из ответа становится черновиком
инструмента с типизированными аргументами; черновик подтверждается
человеком. `/dream` — ночная чистка заметок.

**Фоновое.** follow_up, schedule, инбокс (переживает закрытие Emacs;
ничего не исполняется, пока Emacs закрыт).

**Разрешения.** Три уровня (read-only / ask / auto), y/n/a; вопрос не
блокирует Emacs.

**Против Yeah.** Совпадает в главном: append-only-история, скиллы,
слои, bounded-цикл (80 ответов, анти-зацикливание, retry на месте).
Расходится: живой Emacs (у Yeah — отдельный процесс), eval_elisp как
инструмент (у Yeah — запрет D4), SQLite против JSONL. Нет CI.

## 6. magent — мультиагентность и свой ACP

**Суть.** AI coding agent с job-моделью: родитель порождает детей,
ждёт, шлёт follow-up по job ID; дети — в том же gptel-цикле, опционально
Codex через ACP. **Сам поднимает ACP-сервер** (`magent-acp.el`) —
интеграция с agent-shell без внешнего моста.

**Разрешения.** Полноценная система: permission allow/deny/ask с
пересечениями, bypass-режим (eval всегда требует approval),
`magent-action` — доверенный Elisp, скиллы — только данные: «Markdown
never receives trusted Elisp execution authority».

**Против Yeah.** ACP-сервер в ядре и зрелые permissions — как у Yeah;
мультиагентность живее нашей (у нас live-путь делегации красный).
Но цикл — в живом Emacs, истории-источника истины нет.

## 7. greger.el — git как журнал

**Суть.** Claude-чат major mode: каждый чат — самодостаточный файл;
**каждое изменение агента — git-коммит** (lineage промптов и решений);
ветка на сессию. Инструменты: правки, shell, веб; safe-list команд без
подтверждения, остальное — с подтверждением. Prompt caching.

**Против Yeah.** Третий ответ на историю: не JSONL и не Tape, а сам
git. Прозрачно для ревью (Magit), но история разговоров и кода
перемешаны в одних коммитах. Claude-only; 11 месяцев тишины.

## 8. macher-agent — песочница и легион буферов

**Суть.** Харнесс на gptel+macher, целиком в буферах Emacs: субагенты —
sentinels; каждый — изолированный **VFS-контекст** (клон родительского);
правки — не деструктивны, сливаются unified-хвостом диффа; исполнение
Elisp — в sandbox (PTC); tool-scoping per skill через
`gptel-pre-tool-call-functions`; пайплайны-редьюсеры с приоритетами.

**Против Yeah.** Единственный с настоящей VFS-изоляцией субагентов и
массовым параллелизмом в одной сессии. Молодой (1 тест, нет CI), и
всё в живом Emacs.

## 9. devops.el — агент за инфраструктурой

**Суть.** «Infrastructure as org files»: `#+TARGET` → TRAMP; named
org-babel блоки из `tools.org` проекта = инструменты; async-сессии;
drift-анализ (отклонение реального состояния от описанного). ЛЛМ
ведёт org-документ инфраструктуры.

**Против Yeah.** Не кодинг-агент: вертикаль на DevOps. Показывает
масштаб нишевой специализации — у Yeah вертикаль «агент вообще».

## 10. gptel-agent-harness — надстройка с дисциплиной

**Суть.** v0.4 поверх gptel-agent: completion supervision, Plan/Build,
автосохранение/восстановление сессий, **автокомпакция по порогу
контекста** (70%), bounded Bash (тишина 120 с, SIGTERM→SIGKILL,
обрезка вывода 20 тыс. символов с хвостом), субагенты на дешёвой
модели.

**Против Yeah.** «Дисциплина поверх пресета»: много наших тем
(supervision, границы инструмента, дешёвые дети) — но без отдельного
процесса, без журнала-источника истины, поверх деструктивной базы.

## 11. lispm — Emacs как харнесс, философски самый близкий

**Суть.** DESIGN.org: «Emacs — the harness». Агент — живой Lisp-объект;
контекст — org-буфер (он же файл сессии, перечитывается на каждый
запрос); инструменты — Elisp (`lispm-deftool`); **approvals — org
TODO-состояния** (WAITING→APPROVED/DENIED); память — org-файлы под git,
**каждый turn — коммит**; компакция: очистка старых tool outputs →
память → summary → новый файл; rollback: undo + per-turn snapshots;
делегация ask_agent/send_message; MCP-инструменты; hooks/timers будят
агентов.

**Против Yeah.** Совпадает в цели (Emacs — среда агента, а не клиент),
расходится в исполнении: всё в живом Emacs, org как универсальный
носитель против нашего typed-реестра + JSONL. Самая красивая
концептуальная таблица соответствий «харнесс↔Emacs» в списке.

## 12. i.ar — агент в клетке

**Суть.** Self-modifying среда в hardened Podman-контейнере, локальные
LLЛМ через Ollama, без облака и телеметрии. Два режима: interactive
(gptel-чат) и `--loop` (N циклов с cooldown, Telegram-уведомления).
Personalization-репо: knowledge/, tasks/, **audit/**.

**Против Yeah.** Единственный с контейнерной изоляцией — честный ответ
на вопрос «где граница агента» (у нас: отдельный Emacs + права;
у efrit: доверие; у macher: патч). Плата: не интегрирован в рабочий
Emacs человека.

## 13. emacs-agent — честный минимальный полюс

**Суть.** gptel + **один unrestricted `eval_elisp`** в живом редакторе.
Сильная инженерия вокруг: steering (после батча), редактируемый pending
input, форки, FIFO-очередь, сериализация tool-оценок, компакция с
бюджетом, персистентность/восстановление (credentials не сохраняются).

**Security-раздел образцовой честности:** «eval_elisp can read secrets,
execute shell commands, change editor configuration and delete files
without confirmation… Project scoping, registered helpers and payload
bindings are not security boundaries».

**Против Yeah.** Минимализм против нашей полноты: один инструмент,
никакой политики — и признание этого прямо в README. Полезен как
контрольная точка: сколько можно убрать и остаться агентом.

## 14. scalpel — детерминированная хирургия

**Суть.** «LLM never locates code»: модель планирует и генерирует,
**локацию всегда разрешает LSP/tree-sitter/структурный скан** до
байтовых диапазонов; boundary lock; правки применяются без per-hunk
подтверждения, но видны в момент применения и откатываемы one-shot
rollback; shell — всегда подтверждение; redaction, bounded context,
sandboxed shell.

**Против Yeah.** Уникальная идея в списке: точность как замена
разрешения. Цепочка рассуждения: exactness → скорость → видимость →
откат. Против нашей модели «спроси до эффекта» — их «гарантируй
эффект, спрашивать не надо». Новый (0★, 25 тыс. строк, нет тестов).

## 15. emacs-copilot-agent — простой перенос Copilot Chat

**Суть.** Chat-буфер + tool calling (read/shell/search/edit),
провайдеры Anthropic/Gemini/Qwen, TRAMP: инструменты исполняются на
удалённом хосте. 6,9 тыс. строк, тесты, CI.

**Против Yeah.** Минимальный VSCode-like агент; интересен только
TRAMP-трюком — у Yeah удалённость не решена.

## 16. Yeah — наш ответ

**Суть.** Единственный в списке с **отдельным чистым служебным Emacs**
(`-Q --batch`): редактор не ждёт никогда, мост к живым буферам выключен
по умолчанию. Типизированный реестр инструментов (валидация при
регистрации, не в бою), политика разрешений по объявленному риску
(last matching rule, «всегда» становится правилом сессии), append-only
JSONL-журнал (контекст, интерфейс, стоимость — проекции событий),
компакция с pruning-событиями, bounded delegation, ACP+MCP (stdio+HTTP),
интеграция с Paseo. Map: green, 2026-12-11.

**Открытое против них.** Live-путь делегации красный (2026-12-10:
дети порождаются, ходы не стартуют);placements ещё развиваются;
массовости установки нет.

## Синтез: пять осей, на которых расходится список

1. **Где живёт цикл.** Живой Emacs (14 из 16) против отдельного
   процесса (Yeah) и контейнера (i.ar). Полюс Yeah уникален.
2. **Кому доверяем эффект.** Доверие модели (efrit, emacs-agent) против
   политики разрешений (Yeah, magent, ellama, superchat) против
   отложенного патча (macher, отчасти macher-agent) против
   детерминированной локации (scalpel) против клетки (i.ar).
3. **Что такое история.** Буфер/сессия (gptel-agent, ellama) против
   append-only журнала (Yeah: JSONL; superchat: SQLite Tape) против
   git-коммитов (greger, lispm) против VFS-диффов (macher-agent).
4. **Компакция.** Деструктивная замена (gptel-agent) против порога
   с сохранением сессии (gptel-agent-harness, ellama) против
   якорей+view (superchat) против многоступенчатой (lispm) против
   pruning-событий (Yeah).
5. **Протоколы.** ACP-сервер поднимают только Yeah и magent; MCP —
   gptel-agent (через gptel), ellama, lispm, Yeah; остальные —
   только собственный UI.

## Что взять в этап 3 (сравнение)

- Критерии для страницы: цикл, инструменты+валидация, разрешения,
  история+компакция, субагенты, протоколы, тесты, живость.
- Честные зачёты в пользу других: DLP у ellama; VFS-изоляция у
  macher-agent; git-lineage у greger; детерминированная локация у
  scalpel; ACP + мультиагентность у magent; контейнер у i.ar;
  Tape+скиллы у superchat; org-харнесс у lispm.
- Честные зачёты в пользу Yeah: отдельный процесс; типизированный
  реестр; append-only JSONL как источник истины; ACP+MCP;
  машинная проверка (map green).
