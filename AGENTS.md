# SaneClick Agent Instructions

Follow `~/AGENTS.md` first (cross-LLM policy source of truth). This file carries SaneClick-specific facts.

Philosophy: `~/SaneApps/meta/Brand/NORTH_STAR.md`

## What Is This

Finder context menu customization for macOS — ready-to-use actions for the Finder right-click menu. Website: saneclick.com (`docs/`, Cloudflare Pages).

## Source Of Truth

- Product behavior and setup: `README.md`
- Development workflow: `DEVELOPMENT.md`
- Architecture: `ARCHITECTURE.md`
- Privacy/security claims: `PRIVACY.md`, `SECURITY.md`
- Release history: `CHANGELOG.md`
- Project config: `project.yml` (XcodeGen)
- Shared UI: `~/SaneApps/infra/SaneUI/`; hooks/tooling: `~/SaneApps/infra/SaneProcess/`

Product roster & pricing (canonical): see ~/SaneApps/infra/SaneProcess/docs/FLEET_RESOURCES.md (and ~/SaneApps/apps/SaneBar/AGENTS.md for SaneBar v3 details/pricing — never copy-paste prices here).

## Project Structure

| Path | Purpose |
|------|---------|
| `SaneClick/SaneClickApp.swift` | App entry (SwiftUI App lifecycle, no AppDelegate) |
| `SaneClick/Models/` | Script, Category models |
| `SaneClick/Services/` | ScriptExecutor, ScriptStore |
| `SaneClick/Views/` | SwiftUI settings UI (ContentView is the main surface) |
| `SaneClickExtension/` | Finder Sync Extension (`FinderSync.swift`, extension `Info.plist`) |
| `Tests/` | Unit tests |
| `docs/` | Cloudflare Pages site, appcast |

## Critical Implementation Notes

1. **Extension bundle must be inside the app bundle** — the build system handles this.
2. **App Group required** — `M78L6FXD48.group.com.saneclick.app` for shared data.
3. **User must enable the extension** — System Settings > Privacy & Security > Extensions > Finder.
4. **Don't cache menus** — rebuild `NSMenu` on each `menu(for:)` call.
5. **Script execution happens in the host app** — the extension sends a notification, the app executes.
6. **Always live-verify the real Finder menu** after menu changes; a green build is not proof the menu renders.

## Build and test

The order is in SaneProcess `docs/AI_RESOURCES.md`. From this checkout, before a Mini build or test:

```bash
./scripts/SaneMaster.rb github_mac --app SaneClick --commit SHA
```

Do not prefix that with ruby. `SHA` is the full commit. Call it before the heavy lock. If GitHub's Mac queue is still waiting after 20 minutes, the command cancels that run and exits 75. It does not start the Mini. Exit 75 means the Mini job may start. An app that is not proven yet may still use the Mini queue. A green run does not replace the Mini until three matching test counts are accepted. Release is never refused. The Mini still does signing, notarizing, uploads, Mac screen checks, update checks, and tests that need a real screen, camera or Touch ID. Do not build on the Air.
- Release: `bash ~/SaneApps/infra/SaneProcess/scripts/release.sh --project <path> --full` (ships ZIPs).

## Testing Strategy

All interactive elements need accessibility identifiers (e.g. `.accessibilityIdentifier("addScriptButton")`). If automation can't find a control, the UX is broken — fix the design first.

## Research & Memory

- Past bugs/learnings: agentmemory `memory_recall` / `memory_smart_search` + Claude file memory.
- Apple frameworks: `apple-docs` MCP. Library docs: `plugin:context7:context7` (Claude lane only; resolve-library-id → query-docs) or `gh` CLI. GitHub search: `gh` CLI.
- RAM/process hygiene: follow the RAM-discipline rule in `~/AGENTS.md` (never bulk-kill agent processes).
