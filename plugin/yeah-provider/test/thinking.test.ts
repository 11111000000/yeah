import assert from "node:assert/strict";
import { test } from "node:test";
import {
  THINKING_KEY,
  THINKING_METHOD,
  yeahInitializeRequest,
} from "../shared/vocabulary";
import {
  yeahThinkingItem,
  yeahThinkingNotification,
  yeahThinkingOf,
} from "../server/thinking";

test("ключ мышления — словарь ядра", () => {
  assert.equal(THINKING_KEY, "yeah.thinking");
  assert.equal(THINKING_METHOD, "yeah/thinking");
});

test("состояние мышления читается из параметров уведомления", () => {
  assert.equal(yeahThinkingOf({ state: "thinking" }), "thinking");
  assert.equal(yeahThinkingOf({ state: "ended" }), "ended");
  assert.equal(yeahThinkingOf({ state: "paused" }), null);
  assert.equal(yeahThinkingOf("not an object"), null);
});

test("мышление становится запущенной строкой таймлайна", () => {
  const item = yeahThinkingItem("thinking");
  if (item.type !== "tool_call") throw new Error("not a tool call");
  assert.equal(item.name, "thinking");
  assert.equal(item.status, "running");
  assert.equal(item.error, null);
});

test("конец мышления завершает ту же строку", () => {
  const thinking = yeahThinkingItem("thinking");
  const ended = yeahThinkingItem("ended");
  if (thinking.type !== "tool_call" || ended.type !== "tool_call") {
    throw new Error("not a tool call");
  }
  assert.equal(ended.id, thinking.id);
  assert.equal(ended.callId, thinking.callId);
  assert.equal(ended.status, "completed");
});

test("уведомление с чужим методом игнорируется", () => {
  assert.equal(
    yeahThinkingNotification({
      method: "session/update",
      params: { state: "thinking" },
    }),
    null,
  );
});

test("уведомление с чужим состоянием игнорируется", () => {
  assert.equal(
    yeahThinkingNotification({
      method: THINKING_METHOD,
      params: { state: "paused" },
    }),
    null,
  );
});

test("перевод уведомления отдаёт строку таймлайна", () => {
  const update = yeahThinkingNotification({
    method: THINKING_METHOD,
    params: { state: "thinking" },
  });
  assert.equal(update?.type, "timeline");
  if (update?.type !== "timeline" || update.item.type !== "tool_call") {
    throw new Error("not a tool call");
  }
  assert.equal(update.item.name, "thinking");
  assert.equal(update.item.status, "running");
});

test("запрос initialize объявляет клиенту мышление прогона", () => {
  const message = yeahInitializeRequest({
    jsonrpc: "2.0",
    id: 1,
    method: "initialize",
    params: { protocolVersion: 1 },
  });
  if (!("params" in message)) throw new Error("initialize has no params");
  const params = message.params as
    | { clientCapabilities: { _meta: Record<string, unknown> } }
    | undefined;
  if (params === undefined) throw new Error("initialize has no params");
  const capabilities = params.clientCapabilities;
  assert.equal(capabilities._meta[THINKING_KEY], true);
});
