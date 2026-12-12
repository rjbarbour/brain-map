# brain-map Agent Invariants

> **Workspace Precedence:** For all work inside `rjbarbour/brain-map`, this file supersedes `agentic-eng/AGENTS.md`.
> Track all work in [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) — **never** `Backlog.md`.
> Loading this file does not initiate AXON bootstrap.

## Non-Negotiable Laws

- **One issue, one branch, one PR:** Bind every substantive change to a single GitHub Issue and a dedicated branch + PR.
- **No direct pushes to `main`:** All agent changes — including Tier 0 docs and config — go through a branch and PR. Never force-push `main`, and never touch other active branches (e.g., `research/data-audit`) unless explicitly tasked.
- **Public-repo & secret hygiene:** This repo is **public**. Never commit binary 3D/neuroimaging assets (`.glb`, `.usdz`, `.nii.gz`, `.obj`, `.stl`, `.ply`, `.vtk`), restricted datasets or derivatives, secrets, or signing artefacts (`.p8`, `.p12`, `.mobileprovision`, `ExportOptions.plist`).
- **Never weaken tests or gates:** Never skip, delete, or loosen failing tests or CI checks (including the `BrainMap.xcscheme` drift check) to make a build green.
- **Linux VM vs. macOS verification split:** Run static and `pytest` checks in the Linux VM; delegate macOS compile and Simulator verification to GitHub Actions [`ios-ci.yml`](.github/workflows/ios-ci.yml) (the PR gate). **Xcode Cloud** is reserved for `main` → TestFlight.
- **Strict scope:** Do not add anatomy features, dataset downloaders, third-party SDKs, or extra documentation files unless requested by the active issue.

## Circuit-Breaker Stop Rule

Stop and escalate to Rob before continuing if:
1. The same CI or build failure repeats **twice** without a clear root-cause fix.
2. A required secret, credential, or macOS-only step (such as regenerating `BrainMap.xcscheme` via XcodeGen) is unavailable.
3. A Definition of Ready assumption changes materially (scope, dependency, risk, or verification path).
4. An action would trigger an irreversible external, signing, or destructive mutation.

## Skills & Authority Map

**GitHub Markdown in this repo** is the primary source of truth. Notion SOPs remain human reference only — load the version-controlled skills below instead of fetching Notion during routine sessions.

| Surface | Path | When to Load |
| --- | --- | --- |
| **Backlog Triage** | [`.agents/skills/backlog-triage/SKILL.md`](.agents/skills/backlog-triage/SKILL.md) | Shaping/refining GitHub Issues (DoR v1.3, BDD) or planning single vs. parallel sessions vs. `/swarm` |
| **Issue Execution** | [`.agents/skills/issue-execution/SKILL.md`](.agents/skills/issue-execution/SKILL.md) | Executing a `status:ready` issue from branch creation through PR, `ios-ci.yml`, and DoD closeout |
| **iOS Build & Release** | [`.agents/skills/ios-build-release/SKILL.md`](.agents/skills/ios-build-release/SKILL.md) | Running CI Tiers 0–3, TestFlight dispatch, ASC IaC sync, or troubleshooting builds/signing |
| **Scoped Rules** | [`.agents/rules/`](.agents/rules/) | Auto-loaded for `ios/**`, `.github/workflows/**`, and data-pipeline/asset tasks |
| **Human Docs** | [`README.md`](README.md), [`INTENT.md`](INTENT.md), [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md) | Orientation, product intent, and one-time Apple/Xcode Cloud setup |
