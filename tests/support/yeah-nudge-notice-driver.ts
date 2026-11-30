/**
 * Драйвер проверки: оркестратору не показывают подталкивание.
 *
 * Подталкивание — это надзор самого харнесса: модель описала свой следующий
 * шаг вместо того, чтобы сделать его, и харнесс позвал её к действию.  Человек
 * у таймлайна об этом знать не обязан: в живой сессии 30 ноября 2026 карточка
 * «Агент подтолкнут» стоила 3 083 символа текста надзора в ленте событий и
 * ничего не говорила о том, что агент делает.  Журнал прогона хранит
 * подталкивание и его текст, и свидетельство о надзоре не теряется.
 *
 * Драйвер берёт настоящий код плагина и спрашивает его, что он показывает
 * оркестратору: подталкивание — ничего, прогон без результата — предупреждение,
 * упавший прогон — ошибку.
 */
import { yeahOutcomeNotification } from "../../plugin/yeah-provider/server/outcome";
import { OUTCOME_METHOD } from "../../plugin/yeah-provider/shared/vocabulary";

/** Уведомление оркестратора в том виде, в каком его показывает таймлайн. */
interface Notice {
  severity?: string;
  title?: string;
  description?: string;
}

/** Ответ плагина на уведомление ядра об исходе прогона. */
interface OutcomeUpdate {
  type?: string;
  notice?: Notice;
}

/** Уведомление ядра об исходе прогона. */
function outcomeOf(outcome: string, payload: string) {
  return yeahOutcomeNotification({
    method: OUTCOME_METHOD,
    params: { sessionId: "session-1-driver", outcome, payload },
  }) as OutcomeUpdate | null;
}

function main() {
  const nudge = outcomeOf("nudge", "модель описала свой следующий шаг");
  const unfinished = outcomeOf("unfinished", "прогон закончился без эффекта");
  const failed = outcomeOf("error", "провайдер отказал");

  if (nudge !== null) {
    throw new Error(
      `оркестратору показали подталкивание: ${JSON.stringify(nudge)}`,
    );
  }
  if (unfinished?.notice?.severity !== "warning") {
    throw new Error(
      `прогон без результата пришёл с серьёзностью ${JSON.stringify(unfinished)}`,
    );
  }
  if (failed?.notice?.severity !== "error") {
    throw new Error(
      `упавший прогон пришёл с серьёзностью ${JSON.stringify(failed)}`,
    );
  }

  process.stdout.write(
    `${JSON.stringify({
      ok: true,
      nudgeNotShown: true,
      unfinishedShown: true,
      errorShown: true,
    })}\n`,
  );
}

main();
