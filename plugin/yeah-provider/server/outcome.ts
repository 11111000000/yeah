/**
 * Перевод исхода прогона в то, что показывает оркестратор.
 *
 * Исход прогона — это словарь самого Yeah: подталкивание, прогон, который
 * закончился без эффекта, и ошибка, которая его остановила.  Оркестратор
 * показывает не словарь, а уведомление, и перевод этот живёт здесь.
 *
 * Модуль ничего не знает про библиотеки процесса: типы уведомления приходят
 * из неё, но типы стираются при сборке, и модуль не тянет ни одной
 * зависимости.  Поэтому его читает и проверка метода, у которой нет
 * установленных зависимостей плагина.
 */
import type { AcpVendorUpdate } from "@getpaseo/plugin/server/acp";
import type { ProviderNotice } from "@getpaseo/plugin/server/provider";
import { OUTCOME_METHOD, asRecord } from "../shared/vocabulary";

/** Как исход прогона выглядит в интерфейсе оркестратора. */
interface OutcomeNotice {
  severity: "info" | "warning" | "error";
  title: string;
}

/**
 * Исходы прогона и то, как оркестратор их показывает.
 *
 * Серьёзность отвечает на вопрос человека «надо ли мне вмешиваться»: ошибка
 * прогона — надо, прогон без результата — стоит знать.
 */
const OUTCOME_NOTICES: Record<string, OutcomeNotice | undefined> = {
  unfinished: { severity: "warning", title: "Прогон закончился без результата" },
  error: { severity: "error", title: "Прогон упал" },
};

/**
 * Исходы прогона, которых оркестратор не видит.
 *
 * Подталкивание — это надзор самого харнесса: модель описала свой следующий
 * шаг вместо того, чтобы сделать его, и харнесс позвал её к действию. Человек
 * у таймлайна об этом знать не обязан: в живой сессии 30 ноября 2026 такая
 * карточка стоила 3 083 символа текста надзора в ленте событий и ничего не
 * говорила о том, что агент делает.  Журнал прогона хранит подталкивание и
 * его текст, и свидетельство о надзоре не теряется.
 */
const OUTCOMES_NOT_SHOWN = new Set(["nudge"]);

/** Текст поля, если оно есть и не пустое. */
function textOf(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 ? value : undefined;
}

/**
 * Перевести уведомление ядра об исходе прогона в уведомление оркестратора.
 *
 * Уведомление с чужим методом — не наше: возвращается `null`, и оркестратор
 * не получает ничего. Исход, которого ядро ещё не знает, показывается как
 * событие прогона: лучше тихое уведомление, чем уведомление с чужой
 * серьёзностью.
 */
export function yeahOutcomeNotification(notification: {
  method: string;
  params: unknown;
}): AcpVendorUpdate | null {
  if (notification.method !== OUTCOME_METHOD) return null;
  const params = asRecord(notification.params);
  const outcome = typeof params.outcome === "string" ? params.outcome : "";
  if (OUTCOMES_NOT_SHOWN.has(outcome)) return null;
  const sessionId = typeof params.sessionId === "string" ? params.sessionId : "";
  const kind = OUTCOME_NOTICES[outcome] ?? { severity: "info", title: "Событие прогона" };
  const description = textOf(params.payload) ?? textOf(params.reason);
  const notice: ProviderNotice = {
    id: `yeah-${outcome}-${sessionId}`,
    severity: kind.severity,
    title: kind.title,
  };
  // Описание есть только когда есть о чем сказать: пустое поле оркестратор
  // показал бы как пустое уведомление, а не как уведомление без описания.
  if (description !== undefined) notice.description = description;
  return { type: "notice", notice };
}
