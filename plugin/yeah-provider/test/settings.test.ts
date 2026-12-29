import assert from "node:assert/strict";
import { test } from "node:test";
import {
  yeahAccountKeyName,
  yeahAccountModels,
  yeahAccountOf,
  yeahCatalogEntries,
  yeahCatalogModels,
  yeahDefaultModelId,
  yeahProviderKeyName,
  yeahSettings,
  type YeahSettingsValues,
} from "../shared/settings";

const qwenModels = [
  "qwen4-max",
  "qwen3.8-max",
  "qwen3.8-flash",
  "qwen3.7-max",
  "qwen3.7-plus",
  "qwen3.6-flash",
];

const qwen = {
  id: "qwen",
  host: "token-plan.ap-southeast-1.maas.aliyuncs.com",
  endpoint: "/compatible-mode/v1/responses",
  models: qwenModels.join(","),
  keyFile: "~/.config/yeah/live-qwen.env",
};

/** Значения по умолчанию: те же четыре аккаунта, что в схеме. */
const base: YeahSettingsValues = {
  repoPath: "/tmp/yeah",
  gptelPath: "",
  emacsPath: "",
  accounts: [
    { id: "zai", host: "api.z.ai", endpoint: "/api/v1/responses", models: "glm-5.3-flash,glm-5.3", keyFile: "" },
    { id: "zai_2", host: "api.z.ai", endpoint: "/api/v1/responses", models: "glm-5.3-flash,glm-5.3", keyFile: "" },
    { id: "zai_3", host: "api.z.ai", endpoint: "/api/v1/responses", models: "glm-5.3-flash,glm-5.3", keyFile: "" },
    qwen,
  ],
  defaultAccount: "zai_2",
  profile: "auto",
  serviceMode: "service",
  serviceName: "paseo",
  dataHome: "",
};

test("модели аккаунта читаются через запятую, без пустых имён", () => {
  assert.deepEqual(
    yeahAccountModels({ models: " glm-5.3-flash, , glm-5.3 ,model-c" }),
    ["glm-5.3-flash", "glm-5.3", "model-c"],
  );
  assert.deepEqual(yeahAccountModels({ models: "" }), []);
});

test("каталог несёт модели каждого аккаунта с его префиксом", () => {
  assert.deepEqual(yeahCatalogModels(base), [
    "zai/glm-5.3-flash",
    "zai/glm-5.3",
    "zai_2/glm-5.3-flash",
    "zai_2/glm-5.3",
    "zai_3/glm-5.3-flash",
    "zai_3/glm-5.3",
    ...qwenModels.map((model) => `qwen/${model}`),
  ]);
});

test("аккаунт без моделей — не аккаунт: записей за ним нет", () => {
  const values: YeahSettingsValues = {
    ...base,
    accounts: [
      { id: "zai", host: "api.z.ai", endpoint: "/e", models: "", keyFile: "" },
      { id: "zai_2", host: "api.z.ai", endpoint: "/e", models: "glm-5.3-flash", keyFile: "" },
    ],
  };
  assert.deepEqual(yeahCatalogEntries(values), [
    { accountId: "zai_2", modelId: "zai_2/glm-5.3-flash" },
  ]);
});

test("модель по умолчанию — первая модель аккаунта по умолчанию", () => {
  assert.equal(yeahDefaultModelId(base), "zai_2/glm-5.3-flash");
});

test("аккаунт по умолчанию без моделей — каталог без умолчания", () => {
  const values: YeahSettingsValues = {
    ...base,
    defaultAccount: "zai_9",
    accounts: [base.accounts[0]!],
  };
  assert.equal(yeahDefaultModelId(values), "");
});

test("имена переменных окружения ключей строятся из имени аккаунта", () => {
  assert.equal(yeahAccountKeyName("zai"), "YEAH_ACP_KEY_ZAI");
  assert.equal(yeahAccountKeyName("zai_2"), "YEAH_ACP_KEY_ZAI_2");
});

test("ключ аккаунта Z.ai демона живёт в ZAI<n>_API_KEY", () => {
  assert.equal(yeahProviderKeyName("zai"), "ZAI_API_KEY");
  assert.equal(yeahProviderKeyName("zai_2"), "ZAI2_API_KEY");
  assert.equal(yeahProviderKeyName("zai_3"), "ZAI3_API_KEY");
  assert.equal(yeahProviderKeyName("minimax"), "");
  assert.equal(yeahProviderKeyName("qwen"), "");
});

test("миграция v1 хранит размещение и переносит ключ главного аккаунта в zai_2", () => {
  // Файл этой установки до версии 2: сервисное размещение, ключ ZAI2
  // в live-glm.env, второй аккаунт погашен (MiniMax убран 2026-12-08).
  const stored = {
    serviceMode: "service",
    host: "api.z.ai",
    endpoint: "/api/v1/responses",
    model: "glm-5.3-flash",
    models: "glm-5.3-flash,glm-5.3",
    keyFile: "~/.config/yeah/live-glm.env",
    profile: "auto",
    glmHost: "",
    glmEndpoint: "",
    glmModels: "",
    glmKeyFile: "",
  };
  const migrated = yeahSettings.schema.parse(
    yeahSettings.migrate?.(stored, 1),
  ) as YeahSettingsValues;
  assert.equal(migrated.serviceMode, "service");
  assert.equal(migrated.profile, "auto");
  assert.equal(migrated.defaultAccount, "zai_3");
  assert.equal(migrated.accounts.length, 4);
  const zai2 = yeahAccountOf(migrated, "zai_2");
  const migratedQwen = yeahAccountOf(migrated, "qwen");
  assert.equal(zai2?.keyFile, "~/.config/yeah/live-glm.env");
  assert.equal(yeahAccountOf(migrated, "zai")?.keyFile, "");
  assert.equal(yeahAccountOf(migrated, "zai_3")?.keyFile, "");
  assert.equal(migratedQwen?.host, qwen.host);
  assert.equal(migratedQwen?.endpoint, qwen.endpoint);
  assert.deepEqual(yeahAccountModels(migratedQwen!), qwenModels);
  assert.deepEqual(yeahCatalogModels(migrated), [
    "zai/glm-5.3-flash",
    "zai/glm-5.3",
    "zai_2/glm-5.3-flash",
    "zai_2/glm-5.3",
    "zai_3/glm-5.3-flash",
    "zai_3/glm-5.3",
    ...qwenModels.map((model) => `qwen/${model}`),
  ]);
});

test("миграция пустого хранилища даёт умолчания схемы", () => {
  const migrated = yeahSettings.schema.parse(
    yeahSettings.migrate?.(undefined, 1),
  ) as YeahSettingsValues;
  assert.equal(migrated.defaultAccount, "zai_3");
  assert.equal(migrated.serviceMode, "spawn");
  assert.equal(migrated.accounts.length, 4);
  assert.equal(yeahAccountOf(migrated, "qwen")?.keyFile, qwen.keyFile);
});

test("умолчания схемы публикуют Qwen в каталоге Yeah", () => {
  const values = yeahSettings.schema.parse({}) as YeahSettingsValues;
  assert.deepEqual(yeahAccountModels(yeahAccountOf(values, "qwen")!), qwenModels);
  assert.ok(yeahCatalogModels(values).includes("qwen/qwen4-max"));
});
