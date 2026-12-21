# The two "unproven" ids of wave i124, re-checked (2026-12-15)

> A live agent of the self-improvement loop re-checked the two ids the
> transport-incident reading called unproven -- and refuted the claim:
> both ids carry state and map to complete kernel journals.  What the
> kernel honestly lacks is the Paseo id itself.  Kept as evidence and
> as the source for the follow-up kernel work.

---

# Два «неотслеженных» id волны i124 — перепроверка от 2026-12-15

Контекст: `docs/archive/TRANSPORT-INCIDENT-2026-12-14.md` (коммит d51f100) назвал два id
— `a1a6a7a3-6713-4835-a025-bbca3af444fd` и `12987708-79bf-4742-a0a2-044e43adfed2`
— «not proven»: якобы Paseo-сессии без следа в ядре и в журнале daemon.
Перепроверка инструментами этой машины **опровергает слово «без следа»**: оба id
находятся в состоянии Paseo (`~/.paseo`) и оба однозначно отображаются на
журналы ядра, которые существуют и полны. Что верно из документа — ядро
действительно нигде не записывает сам Paseo-id.

## Где искал (все пути проверены)

- `~/.local/share/yeah/projects/*/sessions/*.jsonl` — grep по обоим id и по
  найденным kernel-session id (grep + grep -rlF).
- `~/.paseo/` целиком (agents, agent-requests ×6764, creations, worktrees,
  daemon.log + 3 ротации, paseo-restart.log, terminal-worker.log).
- `~/.paseo/20261215-*-daemon.log`, `daemon.log` — grep по обоим id: 0 строк
  (ротации нынешнего дня; лог 12–14 не сохранился на диске).
- `journalctl -u paseo` (юнит системный, `paseo.service`, pid 7733): за всё
  удержанное ретеншеном время — **0 строк** с каждым из id; за 2026-12-14 — 0.
- `journalctl --user -u paseo` — юнита нет (system unit), пусто; зафиксировано.
- `/tmp` (включая `/tmp/paseo-agents.json`, `/tmp/opencode/genui-storage`),
  `~/Projects/yeah` (рабочее дерево + git-история: `git log -S` по обоим id
  по всем веткам — только коммит d51f100, сам документ i124).
- CLI `paseo logs <id>` для обоих id.

## Находка по id — a1a6a7a3-6713-4835-a025-bbca3af444fd

- `~/.paseo/agents/home-az-Projects-yeah/a1a6a7a3-…json` (mtime 12-14 07:16):
  provider yeah, cwd /home/az/Projects/yeah, title «Познай себя»,
  createdAt 2026-12-14T04:12:19.965Z, lastUserMessageAt 04:24:08.805Z,
  updatedAt 04:50:16.555Z, **lastStatus "error",
  lastError "ACP transport closed unexpectedly"**, runtimeInfo/persistence:
  `sessionId: session-2-b027d5`.
- Журнал ядра **существует**: `~/.local/share/yeah/projects/2fc80a…71c/sessions/session-2-b027d5.jsonl`,
  875 записей; header 04:12:19 UTC (та же секунда, что createdAt агента),
  последний ход завершён 04:36:58 (turn-end completed, usage-summary, финал
  from-thinking — разбор утечки planning-головы), и последняя запись —
  `service-exit` id 874, 04:50:16, «killed: a signal stopped the service while
  a client was connected» (класс SIGTERM 12-14).
- Снимок workspace `~/.paseo/creations/2ac5620d….json`: тот же agentId,
  workspace wks_72527f7e59f58bcc, status "done".
- `paseo logs a1a6a7a3…` **работает** (1698 строк транскрипта; документ мерил
  «unknown agent» — тогда демон, видимо, не загрузил персистентного агента).
- `/tmp/opencode/genui-storage/a1a6a7a3-…/`, `/tmp/paseo-agents.json` — записи.
- В журнале daemon/journalctl id не встречается ни разу (0 строк).

## Находка по id — 12987708-79bf-4742-a0a2-044e43adfed2

- `~/.paseo/agents/home-az-Projects-yeah/12987708-…json` (mtime 12-14 00:30):
  provider yeah, title «Познай себя.», createdAt 2026-12-13T12:44:48.633Z,
  updatedAt 2026-12-14T00:19:31.858Z, **lastStatus "error",
  lastError "ACP transport closed unexpectedly"**,
  persistence: `sessionId: session-4-f960f0`.
- Журнал ядра **существует**: `sessions/session-4-f960f0.jsonl`, 3487 записей;
  header 2026-12-13T12:44:48 (секунда в секунду с createdAt), последний ход
  завершён 2026-12-14T00:05:26, последняя запись — `service-exit` id 3486,
  00:19:31, тот же SIGTERM-класс.
- Снимок workspace `~/.paseo/creations/f2cb79de….json`: тот же agentId,
  workspace wks_f452ab173701d493, status "done"; 8 agent-request-файлов в
  `~/.paseo/agent-requests/` с этим agentId (state "completed").
- `paseo logs 12987708…` **работает** (7498 строк).
- `/tmp/opencode/genui-storage/12987708-…/` — пустой каталог сам по себе
  упоминания не даёт, но существует.
- В daemon-логах и journalctl — 0 строк с этим id.

## Честный вывод

1. **Доказуемо теперь:** обе «пропавшие» сессии — реальные сессии provider
   `yeah` с полными журналами ядра, и обе умерли в классе 12-14 — внешний
   SIGTERM при подключённом клиенте (`service-exit` «killed: a signal…» в
   04:50:16 и 00:19:31 UTC), что совпадает с четырьмя смертями из таймлайна
   документа. Их «смерть с transport-ошибкой» теперь **обоснована** —
   обратное (что она не evidenced) снимается.
2. **Документ был прав в узком смысле:** Paseo-id в журналах ядра не
   встречается ни разу — в `header`, `session-model`, `turn-*`, `service-exit`
   нет поля с идентификатором агента orchestrator'а. Связь «Paseo-агент →
   kernel-сессия» живёт только в `~/.paseo/agents/*.json`
   (`persistence.metadata.pluginProviderPersistence.data.sessionId`) и в
   `/tmp/paseo-agents.json`. Без этого файла корреляция невозможна.
3. **Документ ошибся в выводе «no trace»:** след есть в `~/.paseo`, и на
   момент перепроверки `paseo logs <id>` отвечает транскриптами. Замер
   «unknown agent» 2026-12-15 был, вероятно, сделан при демон-процессе, не
   загрузившем персистентных агентов (сейчас pid 7733 поднял их из JSON).
4. **Почему id всплыли у человека:** оба агента лежат с `lastStatus: "error"`
   и `lastError: "ACP transport closed unexpectedly"` — это ровно те три
   карточки ошибок, что человек видел в UI Paseo 12-14 (третья — e8077870,
   mtime 16:16, та же ошибка). Загадка «что он видел» закрыта: он видел
   список мёртвых агентов, а не свидетельство ядра.
5. Ограничение честности: daemon-лог самого дня 12-14 (`20261214-*.log`)
   не сохранился в `~/.paseo` (есть только ротации 12-15), поэтому
   «в daemon-логе того дня строк не было» проверяется только по journalctl
   (0 строк за всё ретеншен-время) — это подтверждает документ.

## Рекомендация ядру

1. **Клиентский id в header журнала ядра.** При создании сессии ядро знает
   transport-пир; писать в `header` (или отдельным `session-client`
   рекордом) идентификатор агента orchestrator'а (здесь Paseo agentId) —
   тогда grep по Paseo-id находит kernel-журнал напрямую.
2. **Корреляция в daemon-лог при провале транспорта.** `turn_failed` пишет
   orchestrator; ядро при разрыве транспорта (класс `service-exit`) должно
   строкой в daemon-лог/юнит-лог называть всех подключённых клиентов по их
   внешним id, чтобы смерть сессии была видна из одного места.
3. **Смерть сервиса без открытой сессии.** Сейчас (документ, факт (b))
   `service-exit` некуда писать — нет журнала сессии. Нужен проектный
   (не сессионный) журнал/рекорд смерти сервиса в data-home, чтобы 16:10 и
   17:53 того дня существовали и в ядре, а не только в строках плагина.
4. **Стабильность `paseo logs` после рестарта демона.** Транскрипты агентов
   должны читаться из персистентного состояния сразу после рестарта — замер
   i124 «unknown agent» был следствием именно этого окна.

Приложение-файлы замеров: `/tmp/yeah-live-tasks/grep-a1a6a7a3.txt`,
`/tmp/yeah-live-tasks/grep-12987708.txt`, `journal-probe.txt`,
`agent-mtimes.txt`, `paseo-logs-a1.txt`, `paseo-logs-12.txt`,
`gitS-a1.txt`, `gitS-12.txt` (в `/tmp/yeah-live-tasks/`).
Код репозитория не менялся.
