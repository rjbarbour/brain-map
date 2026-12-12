# Definition of Done (v1.1) & PR Evidence Reference

Distilled from Notion *Standard: Definition of Done v1.1* and *SOP: Tracked Work and Git Change Integration v1.4* for `rjbarbour/brain-map`.

## Shared Done Contract (`DD-01` – `DD-05`)

| ID | Requirement | `brain-map` Evidence Standard |
| --- | --- | --- |
| **DD-01** | Outcome evidence | Every acceptance criterion in the GitHub Issue has objective evidence (command output, CI run URL, or Rob's TestFlight visual confirmation). |
| **DD-02** | Integration | PR is merged into `main`; post-merge CI (and Xcode Cloud / TestFlight processing if applicable) is verified. |
| **DD-03** | Review | Independent review occurred (human PR review or fresh-context diff/code audit) before merge; findings resolved or converted into follow-up issues. |
| **DD-04** | Docs & config | Affected docs/rules/config updated where reality changed; no stale contradictory claims left behind. |
| **DD-05** | Residual risk | Any unrun checks (e.g., physical device verification, deferred follow-ups) are explicitly recorded on the PR and issue. |

## Task-Type Overlays (`DO-01` – `DO-05`)

- **DO-01 (Feature / Bug):** Automated tests (`pytest` and/or `BrainMapTests`) + `ios-ci.yml` Tier 1 (plus Tier 2 `run-ui-tests` when UI/logic tests changed) + TestFlight visual check if user-facing.
- **DO-02 (Spike / Probe):** Documented learning evidence or decision record answering the spike question; no disguised production release required.
- **DO-03 (Refactor / Health):** Behaviour preserved, existing tests pass unmodified, and any new boundary/rule is recorded.
- **DO-04 (Release / CI / Ops):** Link the workflow runs and record secret cleanup and rollback where applicable. For Internal delivery, include the [release evidence record](../../ios-build-release/SKILL.md#release-evidence-record). Distinguish a verified assignment from a tester confirming installation.
- **DO-05 (Docs / Agent Config):** Authority, links, frontmatter/YAML, and hygiene checks pass (Tier 0 — 0 macOS CI minutes).

## PR Description Template

```markdown
## Summary
- <1–3 concise bullets explaining what changed and why>

Closes #<ID> *(use `Refs #<ID>` instead when post-merge TestFlight verification or device acceptance remains)*

## Verification
- **Linux VM:**
  - `git diff --check`: Passed
  - Public-repo binary/secret scan: Passed
  - `<pytest / frontmatter / plist checks>`: Passed (or N/A)
- **GitHub Actions (`ios-ci.yml`):**
  - Tier 1 (Release compile + scheme drift + `100755`): `<Pending / Passed + Run URL / Not triggered (Tier 0)>`
  - Tier 2 (`run-ui-tests` Simulator tests): `<Applied + Passed / Not required>`
- **Xcode Cloud / TestFlight:** `<N/A (reserved for main) / Required post-merge>`

## Residual Risk & Follow-Ups
- <Explicitly state any deferred checks, macOS-only items, or follow-up issues — or "None.">
```

## Git State Reporting Vocabulary

Report exact repository state honestly after every mutating step:
- **local-only:** Committed on local branch, not pushed.
- **pushed:** Branch pushed to `origin/<branch>`, no PR yet.
- **PR open / ready for review:** PR created and checks running or green.
- **merged:** PR merged on GitHub `main`.
- **fully synchronised:** Local `main` fast-forwarded to `origin/main` and verified clean (`git status` empty, SHAs equal).
