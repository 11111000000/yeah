/**
 * Плагин Paseo: агент Yeah.
 *
 * Плагин регистрирует провайдера ACP, который поднимает ACP-сервер ядра
 * Yeah в Emacs и говорит с ним по проводу JSON-RPC. Человек выбирает агента
 * в Paseo так же, как любого другого: провайдер появляется в списке.
 *
 * Ключ провайдера в настройках не хранится: он лежит в файле окружения вне
 * дерева репозитория, и плагин только читает его оттуда.
 */
import type { PluginServerContext } from "@getpaseo/plugin/server";
import { runAcpProvider } from "@getpaseo/plugin/server/acp";
import path from "node:path";
import {
  expandHome,
  resolveEmacs,
  resolveGptelDir,
} from "./server/environment";
import { yeahCatalog } from "./server/catalog";
import {
  yeahOutcomeNotification,
  yeahToolCallTransformer,
  type YeahLaunch,
} from "./server/yeah";
import { yeahTransport, type YeahPlacement } from "./server/transport";
import {
  yeahSteerConnection,
  yeahSteerRegistry,
  yeahSteerWire,
} from "./server/steer";
import type { YeahService } from "./server/service";
import {
  yeahUsageConnection,
  yeahUsageNotification,
  yeahUsageRegistry,
} from "./server/usage";
import { yeahThinkingNotification } from "./server/thinking";
import { yeahDeliveryNotification } from "./server/delivery";
import {
  yeahAccountModels,
  yeahCatalogEntries,
  yeahDefaultModelId,
  yeahSettings,
  type YeahSettingsValues,
} from "./shared/settings";
import { yeahAccountKeyOf } from "./server/keys";
import { repoPathFromEnv } from "./shared/paths";

/** Настройки по умолчанию: те же значения, что в схеме настроек. */
const DEFAULTS: YeahSettingsValues = {
  repoPath: repoPathFromEnv(),
  gptelPath: "",
  emacsPath: "",
  accounts: [
    { id: "zai", host: "api.z.ai", endpoint: "/api/v1/responses", models: "glm-5.3-flash,glm-5.3", keyFile: "" },
    {
      id: "zai_2",
      host: "api.z.ai",
      endpoint: "/api/v1/responses",
      models: "glm-5.3-flash,glm-5.3",
      keyFile: "~/.config/yeah/live-glm.env",
    },
    { id: "zai_3", host: "api.z.ai", endpoint: "/api/paas/v4/chat/completions", models: "glm-5.3-flash,glm-5.3", keyFile: "" },
  ],
  defaultAccount: "zai_3",
  profile: "auto",
  dataHome: "",
  serviceMode: "spawn",
  serviceName: "paseo",
};

/** Собрать запуск ACP-сервера из настроек. */
export function launchOf(values: YeahSettingsValues, client = ""): YeahLaunch {
  const repo = expandHome(values.repoPath);
  return {
    emacs: resolveEmacs(values.emacsPath),
    lib: path.join(repo, "lib"),
    gptel: resolveGptelDir(values.gptelPath),
    accounts: values.accounts.map((account) => ({
      id: account.id,
      host: account.host,
      endpoint: account.endpoint,
      models: yeahAccountModels(account),
      key: yeahAccountKeyOf(values, account.id),
    })),
    defaultAccount: values.defaultAccount,
    profile: values.profile,
    dataHome: values.dataHome ? expandHome(values.dataHome) : "",
    client,
  };
}

/**
 * Аккаунты без ключа: сообщение в журнал.
 *
 * Каталог плагина публикует только то, что ядро сможет провести: аккаунт
 * без ключа в каталог не попадает.  Сам ключ не печатается никогда.
 */
function accountMissingKeyMessage(values: YeahSettingsValues): string | null {
  const withKeys = values.accounts.filter(
    (account) => yeahAccountKeyOf(values, account.id) !== "",
  );
  if (withKeys.length === 0) {
    return (
      "[yeah] ни у одного аккаунта нет ключа: проверьте файлы окружения " +
      "(YEAH_ACP_KEY_*, или ZAI_API_KEY / ZAI2_API_KEY / ZAI3_API_KEY демона)"
    );
  }
  const missing = values.accounts
    .filter((account) => !withKeys.includes(account))
    .map((account) => account.id);
  if (missing.length === 0) return null;
  return `[yeah] аккаунты без ключа (в каталог не попадут): ${missing.join(", ")}`;
}

export default function contribute(server: PluginServerContext) {
  const settings = server.registerSettings(yeahSettings);

  // Настройки читаются один раз и обновляются подпиской; процесс ACP
  // поднимается в момент подключения, поэтому он видит текущие значения и
  // перезапуск плагина не нужен.
  let values: YeahSettingsValues = DEFAULTS;
  const firstRead = settings.read();

  const apply = (next: YeahSettingsValues): void => {
    values = next;
    const missing = accountMissingKeyMessage(next);
    if (missing) console.log(missing);
  };

  firstRead
    .then((state) => {
      if (state.status === "ready") apply(state.values);
      else console.log(`[yeah] настройки не прочитаны: ${state.error}`);
    })
    .catch((error: unknown) => {
      console.log(`[yeah] настройки не прочитаны: ${String(error)}`);
    });

  settings.subscribe((state) => {
    if (state.status === "ready") apply(state.values);
  });

  // Реестр steering: сессия оркестратора и сессия ядра — это разные
  // идентификаторы, и плагин сопоставляет их по проводу.
  const steer = yeahSteerRegistry();

  // Реестр расхода хода: уведомление ядра приходит без указания сессии, а
  // событие провайдера без сессии некуда положить.  Реестр сопоставляет их.
  const usage = yeahUsageRegistry();

  // Идентификатор агента оркестратора, чья сессия открывается сейчас.
  // Хук `agent.open.before` срабатывает перед открытием сессии, а соединение
  // для этой сессии поднимается внутри неё, поэтому агент, чей запрос идёт
  // по проводу, известен к моменту, когда соединитель собирает запуск.
  // Сессии открываются по одной — их соединения поднимаются по очереди, и
  // пары «запрос → соединение» не перекрываются; параллельные открытия
  // сервисного размещения могут сопоставить идентификатор соседу.
  let lastAgentId = "";
  server.addHook("agent.open.before", async ({ request }) => {
    lastAgentId = request.agentId;
    return request;
  });

  // Сервис ядра, если выбрано сервисное размещение.  Он один на плагин:
  // сессии приходят к нему по очереди, и плагин помнит, к какому сокету
  // идти.  Размещение по умолчанию — свой Emacs на соединение, и тогда
  // сервиса нет.
  let service: YeahService | null = null;

  const provider = runAcpProvider({
    id: "yeah",
    label: "Yeah",
    description:
      "The Yeah kernel: an Emacs Lisp agent harness that runs inside Emacs",
    icon: "yeah-icon.svg",
    // Соединитель, а не команда: процесс ACP поднимает плагин, и его
    // окружение (путь к ядру, gptel и ключ) доезжает до Emacs целиком.
    connector: async () => {
      await firstRead.catch(() => undefined);
      const launch = launchOf(values, lastAgentId);
      const transport = await yeahTransport({
        launch,
        mode: values.serviceMode as YeahPlacement,
        serviceName: values.serviceName,
        service,
      });
      // Сервис один на плагин: следующий агент приходит к тому же Emacs, и его
      // соединение не стоит ничего, кроме сокета.
      service = transport.service;
      // Провод обёрнут: плагин видит, какую сессию ядро открыло, и может
      // слать в ядро `session/steer` мимо адаптера.
      return yeahSteerWire(transport.stream, steer);
    },
    transformers: [
      { toolCall: yeahToolCallTransformer },
      {
        // Исход прогона — словарь ядра, а не ACP: ядро шлёт его
        // уведомлением `yeah/outcome` только тем, кто объявил
        // `yeah.runOutcome` в `_meta` возможностей клиента. Оркестратор
        // такого метода не знает, поэтому плагин переводит исход в
        // уведомление, которое оркестратор показывает.
        notification: yeahOutcomeNotification,
      },
      {
        // Расход хода — тоже словарь ядра: ядро шлёт его уведомлением
        // `yeah/usage` тем, кто объявил `yeah.usage`. Соединитель
        // оркестратора выбрасывает ответ на `session/prompt` вместе с
        // полем `usage`, поэтому плагин берёт расход из уведомления и
        // отдаёт его событием `session.usage` — тем, что оркестратор
        // переносит в расход агента.
        notification: yeahUsageNotification(usage),
      },
      {
        // Состояние мышления — словарь ядра: уведомление `yeah/thinking`
        // ядро шлёт тем, кто объявил `yeah.thinking`, и плагин превращает
        // его в строку таймлайна, которую оркестратор рисует как «Thinking»
        // вместо последнего инструмента, который давно закончился.
        notification: yeahThinkingNotification,
      },
      {
        // Аварийная доставка — тоже словарь ядра: уведомление
        // `yeah/delivery` ядро шлёт тем, кто объявил `yeah.delivery`,
        // и плагин превращает его в уведомление, которое человек читает
        // рядом с доставленными словами: ответ восстановлен из
        // черновика, а не написан.
        notification: yeahDeliveryNotification,
      },
      {
        // Модель сессии меняет ядро: оно публикует модели в ответе
        // `session/new` и меняет модель через `session/set_config_option`.
        // Плагин публикует каталог моделей, которые знает его бэкенд, и
        // не перехватывает смену модели -- запрос уходит в ядро.  Аккаунт
        // без ключа в каталог не попадает: модель, которой нет у ядра,
        // клиенту не предлагают.
        discover: (catalog) => {
          const entries = yeahCatalogEntries(values).filter(
            (entry) => yeahAccountKeyOf(values, entry.accountId) !== "",
          );
          const models = entries.map((entry) => entry.modelId);
          const defaultModel = yeahDefaultModelId(values);
          return yeahCatalog(
            catalog,
            models,
            models.includes(defaultModel) ? defaultModel : undefined,
          );
        },
      },
    ],
  });

  server.registerProvider({
    ...provider,
    // Соединение обёрнуто: события соединения идут дальше как есть, а
    // расход хода добавляется к ним -- оркестратор считает токены хода
    // только по событию `session.usage`.  Снаружи -- steering: запрос,
    // пришедший посреди хода, доходит до ядра как уточнение, а не как новый
    // ход, и возможность steering объявляется, только когда оркестратор её
    // предложил.
    connect: async (request) =>
      yeahSteerConnection(
        yeahUsageConnection(await provider.connect(request), usage),
        steer,
        request.capabilities,
        lastAgentId,
      ),
  });

  return () => {
    delete process.env.YEAH_ACP_KEY;
    // Плагин уходит — сервис уходит с ним: сервис без хозяина ждёт клиента,
    // который не придёт.
    void service?.close();
    service = null;
  };
}
