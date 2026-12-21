# Реестр Emacs-агентов — этап 1 исследования

> **Дата:** 2026-12-11. **Цель:** полный список работающих агентов и
> автоматизированных систем взаимодействия с ЛМ в Emacs, как основа для
> страницы сравнения на сайте (этапы: 1 — список, 2 — глубокий анализ,
> 3 — сравнение, 4 — публикация). «Работает» здесь оценено по объективным
> сигналам — свежие коммиты, сборка MELPA/GNU ELPA, звёзды GitHub, —
> а не личным запуском: из перечисленного запускались только Yeah и
> поверхностно gptel-agent. Числа собраны 2026-12-11.

## Критерии включения

**Включаем** системы, в которых цикл агента (модель → план → вызов
инструментов → результат → следующий шаг) исполняется в Emacs или
Emacs является средой исполнения инструментов: агентов, харнесы,
автоматизированные рабочие процессы с ЛМ.

**Исключаем** интерфейсы и обёртки к внешним агентам (ACP/CLI-клиенты,
фронтенды к Claude Code, aider, Codex, Pi и другим бинарникам): по
решению владельца они не являются предметом сравнения. Также исключаем
библиотеки и утилиты экосистемы, не содержащие цикла агента.

## A. Агенты и харнесы — ядро будущего сравнения

| # | Агент | Автор | Версия | Сигналы живости | Что это |
|---|---|---|---|---|---|
| 1 | [ellama](https://github.com/s-kostyaev/ellama) | s-kostyaev | 1.34.2 (MELPA 2026-12-10, GNU ELPA) | 965★, коммиты 2026-12-10 | LLM-клиент с agent loops: план, инструменты, субагенты, DLP-политики, `ellama-setup-agentic-coding`; ~18,7 тыс. строк Elisp |
| 2 | [efrit](https://github.com/steveyegge/efrit) | steveyegge | 0.4.1 | 462★, последний коммит 2026-07-04 | Claude-агент в Emacs: «zero client-side intelligence» — все решения принимает модель, Efrit исполняет; исполняет сгенерированный код в Emacs |
| 3 | [gptel-agent](https://github.com/karthink/gptel-agent) | karthink | 0.0.1 (MELPA 2026-12-05) | 326★, коммиты 2026-12-05 | Пресет-агент на gptel: инструменты (Bash, Eval, файлы, веб), субагенты executor/researcher/introspector, скиллы agentskills.io, компакция; ~3,2 тыс. строк |
| 4 | [macher](https://github.com/kmontag/macher) | kmontag | 0.5.2 (MELPA 2026-11-07) | 163★, коммиты 2026-11-07 | Project-aware multi-file LLM-редактирование: чтение/поиск проекта, патчи по многим файлам |
| 5 | [superchat](https://github.com/yibie/superchat) | yibie | 2.1.0 | 91★, коммиты 2026-12-05 | Агент в Emacs: цикл в процессе Emacs, Tape (append-only запись), скиллы через `/learn`, таймеры, инбокс, фоновые запуски; ~7,4 тыс. строк |
| 6 | [magent](https://github.com/Jamie-Cui/magent) | Jamie-Cui | MELPA 2026-11-29 | 49★, коммиты 2026-12-01 | AI coding agent с мультиагентной архитектурой, permission-based tool access, gptel; тесты и coverage в CI |
| 7 | [greger.el](https://github.com/andreasjansson/greger.el) | andreasjansson | 0.1.0 (MELPA 2025-07-04) | 41★, последний коммит 2026-01-24 | Agentic coding: Claude с инструментами (правка кода, шелл, веб); чаты — самодостаточные файлы |
| 8 | [macher-agent](https://github.com/elij/macher-agent) | elij | — | 35★, коммиты 2026-12-08 | Харнесс на gptel+macher: субагенты-стражи (sentinels) в буферах, VFS-песочница, sandboxed Elisp, точечная связь субагентов |
| 9 | [devops.el](https://github.com/kpassapk/devops.el) | kpassapk | 0.1.0 (MELPA: devops, 2026-12-03) | 31★, коммиты 2026-12-03 | Агент для инфраструктуры на Org: инструменты — именованные org-babel блоки из `tools.org` проекта |
| 10 | [gptel-agent-harness](https://github.com/beacoder/gptel-agent-harness) | beacoder | 0.4 (MELPA 2026-12-08) | 11★, коммиты 2026-12-08 | Харнесс поверх gptel-agent: completion supervision, Plan/Build, session persistence, enhanced tools; ~4,1 тыс. строк |
| 11 | [lispm](https://github.com/LispMachineLab/lispm) | LispMachineLab | 0.2.1 | 9★, коммиты 2026-12-07 | Агенты в Emacs: чат — Org-документ (он же контекст модели), инструменты — Elisp, approvals — TODO-состояния, память — Org+git, MCP, skills |
| 12 | [i.ar](https://github.com/randazzo-ignacio/i.ar) | randazzo-ignacio | — | 8★, коммиты 2026-09-10 | Self-modifying среда в Podman-контейнере, локальные LLM через Ollama, без облака |
| 13 | [emacs-agent](https://github.com/punzik/emacs-agent) | punzik | 0.1.0 | 0★, коммиты 2026-10-22 | Агент на gptel с одним unrestricted `eval_elisp` в живом редакторе: живые буферы, steering, форки, персистентные разговоры; ~5,9 тыс. строк |
| 14 | [scalpel](https://github.com/OverbearingPearl/scalpel) | OverbearingPearl | 0.0.1 | 0★, коммиты 2025-11-23 | Детерминированный агент: модель планирует и генерирует, локацию изменений всегда разрешают LSP/tree-sitter/скан, не модель |
| 15 | [emacs-copilot-agent](https://github.com/yuankuns/emacs-copilot-agent) | yuankuns | 0.1.0 | 0★, коммиты 2026-04-19 | Provider-agnostic агент с tool calling; инструменты исполняются на удалённом хосте через TRAMP |
| 16 | Yeah (наш) | 11111000000 | v0.10.2 | `./scripts/dev map` — green, 2026-12-11 | Харнесс: отдельный чистый служебный Emacs, типизированный реестр инструментов, политика разрешений, append-only JSONL-журнал, ACP+MCP |

Ранние или стагнирующие (в реестре для полноты, в сравнение не
обязаны войти): [lam](https://github.com/mavenlin/lam) (llm-agent-mode,
5★, 2025-10-07), [evolmacs](https://github.com/toracle/evolmacs)
(self-evolving agent, 0★, 2025-04-22).

## B. Пограничные: клиенты и автоматизации с агентными чертами

В ядро сравнения не входят, но для полноты ландшафта учитываются:

- **gptel** (karthink, MELPA 2026-11-30) — LLM-клиент с поддержкой
  tools; фундамент для gptel-agent, magent, macher, emacs-agent.
  Сам по себе — интерактивный клиент, не цикл агента.
- **ollama-buddy**, **org-ai**, **copilot-chat** — клиенты и орг-интеграции
  без самостоятельного цикла агента.
- **chatgpt-shell** (xenodium) — интерактивный клиент; сам README
  заявляет, что проект «largely superseded by agent-shell».

## C. Исключены: интерфейсы к внешним агентам

По критерию владельца — не агенты, а обёртки над внешними процессами:
agent-shell (ACP, 2144★), acp.el (ACP-клиент), agentel (ACP-клиент),
emigo, ai-code-interface.el, **pilish** (frontend для Pi-CLI; сам
называет себя «agent harness», но README: «an Emacs frontend for Pi» —
самоописание и README противоречат друг другу), claude-code.el,
claude-code-ide.el, claude-shell, claudia, aidermacs, aider.el,
pimacs.el, phimacs, magnus, emagent, agent-ui, agent-review,
agent-workspace, agent-workflow, m-x-machina, toko.el, agentty-mode,
ch-ai-workbench, opencode-region, dev-agent-backlog, agent-recall
и расширения agent-shell-*.

## D. Экосистема: не агенты, но релевантны

- **llm** (ahyatt) — библиотека абстракции над провайдерами ЛЛМ.
- **llm-tool-collection** (skissue, 100★) — коллекция инструментов для
  агентных ЛМ в Emacs.
- **anvil.el** (zawatton, 90★) — MCP-сервер на Elisp: воркбенч для
  внешних агентов (файлы, org, буферы).
- **autonomic** (m9h) — инвертированная архитектура: Emacs как
  tool-сервер, харнесс — внешний процесс.
- **emacs-skills** (xenodium), **agent-skills.el** (skissue, WIP) —
  скиллы для агентов.
- **khoj** — AI «second brain», поиск по заметкам, не агентный цикл.

## Метод и честность чисел

- Срез MELPA: `archive.json` загружен 2026-12-11, 6365 пакетов;
  отфильтровано по agent/LLM/AI-признакам.
- Поиск GitHub: 4 запроса («emacs agent LLM», «emacs agent harness»,
  «emacs agentic», «emacs autonomous agent»), 58 уникальных репозиториев.
- Клоны: 21 репозиторий в `../emacs-agents-research/` (обновлены
  2026-12-11), README и заголовки версий прочитаны из исходников.
- Звёзды и даты коммитов: GitHub API, 2026-12-11.
- Версии MELPA — дата сборки, не семвер; семвер берётся из заголовка
  `;; Version:` пакета.

Ограничение: список — по публичным сигналам, без запуска каждого
агента. «Работает» на следующем этапе проверяется установкой и
живым прогоном хотя бы одного хода для кандидатов ядра сравнения.
