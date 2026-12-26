# The plugin SDK contracts — read this before grepping node_modules

The live session of 2026-12-17 spent ~65% of its tokens grepping
`node_modules/@getpaseo` to re-derive what this page holds.  The SDK
is `@getpaseo/plugin` (the server side runs from
`@getpaseo/plugin/server/acp`); this page is the distillation the
agent reads instead.

## The provider entry (index.server.ts)

- `runAcpProvider({ id, label, description, icon, connector, transformers, ... })`
  — the provider registration.  The `connector` is an async callback
  the SDK calls **per agent**: it returns the ACP wire to the kernel
  (`yeahSteerWire(transport.stream, steer)`).
- The SDK does not hand the agent id to the connector directly.  The
  per-agent id travels on the wire instead: the kernel reads
  `session/new` `_meta` (`agentId` / `clientId`, top level or inside
  `_paseo.providerOptions.yeah`), and the plugin threads the id it
  knows into `YEAH_ACP_CLIENT_ID` at the service launch.

## The launch (launch.ts)

- `YeahLaunch` = { emacs, lib, gptel, accounts, defaultAccount,
  profile, dataHome } and `launchEnv(launch, base)` builds the child
  environment: `YEAH_ACP_LIB`, `YEAH_ACP_GPTEL`,
  `YEAH_ACP_ACCOUNTS`, `YEAH_ACP_DEFAULT_ACCOUNT`, `YEAH_ACP_PROFILE`,
  `YEAH_ACP_DATA_HOME`, `YEAH_ACP_SOCKET`, plus
  `YEAH_ACP_ACCOUNT_<ID>_{HOST,ENDPOINT,MODELS,KEY}` per account
  (`accountEnvName(id, field)` — the id is upper-cased, non-alnum →
  `_`), and `YEAH_ACP_CLIENT_ID`.
- The service form (CORE_SETUP / SERVICE_FORM) is the elisp the
  service Emacs runs; the launch form is the per-connection Emacs.

- The SDK registers plugin lifecycle hooks through
  `@getpaseo/plugin/dist/server/lifecycle.d.ts`
  (`PluginLifecycleRegistration`); the hook names the agent events
  (`agent.open.before` and friends) — grep the dist for `addHook` to
  see the full list and the payload shapes.

## The provider options on the wire

- The session config's `providerOptions` travel to the kernel as
  `_meta._paseo.providerOptions`; the kernel reads
  `_paseo.providerOptions.yeah.agentId` as the client of the session
  (see `yeah-acp--request-client` in lib/yeah-acp.el and the test
  `tests/unit/test-yeah-acp-client-id.el`).  The options are
  authoritative: their silence means no client, even when the wire
  carries a top-level field.

## The tests

- The plugin tests run with `npm test` (node --test over
  `test/*.test.ts`, e.g. `service.test.ts`, `steer.test.ts`,
  `yeah.test.ts`); the TypeScript is checked with
  `npx tsc --noEmit`.
- The kernel side of the contracts is pinned by the elisp suite
  (`tests/unit/test-yeah-acp-client-id.el` and friends).

## The model of a session (wave i265)

- The plugin never intercepts a model change: the request goes to the
  kernel, and the kernel decides (`server/catalog.ts`).  Since wave
  i265 a refused change — a model no session may run on, an unknown
  option id, a value of the wrong kind — arrives with a
  `config_option_update` that names the model the session really runs
  on, before the error.  A client that shows the person's word renders
  that update instead of keeping the refused name; the selector of the
  person converges to the truth even when the error is swallowed.
