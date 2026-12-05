# <Project name>

<One or two sentences: what this project does and for whom.>

This project uses shipready. Requirements live in `.shipready/requirements.md`, the definition of
done in `.shipready/definition-of-done.md`, the spec in `SPEC.md`, decisions in `docs/adr/`.
When adding a technology stack or a security control, follow the stack pack guide in
`.shipready/docs/STACK-PACK-GUIDE.md`: it gives the secure default and the test for each
requirement. Do not edit `.shipready/`, `.claude/hooks/` or
`.github/workflows/shipready-security.yml`; they are replaced when shipready core is updated.

## Commands

The same commands are in `shipready.json`; hooks, preflight and CI read them from there.
Keep this list and that file in sync.

| Purpose | Command |
| --- | --- |
| Install dependencies (`commands.install`) | `<command>` |
| First run on a machine | `pwsh .shipready/scripts/first-run.ps1` (or `bash .shipready/scripts/first-run.sh`) |
| Build | `<command>` |
| Lint and format check | `<command>` |
| Format (write) | `<command>` |
| Unit tests | `<command>` |
| All tests | `<command>` |
| Run locally | `<command>` |
| Preflight (PowerShell) | `pwsh .shipready/scripts/preflight.ps1` |
| Preflight (bash) | `bash .shipready/scripts/preflight.sh` |

## Project layout

- `<dir>/`: <what lives there>
- `<dir>/`: <what lives there>

## Rules

### Tests

- Never weaken, skip, delete or loosen a failing test to make code pass. Fix the code. If a test
  is wrong, say so, explain why, and change it in a separate commit that says so.
- Every security control ships with a test that fails when the control is removed. Map the test
  to its requirement ID in `shipready.json` under `controls`.
- A bug fix starts with a test that reproduces the bug.
- Do not mock away the thing under test (authorization, transactions, validation).

### Secrets

- Secrets never enter the repository: not in code, config, compose files, fixtures, docs,
  commit messages or test data. Use the secret store or environment variables; committed config
  holds placeholders only.
- Never put a credential in client-side code. The client authenticates as the signed-in user.
- Do not read or edit `.env` files or secret files; the settings deny it. Ask the user instead.
- If you find a secret in the repository, stop and tell the user; it must be rotated, not just deleted.

### Security defaults

- Every non-public endpoint needs authentication and an authorization check, including an
  object-level ownership check for anything loaded by ID.
- Money-like and multi-step operations run in one transaction, handle concurrency, and accept an
  idempotency key.
- State-changing operations write an audit record: who, what, target, when (UTC), correlation ID.
- Rate limiting, HTTPS with HSTS and security headers are on by default; API docs and debug
  output are off outside development.
- Errors returned to clients are generic; details go to logs, never secrets or tokens.

### Workflow

- Read `SPEC.md` before changing behaviour. If the change contradicts it, stop and ask.
- Record a significant decision as an ADR in `docs/adr/` using the template.
- Small commits with Conventional Commit messages. Never bypass hooks (`--no-verify`).
- Run preflight before declaring work done, and report its result honestly: list every `fail`,
  `could not run` and `manual` row. Do not say "done" while preflight fails.
- Say plainly what you did not verify. Never claim a command passed unless you ran it.

## Project-specific notes

<Domain rules, external services, known constraints. Keep this file under 200 lines.>
