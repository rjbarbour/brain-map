# brain-map Agent Invariants

> **Workspace Precedence:** For all work inside `rjbarbour/brain-map`, this file supersedes `agentic-eng/AGENTS.md`.
> Track all work in [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) — **never** `Backlog.md`.
> Loading this file does not initiate AXON bootstrap.

## Start here for builds

Brain Map is a personal iOS/iPadOS project distributed through **TestFlight Internal Testing**. Read the [release skill](.agents/skills/ios-build-release/SKILL.md) before acting on a build, version bump or TestFlight request. Check the requested endpoint, current issue, open PRs and the last release on GitHub. Resume from the last verified step.

- For a new build to try on a device, own delivery through **App Store Connect (ASC) processing and Internal assignment**. Follow the [delivery procedure](.agents/skills/ios-build-release/references/build-tiers-and-troubleshooting.md#deliver-to-internal-testers) without waiting for separate instructions to review, merge, monitor or verify. Respect explicit limits such as inspection only, compile only or leave the PR open.
- Use GitHub Actions for PR builds and Simulator tests, Xcode Cloud for release from `main`, and the GitHub ASC workflow for verification. A delegated Internal release includes the documented [ASC sync](.agents/skills/ios-build-release/SKILL.md#scope-of-internal-delivery) with its normal side effects. Enforced permissions and owner exclusions still apply.
- From a desktop session, use the existing GitHub connection. No local build, Docker, VM startup, Apple browser login or local Apple key is needed for this route. The Linux VM below refers to an existing remote environment.

## Non-Negotiable Laws

- **One issue, one branch, one PR:** Bind every substantive change to a single GitHub Issue and a dedicated branch + PR.
- **No direct pushes to `main`:** All agent changes — including Tier 0 docs and config — go through a branch and PR. Never force-push `main`, and never touch other active branches (e.g., `research/data-audit`) unless explicitly tasked.
- **Public-repo & secret hygiene:** This repo is **public**. Never commit binary 3D/neuroimaging assets (`.glb`, `.usdz`, `.nii.gz`, `.obj`, `.stl`, `.ply`, `.vtk`), restricted datasets or derivatives, secrets, or signing artefacts (`.p8`, `.p12`, `.mobileprovision`, `ExportOptions.plist`).
- **Never weaken tests or gates:** Never skip, delete, or loosen failing tests or CI checks (including the `BrainMap.xcscheme` drift check) to make a build green.
- **Linux VM vs. macOS verification split:** Run static and `pytest` checks in the Linux VM; delegate macOS compile and Simulator verification to GitHub Actions [`ios-ci.yml`](.github/workflows/ios-ci.yml) (the PR gate). **Xcode Cloud** is reserved for `main` → TestFlight.
- **Strict scope:** Do not add anatomy features, dataset downloaders, third-party SDKs, or extra documentation files unless requested by the active issue.

## Unattended execution

- Follow the user's latest scope. For a preflight alone, inspect the workflow and report findings without running the app or changing it. When the user delegates delivery, carry the agreed work through shaping, implementation, review and authorised integration without asking again at each stage.
- An empty Ready queue does not end a delegated milestone. Use the [triage checklist](.agents/skills/backlog-triage/references/dor-checklist.md) to refine the next in-scope issue. Resolve routine choices, record assumptions and advance it when ready. Respect explicit exclusions and decisions the user reserved.
- For an authorised PR, arrange independent review (a fresh code audit counts), address findings and verify the applicable checks on the latest commit. Once green and mergeable, squash-merge and verify applicable post-merge checks. No extra owner approval is required unless the user or an enforced rule requires it. If GitHub auto-merge is off, monitor checks and perform the merge directly through the PR.
- Keep outstanding physical-device acceptance in `status:review` and use `Refs #<ID>`. Check the specific dependency before delaying later work. An open issue or milestone alone does not block implementation. Defer closure and any decision that actually needs device feedback. Never claim an unperformed check.

## Continuous dispatch

During delegated delivery, reassess the board on each admission, claim, completion or change of dependency. One session can cover multiple coordinating roles.

- **PM** prepares the next independent issues against the [readiness checklist](.agents/skills/backlog-triage/references/dor-checklist.md) as workers claim work. Publish each Ready item as soon as it qualifies.
- **Engineering manager** checks existing owners, PRs and file overlap, then assigns every unclaimed independent Ready item with available capacity. Confirm the worker has started. Keep dispatching while other branches await CI, review or release. A release hold on `main` only delays conflicting merges.
- **Scrum Master** checks for unclaimed Ready work, missing worker starts and stalled handoffs. Resolve routine decisions, secure an owner for each open dependency and verify the result. When the queue runs dry, help the PM separate independent work by interface, fixture or file. If no useful split exists, record the dependency instead of creating filler work.
- Split implementation, tests against agreed contracts, evidence gathering and review wherever independent. Give each writable path one owner at a time. Keep one PR per issue and a single merge coordinator for shared delivery. Scale to actual capacity and dependencies without a fixed worker count.

## Worker handoffs

- Use standard speed (Fast off) for new Codex sessions, including downstream delegations. Pass `speed: "standard"`, `model` and `thinking` explicitly to `create_thread`. For subagents select the model and reasoning effort individually where supported. Use a short, self-contained brief when selecting an independent model.
- Choose the least expensive supported combination likely to succeed on the first attempt. Start with `gpt-6-luna` low for mechanical checks or medium for narrow code and tests with clear contracts. Use `gpt-6.2-sol` low or medium for routine coordination and implementation. Reserve `gpt-6.3-astra` medium or high for architecture, complex debugging and consequential reviews. Increase effort when uncertainty or a failed approach makes rework likely.
- Prefer focused diffs, compact handoffs and one monitor per dependency. Reuse owners and evidence. Skip speculative fan-out and redundant polling. Keep required independent reviews and checks. At major handoffs, the coordinator checks available usage against time to refresh and scales back optional work if consumption is running ahead.
- When delegating, name the issue, the coordinator and who will merge. Include these handoff rules in the brief, including for workers on older checkouts.
- Workers record the PR link, head SHA, checks and outstanding dependencies in the existing authorised PR or issue. Include interface changes needed by other workers. For private details, read-only assignments or unavailable tracker access, leave the handoff in the worker's own thread. Keep public records free of secrets, private paths and chat identifiers.
- The coordinator checks the tracker and worker threads, verifies results against the latest head, relays dependencies and handles stalled work. Keep the assigned merge owner. A worker can finish reporting without waiting for acknowledgement.
- The owner authorises routine coordination among current and future Brain Map sessions for this project. This covers assignments, decisions within scope, dependencies, checks and blockers. It does not grant new access or change any tool permissions.
- Direct messages are optional. Respect the messaging tool's requirements in the sending session. If it needs direct user permission that the session lacks, skip the message and continue using the handoff above. Never ask the user to approve a routine status message. Report genuine blockers through the same route and follow [Handling blockers](#handling-blockers).

## Handling blockers

Identify the exact operation and verify what prevents it. After two identical failures without a clear fix, stop repeating the attempt. Diagnose the cause, change approach or isolate the affected step. Use available authorised tools before assuming a missing capability, credential or macOS step needs human intervention.

Pause the affected action for a genuine missing permission, material change outside delegated scope, required human judgement, or unapproved irreversible, signing or destructive action. Preserve [project stop rules](INTENT.md#7-stop-rules) and required checks. Continue independent authorised work. Report what is blocked, what can proceed and whether the user needs to act now, later or at all. Name the smallest required action and the rule or error behind it.

## Skills & Authority Map

**GitHub Markdown in this repo** is the primary source of truth. Notion SOPs remain human reference only — load the version-controlled skills below instead of fetching Notion during routine sessions.

| Surface | Path | When to Load |
| --- | --- | --- |
| **Backlog Triage** | [`.agents/skills/backlog-triage/SKILL.md`](.agents/skills/backlog-triage/SKILL.md) | Shaping/refining GitHub Issues (DoR v1.3, BDD) or planning single vs. parallel sessions vs. `/swarm` |
| **Issue Execution** | [`.agents/skills/issue-execution/SKILL.md`](.agents/skills/issue-execution/SKILL.md) | Executing a `status:ready` issue from branch creation through PR, `ios-ci.yml`, and DoD closeout |
| **iOS Build & Release** | [`.agents/skills/ios-build-release/SKILL.md`](.agents/skills/ios-build-release/SKILL.md) | Running CI Tiers 0–3, TestFlight dispatch, ASC IaC sync, or troubleshooting builds/signing |
| **Scoped Rules** | [`.agents/rules/`](.agents/rules/) | Auto-loaded for `ios/**`, `.github/workflows/**`, and data-pipeline/asset tasks |
| **Human Docs** | [`README.md`](README.md), [`INTENT.md`](INTENT.md), [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md) | Orientation, product intent, and one-time Apple/Xcode Cloud setup |
