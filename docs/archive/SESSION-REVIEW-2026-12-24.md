# Разбор сессий 14–24 декабря: куда ушли ходы агентов и какие из них были лишними

> **Статус документа: проверочная записка владельцу, по образцу
> `docs/archive/SESSION-REVIEW-2026-12-19.md`.** Не нормативный документ:
> целевой порядок работ остаётся в `docs/PLAN.md`. Всё измерено чтением
> журналов сессий (срез 2026-12-24T19:48Z), историей git, журналами
> харнеса Yeah, журналом демона Paseo и записями расписаний; скрипт счёта
> и команды — в приложении А.
>
> **Чтение прошлого дерева.** Документ описывает сессии, харнес и
> обстановку на дату, названную в нём, — не текущую версию. Названные
> дефекты могли быть закрыты позднейшими волнами: открыта ли работа
> сейчас, решается по `docs/PLAN.md` §17.1, `docs/STATUS.md` и
> `./scripts/dev map`, а не по этому документу.

Коротко. Сессии этого checkout прогнали за десять дней 337 ходов и 51 час.
Половина живого времени — ожидание сборок и прогонов, ещё 44 % — ответы
модели, из которых 95 % несли по одному вызову; больше половины вызовов —
взгляды, которые ничего не меняют. Названное в §6, по оценке, позволяет не
делать 11–12 часов из этих 39. Четыре дела не ждут. Пустой каталог
`/tmp/.git` делает весь /tmp фантомным корнем Git-репозитория для Emacs: с
19:44 UTC юнит-набор на `main` красный и `gate-fast` не отвечает зелёным.
Еженедельный полный гейт не состоялся, и карта отвечает unknown. С 21.12 на
`main` красит проверка старых путей. Расписания на исчерпанной квоте падают
подряд.

## 1. Что разбиралось и как

| Источник | Объём на срезе |
|---|---|
| Журналы Codex в `/home/az/Projects/yeah` с 14.12 | 87 rollout-файлов, 23 нити, 337 ходов, 442 сообщения человека, 6 783 вызова инструментов, 6 671 ответ модели; вход 2 038 M токенов (98,2 % из кэша), выход 4,92 M (3,35 M — рассуждения) |
| Отзывы стража авто-одобрения (auto-review) | 1 157 отзывов |
| Журналы харнеса Yeah с 14.12 | 126 журналов, 260 запусков |
| Журнал демона Paseo | 22.12 23:53 — 24.12 20:04 UTC, 26 776 записей |
| Расписания Paseo | 16 расписаний, запуски с 14.12 |
| git, ветка `main` | 470 коммитов с 14.12 |

Главная ловушка счёта — возобновление нити. Возобновлённая или разветвлённая
нить переносит свою историю в новый rollout-файл и ставит на каждой
перенесённой строке время возобновления. Мой первый подсчёт по файлам дал
14 498 вызовов и 4 074 M входных токенов — вдвое больше правды. Ход — одно
сообщение человека и всё, что агент сделал до остановки — считается один
раз, в самом старом файле, где есть его идентификатор; время берётся только
из ходов, чьи метки действительно расходятся (301 ход из 337, 38,9 часа из
51,1).

В границах обзора: сессии других проектов не читались; агенты расписаний
учтены только по записям о запусках и по журналу демона.

## 2. Куда ушло время

Из 38,9 часа ходов с живыми метками:

| Куда | Часов | Доля | Чем измерено |
|---|---|---|---|
| Ожидание фоновых задач: сборок, гейтов, живых прогонов и `sleep` перед хвостами их логов | 19,1 | 49 % | 451 опрос `write_stdin` |
| Ответ модели перед вызовом | 17,2 | 44 % | 4 875 ответов по 12,7 с |
| Прочее время инструментов | около 2,2 | 6 % | остаток |

95,1 % ответов модели несут ровно один вызов. Каждый взгляд на мир —
отдельный ответ, а ответ стоит 12,7 с в среднем. От размера контекста это
почти не зависит: медиана 5,5 с при контексте до 100k токенов и 7,0–8,3 с от
100k до 700k; девяностый процентиль везде 20–28 с. Кэш работает, платит не
длина, а число ходов туда-обратно.

## 3. Лишние циклы, по их цене

### 3.1 Сборки и ожидание — 19,1 часа

- Сборки мобильного приложения: 35 сборок по минуте и длиннее, 5,2 часа, 25
  версий за семь дней; 10 из них — пересборка версии, которую уже собирали.
  19.12 за день собраны десять разных версий (v0.21–v0.30); вечером 23.12
  v0.56 собиралась пять раз с 17:49 до 18:43. Пять сборок пропали: три убиты
  сигналом, две упали.
- Три раза диск заканчивался посреди работы: 17.12 («NDK-распаковка умерла
  на „No space left on device“»), 19.12 и 23.12 («Копия метода тянет 5 ГБ
  трекнутых APK — только один воркер помещается в диск»). Всего 9 выходов
  команд с этой строкой. Каждый раз работа останавливалась, чистилось и
  запускалось заново.
- 222 команды с `sleep N` — обычно `sleep 280; tail -2 …log` — держат
  оболочку 5,18 часа вместе с опросами; 17 из них закончились ненулевым
  кодом. Такой взгляд стоит двух ответов модели вместо одного: `sleep`
  возвращает идентификатор сессии, и его тоже приходится опрашивать.
- 140 команд живых прогонов Yeah, 2,34 часа, 10 ненулевых выходов.

Что можно не делать. Собирать одну сборку на пакет правок — владелец сам
сказал это 19.12 в 12:57 («ок. планируем все в одну сборку»), но день
закончился десятью версиями. Не держать артефакты в дереве метода. Ждать
одним длинным опросом: `yield_time_ms: 600000` уже использовался 81 раз и
работал.

### 3.2 Взгляды — 3 636 вызовов, 9,65 часа

54 % всех вызовов ничего не меняют: читают, ищут, спрашивают git, смотрят
хвост лога. В живых ходах их 2 732, и перед ними модель думала 9,65 часа.

| Что | Вызовов |
|---|---|
| `tail` лога | 454 |
| `git log` | 421 |
| Чтения файлов (`cat`, `sed -n`, `head`, `tail`) | 1 081 |
| `git status` | 258 |
| `pgrep` или `ps` | 243 |

Повторные чтения: в одной нити `lib/yeah-turn.el` прочитан 56 раз, в другой
`lib/yeah-perm.el` — 23, `lib/yeah-approval-ui.el` — 19. Файл на три тысячи
строк листали по сотне строк за ответ. Каждый такой взгляд стоит полного
ответа с полным контекстом; по оценке (доля вызовов, умноженная на средний
контекст 305k токенов) взгляды уносят около 1,1 из 2,0 млрд входных токенов
— почти целиком из кэша, но ходами они платят сполна.

Что можно не делать. Просить несколько независимых вещей одним ответом:
инструмент принимает параллельные вызовы, сессия 23.12 в 06:17 читала по
четыре файла за ответ, но в среднем на это приходится 4,9 % ответов. Искать
символ через `grep -n` и читать 30 строк вокруг него, а не файл с начала.
Три взгляда на ответ экономили бы около 6 часов из 38,9 (оценка по 12,7 с на
ответ).

### 3.3 Эскалации и страж — 631 вызов, 1 157 отзывов

В живых ходах 589 команд пошли через эскалацию и стоили 10,1 с против 3,0 с
у обычных; лишние 7 секунд на команду — это 1,2 часа. Всего за обзор
эскалаций 631. Страж авто-одобрения получил 1 157 запросов, отвечал 3,1 с в
медиане и прочитал 127 M токенов; разрешил 1 153 раза, отказал 4.

Причина не в осторожности агентов, а в профиле песочницы: `.git` смонтирован
только для чтения, проверкам Yeah нужен биндинг unix-сокета, worktree лежат
вне разрешённых корней, push и живые прогоны требуют сети. Стандартный путь
волны — коммит, ert, worktree, push — почти целиком требует эскалации. В 502
из 631 эскалации агент предлагал правило префикса, и в следующей сессии те
же префиксы предлагались снова (`grep` — 40 раз, `python3` — 35,
`./scripts/dev ert` — 28): правила не запоминаются.

Что можно сделать один раз. Профиль прав проекта: `.git` и
`~/.paseo/worktrees` на запись, сокеты разрешены. Либо память правил у
авто-одобрения.

### 3.4 Полные прогоны вместо ежедневных

`mathc run` без `--changed` запускался 59 раз (1,66 часа), с `--changed` —
11 раз (0,06 часа). 23.12 с 17:24 до 21:12 прошло 18 запусков по 20 секунд и
длиннее, шесть из них — по семь минут и больше. Три полных гейта уложились в
двадцать минут 23.12 (16:02, 16:08, 16:21), и ещё один сопровождал одно
слияние 24.12 в 07:27 — при правиле «полный гейт раз в неделю, на слияние не
запускать» из `AGENTS.md`. Сам `gate-fast` хлопот не доставил: 105 команд,
3,05 часа, один красный выход.

### 3.5 Остановки, «го» и обрывы

47 ходов начались с «го», «go», «делай»:

| Предыдущий ход | Ходов | Медиана паузы человека | Сумма |
|---|---|---|---|
| Закончился сам, без ошибки | 28 | 217 с | 3,5 ч |
| Погиб с ошибкой | 8 | 42 с | 0,3 ч |
| Был прерван человеком | 10 | 4 с | 3,1 ч |
| Не оставил записи о конце | 1 | 309 с | 0,1 ч |

В 19 из 28 случаев последнее сообщение агента ни о чём не спрашивало (вопрос
или знак вопроса в конце — по регулярному выражению): ход кончался отчётом о
сделанном, и человек должен был сказать «го», чтобы работа продолжилась.
Десять прерываний с паузой в 4 секунды — это «прервал и сразу сказал „go“»:
человек перезапускал то, что считал застрявшим. Внутри 38 прерванных ходов
прошло 10,9 часа; ещё 7 ходов не оставили записи о конце. Десять раз рендер
`ui` возвращал блок на исправление.

Что можно не делать. План — не финиш: в `AGENTS.md` стоит сказать прямо, что
после плана ход продолжается до слияния, если не нужно решение владельца из
`docs/PLAN.md` §13.

### 3.6 Параллельные сессии топчут друг друга

В 31 ходе агенты заметили параллельную сессию на своём пути — 58 сообщений.
18.12 в 15:18: «параллельные агенты эволюционировали bootstrap до v2 … прямо
в рабочем дереве без коммита, и мои наложения это затёрли». 20.12 в 08:32:
«файл правили во время прогона d. Кто-то параллельный снова влез». 23.12 в
20:41: «Параллельная сессия прямо сейчас портирует тот же product-фикс в
main-чекаут» — одну правку делали дважды.

93 из 475 патчей легли прямо в главный checkout — дерево, которое читают все
агенты и гейт (23 хода); 382 — в worktree. На `main` с 14.12 пришли 470
коммитов; 225 из них на первой родительской линии — 154 слияния и 71 без
merge-коммита, 37 из этих 71 трогают код. По истории не отличить прямую
запись в `main` от fast-forward слияния, но в обоих случаях волна не
оставила записи «Merge …».

### 3.7 Квоты

- 11 ходов в yeah-сессиях погибли с `429 Too Many Requests` после исчерпания
  повторов.
- Расписания с 14.12: 140 запусков, 52 неудачных, 49 из них — 429. Все
  падающие расписания работают на `zai_2/glm-5.3-flash`; `pm-global` на
  `zai_3` с 21.12 прошёл 12 из 12. Хвосты неудач на срезе: `pm-geopulse` — 9
  подряд, `eco-global` — 5, `findings-digest` — 4, `math-coding-daily` — 2.
- **Еженедельный полный гейт не состоялся.** У `yeah-weekly-full-gate` за
  неделю был один запуск, 22.12 в 20:00, и он умер с 429.
  `./scripts/dev map` на `main` (89fae42) в 20:34 UTC 24.12 отвечает exit 3:
  19 утверждений ждут свежей проверки.

### 3.8 Мусор в выводе

619 выходов команд несут две строки
`unix_listener_tmp: bind … Operation not permitted`: песочница запрещает
сокет ssh-agent, и почти каждая обычная команда печатает об этом. 119
выходов обрезаны лимитом инструмента, после чего файл читают кусками. Десять
пустых команд `true`; семь из них подряд 23.12 в 06:18–06:19, внутри одного
ответа, между кусками итогового текста.

## 4. Харнес Yeah на собственных журналах

| Что | За 14–24.12 |
|---|---|
| Запусков | 260; из них дошли до записи о конце 180 |
| Концы | completed 95, handed-off 34, failed 29, interrupted 10, aborted 10, superseded 2 |
| Подталкиваний (`nudge`) | 274 |
| Вызовов `finish` | 160, отклонено 79 |
| Вызовов `handoff` | 157, отклонено 122 |
| `service-exit` | 78, все — «killed: a signal stopped the service while a client was connected» |
| Ошибок | 35: 12 «a turn is already active», 12 исчерпание квоты, 6 исчерпание бюджета, 5 прочих |
| Откатов на запасную модель | 19, все из-за квоты |

Каждое отклонение `finish` или `handoff` — ещё один запрос модели с полным
контекстом. Разбор от 19.12 уже описал эти дефекты; волны
`waves/wave-i174.json` и `waves/wave-i175.json` смягчили часть — подсказку
при первом отказе `finish` и контракт `handoff`. Проверить починку не на
чем: с 20.12 в харнесе произошёл один запуск, и он упал. Вся работа с 20.12
шла в сессиях Codex.

## 5. Демон и расписания Paseo

За 44 часа журнала демона:

- 4 047 раз «Git worktree discovery failed; spawn git ENOENT» по трём
  каталогам (`/home/az/Projects/geopulse` — 1 366, `/tmp/pilot-live-test` —
  1 351, `/home/az/Projects/petsitter` — 1 330): у демона нет `git` в PATH,
  и он повторяет попытку снова и снова.
- 49 отказов «Structured generation failed for all providers: codex
  (MiniMax-M3.1-Flash) … model_not_found» (98 записей, по две на отказ).
  Генератор названий веток и заголовков смотрит на модель, которой нет: в
  `~/.paseo/config.json` путь `agents.metadataGeneration.providers[0].model`
  называет `MiniMax-M3.1-Flash`.
- 29 `turn_failed` с 429; 16 из них на минутах :00 и :30, когда стартуют
  расписания.
- Шум сокетов: 3 249 «Failed to emit source frame», 2 836 `ws_send_failed`,
  1 462 `ws_slow_request`; 749 раз «watcher unavailable; using polling».

## 6. Что можно не делать и что выигрывается

| Цикл | Что делать | Выигрыш (оценка) |
|---|---|---|
| Один взгляд на ответ | 3–5 независимых чтений и поисков одним ответом; символ через `grep -n`, читать узко | около 6 ч из 38,9 |
| Пересборки и погибшие сборки | пакет правок на сборку; без артефактов в дереве; чистить `stage-*` до сборки | 1,5–2,5 ч |
| `sleep` перед хвостом лога | один длинный опрос сессии | около 0,8 ч |
| Эскалации стандартного пути | профиль прав проекта или память правил у стража | 1,2 ч и 127 M токенов стража |
| Полный `mathc run` и полный гейт | `--changed` по умолчанию, полный — по расписанию | около 1,4 ч |
| Остановка без вопроса | план — не финиш | до 1,7 ч ожидания человека |
| Расписания на исчерпанной квоте | разнести по минутам, запасная модель, тревога на серию неудач | запуски, которые сейчас пропадают |
| Патчи в главный checkout | одна задача — один worktree; видно всем через доску или замок | часть 58 сообщений о потоптанной работе |

Сумма названного — около 11–12 часов из 38,9, меньше трети живого времени.
Оценки арифметические, по измеренным 12,7 с на ответ и 8,9 минутам на
сборку; они не обещают, что третий взгляд не понадобится.

## 7. Чему учимся

1. Считать ходы, а не файлы. Возобновлённая нить удваивает всё; первый
   подсчёт этого разбора был вдвое щедрее правды.
2. Контекст не тормозит, тормозит число ходов. Медлить с компакцией незачем,
   медлить с выдачей трёх команд вместо одной — стоит.
3. Артефакты в дереве метода умножают цену каждого прогона: 5 ГБ APK
   перезаписывались каждой копией, пока диск не кончился.
4. Фоновые дети умирают вместе с exec-сессией (20.12, 08:38: «Тихая смерть
   без единого байта в логе»). То, что должно пережить ход, запускают
   оторванно и проверяют по факту, а не по наличию лога.
5. Трение песочницы чинят один раз в профиле, а не 589 эскалациями.
6. Среда маскируется под код: красный набор из 987 тестов оказался пустым
   каталогом в /tmp. Прежде чем чинить дерево, проверь, в какой среде оно
   красное.
7. Расписание без тревоги — не расписание. Четыре периодических задания
   падали подряд (одно — девять запусков кряду), еженедельный гейт не
   пережил своего единственного запуска за неделю, и никто не знал. Пока его
   не было, на `main` три дня сидела красная проверка.
8. Параллельная работа требует видимости: одинаковые правки в двух сессиях и
   патчи в общем дереве стоили переделок, которые можно было не делать.
9. Починка без прогона — предположение. Волны i174 и i175 закрыли дефекты
   `finish` и `handoff` на проверках, но живой запуск после них один, и он
   неудачный.

## 8. Противоречия источников и решения владельца

- **Пуш после слияния.** `AGENTS.md` называет слияние с `main` разрешением
  на пуш и установку; системный промпт агентов требует пуш только по явной
  просьбе. За десять дней `origin/main` обновился 121 раз, то есть сессии
  шли по `AGENTS.md`. Этот отчёт слит локально и не запушен: решите, какое
  правило главное.
- **Еженедельный гейт.** `AGENTS.md` считает его ритуалом расписания,
  расписание его не выполнило (22.12, 429), карта отвечает unknown. Полный
  гейт нужно запустить руками или починить расписание — до этого «карта на
  записи» для слияний — вежливое слово.
- **Фантомный корень в /tmp.** Пустой каталог `/tmp/.git` (рождён 2026-12-24
  19:44:34 UTC, владелец az) превращает /tmp в корень несуществующего
  репозитория: `(project-current nil "/tmp/x")` отвечает `(vc Git "/tmp/")`,
  `project-files` зовёт `git ls-files` и падает с exit 128. Юнит-тест
  `yeah-compose-completion-offers-files-and-buffers-after-at`
  (`tests/unit/test-yeah-compose.el:106`) создаёт временный каталог в /tmp и
  от этого краснеет; претензия `unit-tests-pass` опровергнута, `gate-fast`
  отвечает 3. Опыт 20:54 UTC: без `/tmp/.git` набор зелёный целиком — 987 из
  987 (`./scripts/dev ert tests/unit/*.el`), с ним — 986 из 987. Песочница
  Codex пересоздаёт каталог на каждой команде каждого агента (удалили —
  через секунду он снова там), поэтому слияния с 19:44 идут по красному
  набору или мимо гейта. Чинить надо продукт: `yeah-compose--mentions`
  должен прощать нечитаемый проект — одной волной; каталог сам по себе не
  трогать, он возвращается.
- **Красная проверка на `main` с 21.12.**
  `tests/checks/check-the-readings-of-the-past-are-marked-as-past.el` на
  `main` 89fae42 отвечает exit 1: тринадцать документов переехали в
  `docs/archive/` (коммиты 562f2a1 и c1c3762, 21.12), а список проверки
  называет старые пути. `gate-fast` смотрит только изменённые претензии, и
  слияния после 21.12 проходили мимо; полный гейт, который мог бы поймать,
  не состоялся. Лечится одной волной — тринадцать путей в списке.
- **Worktree прежде всего.** Правило есть в `AGENTS.md` и в системном
  промпте; 93 патча легли в главный checkout, среди них и код
  (`lib/yeah-accounts.el`, `lib/yeah-configure.el`). Считать ли это
  нарушением — решение владельца.
- **Полный гейт на слияние.** Запрещён `AGENTS.md`, запускался четыре раза.
- **Слияние самого этого отчёта.** Ветка `docs/session-review-2026-12-24`
  (коммиты f6e26b4, 43f7b39) ждёт зелёного `gate-fast`: в среде по умолчанию
  набор красит фантомный `/tmp/.git`, в среде с `TMPDIR=/var/tmp` юнит-набор
  зелёный (987 из 987 на `main` в 20:54 UTC), но полный прогон 21:01 UTC в
  worktree был снят по SIGTERM на четвёртой минуте при четырёх работающих
  агентах.

## Приложение А. Скрипт счёта

Скрипт читает rollout-файлы Codex и печатает числа этого документа.
Сохранить как `count.py`; три обязательных аргумента — дата начала, каталог
и время среза.

```sh
python3 count.py 2026-12-14 /home/az/Projects/yeah 2026-12-24T19:48:00            # §1, §2, сборки, страж
python3 count.py 2026-12-14 /home/az/Projects/yeah 2026-12-24T19:48:00 --lat --guard --goon --read
python3 count.py 2026-12-14 /home/az/Projects/yeah 2026-12-24T19:48:00 --cmd gate-fast 'scripts/dev gate-fast' \
  --cmd 'full gate' '^\s*(\( )?(cd \S+ && )?([A-Z_]+=\S+ |PATH="[^"]*" )*(nix develop -c )?\./scripts/(dev gate|gate)( |$)' \
  --cmd 'mathc run, full' 'mathc( --root \S+)? run(?![^\n]*--changed)' --cmd 'mathc run --changed' 'mathc( --root \S+)? run[^\n]*--changed' \
  --cmd 'sleep N' '(^|[;&|]\s*|\bdo\b\s*)sleep \d' --cmd 'tail of a log' '(^|[;&|]\s*)tail -?\d* \S*\.log' --cmd 'git log' 'git log' --cmd 'git status' 'git status' \
  --cmd 'pgrep or ps' '\b(pgrep|ps aux|ps -ef|ps -eo|kill -0)\b' --cmd 'true alone' '^\s*true\s*$' \
  --out 'ssh agent socket noise' "unix_listener_tmp|Couldn't prepare agent socket" --out 'No space left on device' 'No space left on device' \
  --user '[genui] correction' '^\[genui\]' --user 'Output of the command the person ran' '^Output of `' \
  --agent 'parallel session noticed' 'параллельн\w+ (сесси|агент|запуск)|друг(ой|ая) сесси|соседн\w+ (сесси|агент|запуск)|кто-то параллельный' \
  --patch 'into the main checkout' '^\*\*\* (Update|Add|Delete) File: (/home/az/Projects/yeah/|(?![/~$]))' \
  --patch 'into a worktree' '^\*\*\* (Update|Add|Delete) File: .*(\.paseo/worktrees|/tmp/|yeah-mobile)'
```

Журналы Yeah, демон и расписания считаются тремя короткими командами того же
вида (срез 24.12):

```sh
# журналы харнеса: запуски, концы, отклонения finish и handoff (§4)
python3 - <<'PY'
import collections, glob, json, os
J = '~/.local/share/yeah/projects/2fc80a2bfeda56cd771c563359c5b8ca5c54883bf93f275c9f6d5ac09e99171c/sessions'
c = collections.Counter(); states = collections.Counter(); tools = collections.Counter(); refused = collections.Counter(); late = collections.Counter()
for f in glob.glob(os.path.expanduser(J + '/*.jsonl')):
    if os.path.getmtime(f) < 1797206400:          # 2026-12-14T00:00Z
        continue
    for line in open(f):
        try: r = json.loads(line)
        except ValueError: continue
        if not isinstance(r, dict): continue
        t = r.get('type'); c[t] += 1
        if t == 'turn-end': states[r.get('state')] += 1
        if t == 'tool-end': tools[r.get('tool')] += 1; refused[r.get('tool')] += not r.get('ok')
        if t in ('turn-start', 'turn-end') and r.get('timestamp', '') >= '2026-12-20': late[t + ':' + str(r.get('state'))] += 1
print('turn-start %d, turn-end %s' % (c['turn-start'], dict(states)))
print('nudge %d, raw-thought %d, handoff %d, service-exit %d, error %d, model-fallback %d' % (c['nudge'], c['raw-thought'], c['handoff'], c['service-exit'], c['error'], c['model-fallback']))
print('finish: calls %d, refused %d; handoff: calls %d, refused %d' % (tools['finish'], refused['finish'], tools['handoff'], refused['handoff']))
print('since 12-20:', dict(late))
PY
# демон Paseo: предупреждения и ошибки с 22.12 20:00 UTC (§5)
python3 - <<'PY'
import collections, glob, json, os
c = collections.Counter()
for f in sorted(glob.glob(os.path.expanduser('~/.paseo/*daemon.log*'))):
    if os.path.getmtime(f) < 1797960000: continue
    for line in open(f, errors='replace'):
        try: d = json.loads(line)
        except ValueError: continue
        if not isinstance(d, dict) or d.get('level', 0) < 40: continue
        m = d.get('msg') or ''; e = json.dumps(d.get('err') or d.get('error') or '')
        if m.startswith('Git worktree discovery failed'): c['git discovery failed (' + e[30:45] + ')'] += 1
        elif 'turn_failed' in m: c['turn_failed: ' + ('429' if '429' in e else 'model_not_found' if 'model_not_found' in e else 'other')] += 1
        elif m.startswith('Structured'): c['structured generation failed'] += 1
        elif m == 'Failed to emit source frame': c['source frame to a closed socket'] += 1
        elif m == 'ws_send_failed': c['ws_send_failed'] += 1
        elif m == 'ws_slow_request': c['ws_slow_request'] += 1
        elif 'watcher' in m: c['watcher unavailable -> polling'] += 1
        else: c['other warn'] += 1
for k, v in c.most_common(): print('%6d %s' % (v, k))
PY
# расписания: запуски и неудачи с 14.12 (§3.7)
python3 - <<'PY'
import collections, glob, json, os
per = collections.Counter(); err = collections.Counter(); tail = []
for f in sorted(glob.glob(os.path.expanduser('~/.paseo/schedules/*.json'))):
    s = json.load(open(f)); runs = sorted(s.get('runs') or [], key=lambda r: r.get('scheduledFor') or '')
    n = 0
    for r in reversed(runs):
        if r.get('status') == 'succeeded': break
        n += 1
    if n >= 2: tail.append((s.get('name'), n))
    for r in runs:
        if (r.get('scheduledFor') or '')[:10] >= '2026-12-14':
            per[r.get('status')] += 1
            if r.get('status') == 'failed': err[(r.get('error') or '')[:34]] += 1
print('scheduled runs since 12-14:', dict(per)); print(err.most_common(4)); print('failing tails:', tail)
PY
# git: что попало на main вне merge-коммита (§3.6)
git log --first-parent --since='2026-12-14' --oneline main | wc -l
git log --first-parent --since='2026-12-14' --no-merges --oneline main | wc -l
git log --first-parent --since='2026-12-14' --no-merges --format='%h' main -- lib tests scripts plugin bench spec.json | wc -l
./scripts/dev map; echo "map exit=$?"
./scripts/dev check tests/checks/check-the-readings-of-the-past-are-marked-as-past.el; echo "exit=$?"   # §8
```

Замечание о воспроизводимости: журналы живут вне репозитория и растут, пока
идут сессии, а журнал демона ротируется. Третий аргумент срезает сессии по
времени среза; числа демона и расписаний повторить можно только на
сохранённой копии логов.

```python
#!/usr/bin/env python3
"""Count the Codex rollouts of one checkout since a date.

A resumed or forked thread replays its history into a new rollout file, and
every replayed line is stamped at the resume.  A turn is therefore counted
once, in the oldest file that holds its id; a turn whose events do not span
half of the time it really took is a replay and is left out of every time.

    python3 count.py 2026-12-14 /home/az/Projects/yeah 2026-12-24T19:48:00
    python3 count.py SINCE CWD UNTIL --cmd LABEL REGEX ... --user LABEL REGEX
                                       --patch LABEL REGEX --read --goon --guard --esc --lat

Times are UTC.  The third argument freezes the snapshot: the sessions of the
checkout were still running while it was read.
"""
import collections, datetime, glob, json, os, re, statistics, sys

args = sys.argv[1:]
SINCE, CWD = args[0], args[1]
UNTIL = args[2] if len(args) > 2 and not args[2].startswith("--") else "9999"
filters = []
i = 3
while i < len(args):
    if args[i] in ("--cmd", "--user", "--patch", "--out", "--agent"):
        filters.append((args[i][2:], args[i + 1], re.compile(args[i + 2], re.S | re.M)))
        i += 3
    else:
        filters.append((args[i][2:], None, None))
        i += 1


def ts(iso):
    return datetime.datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp()


def read(path):
    """Return (stamp, source, cwd, events); an event is [kind, iso, turn, data]."""
    stamp = source = cwd = None
    events, turn = [], None
    with open(path) as handle:
        for line in handle:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            p = d.get("payload") or {}
            if d.get("type") == "session_meta":
                if stamp is None:
                    stamp, source, cwd = p.get("timestamp"), p.get("source"), p.get("cwd")
                continue
            iso, kind, data = d.get("timestamp"), None, None
            part = p.get("type") if isinstance(p, dict) else None
            if d.get("type") == "event_msg" and part == "task_started":
                turn, kind, data = p.get("turn_id"), "start", p.get("started_at")
            elif d.get("type") == "event_msg" and part in ("task_complete", "turn_aborted"):
                kind, data = "end", (p.get("duration_ms"), part == "turn_aborted", "429" in json.dumps(p.get("error")))
            elif d.get("type") == "event_msg" and part == "user_message":
                kind, data = "user", p.get("message") or ""
            elif d.get("type") == "event_msg" and part == "agent_message":
                kind, data = "agent", p.get("message") or ""
            elif d.get("type") == "event_msg" and part == "token_count" and (p.get("info") or {}).get("last_token_usage"):
                kind, data = "tokens", p["info"]["last_token_usage"]
            elif d.get("type") == "response_item" and part in ("function_call", "custom_tool_call"):
                if part == "function_call":
                    try:
                        arg = json.loads(p.get("arguments"))
                    except (ValueError, TypeError):
                        arg = {}
                else:
                    arg = {"input": p.get("input") or ""}
                kind, data = "call", (p.get("call_id"), p.get("name"), arg if isinstance(arg, dict) else {})
            elif d.get("type") == "response_item" and part == "web_search_call":
                kind, data = "call", (p.get("call_id"), "web_search", {})
            elif d.get("type") == "response_item" and part in ("function_call_output", "custom_tool_call_output"):
                out = p.get("output")
                kind, data = "out", (p.get("call_id"), out if isinstance(out, str) else json.dumps(out))
            if kind and iso <= UNTIL:
                events.append([kind, iso, turn, data])
    return stamp, source, cwd, events


def family(source):
    if source == "vscode":
        return "main"
    return "guardian" if "guardian" in json.dumps(source) else "spawn"


def cmdcat(cmd):
    """The family of a shell command; `sleep N; ...` is a wait whatever follows."""
    body = re.sub(r"^(cd \S+ && |export [A-Z_]+=\S+ ; && |[A-Z_]+=\S+ )+", "", re.sub(r"\s+", " ", cmd.strip()))
    if re.search(r"(^|&& |; )sleep \d", cmd):
        return "sleep"
    if re.match(r"(cat|head|tail|sed -n|less|bat|wc)\b", body):
        return "read"
    if re.match(r"(grep|rg|ag|find|ls|fd|tree|du|stat|file)\b", body):
        return "search"
    if re.match(r"git (status|log|diff|branch|show|rev-parse|ls-files|worktree list|remote|symbolic-ref|stash list|describe|ls-remote)\b", body):
        return "git-read"
    return "act"


def peek(cmd):
    """A look that changes nothing: a read, a search, a git question, a tail."""
    flat = re.sub(r"\s+", " ", cmd)
    if cmdcat(cmd) in ("read", "search", "git-read"):
        return True
    return bool(re.search(r"(^|[;&|] |\|\| )(tail|head) -?\d* ", flat) or re.search(r"\b(pgrep|ps aux|ps -|git log|git status|wc -l)\b", flat))


files = {}
for path in sorted(glob.glob(os.path.expanduser("~/.codex/sessions/*/*/*/rollout-*.jsonl"))):
    stamp, source, cwd, events = read(path)
    if stamp and stamp[:10] >= SINCE and events and (cwd or "").startswith(CWD):
        files[path] = (stamp, family(source), events)

holders = collections.defaultdict(set)
for path, (_, _, events) in files.items():
    for _, _, turn, _ in events:
        if turn:
            holders[turn].add(path)
live_in = {turn: min(paths, key=lambda p: files[p][0]) for turn, paths in holders.items()}
turns = collections.defaultdict(list)
for path, (_, _, events) in files.items():
    for event in events:
        if event[2] and live_in[event[2]] == path:
            turns[event[2]].append(event)
of = {t: files[live_in[t]][1] for t in turns}
main = [t for t in turns if of[t] == "main"]
guard = [t for t in turns if of[t] == "guardian"]

parent = {p: p for p in files}


def root(x):
    while parent[x] != x:
        x = parent[x] = parent[parent[x]]
    return x


for paths in holders.values():
    for p in sorted(paths)[1:]:
        parent[root(p)] = root(sorted(paths)[0])
thread = {t: root(live_in[t]) for t in turns}
first_turn = {}
for t in main:
    b = next((e[3] for e in turns[t] if e[0] == "start" and e[3]), None)
    if b and (thread[t] not in first_turn or b < first_turn[thread[t]]):
        first_turn[thread[t]] = b
thread_label = {th: datetime.datetime.fromtimestamp(first_turn[th], datetime.timezone.utc).strftime("%m-%d %H:%M") for th in first_turn}


def seconds(group):
    return sum(e[3][0] or 0 for t in group for e in turns[t] if e[0] == "end") / 1000


def begun(t):
    return next((e[3] for e in turns[t] if e[0] == "start" and e[3]), None)


# a replay is stamped within seconds of the resume: its events cannot span
# half of the time the turn really took
timed = [t for t in main if seconds([t]) < 5 or ts(turns[t][-1][1]) - ts(turns[t][0][1]) > seconds([t]) / 2]

if not filters:
    usage = collections.Counter()
    for t in main:
        for e in turns[t]:
            if e[0] == "tokens":
                for key in ("input_tokens", "cached_input_tokens", "output_tokens", "reasoning_output_tokens"):
                    usage[key] += e[3].get(key) or 0
    print("rollout files %d (main/guardian/spawn turns %d/%d/%d), threads %d" % (
        len(files), len(main), len(guard), len(turns) - len(main) - len(guard), len({thread[t] for t in main})))
    print("user messages %d, tool calls %d, model responses %d" % (
        sum(e[0] == "user" for t in main for e in turns[t]),
        sum(e[0] == "call" for t in main for e in turns[t]),
        sum(e[0] == "tokens" for t in main for e in turns[t])))
    print("tokens: in %.0fM (cached %.1f%%), out %.2fM (reasoning %.2fM)" % (
        usage["input_tokens"] / 1e6, 100 * usage["cached_input_tokens"] / max(1, usage["input_tokens"]),
        usage["output_tokens"] / 1e6, usage["reasoning_output_tokens"] / 1e6))
    print("turn time %.1fh; turns with live time %d of %d, %.1fh" % (seconds(main) / 3600, len(timed), len(main), seconds(timed) / 3600))
    ends = [e[3] for t in main for e in turns[t] if e[0] == "end"]
    print("turn ends: complete %d, interrupted %d (%.1fh inside), error %d, of them 429 %d" % (
        sum(not e[1] and not e[2] for e in ends), sum(e[1] for e in ends),
        sum(e[0] or 0 for e in ends if e[1]) / 3.6e6, sum(e[2] for e in ends), sum(e[2] for e in ends)))
    print("main turns without an end record: %d" % sum(not any(e[0] == "end" for e in turns[t]) for t in main))

# the time of the live turns: the wait of the model before each call, and the
# time the tools took
wait, count = collections.Counter(), collections.Counter()
escalated, plain, jobs = [], [], {}
responses = singles = 0
lat = []
all_count = collections.Counter()
for t in main:
    for e in turns[t]:
        if e[0] == "call":
            cmd = e[3][2].get("cmd") or e[3][2].get("input") or ""
            all_count[("sleep" if e[3][1] == "exec_command" and cmdcat(cmd) == "sleep" else
                       "peek" if e[3][1] == "exec_command" and peek(cmd) else
                       "poll" if e[3][1] == "write_stdin" else
                       "patch" if e[3][1] == "apply_patch" else "act")] += 1
for t in timed:
    events = sorted(turns[t], key=lambda e: e[1])
    calls = {e[3][0]: e for e in events if e[0] == "call"}
    previous, batch, stamp = ts(events[0][1]), None, None
    context = [0]

    def flush(latency):
        global responses, singles
        if not batch:
            return
        responses += 1
        lat.append((context[0], latency))
        singles += len(batch) == 1
        for _, name, args in batch:
            cmd = args.get("cmd") or args.get("input") or ""
            label = ("sleep" if name == "exec_command" and cmdcat(cmd) == "sleep" else
                     "peek" if name == "exec_command" and peek(cmd) else
                     "poll" if name == "write_stdin" else
                     "patch" if name == "apply_patch" else "act")
            count[label] += 1
            wait[label] += max(0.0, latency)

    for e in events:
        if e[0] == "call":
            if e[1][:19] != (stamp or "")[:19]:      # a new response; the calls of one response share a second
                flush(ts(e[1]) - previous)
                batch, stamp = [], e[1]
            batch.append(e[3])
        elif e[0] == "out":
            call = calls.get(e[3][0])
            if call is not None:
                took = max(0.0, ts(e[1]) - ts(call[1]))
                wait["tool"] += took
                args = call[3][2]
                if call[3][1] == "exec_command":
                    (escalated if "require_escalated" in json.dumps(args) else plain).append(took)
                running = re.search(r"Process running with session ID (\d+)", e[3][1])
                if running and call[3][1] == "exec_command":
                    jobs[(t, running.group(1))] = [args.get("cmd") or "", took, None]
                if call[3][1] == "write_stdin":
                    job = jobs.get((t, str(args.get("session_id"))))
                    if job:
                        job[1] += took
                        done = re.search(r"Process exited with code (\d+)", e[3][1])
                        if done:
                            job[2] = int(done.group(1))
            previous = ts(e[1])
        elif e[0] in ("user", "start"):
            previous = ts(e[1])
        elif e[0] == "tokens":
            context[0] = e[3].get("input_tokens") or 0
    flush(0.0)

if not filters:
    total = sum(wait[k] for k in ("peek", "act", "poll", "patch", "sleep"))
    print("model wait before the call: %.1fh over %d responses (%.1fs each); one call per response %d (%.1f%%)" % (
        total / 3600, responses, total / max(1, responses), singles, 100 * singles / max(1, responses)))
    for label in ("peek", "act", "poll", "patch", "sleep"):
        print("  %-5s calls %5d of all %d (%.0f%%); in the live turns the wait before them %.2fh" % (
            label, all_count[label], sum(all_count.values()), 100 * all_count[label] / max(1, sum(all_count.values())), wait[label] / 3600))
    print("tool time %.1fh, of it waiting for background jobs %.1fh over %d polls" % (
        wait["tool"] / 3600, sum(v[1] for v in jobs.values()) / 3600, count["poll"]))
    print("escalated calls %d: %.1fs each; not escalated: %.1fs each" % (
        len(escalated), statistics.mean(escalated), statistics.mean(plain)))
    gd = sorted(e[3][0] / 1000 for t in guard for e in turns[t] if e[0] == "end")
    gin = sum(e[3].get("input_tokens") or 0 for t in guard for e in turns[t] if e[0] == "tokens")
    print("guardian reviews %d: p50 %.1fs, input %.0fM tokens" % (len(gd), gd[len(gd) // 2], gin / 1e6))
    builds = [v for v in jobs.values() if "build-yeah-mobile.sh" in v[0] and v[1] >= 60
              and not re.match(r"(tail|cat|grep|head|ls|echo|sed|wc|rm|cp|stat|sha256sum|test|\[|#)", v[0].strip())]
    versions = collections.Counter(m.group(1) for v in builds for m in [re.search(r"v(\d+\.\d+)", v[0])] if m)
    ends_b = collections.Counter("killed by a signal" if v[2] is not None and v[2] > 128 else
                                 "failed" if v[2] not in (0, None) else "ok or not seen" for v in builds)
    print("mobile builds of 60 s and more: %d, %.1fh, %d versions, repeated builds %d, ends %s" % (
        len(builds), sum(v[1] for v in builds) / 3600, len(versions), sum(n - 1 for n in versions.values()), dict(ends_b)))

# the filters: each counts what matches, over all main turns
allcalls = [(t, e) for t in main for e in turns[t] if e[0] == "call"]
outputs = {(t, e[3][0]): e[3][1] for t in main for e in turns[t] if e[0] == "out"}
jobtime = collections.Counter()
for (t, _), v in jobs.items():
    jobtime[_] = 0
for name, label, rx in filters:
    if name == "cmd":
        hit = [(t, e) for t, e in allcalls if e[3][1] == "exec_command" and rx.search(e[3][2].get("cmd") or "")]
        bad = sum(1 for t, e in hit if re.search(r"Process exited with code ([1-9]\d*)", outputs.get((t, e[3][0]), "")))
        took = 0.0
        for t, e in hit:
            out = outputs.get((t, e[3][0]))
            if out is None:
                continue
            running = re.search(r"Process running with session ID (\d+)", out)
            job = jobs.get((t, running.group(1))) if running else None
            took += job[1] if job else 0.0
        print("cmd %-34s calls %4d, of them exited non-zero %3d; their time in the live turns %.2fh" % (label, len(hit), bad, took / 3600))
    elif name in ("user", "agent"):
        hit = [e for t in main for e in turns[t] if e[0] == name and rx.search(e[3].strip())]
        print("%-5s %-33s messages %4d in %d turns" % (name, label, len(hit), len({next(t for t in main if e in turns[t]) for e in hit})))
    elif name == "out":
        hit = [(t, e) for t, e in allcalls if rx.search(outputs.get((t, e[3][0]), "") or "")]
        print("out   %-33s outputs %4d" % (label, len(hit)))
    elif name == "patch":
        hit = [(t, e) for t in main for e in turns[t] if e[0] == "call" and e[3][1] == "apply_patch" and rx.search(e[3][2].get("input") or "")]
        print("patch %-32s patches %4d in %d turns" % (label, len(hit), len({t for t, _ in hit})))
    elif name == "read":
        reads = collections.defaultdict(collections.Counter)
        for t, e in allcalls:
            if e[3][1] != "exec_command":
                continue
            for m in re.finditer(r"(?:^|[;&|]\s*|\bthen\b\s*)(?:cd \S+ && )?(?:sed -n '[^']*p'?|cat|head(?: -n \d+)?|tail(?: -n \d+)?) +((?:\./|/|~|\$[A-Z_]+/)[\w./@*+$-]*[\w]|\w[\w./@*+-]*\.(?:el|md|json|sh|py|txt|nix|yaml|yml|toml|kt|java|gradle))", e[3][2].get("cmd") or ""):
                reads[thread[t]][m.group(1)] += 1
        print("file reads %d" % sum(sum(c.values()) for c in reads.values()))
        for th, c in sorted(reads.items(), key=lambda kv: -sum(kv[1].values()))[:6]:
            print("  thread of %s: reads %d, distinct %d, most read %s" % (
                thread_label.get(th, "?"), sum(c.values()), len(c), c.most_common(3)))
    elif name == "goon":
        goon = re.compile(r"^(го|go|g|погнали|продолжай|продолжи|давай|да|yes|ок|ok|\?|делай|go ahead|go with|well|continue)\b", re.I)
        gaps = collections.defaultdict(list)
        by = collections.defaultdict(list)
        for t in main:
            if begun(t):
                by[thread[t]].append(t)
        for th, ts_ in by.items():
            ts_.sort(key=begun)
            for a, b in zip(ts_, ts_[1:]):
                first = next((e[3].strip() for e in turns[b] if e[0] == "user"), "")
                if goon.search(first) and len(first) <= 60:
                    end = [e[3] for e in turns[a] if e[0] == "end"]
                    kind = ("error" if end and end[0][2] else "interrupted" if end and end[0][1] else "ended" if end else "no end")
                    gaps[kind].append(max(0, begun(b) - (begun(a) + seconds([a]))))
        for kind, v in sorted(gaps.items()):
            v.sort()
            print("go-on after %-11s n %2d, wait of the person p50 %.0fs, sum %.1fh" % (kind, len(v), v[len(v) // 2], sum(v) / 3600))
        asked = 0
        for th, ts_ in by.items():
            ts_.sort(key=begun)
            for a, b in zip(ts_, ts_[1:]):
                first = next((e[3].strip() for e in turns[b] if e[0] == "user"), "")
                last = [e[3] for e in turns[a] if e[0] == "agent"]
                calm = any(e[0] == "end" and not e[3][1] and not e[3][2] for e in turns[a])
                if calm and goon.search(first) and len(first) <= 60:
                    asked += bool(last and re.search(r"\?\s*$|(хочешь|скажите|скажи|жду|готов\?|делать\?|запускать|начинать|shall I|should I)", last[-1].strip()[-400:], re.I))
        print("after a normal end the last message of the agent asked something in %d of %d go-ons" % (asked, len(gaps["ended"])))
    elif name == "lat":
        buckets = collections.defaultdict(list)
        for ctx, seconds_ in lat:
            buckets[ctx // 100000 * 100].append(seconds_)
        for k in sorted(buckets):
            v = sorted(buckets[k])
            print("context %4d-%4dk: answers %4d, p50 %4.1fs, p90 %4.1fs" % (k, k + 100, len(v), v[len(v) // 2], v[int(0.9 * len(v))]))
    elif name == "esc":
        hit = [e for t in main for e in turns[t] if e[0] == "call" and "require_escalated" in json.dumps(e[3][2])]
        rules = collections.Counter(json.dumps(e[3][2].get("prefix_rule")) for e in hit if e[3][2].get("prefix_rule"))
        print("escalated calls %d in all main turns; a prefix rule was proposed in %d; most proposed %s" % (len(hit), sum(rules.values()), rules.most_common(4)))
    elif name == "guard":
        verdicts = collections.Counter()
        for t in guard:
            last = [e[3] for e in turns[t] if e[0] == "user"]
            v = json.dumps(turns[t])
            verdicts["deny" if '"outcome\\":\\"deny' in v or '"outcome":"deny"' in v else "allow" if "allow" in v else "other"] += 1
        print("guardian verdicts %s" % dict(verdicts))
```
