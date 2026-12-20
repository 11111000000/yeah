/**
 * Аварийная доставка ответа на пути к человеку.
 *
 * Лестница доставки ядра (волны i75-i188) выхватывает слова, которые
 * модель иначе потеряла: из финального блока мышления или из summary
 * инструмента finish.  Человек читает эти слова как обычный ответ —
 * и в живой сессии 19 декабря 2026 приходилось переспрашивать, потому
 * что дорога текста была невидима.  Ядро называет дорогу
 * уведомлением `yeah/delivery`, а перевод его в уведомление
 * оркестратора живёт здесь: человек видит блок «ответ восстановлен из
 * черновика» рядом с самими словами.
 */
import type { AcpVendorUpdate } from "@getpaseo/plugin/server/acp";
import type { ProviderNotice } from "@getpaseo/plugin/server/provider";

import { DELIVERY_METHOD, asRecord } from "../shared/vocabulary";

/** Как дорога доставки выглядит в интерфейсе оркестратора. */
const DELIVERY_ROADS: Record<string, string | undefined> = {
  "from-thinking": "Ответ восстановлен из черновика мышления",
  "from-summary": "Ответ восстановлен из отчёта finish",
};

/** Текст поля, если он есть и не пустой. */
function textOf(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 ? value : undefined;
}

/**
 * Перевести уведомление ядра об аварийной доставке в уведомление
 * оркестратора.
 *
 * Уведомление с чужим методом — не наше: возвращается `null`, и
 * оркестратор не получает ничего. Дорога, которой ядро не знает, тоже
 * не переводится: блок с чужой дорогой сказал бы человеку то, чего
 * ядро не говорило.
 */
export function yeahDeliveryNotification(notification: {
  method: string;
  params: unknown;
}): AcpVendorUpdate | null {
  if (notification.method !== DELIVERY_METHOD) return null;
  const params = asRecord(notification.params);
  const road = typeof params.road === "string" ? params.road : "";
  const title = DELIVERY_ROADS[road];
  if (title === undefined) return null;
  const sessionId = typeof params.sessionId === "string" ? params.sessionId : "";
  const notice: ProviderNotice = {
    id: `yeah-delivery-${road}-${sessionId}`,
    severity: "info",
    title,
  };
  const chars = typeof params.chars === "number" && Number.isFinite(params.chars)
    ? Math.round(params.chars)
    : undefined;
  if (chars !== undefined) {
    notice.description = `Ядро доставило ${chars} символов текста, который модель написала не в сообщении.`;
  }
  return { type: "notice", notice };
}
