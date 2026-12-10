/**
 * Состояние мышления прогона на пути к оркестратору.
 *
 * Ядро знает, когда прогон у провайдера и когда он у инструмента, а
 * оркестратор — нет: между вызовом инструмента, который закончился, и
 * мыслью, которая ещё не приехала, провод молчит, и клиент, который рисует
 * ход по последнему инструменту, показывает чтение, которое давно кончилось.
 *
 * Перевод один: уведомление ядра `yeah/thinking` становится строкой
 * таймлайна — вызовом с именем `thinking`, который оркестратор рисует как
 * «Thinking», запущенным, пока ядро говорит `thinking`, и завершённым,
 * когда ядро говорит `ended`. Идентификатор строки один на сессию: новое
 * состояние заменяет прежнее, а не рождает новую строку.
 */
import type { AcpVendorUpdate } from "@getpaseo/plugin/server/acp";
import type { ProviderTimelineItem } from "@getpaseo/plugin/server/provider";

import { THINKING_METHOD, asRecord } from "../shared/vocabulary";

// Метод и ключ мышления — словарь Yeah, и он живёт вместе с остальным
// словарём: его читает и процессный путь плагина, и сервисный.
export { THINKING_METHOD, THINKING_KEY } from "../shared/vocabulary";

/** Идентификатор строки мышления: один на сессию, состояние заменяет себя. */
const THINKING_ITEM_ID = "yeah-thinking";

/** Состояние мышления, которое ядро называет в уведомлении. */
export type YeahThinkingState = "thinking" | "ended";

/** Строка таймлайна, которую оркестратор рисует как мышление прогона. */
export function yeahThinkingItem(
  state: YeahThinkingState,
): ProviderTimelineItem {
  return {
    type: "tool_call",
    id: THINKING_ITEM_ID,
    callId: THINKING_ITEM_ID,
    name: "thinking",
    detail: { type: "unknown", input: null, output: null },
    status: state === "thinking" ? "running" : "completed",
    error: null,
  };
}

/** Состояние мышления из параметров уведомления, если оно есть. */
export function yeahThinkingOf(params: unknown): YeahThinkingState | null {
  const state = asRecord(params).state;
  return state === "thinking" || state === "ended" ? state : null;
}

/**
 * Перевести уведомление ядра о мышлении в строку таймлайна.
 *
 * Уведомление с чужим методом — не наше: возвращается `null`, и
 * оркестратор не получает ничего. Состояние, которого ядро не знает,
 * тоже не переводится: строка с чужим состоянием сказала бы оркестратору
 * то, чего ядро не говорило.
 */
export function yeahThinkingNotification(notification: {
  method: string;
  params: unknown;
}): AcpVendorUpdate | null {
  if (notification.method !== THINKING_METHOD) return null;
  const state = yeahThinkingOf(notification.params);
  if (state === null) return null;
  return { type: "timeline", item: yeahThinkingItem(state) };
}
