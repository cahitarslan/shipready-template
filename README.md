English | [Türkçe](README.tr.md)

# New project (shipready, technology-agnostic)

This repository was created from the technology-agnostic shipready template. It already contains
the shipready core: requirements SR-01 to SR-26, Claude Code settings and hooks, git hooks, CI
security workflow and the preflight score. It contains no application code and no language
toolchain yet: you choose the stack.

Replace this README with your project's own once the steps below are done.

## Right after "Use this template"

1. **Clone and run first-run** (needs git, bash, gitleaks and lefthook; see "Requirements"):

   ```bash
   pwsh .shipready/scripts/first-run.ps1      # PowerShell 7
   bash .shipready/scripts/first-run.sh       # bash / Git Bash
   ```

   It installs the git hooks (`lefthook install`), runs `commands.install` and a
   `scripts/setup-secrets.*` script once they exist, and lists what is still a placeholder.
   Run it again on every new machine or clone; it is safe to repeat.

2. **Fill in `SPEC.md`** (problem, roles, what each role must never do) and **`CLAUDE.md`**
   (commands, layout, project notes). Update the holder in `LICENSE`, or replace the license.

3. **Set the commands in `shipready.json`.** Every value that still looks like `<...>` counts as
   not set. `build`, `lint` and `test` are required; `format` and `install` are optional. Each
   command runs in bash (git hooks, CI, Claude Code Stop hook) and in PowerShell 7
   (`preflight.ps1`, `first-run.ps1`), so use commands that work in both, such as `npm test`,
   `dotnet test`, `go test ./...` or `uv run pytest`.

4. **Map a named test to each requirement** under `controls` in `shipready.json`: one entry per
   requirement whose Proof column in `.shipready/requirements.md` contains `test`
   (`{ "SR-07": { "test": "<exact test name>", "file": "<path to the test file>" } }`). The test
   must fail when its control is removed. A requirement your project genuinely cannot have goes
   under `notApplicable` with a real reason. Record the evidence for SR-24 to SR-26 under
   `manual`.

5. **Run preflight:**

   ```bash
   pwsh .shipready/scripts/preflight.ps1      # or: bash .shipready/scripts/preflight.sh
   ```

   Until steps 3 and 4 are done it reports **FAIL**: placeholder commands and unmapped tests are
   never counted as pass. It writes `preflight-report.md` with one row per requirement.

6. **In GitHub:** add your toolchain setup steps to the `build-test` job in
   `.github/workflows/ci.yml` (actions pinned to a commit SHA), set its `dockerfile` input if you
   ship a container, add your package ecosystems to `.github/dependabot.yml`, and make `ci-ok` the
   only required status check on the default branch.

## Writing the stack

To turn this into a secure-by-default project for a specific technology, follow the stack pack
guide: [.shipready/docs/STACK-PACK-GUIDE.md](.shipready/docs/STACK-PACK-GUIDE.md). It lists the
secure default and the test for every requirement, with a worked example, and can be given to an
AI coding assistant as its instructions.

## What is where

| Path | Owner | What |
| --- | --- | --- |
| `.shipready/` | shipready | Requirements, definition of done, preflight, first-run, the stack pack guide, `VERSION` |
| `.claude/hooks/`, `.claude/agents/security-reviewer.md` | shipready | Claude Code hooks and the read-only security reviewer |
| `.github/workflows/shipready-security.yml` | shipready | Reusable security workflow (gitleaks, Semgrep, Trivy, hadolint) |
| `.claude/settings.json`, `lefthook.yml`, `.github/workflows/ci.yml`, `.github/dependabot.yml` | this project | Start as shipready copies; extend them |
| `CLAUDE.md`, `SPEC.md`, `shipready.json`, `docs/adr/` | this project | Your instructions, spec, commands and decisions |

Do not edit the files owned by shipready: a newer core replaces them. `.shipready/VERSION`
records the shipready commit they came from. To update, check out a newer shipready and run its
`scripts/sync-core.ps1 -Project <this folder>` (or `scripts/sync-core.sh <this folder>`), then
review `git diff` and commit.

## Requirements

- git, bash (Git Bash on Windows), PowerShell 7 for the `.ps1` scripts
- [gitleaks](https://github.com/gitleaks/gitleaks) and [lefthook](https://github.com/evilmartians/lefthook)
  on PATH (Windows: `winget install --id Gitleaks.Gitleaks -e` and
  `winget install --id evilmartians.lefthook -e`, then open a new terminal)
- Docker, for the Semgrep, Trivy and hadolint images that preflight runs
- jq, Python or Node, so the bash scripts can read `shipready.json`
