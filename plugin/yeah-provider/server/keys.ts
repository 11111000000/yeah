/**
 * Ключи аккаунтов провайдера.
 *
 * Чтение файла окружения — серверное дело: общий бандл плагина не должен
 * знать про `node:fs`.  Чистые имена переменных живут в `shared/settings`,
 * здесь только их разрешение в значение.
 */
import { expandHome, readEnvFile } from "./environment";
import {
  yeahAccountKeyName,
  yeahAccountOf,
  yeahProviderKeyName,
  type YeahSettingsValues,
} from "../shared/settings";

/**
 * Ключ аккаунта: своё окружение, затем свой файл, затем окружение демона
 * Z.ai.  Значение не возвращается наружу и не печатается.
 */
export function yeahAccountKeyOf(
  values: YeahSettingsValues,
  accountId: string,
  env: NodeJS.ProcessEnv = process.env,
): string {
  const fromEnv = env[yeahAccountKeyName(accountId)] ?? "";
  if (fromEnv) return fromEnv;
  const account = yeahAccountOf(values, accountId);
  if (account && account.keyFile.length > 0) {
    const file = readEnvFile(expandHome(account.keyFile));
    const fromFile = file.YEAH_ACP_KEY ?? file.YEAH_TEST_KEY ?? "";
    if (fromFile) return fromFile;
  }
  const provider = yeahProviderKeyName(accountId);
  return provider ? (env[provider] ?? "") : "";
}
