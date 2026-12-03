/**
 * Формы запуска плагина — для проверки, которая гоняет их в настоящем Emacs.
 *
 * Проверка поднимает ядро так же, как плагин: тем же кодом `launch.ts` и
 * тем же окружением.  Чтобы форма дошла до проверки, драйвер печатает её
 * одним документом JSON: проверки читают его, а не копируют форму руками —
 * копия drift'ит, а печатная форма — та самая, что поднимает сервис.
 */
import { ENV, LAUNCH_FORM, SERVICE_FORM } from "../../plugin/yeah-provider/server/launch";

process.stdout.write(
  JSON.stringify({ launch: LAUNCH_FORM, service: SERVICE_FORM, env: ENV }),
);
