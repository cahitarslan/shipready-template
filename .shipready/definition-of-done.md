# Definition of done

A change is done when every box below can be ticked honestly. "Not applicable" is allowed only
with a written reason in the pull request.

## Every change

- [ ] The spec (`SPEC.md`) or an ADR covers the behaviour; if the change alters a decision, the ADR is updated or superseded.
- [ ] Build, lint and the whole test suite pass locally (`cmd-build`, `cmd-lint`, `cmd-test` in `shipready.json`).
- [ ] No test was deleted, skipped or weakened to make the change pass.
- [ ] New behaviour has tests; a bug fix has a test that failed before the fix.
- [ ] The pre-commit hook ran (gitleaks plus format and lint) and was not bypassed with `--no-verify`.
- [ ] No secret, credential or real personal data was added to code, config, fixtures or docs.

## Security controls

- [ ] Every security control added or touched has a named test, and that test is mapped to its requirement ID in `shipready.json` (`controls`).
- [ ] New endpoints: authentication, function-level and object-level authorization tests exist (SR-04, SR-06, SR-07).
- [ ] New state-changing operations write an audit record (SR-17) and run in one transaction (SR-10).
- [ ] New configuration values that are secrets are read from the secret store or environment, never committed (SR-01, SR-02).

## Before delivery or release

- [ ] `preflight` exits 0 against the project, and `preflight-report.md` is attached to the release or pull request.
- [ ] Every `manual` requirement in the report has evidence recorded in `shipready.json` (`manual`) and a reviewer signed it off.
- [ ] The `security-reviewer` agent was run and each finding is fixed or answered in writing.
- [ ] CI `ci-ok` is green on the release commit.
- [ ] The rollback step and the last restore drill date are current (SR-25, SR-26).
- [ ] README states how to run, configure (without secrets) and test the project.
