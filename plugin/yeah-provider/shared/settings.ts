import { defineSettings } from "@getpaseo/plugin";
import { z } from "zod";
import { expandHome, readEnvFile } from "../server/environment";
import { repoPathFromEnv } from "./paths";

/** Один аккаунт провайдера: GLM-аккаунт с именем и своим ключом. */
const accountSchema = z.strictObject({
  /** Имя аккаунта: оно же префикс модели (`zai_2/glm-5.3-flash`). */
  id: z.string().max(40),
  /** Хост провайдера. */
  host: z.string().max(200),
  /**
   * Эндпоинт провайдера.
   *
   * Для GLM это Responses API Z.ai. Для OpenAI-совместимых провайдеров
   * можно вернуть `/v1/chat/completions`.
   */
  endpoint: z.string().max(4096),
  /** Модели аккаунта: список через запятую. */
  models: z.string().max(2000),
  /**
   * Файл окружения с ключом аккаунта; вне дерева репозитория.
   *
   * Пустое имя файла — ключ берётся из окружения демона: у аккаунтов Z.ai
   * это `ZAI_API_KEY`, `ZAI2_API_KEY`, `ZAI3_API_KEY` по номеру имени.
   */
  keyFile: z.string().max(4096),
});

/**
 * Настройки провайдера Yeah.
 *
 * Ключи аккаунтов здесь не хранятся: каждый лежит в своём файле окружения
 * вне дерева репозитория, или в окружении демона.  Настройки видны человеку
 * в настройках хоста Paseo.
 *
 * Плагин лежит в репозитории ядра (`plugin/yeah-provider`), но собранный
 * бандл не знает, где он лежит, поэтому корень ядра приходит из окружения
 * (`YEAH_REPO_PATH`) или из этой настройки.
 */
/** Аккаунты по умолчанию: три GLM-аккаунта Z.ai, как в конфиге codex. */
const DEFAULT_ACCOUNTS = [
  { id: "zai", host: "api.z.ai", endpoint: "/api/v1/responses", models: "glm-5.3-flash,glm-5.3", keyFile: "" },
  {
    id: "zai_2",
    host: "api.z.ai",
    endpoint: "/api/v1/responses",
    models: "glm-5.3-flash,glm-5.3",
    keyFile: "~/.config/yeah/live-glm.env",
  },
  { id: "zai_3", host: "api.z.ai", endpoint: "/api/v1/responses", models: "glm-5.3-flash,glm-5.3", keyFile: "" },
];

export const yeahSettings = defineSettings({
  id: "yeah",
  scope: "host",
  version: 2,
  schema: z.strictObject({
    /** Каталог ядра Yeah: там `lib/`, из которого грузятся модули. */
    repoPath: z.string().max(4096).default(repoPathFromEnv()),
    /** Каталог сборки gptel; пусто — искать в `~/.emacs.d/elpa`. */
    gptelPath: z.string().max(4096).default(""),
    /** Путь к Emacs; пусто — искать в известных местах. */
    emacsPath: z.string().max(4096).default(""),
    /**
     * Аккаунты провайдера: три GLM-аккаунта Z.ai, как в конфиге codex
     * (`zai`, `zai_2`, `zai_3`).  Модель каталога носит префикс аккаунта
     * (`zai_2/glm-5.3-flash`), и ядро ведёт её на бэкенде своего аккаунта.
     * MiniMax здесь нет: решение владельца от 2026-12-08 (docs/PLAN.md §13).
     */
    accounts: z.array(accountSchema).min(1).max(8).default(DEFAULT_ACCOUNTS),
    /** Аккаунт по умолчанию: его первую модель получает новая сессия. */
    defaultAccount: z.string().max(40).default("zai_2"),
    /**
     * Профиль разрешений: `build` спрашивает человека, `plan` запрещает, `auto` никого не спрашивает.
     *
     * Профиль по умолчанию — `auto`: оркестратор запускает агента без человека
     * у клавиатуры (решение владельца от 2026-11-19, docs/ARCHITECTURE.md D9),
     * и вопрос, на который никто не ответит, — это вопрос, который стоит
     * прогона.  Профиль `build` оставлен для той установки, где человек
     * отвечает за агента.
     */
    profile: z
      .union([
        z.literal("plan"),
        z.literal("workspace"),
        z.literal("build"),
        z.literal("auto"),
      ])
      .default("auto"),
    /**
     * Размещение ядра: `spawn` — свой Emacs на соединение, `service` — один
     * Emacs на всех агентов, сессии приходят к нему по сокету.
     *
     * По умолчанию — `spawn`: так плагин работал, и человек ничего не
     * выбирал.  Сервисное размещение меняет то, как агент получает ядро, и
     * решение о нём — за человеком.
     */
    serviceMode: z.union([z.literal("spawn"), z.literal("service")]).default("spawn"),
    /** Имя сервиса: имя его сокета; сервисы с разным именем не мешают друг другу. */
    serviceName: z.string().max(200).default("paseo"),
    /** Каталог данных Yeah; пусто — умолчание ядра. */
    dataHome: z.string().max(4096).default(""),
  }),
  /**
   * Версия 1 хранила один главный аккаунт и второй (`glm/`).  MiniMax убран
   * (решение владельца от 2026-12-08), и главный аккаунт этой установки вёл
   * ключ ZAI2 из `live-glm.env` — он становится `zai_2`, аккаунтом по
   * умолчанию.  Ключи `zai` и `zai_3` берутся из окружения демона.
   */
  migrate: (values, fromVersion) => {
    if (fromVersion >= 2) return values;
    const old = (values ?? {}) as Record<string, unknown>;
    const str = (value: unknown, fallback: string): string =>
      typeof value === "string" && value.length > 0 ? value : fallback;
    const host = str(old.host, "api.z.ai");
    const endpoint = str(old.endpoint, "/api/v1/responses");
    const models = str(old.models, "glm-5.3-flash,glm-5.3");
    return {
      repoPath: str(old.repoPath, repoPathFromEnv()),
      gptelPath: str(old.gptelPath, ""),
      emacsPath: str(old.emacsPath, ""),
      accounts: [
        { id: "zai", host, endpoint, models, keyFile: "" },
        { id: "zai_2", host, endpoint, models, keyFile: str(old.keyFile, "~/.config/yeah/live-glm.env") },
        { id: "zai_3", host, endpoint, models, keyFile: "" },
      ],
      defaultAccount: "zai_2",
      profile: str(old.profile, "auto"),
      serviceMode: str(old.serviceMode, "spawn"),
      serviceName: str(old.serviceName, "paseo"),
      dataHome: str(old.dataHome, ""),
    };
  },
});

/** Значения настроек провайдера. */
export type YeahSettingsValues = z.output<typeof yeahSettings.schema>;

/** Аккаунт в значениях настроек, как их читает запуск. */
export type YeahAccountValues = z.output<typeof accountSchema>;

/** Модели аккаунта: список через запятую, без пустых имён. */
export function yeahAccountModels(account: Pick<YeahAccountValues, "models">): string[] {
  return account.models
    .split(",")
    .map((name) => name.trim())
    .filter((name) => name.length > 0);
}

/** Аккаунт по его имени, или nil. */
export function yeahAccountOf(
  values: YeahSettingsValues,
  accountId: string,
): YeahAccountValues | undefined {
  return values.accounts.find((account) => account.id === accountId);
}

/**
 * Запись каталога: модель одного аккаунта.
 *
 * Имя на проводе — `<аккаунт>/<модель>`: префикс — это имя аккаунта,
 * а не часть имени модели.  Ядро читает его из маршрута и передаёт в
 * аккаунт голое имя.
 */
export interface YeahCatalogEntry {
  accountId: string;
  modelId: string;
}

/**
 * Записи каталога: модели каждого аккаунта с его префиксом.
 *
 * Аккаунт без моделей — не аккаунт: записей за ним нет.
 */
export function yeahCatalogEntries(values: YeahSettingsValues): YeahCatalogEntry[] {
  const entries: YeahCatalogEntry[] = [];
  const seen = new Set<string>();
  for (const account of values.accounts) {
    for (const model of yeahAccountModels(account)) {
      const modelId = `${account.id}/${model}`;
      if (seen.has(modelId)) continue;
      seen.add(modelId);
      entries.push({ accountId: account.id, modelId });
    }
  }
  return entries;
}

/** Имена моделей каталога: `<аккаунт>/<модель>`, по одному разу. */
export function yeahCatalogModels(values: YeahSettingsValues): string[] {
  return yeahCatalogEntries(values).map((entry) => entry.modelId);
}

/**
 * Модель по умолчанию: первая модель аккаунта по умолчанию.
 *
 * Аккаунт без моделей или без имени — каталог без умолчания: пустая строка.
 */
export function yeahDefaultModelId(values: YeahSettingsValues): string {
  const account = yeahAccountOf(values, values.defaultAccount);
  const model = account ? yeahAccountModels(account)[0] : undefined;
  return account && model ? `${account.id}/${model}` : "";
}

/**
 * Имя переменной окружения с ключом аккаунта: `YEAH_ACP_KEY_<ИМЯ>`.
 * Не-буквы имени становятся подчёркиваниями: `zai_2` даёт
 * `YEAH_ACP_KEY_ZAI_2`.
 */
export function yeahAccountKeyName(accountId: string): string {
  const san = accountId.toUpperCase().replace(/[^A-Z0-9]/g, "_");
  return `YEAH_ACP_KEY_${san}`;
}

/**
 * Имя переменной окружения демона с ключом аккаунта Z.ai: `zai` живёт в
 * `ZAI_API_KEY`, `zai_2` — в `ZAI2_API_KEY`.  Имя не по этому правилу
 * fallback-а не имеет: пустая строка.
 */
export function yeahProviderKeyName(accountId: string): string {
  const match = /^zai(?:_([0-9]+))?$/i.exec(accountId);
  if (!match) return "";
  return match[1] ? `ZAI${match[1]}_API_KEY` : "ZAI_API_KEY";
}

/**
 * Ключ аккаунта: своё окружение, затем свой файл, затем окружение демона
 * Z.ai.  Значение не возвращается наружу и не печатается.
 */
export function yeahAccountKeyOf(
  values: YeahSettingsValues,
  accountId: string,
  env: NodeJS.ProcessEnv = process.env,
): string {
  const fromEnv = env[yeahAccountKeyName(accountId)] ?? "";
  if (fromEnv) return fromEnv;
  const account = yeahAccountOf(values, accountId);
  if (account && account.keyFile.length > 0) {
    const file = readEnvFile(expandHome(account.keyFile));
    const fromFile = file.YEAH_ACP_KEY ?? file.YEAH_TEST_KEY ?? "";
    if (fromFile) return fromFile;
  }
  const provider = yeahProviderKeyName(accountId);
  return provider ? (env[provider] ?? "") : "";
}
