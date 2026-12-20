import assert from "node:assert/strict";
import { test } from "node:test";
import {
  DELIVERY_KEY,
  DELIVERY_METHOD,
  yeahInitializeRequest,
} from "../shared/vocabulary";
import { yeahDeliveryNotification } from "../server/delivery";

test("ключ доставки — словарь ядра", () => {
  assert.equal(DELIVERY_KEY, "yeah.delivery");
  assert.equal(DELIVERY_METHOD, "yeah/delivery");
});

test("инициализация плагина просит дорогу доставки", () => {
  const request = yeahInitializeRequest({
    jsonrpc: "2.0",
    id: 1,
    method: "initialize",
    params: {
      protocolVersion: 1,
      clientCapabilities: {},
      clientInfo: { name: "paseo", version: "1" },
    },
  });
  const params = (request as {
    params: {
      clientCapabilities: { _meta: Record<string, unknown> };
    };
  }).params;
  assert.equal(params.clientCapabilities._meta[DELIVERY_KEY], true);
});

test("доставка из мышления становится уведомлением", () => {
  const update = yeahDeliveryNotification({
    method: DELIVERY_METHOD,
    params: { sessionId: "s1", road: "from-thinking", chars: 1234.6 },
  });
  if (update === null || update.type !== "notice") {
    throw new Error("not a notice");
  }
  assert.equal(update.notice.severity, "info");
  assert.match(update.notice.title, /черновика мышления/);
  if (update.notice.description === undefined) {
    throw new Error("no description");
  }
  assert.match(update.notice.description, /1235 символов/);
});

test("доставка из summary называет свою дорогу", () => {
  const update = yeahDeliveryNotification({
    method: DELIVERY_METHOD,
    params: { sessionId: "s2", road: "from-summary", chars: 600 },
  });
  if (update === null || update.type !== "notice") {
    throw new Error("not a notice");
  }
  assert.match(update.notice.title, /отчёта finish/);
});

test("уведомление с чужим методом игнорируется", () => {
  assert.equal(
    yeahDeliveryNotification({
      method: "session/update",
      params: { road: "from-thinking" },
    }),
    null,
  );
});

test("дорога, которой ядро не знает, не переводится", () => {
  assert.equal(
    yeahDeliveryNotification({
      method: DELIVERY_METHOD,
      params: { sessionId: "s3", road: "from-nowhere", chars: 10 },
    }),
    null,
  );
});
