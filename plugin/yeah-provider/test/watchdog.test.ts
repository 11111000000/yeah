import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { test } from "node:test";
import { ensureService, serviceListens, serviceSocketPath } from "../server/service";

console.log("WATCHDOG-PROBE file:", import.meta.url, "cwd:", process.cwd());

/**
 * Фальшивый сервис: слушает свой сокет и живёт до SIGTERM.
 *
 * Надзору важно только то, что сервис жив и что он умер: провод ACP тут
 * не нужен.
 */
const fakeService = `
const net = require("node:net");
const fs = require("node:fs");
const path = process.env.YEAH_ACP_SOCKET;
fs.rmSync(path, { force: true });
const server = net.createServer(() => {});
server.listen(path);
process.on("SIGTERM", () => process.exit(0));
`;

function sandbox(): { root: string; env: NodeJS.ProcessEnv } {
  const root = mkdtempSync(path.join(tmpdir(), "yeah-watchdog-"));
  return { root, env: { ...process.env, XDG_RUNTIME_DIR: root } };
}

test("мёртвый сервис переподнимается сам, штатный close — нет", async () => {
  const { root, env } = sandbox();
  const socketPath = serviceSocketPath("watchdog", env);
  let svc: Awaited<ReturnType<typeof ensureService>> | null = null;
  try {
    svc = await ensureService({
      name: "watchdog",
      command: ["node", "-e", fakeService],
      env,
      timeoutMs: 10_000,
      retryDelaysMs: [50],
    });
    assert.ok(svc.process, "the service was raised by somebody else");
    assert.ok(await serviceListens(socketPath), "the first raise failed");
    svc.process.kill("SIGKILL");
    // Сначала дождаться фактической смерти: SIGKILL до разбора ядром
    // ещё отвечает true на подключение, и проверка была бы гонкой.
    const deathline = Date.now() + 5_000;
    while (
      svc.process.exitCode === null &&
      svc.process.signalCode === null &&
      Date.now() < deathline
    ) {
      await delay(20);
    }
    assert.ok(
      svc.process.exitCode !== null || svc.process.signalCode !== null,
      "the SIGKILL did not land",
    );
    await delay(200);
    // Смерть не наша: надзор переподнимает сервис сам, через 50 мс.
    const deadline = Date.now() + 5_000;
    while (!(await serviceListens(socketPath)) && Date.now() < deadline) {
      await delay(50);
    }
    assert.ok(
      await serviceListens(socketPath),
      "the watchdog did not raise the dead service",
    );
    // Штатный close выключает надзор: после него никто не переподнимается.
    await svc.close();
    await delay(300);
    assert.ok(
      !(await serviceListens(socketPath)),
      "close re-raised the service it stopped",
    );
  } finally {
    // Уборка при падении: сервис теста не должен переживать проверку.
    if (svc) await svc.close().catch(() => undefined);
    rmSync(root, { recursive: true, force: true });
  }
});
