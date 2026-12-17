/**
 * Запуск ACP-сервера Yeah: команда, окружение и формы.
 *
 * Всё живое форма берёт из окружения, а не из текста команды: путь к ядру,
 * каталог gptel, аккаунты и их ключи приходят переменными `YEAH_ACP_*`.
 * Ключ аккаунта в команду не попадает — он живёт в окружении процесса.
 *
 * Модуль ничего не знает про библиотеки: тут только то, что нужно, чтобы
 * поднять ядро.  Сервисный путь плагина (server/service.ts) берёт отсюда
 * команду сервиса и не тянет за собой ничего, что не работает без
 * установленных зависимостей.
 */
import path from "node:path";

/** Аккаунт провайдера в запуске: бэкенд gptel и его модели. */
export interface YeahAccountLaunch {
  /** Имя аккаунта: префикс моделей на проводе (`zai_2/glm-5.3-flash`). */
  id: string;
  /** Хост провайдера. */
  host: string;
  /** Эндпоинт провайдера. */
  endpoint: string;
  /** Имена моделей аккаунта, как их знает бэкенд (без префикса). */
  models: readonly string[];
  /** Ключ аккаунта; пустое значение — аккаунта нет. */
  key: string;
}

/** Пути и параметры, из которых собирается запуск ACP-сервера Yeah. */
export interface YeahLaunch {
  /** Абсолютный путь к Emacs. */
  emacs: string;
  /** Каталог `lib` ядра Yeah. */
  lib: string;
  /** Каталог сборки gptel; пусто, если gptel на хосте нет. */
  gptel: string;
  /** Аккаунты провайдера: бэкенд gptel на каждый. */
  accounts: readonly YeahAccountLaunch[];
  /** Аккаунт по умолчанию: его первая модель ждёт новую сессию. */
  defaultAccount: string;
  /** Профиль разрешений: `plan` запрещает, `build` спрашивает человека. */
  profile: "plan" | "workspace" | "build" | "auto";
  /** Каталог данных Yeah; пусто — умолчание ядра. */
  dataHome: string;
  /**
   * Идентификатор клиента, которого обслуживает этот запуск: агент
   * оркестратора.  Пусто — идентификатора нет, и ядро ведёт сессию
   * без имени клиента.
   */
  client: string;
}

/** Имена переменных окружения, через которые ACP-сервер получает настройки. */
export const ENV = {
  lib: "YEAH_ACP_LIB",
  gptel: "YEAH_ACP_GPTEL",
  /** Имена аккаунтов через запятую, в порядке каталога. */
  accounts: "YEAH_ACP_ACCOUNTS",
  /** Аккаунт по умолчанию: его первая модель ждёт новую сессию. */
  defaultAccount: "YEAH_ACP_DEFAULT_ACCOUNT",
  profile: "YEAH_ACP_PROFILE",
  dataHome: "YEAH_ACP_DATA_HOME",
  /** Постоянный самописец ошибок: `1`/`true`/`on` — включён с запуска. */
  debugRecord: "YEAH_DEBUG_RECORD",
  /** Путь сокета, на котором сервис слушает ACP. */
  socket: "YEAH_ACP_SOCKET",
  /** Идентификатор клиента (агента оркестратора), которого обслуживает запуск. */
  client: "YEAH_ACP_CLIENT_ID",
} as const;

/**
 * Имя переменной окружения аккаунта.
 *
 * Идентификатор в верхнем регистре, не-буквы становятся подчёркиваниями:
 * `zai_2` даёт `YEAH_ACP_ACCOUNT_ZAI_2_HOST` и соседей.  Форма запуска
 * строит имя тем же правилом из `id` — контракт двух сторон.
 */
export function accountEnvName(
  id: string,
  field: "HOST" | "ENDPOINT" | "MODELS" | "KEY",
): string {
  const san = id.toUpperCase().replace(/[^A-Z0-9]/g, "_");
  return `YEAH_ACP_ACCOUNT_${san}_${field}`;
}

/**
 * Форма запуска Emacs.
 *
 * Порядок важен: сначала путь поиска модулей, потом gptel и бэкенды
 * аккаунтов, потом ядро Yeah и профиль разрешений, и только потом сервер ACP.
 *
 * Пустая переменная окружения — это отсутствие значения, а не значение:
 * пустой каталог в `load-path` и пустой каталог данных ломают ядро.
 *
 * Каждый аккаунт получает свой бэкенд gptel и маршруты своих моделей:
 * модель сессии меняется по проводу, и gptel берёт только ту модель,
 * которую знает бэкенд её аккаунта.
 */
/**
 * Настройка ядра в процессе сервера: путь поиска модулей, gptel и бэкенды
 * аккаунтов, профиль прав.
 *
 * Настройка одна и та же для обоих размещений: и для сервера на stdio, и для
 * сервиса на сокете.  Различается только последняя строка формы — куда
 * сервер слушает.
 */
const CORE_SETUP = `  (dolist (dir (list (getenv "${ENV.lib}") (getenv "${ENV.gptel}")))
    (when (and dir (not (string-empty-p dir)))
      (add-to-list 'load-path dir)))
  (let ((home (getenv "${ENV.dataHome}")))
    (when (and home (not (string-empty-p home)))
      (setq yeah-data-home home)))
  (require 'gptel)
  (require 'gptel-openai)
  (require 'gptel-openai-responses)
  (require 'yeah-model)
  ;; Аккаунты провайдера: бэкенд gptel на каждый, и маршрут
  ;; "<аккаунт>/<модель>" на каждую его модель.  Модель, которую клиент
  ;; называет с префиксом аккаунта (zai_2/glm-5.3-flash), ядро ведёт на
  ;; бэкенде этого аккаунта под голым именем.  Имя переменных аккаунта
  ;; строит то же правило, что пишет окружение: идентификатор в верхнем
  ;; регистре, не-буквы в "_".  Аккаунт без ключа или без моделей — не
  ;; аккаунт: пустая переменная окружения значит отсутствие значения.
  (setq yeah-model-backends nil)
  (let ((ids (split-string (or (getenv "${ENV.accounts}") "") "," t "[ \\\\t]+"))
        (default-id (getenv "${ENV.defaultAccount}"))
        (first-backend nil)
        (first-model nil))
    (dolist (id ids)
      (let* ((prefix (concat "YEAH_ACP_ACCOUNT_"
                             (replace-regexp-in-string "[^A-Za-z0-9]" "_"
                                                       (upcase id))))
             (host (getenv (concat prefix "_HOST")))
             (endpoint (getenv (concat prefix "_ENDPOINT")))
             (key (getenv (concat prefix "_KEY")))
             (raw (getenv (concat prefix "_MODELS"))))
        (when (and key (not (string-empty-p key))
                   raw (not (string-empty-p raw)))
          (let* ((names (split-string raw "," t "[ \\\\t]+"))
                 (api-host (if (and host (not (string-empty-p host)))
                               host
                             "api.z.ai"))
                 (api-endpoint (if (and endpoint (not (string-empty-p endpoint)))
                                   endpoint
                                 "/api/v1/responses"))
                 (backend (if (string-match-p "responses" api-endpoint)
                              (gptel-make-openai-responses (concat "paseo-" id)
                                :host api-host
                                :endpoint api-endpoint
                                :key key
                                :models (mapcar #'intern names)
                                :stream t)
                            (gptel-make-openai (concat "paseo-" id)
                              :host api-host
                              :endpoint api-endpoint
                              :key key
                              :models (mapcar #'intern names)
                              :stream t))))
            (unless first-backend (setq first-backend backend))
            (unless first-model
              (setq first-model (intern (concat id "/" (car names)))))
            (setq yeah-model-backends
                  (append yeah-model-backends
                          (mapcar (lambda (name)
                                    (list :name (concat id "/" name)
                                          :backend backend
                                          :model (intern name)))
                                  names)))
            (when (and default-id (string-equal id default-id))
              (setq gptel-backend backend)
              (setq gptel-model (intern (concat id "/" (car names)))))))))
    ;; Сессия, которую никто не дал модели, едет на аккаунт по умолчанию;
    ;; аккаунт по умолчанию без ключа — на первый живой аккаунт.
    (unless (and (boundp 'gptel-backend) gptel-backend)
      (setq gptel-backend first-backend))
    (unless (and (boundp 'gptel-model) gptel-model)
      (setq gptel-model first-model)))
  (require 'yeah-perm)
  (require 'yeah-acp)
  (require 'yeah-debug)
  (yeah-debug-maybe-arm-from-environment)
  (dolist (rule (yeah-perm-profile (let ((profile (getenv "${ENV.profile}")))
                                     (if (and profile (not (string-empty-p profile)))
                                         profile
                                       "build"))))
    (yeah-perm-rules-add rule))
`;

export const LAUNCH_FORM = `(progn${CORE_SETUP}
  (yeah-acp-serve))`;

/**
 * Форма запуска сервиса: те же бэкенды аккаунтов, но сервер слушает сокет.
 *
 * Путь сокета приходит в окружении: имя сокета — это имя сервиса, и плагин
 * знает его раньше, чем сервис поднимется.  Жизнь сервиса — это сокет жизни
 * хозяина: сервис смотрит на него и заканчивается, когда хозяин уходит.
 */
export const SERVICE_FORM = `(progn${CORE_SETUP}
  (yeah-acp-serve-socket (getenv "${ENV.socket}") nil nil 'local nil))`;

/** Команда запуска ACP-сервера: Emacs в пакетном режиме и форма выше. */
export function acpCommand(launch: YeahLaunch): readonly [string, ...string[]] {
  return [launch.emacs, "-Q", "--batch", "--eval", LAUNCH_FORM];
}

/** Команда запуска сервиса: Emacs в пакетном режиме и форма сервиса. */
export function serviceCommand(launch: YeahLaunch): readonly [string, ...string[]] {
  return [launch.emacs, "-Q", "--batch", "--eval", SERVICE_FORM];
}

/**
 * Окружение процесса ACP.
 *
 * За основу берётся окружение плагина, а поверх него — переменные запуска
 * ядра. Ключ аккаунта попадает сюда из файла вне дерева репозитория или из
 * окружения демона и в настройки плагина не попадает: значение не печатается
 * и не сохраняется.
 *
 * В `PATH` добавляется каталог Emacs: окружение демона не содержит профиля
 * Nix, а ядру нужен `bash` и `git` рядом с Emacs.
 */
export function launchEnv(
  launch: YeahLaunch,
  base: NodeJS.ProcessEnv = process.env,
): Record<string, string> {
  const env: Record<string, string> = {};
  for (const [name, value] of Object.entries(base)) {
    if (typeof value === "string") env[name] = value;
  }
  env[ENV.lib] = launch.lib;
  env[ENV.gptel] = launch.gptel;
  env[ENV.accounts] = launch.accounts.map((account) => account.id).join(",");
  env[ENV.defaultAccount] = launch.defaultAccount;
  env[ENV.profile] = launch.profile;
  env[ENV.dataHome] = launch.dataHome;
  // Идентификатор клиента ядро читает из окружения: пустая переменная —
  // отсутствие значения, и ядро ведёт сессию без имени клиента.
  if (launch.client) env[ENV.client] = launch.client;
  for (const account of launch.accounts) {
    env[accountEnvName(account.id, "HOST")] = account.host;
    env[accountEnvName(account.id, "ENDPOINT")] = account.endpoint;
    env[accountEnvName(account.id, "MODELS")] = account.models.join(",");
    env[accountEnvName(account.id, "KEY")] = account.key;
  }
  const emacsDir = path.dirname(launch.emacs);
  const currentPath = env.PATH ?? "";
  env.PATH = currentPath
    .split(path.delimiter)
    .filter((entry) => entry && entry !== emacsDir)
    .join(path.delimiter);
  env.PATH = [emacsDir, env.PATH].filter(Boolean).join(path.delimiter);
  return env;
}
