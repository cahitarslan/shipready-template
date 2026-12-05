# shipready requirements

These are the requirements every project adopting shipready must meet before delivery.
Each one is answerable with yes or no, carries a stable ID, and names how it is proven.

## Sources

- **OWASP ASVS 5.0.0, Level 2.** Requirement numbers were checked against the
  `v5.0.0_release` tag of the official repository
  (`https://github.com/OWASP/ASVS/tree/v5.0.0_release/5.0/en`). Chapter names used here:
  V1 Encoding and Sanitization, V2 Validation and Business Logic, V3 Web Frontend Security,
  V4 API and Web Service, V6 Authentication, V7 Session Management, V8 Authorization,
  V9 Self-contained Tokens, V11 Cryptography, V12 Secure Communication, V13 Configuration,
  V14 Data Protection, V15 Secure Coding and Architecture, V16 Security Logging and Error Handling.
  V3 is outside the "core" chapter set but is cited for HSTS and security headers because
  their absence is a common delivery defect.
- **Mercari Production Readiness Checklist, level B** (`https://github.com/mercari/production-readiness-checklist`):
  readiness probe, graceful shutdown, recovery from backup, automated rollback. Mercari's
  liveness probe and backup items are adapted, not copied.
- Items marked "shipready addition" have no exact ASVS number; the closest chapter is given.

## How to read the Proof column

The Proof column is machine-readable. `scripts/preflight.ps1` and `scripts/preflight.sh`
parse it. It holds one or more tokens joined by `+`:

| Token | Meaning | Preflight status |
| --- | --- | --- |
| `gitleaks` | gitleaks finds nothing in the working tree and the full git history | pass / fail / could not run |
| `semgrep` | Semgrep CE (registry ruleset `p/default`) reports no finding at all; any finding fails every requirement that uses this token, whatever its topic | pass / fail / could not run |
| `trivy` | Trivy fs reports no HIGH or CRITICAL vulnerability or misconfiguration | pass / fail / could not run |
| `hadolint` | hadolint reports nothing for every Dockerfile; not-applicable when there is none | pass / fail / could not run / not-applicable |
| `cmd-build`, `cmd-lint`, `cmd-test` | the project command of that name in `shipready.json` exits 0; fail when it is missing | pass / fail |
| `test` | a named test mapped to this ID in `shipready.json` exists in the named file and the project test command passed | pass / fail |
| `manual` | no tool can prove it; a human checks it and records evidence | always manual |

A requirement is reported **pass** only when every token passes. Any failing token makes it
**fail**; otherwise any token that could not run makes it **could not run**; otherwise any
`manual` token makes it **manual**. A project may declare a requirement not applicable in
`shipready.json` with a reason; that removes `test` and `manual` tokens, but tool tokens still
run and can still fail.

A passing scanner proves only that the scanner found nothing it knows about. A passing `test`
token proves that a test with that name exists and the suite is green, not that the test checks
the right thing. The security reviewer agent and a human review close that gap.

## Requirements

| ID | Requirement | ASVS 5.0.0 | Proof | How it is proven |
| --- | --- | --- | --- | --- |
| SR-01 | The repository and its full git history contain no secret: no password, API key, token, private key or credential-bearing connection string. | V13.3.1 | gitleaks | gitleaks on the working tree and on every commit (preflight, pre-commit hook, CI) |
| SR-02 | Backend secrets are read at runtime from a secret store or platform-injected environment, and committed config files (app settings, compose files) hold only placeholders. | V13.3.1, V13.3.2 | test | Named test: starting with committed config and no injected secret fails fast with a clear error |
| SR-03 | The client bundle that reaches browsers or devices contains no credential, and the client calls the API as the signed-in end user. | V8.3.1, V14.2.1 | test | Named test: built client artefacts are scanned for keys and contain none |
| SR-04 | Every non-public endpoint requires an authenticated individual identity (end user or dedicated service account); no shared static API key grants access. | V6 (chapter), V13.2.1 | test | Named test: each non-public route returns 401 without credentials and with a static key |
| SR-05 | Bearer or session tokens are accepted only after signature, validity time and audience are verified on the server. | V9.1.1, V9.2.1, V9.2.3, V7.2.1 | test | Named test: tampered, expired and wrong-audience tokens are rejected |
| SR-06 | Function-level authorization is enforced on the server and denies by default. | V8.2.1, V8.3.1 | test | Named test: a caller without the required permission gets 403 on each protected operation |
| SR-07 | Object-level authorization stops a caller from reading or changing a resource they do not own (no IDOR or BOLA). | V8.2.2 | test | Named test: user A requesting user B's resource by ID gets 403 or 404 and nothing changes |
| SR-08 | All input is validated against an allow-list or schema, including business limits such as positive amounts and maximum values. | V2.2.1, V2.3.2 | test | Named test: out-of-range, wrong-type and over-limit input is rejected with 400 |
| SR-09 | Database queries and OS calls are parameterized; no input is concatenated into an interpreter. | V1.2.4, V1.2.5 | semgrep | Semgrep CE finds no injection pattern |
| SR-10 | A money-like or multi-step business operation either completes fully or leaves no change (single transaction). | V2.3.3 | test | Named test: a failure injected mid-operation leaves every balance unchanged |
| SR-11 | Concurrent requests cannot double-spend or overbook a limited resource, and a retried write with the same idempotency key is applied once. | V2.3.4 (idempotency key is a shipready addition) | test | Named test: parallel debits never exceed the balance; a replayed request is applied once |
| SR-12 | Rate limiting or other anti-automation controls protect authentication and costly or state-changing endpoints. | V2.4.1, V6.3.1 | test | Named test: exceeding the configured limit returns 429 |
| SR-13 | The service is reachable only over TLS outside local development, and responses send HSTS with max-age of at least one year and includeSubDomains. | V12.2.1, V3.4.1 | test | Named test: HTTP is redirected or refused and the HSTS header has the required values |
| SR-14 | Responses carry security headers: Content-Security-Policy with frame-ancestors, X-Content-Type-Options nosniff, and a Referrer-Policy. | V3.4.3, V3.4.4, V3.4.5, V3.4.6 | test | Named test: a sample of responses carries each header with the expected value |
| SR-15 | API documentation, debug pages and debug modes are disabled outside development unless explicitly intended and protected. | V13.4.2, V13.4.5 | test | Named test: in the production profile the docs and debug routes return 404 |
| SR-16 | Unexpected errors return a generic message without stack traces, queries, keys or tokens. | V16.5.1 | test | Named test: a forced server error returns a generic body with a correlation ID only |
| SR-17 | Every state-changing business operation writes an audit record of who (authenticated identity), what, which target, when (UTC) and the correlation ID. | V16.2.1, V16.2.2, V16.3.2, V16.3.3 | test | Named test: performing an operation produces an audit record with each field filled |
| SR-18 | Logs never contain credentials, tokens or sensitive data in clear, and log output is encoded against log injection. | V16.2.5, V16.4.1 | test | Named test: a request carrying a token and CR/LF input produces redacted, single-line log entries |
| SR-19 | Only approved cryptography is used: no MD5 or SHA-1 for security purposes, and stored passwords use a password hashing function. | V11.4.1, V11.4.2 | semgrep | Semgrep CE finds no weak-crypto pattern |
| SR-20 | No third-party dependency has a known HIGH or CRITICAL vulnerability with an available fix, and lock files are committed. | V15.2.1 | trivy | Trivy fs (and Trivy image in CI) |
| SR-21 | Container images run as a non-root user, use a pinned base image (no `latest`), and pass Dockerfile lint. | V13.2.2 (least privilege; Dockerfile rules are a shipready addition) | hadolint+trivy | hadolint on every Dockerfile; Trivy misconfiguration scan |
| SR-22 | The project builds, its linters pass and its whole automated test suite passes. | V15 (chapter; shipready addition) | cmd-build+cmd-lint+cmd-test | Project commands from `shipready.json` |
| SR-23 | The service exposes a liveness endpoint and a readiness endpoint, and readiness fails while a required dependency is unavailable. | Mercari level B (readiness probe); no ASVS number | test | Named test: readiness returns 503 when the database is unreachable and 200 when it is back |
| SR-24 | On a termination signal the service stops accepting new work and finishes in-flight requests within a documented timeout. | Mercari level B (graceful shutdown); no ASVS number | manual | Reviewer records the timeout setting and a run where in-flight requests completed during shutdown |
| SR-25 | Data can be restored from backup, and a restore has been performed and recorded with a date. | Mercari level B (recovery); V14 (chapter) | manual | Reviewer links the dated restore drill record |
| SR-26 | The deployment has a documented, rehearsed rollback step, including how schema migrations are reversed or kept compatible. | Mercari level B (rollback); no ASVS number | manual | Reviewer links the rollback runbook and the date it was rehearsed |
