/**
 * Печать команды запуска Yeah: проверка вручную, без Paseo.
 *
 * Без аргументов печатается форма ACP-сервера по stdio — дорога
 * ручной проверки транспорта. С `--socket ПУТЬ` печатается форма
 * поднятия сервиса: тот же код, но сервер слушает unix-сокет — ровно
 * та форма, которой плагин поднимает сервис. `--life ПУТЬ` добавляет
 * в окружение сокет жизни хозяина: сервис без хозяина уходит сам, и
 * ручной подъём должен назвать хозяина, который проживёт прогон.
 *
 * Ключ в вывод не попадает: команда читает его из окружения, а
 * значение ключа печатается как «скрыто».
 */
import { readEnvFile, resolveEmacs, resolveGptelDir } from "../server/environment";
import { ENV, acpCommand, launchEnv, serviceCommand, type YeahLaunch } from "../server/launch";
import { ENV_LIFE } from "../server/service";
import { repoPathFromEnv } from "../shared/paths";
import path from "node:path";

function argValue(flag: string): string | undefined {
  const at = process.argv.indexOf(flag);
  return at >= 0 ? process.argv[at + 1] : undefined;
}

const socket = argValue("--socket");
const life = argValue("--life");
if (socket !== undefined && !socket) {
  process.stderr.write("print-command: --socket needs a path\n");
  process.exit(2);
}
if (life !== undefined && !life) {
  process.stderr.write("print-command: --life needs a path\n");
  process.exit(2);
}

const keyFile = `${process.env.HOME ?? "/home/az"}/.config/yeah/live-glm.env`;
const values = readEnvFile(keyFile);
const launch: YeahLaunch = {
  emacs: resolveEmacs(),
  lib: path.join(repoPathFromEnv(), "lib"),
  gptel: resolveGptelDir(),
  accounts: [
    {
      id: "zai_2",
      host: values.YEAH_TEST_HOST ?? "api.z.ai",
      endpoint: "/api/v1/responses",
      models: [values.YEAH_TEST_MODEL ?? "glm-5.3-flash"],
      key: values.YEAH_TEST_KEY ?? "",
    },
  ],
  defaultAccount: "zai_2",
  profile: "build",
  dataHome: "",
  client: "",
};
const env: Record<string, string> = { ...launchEnv(launch) };
if (socket !== undefined) {
  env[ENV.socket] = socket;
}
if (life !== undefined) {
  env[ENV_LIFE] = life;
}
const shown: Record<string, string> = { ...env };
for (const name of Object.keys(shown)) {
  if (name.startsWith("YEAH_ACP_ACCOUNT_") && name.endsWith("_KEY")) {
    shown[name] = shown[name] ? "скрыто" : "";
  }
}
const command = socket === undefined ? acpCommand(launch) : serviceCommand(launch);
process.stdout.write(`${JSON.stringify({ command, env: shown }, null, 2)}\n`);
