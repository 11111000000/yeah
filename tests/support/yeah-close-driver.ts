/**
 * Драйвер проверки: close хозяина не убивает сервис с клиентами.
 *
 * Клиенты сервиса — процессы плагина других агентов, и все они делят
 * один сокет.  Когда хозяин, поднявший сервис, уходит, его close не
 * должен убивать работу других: число подключённых клиентов ядро
 * публикует в файл `clients` рядом с каталогом данных (волна i112), и
 * close читает то же число.  Сервис без клиентов close останавливает,
 * как останавливал всегда.
 *
 * Драйвер поднимает фальшивый сервис собственным кодом плагина
 * (`ensureService`) и проверяет обе ноги:
 *
 * 1. файл клиентов называет одного — close уходит без остановки, и
 *    процесс сервиса жив;
 * 2. файла клиентов нет — close останавливает процесс.
 */
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { launchEnv, type YeahLaunch } from "../../plugin/yeah-provider/server/launch";
import { ensureService, serviceSocketPath } from "../../plugin/yeah-provider/server/service";

/** Фальшивый сервис: слушает свой сокет и живёт до SIGTERM. */
const fakeService = `
const net = require("node:net");
const fs = require("node:fs");
fs.rmSync(process.env.YEAH_ACP_SOCKET, { force: true });
net.createServer(() => {}).listen(process.env.YEAH_ACP_SOCKET);
process.on("SIGTERM", () => process.exit(0));
`;

/** Форма запуска для теста: ядро тут не поднимается. */
const launchBase: Omit<YeahLaunch, "dataHome"> = {
  emacs: "/bin/true",
  lib: "/tmp/yeah/lib",
  gptel: "",
  accounts: [],
  defaultAccount: "",
  profile: "build",
  client: "",
};

/** Ждать сокета; ложь — процесс умер или время вышло. */
async function waitSocket(
  socketPath: string,
  child: { exitCode: number | null },
  timeoutMs: number,
): Promise<boolean> {
  const deadline = Date.now() + timeoutMs;
  while (!existsSync(socketPath) && Date.now() < deadline && child.exitCode === null) {
    await delay(50);
  }
  return existsSync(socketPath);
}

/** Одна нога проверки; возврат — текст отказа или пусто. */
async function leg(
  name: string,
  root: string,
  dataHome: string,
  clients: string | null,
): Promise<string | null> {
  const env = launchEnv({ ...launchBase, dataHome }, { ...process.env, XDG_RUNTIME_DIR: root });
  const socketPath = serviceSocketPath(name, env);
  mkdirSync(path.dirname(socketPath), { recursive: true });
  const service = await ensureService({
    name,
    command: [process.execPath, "-e", fakeService],
    env,
    timeoutMs: 10_000,
  });
  if (!service.process) {
    return "плагин не поднял сервис: сокет уже слушал кто-то чужой";
  }
  if (!(await waitSocket(socketPath, service.process, 10_000))) {
    await service.close().catch(() => undefined);
    return "сервис не поднял свой сокет";
  }
  if (clients !== null) {
    writeFileSync(path.join(dataHome, "clients"), clients);
  }
  await service.close();
  await delay(300);
  if (clients !== null) {
    if (service.process.exitCode !== null) {
      return "close убил сервис, у которого были клиенты";
    }
    service.process.kill("SIGTERM");
    // Освободить сокет жизни этого драйвера: в продакшене его закрывает
    // выход процесса хозяина, а драйвер закрывает его сам -- без файла
    // клиентов второй close проходит полный путь остановки.
    rmSync(path.join(dataHome, "clients"), { force: true });
    await service.close().catch(() => undefined);
    return null;
  }
  const deadline = Date.now() + 5_000;
  while (service.process.exitCode === null && Date.now() < deadline) {
    await delay(100);
  }
  if (service.process.exitCode === null) {
    service.process.kill("SIGTERM");
    return "close не остановил сервис без клиентов";
  }
  return null;
}

const root = mkdtempSync(path.join(tmpdir(), "yeah-close-"));
const sparedHome = path.join(root, "data-spared");
const stoppedHome = path.join(root, "data-stopped");
mkdirSync(sparedHome, { recursive: true });
mkdirSync(stoppedHome, { recursive: true });
const failures: string[] = [];
try {
  const spared = await leg("check-close-spared", root, sparedHome, "1");
  if (spared) failures.push(spared);
  const stopped = await leg("check-close-stopped", root, stoppedHome, null);
  if (stopped) failures.push(stopped);
} finally {
  rmSync(root, { recursive: true, force: true });
}
if (failures.length > 0) {
  for (const failure of failures) console.error(`close: ${failure}`);
  process.exit(1);
}
console.log(JSON.stringify({ spared: true, stopped: true }));
