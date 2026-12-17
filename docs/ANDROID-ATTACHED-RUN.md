# Yeah на стоковом приложении Emacs: анализ запуска агента

**Дата анализа:** 2026-12-17.
**Что это:** чтение текущего дерева кода под вопрос владельца: запустить агента
на обычном Emacs, установленном приложением на Android, встроенными средствами
Emacs, одной простой командой — чтобы агент мог исследовать свою среду и
достигать целей. Код не менялся; этот файл — анализ, который предшествует волне
установщика (`install/yeah-android-fetch.el`, ветка
`feat/android-pure-elisp-fetch`).

## 1. Ответ коротко

Строка запуска существует в коде уже сегодня: **`M-x yeah`**. Команда сначала
пытается поднять сервис, а при отказе сама открывает attached-placement
(`lib/yeah.el:44-51`) — агент живёт в этом же Emacs, без внешних бинарников.
Для детерминированного запуска есть `M-x yeah-attached` (`lib/yeah.el:55-59`).
Новых строчек в ядре для запуска не нужно.

Работа сводится к трём вещам: доставить файлы на устройство без git/tar/curl
(установщик, отдельная волна), настроить gptel обычным способом и проверить на
устройстве два факта, которые код не может гарантировать (§6).

## 2. Путь запуска по коду

- `M-x yeah` → `yeah-service` → при ошибке, если живого сервиса нет,
  сообщение и `yeah--open-attached` (`lib/yeah.el:44-51`).
- `yeah-service--emacs-program` выбирает программу: PATH → `EMACS` →
  **`/proc/self/exe`** → nix-profile (`lib/yeah-service.el:57-62`). Значит
  вывод доклада от 2026-11-19 «service в приложении не работает, нужен emacs в
  PATH» устарел как утверждение о коде: fallback на работающий бинарник уже
  есть. Работает ли сервис на устройстве — решает поддержка `make-process` в
  сборке приложения (§6, проба 1). Доклад описывал состояние кода ноября;
  настоящий анализ — чтение дерева 2026-12-17 (5a3228e).
- Attached-placement — документированный fallback: «the model runs in this
  Emacs, and the bridge stays off» (`lib/yeah.el:29-31`). Мост здесь не нужен
  по определению: агент и есть этот Emacs.

## 3. Чем агент исследует среду без внешних программ

Реестр built-ins (`lib/yeah-builtins.el:200-217`) даёт в attached-режиме:

| Инструменты | Реализация | На стоковом приложении |
|---|---|---|
| `read`, `glob`, `grep` | чистый Elisp, `directory-files` (`lib/yeah-files.el:191,306,413-425`) | да |
| `edit`, `write` | проверка тика, нативный undo (`lib/yeah-edit.el:403-426`) | да |
| `project-digest`, `todo`, `trash`, `journal-query`, `json-query` | чистый Elisp | да |
| `introspect`, `buffer-read`, `elisp-check`, `diagnostics` | Emacs сам (`lib/yeah-emacs.el:247-268`) | да |
| `finish`, `handoff` | журнал | да |
| `bash`, `job-*` | `make-process` + `sh -c` (`lib/yeah-process.el:417-420`) | только если подпроцессы работают (§6) |
| `git_status`, `git_diff`, `git_commit` | бинарник `git` (`lib/yeah-git.el:298+`) | нет; регистрируются и честно падают структурной ошибкой |

Вывод: исследовать файловую среду, читать и править файлы, вести журнал целей
агент может встроенными средствами уже сейчас. Shell расширяет это до команд
toybox (`/system/bin/sh`) — и решается той же пробой подпроцессов, что и сервис.

## 4. Где живут данные и что считать проектом

- Данные сессий: `yeah-data-home` = `~/.local/share/yeah/` от `HOME`
  (`lib/yeah-product.el:46-50`); у приложения `HOME` — его приватный каталог,
  запись туда разрешена (руководство Emacs, приложение H, «app data»).
- Корень проекта: `project-current` или `default-directory`
  (`lib/yeah-product.el:107-113`). На телефоне пользователь открывает каталог
  (например, `/sdcard/...`) — это и есть среда агента. Доступ к `/sdcard` на
  Android 11+ требует выдать приложению «All files access» (приложение H,
  «external storage»).

## 5. Модель

- gptel требуется мягко: `(require 'gptel nil t)` (`lib/yeah-gptel.el:22`);
  `(require 'yeah)` проходит и без него, падает только вызов модели.
- Поддерживаемый контракт: gptel 0.9.9.5/0.9.9.6 (`lib/yeah-gptel.el:51-53`);
  бутстрап ставит пин v0.9.9.6.
- Бэкенд и модель — обычные глобалы gptel: `gptel-backend`, `gptel-model`
  (`lib/yeah-model.el:105-107`, `lib/yeah-gptel.el:510-512`). Ключ — через
  механизм gptel; ядро глобальный gptel не мутирует.
- Транспорт на устройстве: curl в приложении нет, значит `gptel-use-curl`
  nil — HTTP через встроенный `url-retrieve`; работает он только при TLS и
  доверенных сертификатах в сборке приложения (§6, проба 2).
- `M-x yeah-doctor` требует Emacs ≥ 30.2 (`lib/yeah-doctor-ui.el:32-34`);
  F-Droid-приложение — 31.1, условие выполнено.

## 6. Две пробы, которые решают всё

Код гарантирует запуск UI и работу файловых инструментов. Что код гарантировать
не может, и что проверяется на устройстве за минуту в `M-:`:

```elisp
;; Проба 1: подпроцессы (решает bash/job-инструменты и сервис)
(condition-case e
    (let ((b (generate-new-buffer " *probe*")))
      (make-process :command '("sh" "-c" "echo ok")
                    :buffer b :connection-type 'pipe)
      (sleep-for 1) (prog1 (buffer-string) (kill-buffer b)))
  (error (format "no subprocess: %s" (error-message-string e))))

;; Проба 2: TLS встроенного HTTP (решает вызов модели)
(condition-case e (url-retrieve-synchronously
                   "https://melpa.org/packages/archive-contents")
  (error (format "no TLS: %s" (error-message-string e))))
```

Unknown здесь не pass: пока пробы не сняты, смышленость агента на устройстве —
гипотеза, а не факт. Красная проба 1 оставляет агента с файловой половиной
реестра (§3) и убирает сервис; красная проба 2 не оставляет ничего — тогда
модель достигается только снаружи (вариант C доклада об установке: Termux-сервер
+ ACP-клиент), и это отдельное решение владельца.

## 7. Простая строка (цель владельца)

После установщика и одноразовой настройки — одна команда:

```
M-x yeah           ; сервис попробуется, при отказе откроется attached
M-x yeah-attached  ; детерминированно без сервиса
```

Одноразовая настройка приложения (init.el, кладётся установщиком):

```elisp
(add-to-list 'load-path "/sdcard/emacs-lisp/yeah")
(add-to-list 'load-path "/sdcard/emacs-lisp/gptel")
(require 'yeah)
(setq gptel-use-curl nil)      ;; curl в приложении нет
;; gptel-backend, gptel-model, ключ — обычным способом gptel
```

## 8. Что проверено источниками, а что нет

Проверено чтением кода 2026-12-17 (ветка feat/android-pure-elisp-fetch,
5a3228e): fallback attached (`yeah.el:44-59`), `/proc/self/exe`
(`yeah-service.el:57-62`), чистый Elisp у файлов-инструментов
(`yeah-files.el:191,306,413-425`), make-process у bash (`yeah-process.el:417-420`),
git-инструменты (`yeah-git.el:298+`), data home (`yeah-product.el:46-50`),
project root (`yeah-product.el:107-113`), мягкий gptel (`yeah-gptel.el:22,51-53`),
doctor ≥ 30.2 (`yeah-doctor-ui.el:32-34`).

Не проверено (нужно устройство): поддержка `make-process` в сборке приложения;
TLS/сертификаты; доступ к `/sdcard` на конкретной версии Android; поведение
`/proc/self/exe` как программы сервиса. См. доклад
`docs/ANDROID-INSTALL.md` §5 (вариант B), §14 и §9 — выбор платформы и пути
остаётся за владельцем; настоящий файл готовит почву для волны установщика.
