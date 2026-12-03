import assert from "node:assert/strict";
import { test } from "node:test";
import {
  yeahCatalogModels,
  yeahGlmModelsOf,
  yeahModelsOf,
  type YeahSettingsValues,
} from "../shared/settings";

const base: YeahSettingsValues = {
  repoPath: "/tmp/yeah",
  gptelPath: "",
  emacsPath: "",
  model: "MiniMax-M3.1-Flash",
  models: "",
  host: "api.minimax.io",
  endpoint: "/v1/chat/completions",
  profile: "build",
  serviceMode: "spawn",
  serviceName: "paseo",
  keyFile: "~/.config/yeah/live.env",
  glmHost: "api.z.ai",
  glmEndpoint: "/api/v1/responses",
  glmModels: "",
  glmKeyFile: "~/.config/yeah/live-glm.env",
  dataHome: "",
};

test("пустой список моделей — одна модель запуска", () => {
  assert.deepEqual(yeahModelsOf(base), ["MiniMax-M3.1-Flash"]);
});

test("список моделей читается через запятую", () => {
  // Модель запуска есть в списке всегда, и она первая: на ней сервер
  // стартует, и она модель по умолчанию.
  assert.deepEqual(yeahModelsOf({ ...base, models: "model-a, model-b ,model-c" }), [
    "MiniMax-M3.1-Flash",
    "model-a",
    "model-b",
    "model-c",
  ]);
});

test("модель запуска есть в списке всегда", () => {
  assert.deepEqual(yeahModelsOf({ ...base, model: "model-a", models: "model-b" }), [
    "model-a",
    "model-b",
  ]);
});

test("модели второго аккаунта читаются через запятую", () => {
  assert.deepEqual(yeahGlmModelsOf({ ...base, glmModels: "glm-5.3-flash, glm-5.3" }), [
    "glm-5.3-flash",
    "glm-5.3",
  ]);
  assert.deepEqual(yeahGlmModelsOf({ ...base, glmModels: "" }), []);
});

test("каталог несёт оба аккаунта: второй — с префиксом glm/", () => {
  assert.deepEqual(
    yeahCatalogModels({ ...base, models: "MiniMax-M3.1-Flash", glmModels: "glm-5.3-flash,glm-5.3" }),
    ["MiniMax-M3.1-Flash", "glm/glm-5.3-flash", "glm/glm-5.3"],
  );
  // Аккаунт без моделей — не аккаунт: каталог несёт только первый аккаунт.
  assert.deepEqual(yeahCatalogModels({ ...base, models: "MiniMax-M3.1-Flash", glmModels: "" }), [
    "MiniMax-M3.1-Flash",
  ]);
  // Модель, которая есть в обоих списках, в каталоге одна.
  // Модель запуска есть в каталоге всегда, даже когда её нет в списках.
  assert.deepEqual(yeahCatalogModels({ ...base, models: "m", glmModels: "m" }), [
    "MiniMax-M3.1-Flash",
    "m",
    "glm/m",
  ]);
});
