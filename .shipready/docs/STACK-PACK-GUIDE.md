English | [Türkçe](STACK-PACK-GUIDE.tr.md)

# Stack pack guide

How to write a shipready stack pack for any technology (Node/NestJS, Python/FastAPI, Java/Spring,
Go, ...). It is written for people and, equally, as the instructions an AI coding assistant
follows when it generates a new pack. Where it says "must", the acceptance bar at the end checks it.

The source of truth for the requirements is `requirements.md` (in a project:
`.shipready/requirements.md`; in the shipready repository: `core/requirements.md`). IDs and
wording below are copied from it. If the two ever disagree, `requirements.md` wins.

The worked example is the `dotnet-react` pack (ASP.NET Core 10, EF Core, PostgreSQL, React).
Paths in the example column are relative to a project generated from it.

## Contents

1. What a pack is
2. Commands a pack must provide
3. How each tool calls the commands
4. Secure default and test per requirement (SR-01 to SR-26)
5. Extra controls without an SR row
6. Plugging into CI and Dependabot
7. Acceptance bar and the sabotage check
8. Do not
9. Checklist for an AI assistant generating a pack

## 1. What a pack is

In the shipready repository a pack lives in `stacks/<name>/`:

| Path | Required | What |
| --- | --- | --- |
| `template/` | yes | The project root as a new project gets it: code, tests, `shipready.json`, `CLAUDE.md`, `SPEC.md`, `README.md`, `.gitignore`, `docs/adr/` |
| `template/shipready.json` | yes | Commands and the test mapped to each requirement |
| `template/scripts/setup-secrets.ps1` and `.sh` | if the stack needs local secrets | Generates them outside the working tree; run by first-run |
| `ci/ci.yml` | yes | `core/ci/ci.template.yml` plus the toolchain steps |
| `ci/dependabot.yml` | yes | `core/ci/dependabot.yml` plus the stack's ecosystems |
| `README.md` | yes | Requirement map (ID, file that implements it, test that proves it), versions, decisions |

`scripts/new-project.*` and `scripts/export-template.* --stack <name>` copy only files tracked by
git, so commit the pack before trying it.

## 2. Commands a pack must provide

Set them in `template/shipready.json` under `commands`:

| Key | Required | Contract |
| --- | --- | --- |
| `install` | recommended | Restores tools and dependencies from lock files. first-run runs it. |
| `build` | yes | Compiles everything, including the client bundle. Exit 0 = success. |
| `lint` | yes | Fails on lint errors **and** on formatting differences, without changing files. Warnings count as errors. |
| `format` | optional | Checks formatting without changing files, when `lint` does not already. |
| `test` | yes | Runs the whole automated suite: unit, integration (real database, for example in a container) and client tests. |

Migration drift check: a pack with a database must also provide a command that fails when the
data model has changes without a migration (dotnet-react:
`dotnet ef migrations has-pending-model-changes --project src/App.Infrastructure --startup-project src/App.Api`).
There is no `shipready.json` key for it: run it as a step in the pack's CI `build-test` job and
list it in the template's `CLAUDE.md`.

Rules for every command:

- It runs from the project root, in **bash** and in **PowerShell 7**, with the same result. Use
  plain tool invocations joined with `&&` (both shells support it). No bash-only syntax
  (`$(...)`, `VAR=x cmd`, `;` chains that hide failures, globs), no PowerShell-only syntax.
- It exits non-zero on failure and never needs a prompt or a terminal.
- It needs no secret in the environment; integration tests create what they need (containers,
  random passwords) at run time.
- A value that looks like `<...>` is a placeholder: hooks skip it and preflight reports it as
  not set, never as pass.

dotnet-react:

```json
"install": "dotnet tool restore && dotnet restore App.slnx && npm ci --prefix web --no-audit --no-fund",
"build": "dotnet build App.slnx && npm --prefix web run build",
"lint": "dotnet format App.slnx --verify-no-changes && npm --prefix web run lint",
"test": "dotnet test --solution App.slnx && npm --prefix web test"
```

## 3. How each tool calls the commands

| Caller | When | Commands | How it runs them |
| --- | --- | --- | --- |
| `preflight.ps1` | on demand, before delivery | `build`, `lint`, `test` | `pwsh -NoProfile -NonInteractive -Command <cmd>` in the project root |
| `preflight.sh` | same | `build`, `lint`, `test` | `bash -c "<cmd>"` in the project root |
| lefthook `pre-commit` | every commit | gitleaks on staged changes, then `format`, `lint` | `bash .shipready/scripts/run-project-command.sh <name>` (`bash -c`) |
| lefthook `pre-push` | every push | `test` | same script |
| Claude Code Stop hook | when the assistant wants to finish | `build`, then `test` | `bash -c`, result cached per working-tree fingerprint; a failure blocks finishing (exit 2) |
| CI `build-test` job | every push and pull request | `build`, `lint`, `test` | `run-project-command.sh` with `SHIPREADY_REQUIRE_COMMAND=1`, so a missing or placeholder command fails |
| `first-run.ps1` / `.sh` | first run on a machine | `install` | pwsh `-Command` / `bash -c` |

Preflight maps the results to requirements: `cmd-build`, `cmd-lint`, `cmd-test` (SR-22) pass when
the command exits 0. A `test` token passes when `controls.<ID>.test` is found as text in
`controls.<ID>.file` **and** the `test` command passed. So the test name must appear literally in
that file (the method or test-case name, not a generated display name).

## 4. Secure default and test per requirement

Proof tokens: `test` = a named test mapped in `shipready.json`; `gitleaks`, `semgrep`, `trivy`,
`hadolint` = scanner runs by core; `cmd-*` = project commands; `manual` = a person records
evidence. "Test to write" is what the named test must do; it must fail when the control is
removed.

| ID | Requirement (from requirements.md) | Proof | Secure default to implement | Test to write | dotnet-react example |
| --- | --- | --- | --- | --- | --- |
| SR-01 | The repository and its full git history contain no secret: no password, API key, token, private key or credential-bearing connection string. | gitleaks | Secret setup script writes local secrets **outside** the working tree; `.gitignore` covers `.env`, `secrets/`, key and certificate files; sample config holds placeholders. | None of your own: gitleaks runs in pre-commit, preflight and CI. | `scripts/setup-secrets.*` writes to `~/.shipready-secrets/<UserSecretsId>/`; `.gitignore` |
| SR-02 | Backend secrets are read at runtime from a secret store or platform-injected environment, and committed config files (app settings, compose files) hold only placeholders. | test | Required secret settings validated at startup (fail fast with a clear message); read from environment, secret files (`/run/secrets`) or the platform's secret store; connection strings assembled at runtime. | Start the app with only committed config: it refuses to start and names the missing setting. Optionally scan committed config for credentials. | `src/App.Infrastructure/Persistence/DatabaseOptions.cs`, `src/App.Api/Composition/ContainerSecrets.cs`; `tests/App.Tests/Configuration/SecretConfigurationTests.cs` :: `App_refuses_to_start_without_the_database_password_secret` |
| SR-03 | The client bundle that reaches browsers or devices contains no credential, and the client calls the API as the signed-in end user. | test | Same-origin session cookie or a user-bound token flow; the client holds no API key; no secret in client build-time variables. | Build the client, scan every output file for key and token patterns; none found. | `web/src/api.ts`; `web/src/security/bundle.test.ts` :: `SR03_built_bundle_contains_no_credentials` |
| SR-04 | Every non-public endpoint requires an authenticated individual identity (end user or dedicated service account); no shared static API key grants access. | test | Authentication with individual identities; a fallback policy that requires an authenticated user, so a new endpoint is protected unless it opts out explicitly. | Enumerate every route that is not explicitly public; each returns 401 without credentials and with a static key header. | Fallback policy in `src/App.Api/Composition/ApiServices.cs`; `tests/App.Tests/Security/AuthenticationTests.cs` :: `Every_protected_endpoint_returns_401_without_credentials_or_with_a_static_key` |
| SR-05 | Bearer or session tokens are accepted only after signature, validity time and audience are verified on the server. | test | Signed or encrypted session (HttpOnly, Secure, SameSite cookie) or tokens validated for signature, expiry and audience; short lifetime. | A tampered token, a token issued for another purpose or audience, and an expired token are each rejected with 401. | `__Host-` cookie and data protection in `ApiServices.cs`; `AuthenticationTests.cs` :: `Tampered_foreign_purpose_and_expired_session_cookies_are_rejected` |
| SR-06 | Function-level authorization is enforced on the server and denies by default. | test | Named policies or roles checked on the server for each privileged operation; default deny. | A signed-in user without the permission gets 403 on each protected operation. | `admin` policy on `/api/admin/audit` (`src/App.Api/Endpoints/AdminEndpoints.cs`); `tests/App.Tests/Security/AuthorizationTests.cs` :: `User_without_admin_role_gets_403_on_admin_endpoint` |
| SR-07 | Object-level authorization stops a caller from reading or changing a resource they do not own (no IDOR or BOLA). | test | Load every resource by ID **together with** the owner (or tenant) ID in the same query; answer 404 (or 403) for someone else's resource. | User A reads, changes and uses user B's resource by ID: gets 403 or 404 and B's data is unchanged. | `FindOwnedAsync`, `LockOwnedAsync` in `src/App.Infrastructure/Persistence/AccountRepository.cs`, ADR 0001; `AuthorizationTests.cs` :: `User_cannot_read_or_change_another_users_account` |
| SR-08 | All input is validated against an allow-list or schema, including business limits such as positive amounts and maximum values. | test | Schema or explicit validation at the boundary; business limits in the domain; malformed JSON and wrong types answer 400, never 500. | Out-of-range, wrong-type and over-limit input is rejected with 400. | `src/App.Domain/Accounts/MoneyRules.cs`, `AccountService`; `tests/App.Tests/Accounts/ValidationTests.cs` :: `Invalid_input_is_rejected_with_400` |
| SR-09 | Database queries and OS calls are parameterized; no input is concatenated into an interpreter. | semgrep | ORM or parameterized queries only; no shell calls with input. | None of your own: Semgrep runs in preflight and CI. | EF Core LINQ and parameterized `FromSql` |
| SR-10 | A money-like or multi-step business operation either completes fully or leaves no change (single transaction). | test | One database transaction per business operation, with its audit row inside it; commit only when every step succeeded. | Inject a failure mid-operation (for example make the audit insert fail); every balance or row is unchanged afterwards. | `src/App.Infrastructure/Persistence/UnitOfWork.cs` (`ExecuteInTransactionAsync`); `tests/App.Tests/Accounts/TransferTests.cs` :: `Failure_injected_mid_transfer_leaves_every_balance_unchanged` |
| SR-11 | Concurrent requests cannot double-spend or overbook a limited resource, and a retried write with the same idempotency key is applied once. | test | Row locks (`SELECT ... FOR UPDATE`) taken in a fixed order, or optimistic concurrency with retry; an `Idempotency-Key` header with a unique constraint on (owner, key), checked under the lock. | Many parallel debits never exceed the balance; the same request sent twice with one key is applied once. | `LockOwnedAsync`, unique index on (owner, key); `TransferTests.cs` :: `Parallel_transfers_never_overdraw_the_balance`, `Replayed_transfer_with_same_idempotency_key_is_applied_once` |
| SR-12 | Rate limiting or other anti-automation controls protect authentication and costly or state-changing endpoints. | test | A global limiter per user (per IP when anonymous) and a stricter one on login and register; 429 with `Retry-After`; limits in configuration. | Exceed the configured limit: 429 with `Retry-After`; also for login. | `src/App.Api/Security/RateLimitPolicies.cs`; `tests/App.Tests/Security/RateLimitTests.cs` :: `Exceeding_the_per_user_limit_returns_429_with_retry_after` |
| SR-13 | The service is reachable only over TLS outside local development, and responses send HSTS with max-age of at least one year and includeSubDomains. | test | HTTPS redirection (or refusal of HTTP) and HSTS (max-age >= 31536000, includeSubDomains) outside development; forwarded-headers support for a TLS-terminating proxy. | Plain HTTP is redirected or refused; an HTTPS response carries HSTS with the required values. | `UseHsts`, `UseHttpsRedirection` in `src/App.Api/Composition/ApiPipeline.cs`; `tests/App.Tests/Security/TransportAndHeaderTests.cs` :: `Http_is_redirected_and_https_responses_send_hsts` |
| SR-14 | Responses carry security headers: Content-Security-Policy with frame-ancestors, X-Content-Type-Options nosniff, and a Referrer-Policy. | test | Header middleware on every response: CSP with `frame-ancestors 'none'`, `nosniff`, a strict Referrer-Policy. | A sample of responses (API, static file, error) carries each header with the expected value. | `src/App.Api/Composition/SecurityHeaderPolicies.cs`; `TransportAndHeaderTests.cs` :: `Responses_carry_security_headers` |
| SR-15 | API documentation, debug pages and debug modes are disabled outside development unless explicitly intended and protected. | test | Map API docs, debug pages and developer exception pages only in the development environment. | In the production profile the docs and debug routes return 404. | `MapOpenApi` and Scalar only when `IsDevelopment()`; `TransportAndHeaderTests.cs` :: `Api_docs_return_404_in_production` |
| SR-16 | Unexpected errors return a generic message without stack traces, queries, keys or tokens. | test | A global error handler that returns a generic problem body (RFC 9457) with a correlation ID; details go to logs only. | Force a server error: the body is generic and holds only a correlation ID. | `AddProblemDetails`, `UseExceptionHandler`; `tests/App.Tests/Security/ErrorAndLoggingTests.cs` :: `Unexpected_error_returns_generic_problem_with_trace_id_only` |
| SR-17 | Every state-changing business operation writes an audit record of who (authenticated identity), what, which target, when (UTC) and the correlation ID. | test | Audit row written in the **same transaction** as the change; a guard that refuses to save an audited entity without one; the runtime role cannot update or delete audit rows. | Perform an operation; one audit row exists with each field filled and the acting user's ID. | `src/App.Infrastructure/Persistence/AuditTrail.cs`, `AuditGuardInterceptor.cs`; `tests/App.Tests/Auditing/AuditTests.cs` :: `Operation_writes_audit_record_with_acting_user` |
| SR-18 | Logs never contain credentials, tokens or sensitive data in clear, and log output is encoded against log injection. | test | Request logging without headers, query strings or bodies; values sanitized (CR/LF neutralized); structured (JSON) logs. | A request carrying a token and CR/LF input produces redacted, single-line log entries. | `src/App.Api/Logging/RequestLoggingMiddleware.cs`, `LogSanitizer.cs`; `ErrorAndLoggingTests.cs` :: `Logs_hold_no_credentials_and_neutralize_line_breaks` |
| SR-19 | Only approved cryptography is used: no MD5 or SHA-1 for security purposes, and stored passwords use a password hashing function. | semgrep | The framework's password hasher (PBKDF2, bcrypt, scrypt or Argon2); no home-made crypto. | None of your own: Semgrep runs in preflight and CI. | ASP.NET Core Identity (PBKDF2) |
| SR-20 | No third-party dependency has a known HIGH or CRITICAL vulnerability with an available fix, and lock files are committed. | trivy | Lock files committed and used in locked mode (`npm ci`, `--locked-mode`, `uv sync --locked`, `go.sum`); audit on restore where the tool has it. | None of your own: Trivy fs runs in preflight, Trivy image in CI. | `packages.lock.json`, `package-lock.json`, NuGetAudit |
| SR-21 | Container images run as a non-root user, use a pinned base image (no `latest`), and pass Dockerfile lint. | hadolint+trivy | Multi-stage Dockerfile; base images pinned by tag **and** digest; minimal runtime image; `USER` non-root; no secrets in build args or layers. | None of your own: hadolint and Trivy misconfiguration scan. | `Dockerfile` (chiseled image, `USER 1654`) |
| SR-22 | The project builds, its linters pass and its whole automated test suite passes. | cmd-build+cmd-lint+cmd-test | The commands in section 2. | The whole suite. | `shipready.json` commands |
| SR-23 | The service exposes a liveness endpoint and a readiness endpoint, and readiness fails while a required dependency is unavailable. | test | Liveness with no dependency checks; readiness that checks each required dependency (database). Both anonymous and cheap. | Readiness returns 503 when the database is unreachable and 200 when it is back. | `/health/live`, `/health/ready`; `tests/App.Tests/HealthTests.cs` :: `Readiness_reflects_database_availability` |
| SR-24 | On a termination signal the service stops accepting new work and finishes in-flight requests within a documented timeout. | manual | A documented shutdown timeout in config, shorter than the orchestrator's grace period. | No automated test required; record a run where in-flight requests completed during shutdown under `manual.SR-24`. | `Shutdown:TimeoutSeconds` 30 s, compose `stop_grace_period` 40 s |
| SR-25 | Data can be restored from backup, and a restore has been performed and recorded with a date. | manual | Document the backup and restore procedure. | None; record the dated restore drill under `manual.SR-25`. | not in the template |
| SR-26 | The deployment has a documented, rehearsed rollback step, including how schema migrations are reversed or kept compatible. | manual | Migrations that are reversible or backward compatible; a rollback runbook. | None; record the runbook and rehearsal date under `manual.SR-26`. | not in the template |

The map in `shipready.json` for the 17 `test` rows looks like this (dotnet-react):

```json
"controls": {
  "SR-07": { "test": "User_cannot_read_or_change_another_users_account", "file": "tests/App.Tests/Security/AuthorizationTests.cs" }
}
```

## 5. Extra controls without an SR row

A pack should also ship these; they have no SR ID, so map nothing, but keep the tests.

| Control | Secure default | dotnet-react test |
| --- | --- | --- |
| CSRF for cookie sessions | Antiforgery token in a header on every state-changing request | `AuthenticationTests.cs` :: `State_changing_request_without_antiforgery_token_is_rejected` |
| No account enumeration | Login and register answer the same way whether or not the account exists | `AuthenticationTests.cs` :: `Registering_an_existing_email_answers_like_a_new_registration` |
| Database least privilege | Two roles: an owner role that runs migrations as a separate step, and a runtime role the app connects with (DML only, no DDL, no UPDATE or DELETE on the audit table) | `AuditTests.cs` :: `Runtime_database_role_cannot_run_ddl`, `Runtime_database_role_cannot_change_or_delete_audit_rows` (ADR 0003, `db/init/01-roles.sh`) |
| Layering | The domain depends on nothing | `ArchitectureTests.cs` |

## 6. Plugging into CI and Dependabot

`ci/ci.yml`: start from `core/ci/ci.template.yml` and change only the `build-test` job and the
`dockerfile` input.

1. Insert the toolchain setup steps after `actions/checkout`, each action pinned to a full commit
   SHA with the version in a comment (`uses: actions/setup-node@<40-char sha> # v7.2.0`). Take the
   toolchain version from a file in the template when the tool supports it (`global.json`,
   `.nvmrc`, `.python-version`, `go.mod`).
2. Add caches keyed on the lock files, and a restore step in locked mode.
3. Keep the Build, Lint and Test steps calling `run-project-command.sh`; keep
   `SHIPREADY_REQUIRE_COMMAND: "1"`.
4. Add the migration drift check as a step after the tests.
5. Set `dockerfile:` in the `security` job to the service Dockerfile, so the image is built and
   scanned by Trivy. Leave it empty when the stack ships no container.
6. Keep `permissions: {}` at the top and `contents: read` per job; add nothing else unless a step
   needs it. Keep `ci-ok` as the last job and add any new job to its `needs`.

`ci/dependabot.yml`: start from `core/ci/dependabot.yml` and add one entry per package ecosystem
(for example `npm` with `directory: /web`, `pip`, `maven`, `gomod`, `nuget`, `docker-compose`),
each with `cooldown: default-days: 7`.

Preflight always runs Semgrep with `p/default`. If the stack needs more rules, pass
`semgrep-config` in CI and say so in the pack README.

## 7. Acceptance bar and the sabotage check

A pack is accepted when both of these hold on a project generated from it with no further
changes (`scripts/new-project.ps1 -Path <dir> -Stack <name>`, or an export from
`scripts/export-template.ps1 -Stack <name>` after first-run):

1. **Fresh project passes.** `preflight.ps1` and `preflight.sh` both exit 0 with only the
   `manual` rows (SR-24, SR-25, SR-26) left; every other row is `pass` (or `not-applicable` with a
   real reason).
2. **Sabotage check: removing any single control makes a test fail.** For each control: remove or
   disable it in the code (not in the test), run the `test` command, confirm that the mapped test
   fails and preflight reports the requirement as `fail`, then restore the code.

How to run one sabotage round, in the generated project:

```bash
# 1. remove one control, for example HSTS (dotnet-react: delete app.UseHsts() in ApiPipeline.cs)
# 2. run only the mapped test first, then the whole suite
dotnet test --solution App.slnx -- --filter-method "*Http_is_redirected_and_https_responses_send_hsts"
pwsh .shipready/scripts/preflight.ps1      # expect FAIL, with SR-13 among the failed rows
# 3. restore
git checkout -- .
```

Do at least SR-04 (remove the fallback policy), SR-07 (drop the owner filter), SR-12 (remove the
limiter), SR-13 (remove HSTS) and SR-17 (remove the audit record); for a new pack, do every `test`
row. A test that still passes after its control is gone is not a test of that control: fix the
test.

## 8. Do not

- Do not put a secret in any file: not in code, config, compose files, fixtures, docs, test data or
  commit messages. Generate local secrets outside the working tree; tests create their own.
- Do not weaken, skip or delete a test to make a build pass, and do not map a requirement to a test
  that does not check it.
- Do not use static or shared API keys for identity, and never put a key or token in client code.
- Do not expose API docs, debug pages or developer error pages outside development.
- Do not let the application connect as the database owner or superuser, and do not migrate on
  application startup.
- Do not mark a requirement `notApplicable` to hide a missing control; the reason must be true for
  the stack.
- Do not pin anything to `latest` or to a floating tag; do not add unpinned GitHub Actions.
- Do not edit core files inside a pack; change core in `core/` so every pack gets the fix.

## 9. Checklist for an AI assistant generating a pack

1. Read `requirements.md`, this guide, and the dotnet-react pack as the reference.
2. Create `stacks/<name>/template/` with the smallest real domain that exercises SR-07, SR-10,
   SR-11 and SR-17 (two resources owned by users and one multi-step operation is enough).
3. Implement every secure default in section 4 and the extra controls in section 5.
4. Write one named test per `test` row; map each in `shipready.json` `controls`.
5. Add `commands` (section 2) and check each in both bash and PowerShell 7.
6. Add `scripts/setup-secrets.ps1` and `.sh` if anything secret is needed locally.
7. Write `ci/ci.yml`, `ci/dependabot.yml` (section 6), the template's `CLAUDE.md`, `SPEC.md`,
   `README.md`, and the pack `README.md` with the requirement map.
8. Commit, generate a project, run both preflights, then the sabotage check (section 7).
9. Report honestly: what passed, what is `manual`, what you could not run. Never claim a check
   passed without running it.
