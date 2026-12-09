import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { yeahAccountKeyOf } from "../server/keys";
import type { YeahSettingsValues } from "../shared/settings";

const base: YeahSettingsValues = {
  repoPath: "/tmp/yeah",
  gptelPath: "",
  emacsPath: "",
  accounts: [
    { id: "zai", host: "api.z.ai", endpoint: "/e", models: "m", keyFile: "" },
    { id: "zai_2", host: "api.z.ai", endpoint: "/e", models: "m", keyFile: "" },
    { id: "zai_3", host: "api.z.ai", endpoint: "/e", models: "m", keyFile: "" },
  ],
  defaultAccount: "zai_2",
  profile: "auto",
  serviceMode: "service",
  serviceName: "paseo",
  dataHome: "",
};

test("ключ аккаунта: своё окружение, затем файл, затем демон", () => {
  const dir = mkdtempSync(path.join(tmpdir(), "yeah-keys-"));
  const file = path.join(dir, "key.env");
  writeFileSync(file, "export YEAH_TEST_KEY=sk-from-file\n");
  const values: YeahSettingsValues = {
    ...base,
    accounts: [
      { id: "zai", host: "api.z.ai", endpoint: "/e", models: "m", keyFile: "" },
      { id: "zai_2", host: "api.z.ai", endpoint: "/e", models: "m", keyFile: file },
      { id: "zai_3", host: "api.z.ai", endpoint: "/e", models: "m", keyFile: "" },
    ],
  };
  const env = {
    YEAH_ACP_KEY_ZAI: "sk-from-env",
    ZAI3_API_KEY: "sk-from-daemon",
  };
  assert.equal(yeahAccountKeyOf(values, "zai", env), "sk-from-env");
  assert.equal(yeahAccountKeyOf(values, "zai_2", env), "sk-from-file");
  assert.equal(yeahAccountKeyOf(values, "zai_3", env), "sk-from-daemon");
  assert.equal(yeahAccountKeyOf(values, "zai_9", env), "");
});
