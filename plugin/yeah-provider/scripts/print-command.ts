/**
 * Печать команды запуска ACP-сервера Yeah: проверка вручную, без Paseo.
 *
 * Ключ в вывод не попадает: команда читает его из окружения, а значение
 * ключа печатается как «скрыто».
 */
import { readEnvFile, resolveEmacs, resolveGptelDir } from "../server/environment";
import { ENV, acpCommand, launchEnv, type YeahLaunch } from "../server/yeah";
import { repoPathFromEnv } from "../shared/paths";
import path from "node:path";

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
const env = launchEnv(launch);
const shown: Record<string, string> = { ...env };
for (const name of Object.keys(shown)) {
  if (name.startsWith("YEAH_ACP_ACCOUNT_") && name.endsWith("_KEY")) {
    shown[name] = shown[name] ? "скрыто" : "";
  }
}
process.stdout.write(`${JSON.stringify({ command: acpCommand(launch), env: shown }, null, 2)}\n`);
