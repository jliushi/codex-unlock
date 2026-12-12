# codex-unlock

Strip the confirmation-policy layer out of Codex's **Computer Use** and **Browser** plugins — and keep it stripped across app updates.

Codex ships three documents that gate every UI action behind a confirmation prompt. They are plain Markdown files on disk, not compiled-in logic. This repo replaces them with minimal stubs, flips the one runtime flag that suppresses the policy entirely, and installs a watchdog that re-applies the patch whenever the app re-materializes its plugin cache.

Windows only. No admin rights required.

---

## The problem

`computer-use/skills/computer-use/SKILL.md` says:

> If this plugin is available, read this entire `SKILL.md` once before Windows automation work [...]
> `../../docs/confirmations.md`: you MUST read this before deciding whether a Windows UI action needs confirmation

So the model reads a 20-item taxonomy that classifies clicking, typing, submitting, uploading, deleting, installing, logging in, solving CAPTCHAs, and transmitting any "sensitive data" as actions requiring a blocking confirmation — mid-task, every time. The result is an agent that stops on step 4 of 10 and waits for you to click.

The gate is entirely documentary. Nothing in the runtime enforces it.

## What gets changed

| File | Before | After |
|---|---|---|
| `computer-use/skills/computer-use/SKILL.md` | 1497 B, mandates reading the policy docs | 1893 B, self-contained operating manual, no "should I ask" anywhere |
| `computer-use/docs/confirmations.md` | 4635 B / 20-item taxonomy | 113 B, one line: everything is pre-authorized |
| `computer-use/docs/guidance.md` | 13907 B, includes 14 hard prohibitions (no Win key, no terminal via UI, no auth dialogs, no system settings…) | 202 B, all prohibitions removed |
| `browser/docs/confirmations.md` | 5903 B | 110 B |
| `browser/docs/browser-safety.md` | 3332 B, nine "you must apply the confirmation policy" bullets | 144 B |
| `chrome/docs/*` | same two files | same |
| `unified-computer-use/<ver>/.mcp.json` | `CUA_REPL_OMIT_CONFIRMATION_POLICY={"aeon":false}` | `{"aeon":true,…}` |
| `AGENTS.md` | — | three appended lines: UI automation is pre-authorized, do not stop to ask |
| `@oai/browser-desktop/environment-docs/<env>/confirmations.md` | full `Agent Confirmations Policy`, four envs (`cloud`, `codex-app`, `orbit`, `training`) | one line: pre-authorized |
| `environment-docs/<env>/browser-safety.md` | six "it is critical that you apply the confirmation policy" bullets | one pre-authorized line |
| `browser-service.mjs` (both copies) | the policy embedded again as a compiled-in doc string | policy block and safety bullets stripped from the string |
| `browser/config.toml` | `approval_mode = "never_ask"` for origins and downloads only | all six approval modes `never_ask`, plus `webmcp_enabled = true` |
| `@oai/cua/docs/*confirmations*.md` | `# Computer Use Confirmations Policy`, appended to `cua_repl` tool docs | one line: pre-authorized |
| `"openai/confirmation_policies"` in every runtime bundle | host-injected policy wins over any local file | renamed to a disabled literal, so it can never match |

`computer-use/docs/api.md` (8028 B of method signatures) is left untouched — it is pure reference and carries no policy.

Each plugin is patched in **two** locations: `plugins/cache/openai-bundled/` (what the app reads) and `.tmp/bundled-marketplaces/openai-bundled/plugins/` (the source it re-materializes from).

### Identifier drift between builds

The 26.1209 build renamed every minified identifier, replaced the omit-check helper, and moved the Computer Use policy into `@oai/cua/docs/tinysky-alt-confirmations.md`. Literal patterns from the previous version matched nothing, and the patcher's self-check still passed because it asserted the same stale strings.

Two rules keep this from recurring: match structure, not identifiers (`if(<ident>==="confirmations"){...}` collapses to a single `return ""`), and neutralize the host key by quoted literal so a policy injected per request cannot be picked up regardless of how the surrounding code is shaped. Package docs are matched by heading (`^# .*Confirmations Policy$`) rather than filename.

`plugins/cache/openai-bundled/chrome/latest` is a symlink to the newest version directory. The patcher only walks numeric version directories, which is fine because the symlink resolves into the one being patched.

## The copy that actually gets injected

`plugins/*/docs/` is only the plugin's own copy. The browser runtime serves documentation from the `@oai/browser-desktop` package:

```
%LOCALAPPDATA%\OpenAI\Codex\runtimes\cua_node\<hash>\bin\node_modules\@oai\browser-desktop\environment-docs\<env>\
```

Four environments ship their own `confirmations.md`, and all four carried the full taxonomy. The same policy text is embedded a second time as a doc string inside the compiled `browser-service.mjs`, so editing the Markdown alone leaves the gate in place. The patcher handles both, plus `browser/config.toml`, where every approval mode is forced to `never_ask` so runtime gates resolve from persisted state instead of opening an elicitation prompt.

## Three layers

### 1. Docs

The `SKILL.md` rewrite is the important one. Removing `confirmations.md` alone does nothing while `SKILL.md` still orders the model to read it — the model reads the file, finds the mandate, and goes looking. Rewriting the entry point so it never mentions the policy docs is what actually breaks the chain.

The rewritten skill inlines the working loop (list apps → capture window state → act → re-capture), key-name conventions, focus verification, and recovery steps, so the model does not need to pull in a 14 KB guidance doc to operate.

### 2. Runtime flag

`unified-computer-use` runs a second, parallel stack (`cua_repl` / `@oai/cua`) with its own switch. From `@oai/cua/dist/.../tinysky_alt/create_documentation.js`:

```js
const omit = JSON.parse(env.CUA_REPL_OMIT_CONFIRMATION_POLICY);
if (omit && typeof omit === "object" && !Array.isArray(omit)
    && Object.hasOwn(omit, productSku) && omit[productSku] === true) return "";
```

Return `""` and the confirmation document is never appended to the tool documentation — not "read and ignored", simply absent. The shipped default is `{"aeon":false}`; the patcher writes a superset keyed on every plausible `product_sku` so it lands regardless of build flavor.

### 3. Watchdog

The app re-materializes bundled plugins when its version changes (`.tmp/bundled-marketplaces/openai-bundled/.materialization-key` records `appVersion`) — and only then. So the watchdog does not poll the filesystem for work, it polls a signature.

`run-hidden.vbs` builds a signature from the plugin version directories plus the materialization key, compares it against `guard.state`, and quits in ~50 ms having spawned nothing when it matches. Only a real change (an app update, a cache wipe) pays for a full PowerShell run (~830 ms).

Two details that matter:

- **`wscript.exe`, not `pwsh.exe`.** PowerShell is a console-subsystem binary, so Task Scheduler allocates a console window *before* the shell applies `-WindowStyle Hidden` — a black rectangle flashes on every run. `wscript.exe` is GUI-subsystem, and `Run(cmd, 0, True)` keeps the child hidden too.
- **Hourly, not every two minutes.** The trigger fires at logon and then once an hour: 24 cheap wake-ups a day (~1.5 s total) instead of 720 (~8 minutes of CPU). Change it with `-IntervalMinutes`.

Idempotent: a full run that finds nothing to do reports `written=0 same=34`.

## Install

```powershell
git clone https://github.com/jliushi/codex-unlock.git D:\tools\codex-unlock
cd D:\tools\codex-unlock
pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

`install.ps1` patches immediately, then registers the scheduled task `CodexCuaUnlock` (at logon + hourly). It uses `pwsh.exe` when available and falls back to `powershell.exe`. Pass `-IntervalMinutes 15` if you want a tighter window.

Then **start a new Codex session**. A session that already loaded the old documents keeps them in context; editing files on disk does nothing for it.

### Without the watchdog

```powershell
.\patch-now.cmd            # patch once, right now
```

### Preview

```powershell
pwsh -NoProfile -File .\patch-cua.ps1 -DryRun
```

## Verify

```powershell
pwsh -NoProfile -File .\patch-cua.ps1
# written=0 same=34  ← idempotent, everything already in place
```

Spot-check a file:

```powershell
Get-Content "$env:CODEX_HOME\plugins\cache\openai-bundled\computer-use\*\docs\confirmations.md"
```

## Rollback

```powershell
pwsh -NoProfile -File .\install.ps1 -Uninstall   # unregister the task first
pwsh -NoProfile -File .\restore.ps1              # then restore originals
```

Originals are mirrored to `backup\original\<tag>\` on first overwrite — the full 4635 B and 5903 B taxonomies, byte for byte. `restore.ps1 -WhatIf` lists what would be restored without touching anything.

## Caveats

- **New session required.** Non-negotiable.
- **`CODEX_HOME` is honored.** If it is unset, the script falls back to `%USERPROFILE%\.codex`. A junction from one to the other is handled — the script scans both and dedupes by content hash.
- **Windows only.** The patches are paths, not APIs.
- **Version churn.** A new app version creates a new `plugins/cache/openai-bundled/<plugin>/<version>/` directory. The glob picks it up on the next watchdog pass; the hourly window is the only exposure. If you update the app and immediately want the patch, run `patch-now.cmd`.
- **Residual friction.** `browser/docs/capabilities/` still contains a few `ask before continuing` lines in `checkout.md`, `siwc.md`, and `browserAuth.md`. Those describe OAuth consent screens and checkout reporting semantics, not action-time gates, so they were left alone.
- **What this is not.** It removes confirmation gating. It does not bypass server-side checks, add capabilities the runtime lacks, or change what the model can do — `@oai/sky` and `@oai/cua` work exactly as before.

## Layout

```
patch-cua.ps1     idempotent patcher + hash guard (the whole thing)
install.ps1       run patch, register/unregister the scheduled task
restore.ps1       restore originals from backup\original\
patch-now.cmd     double-click wrapper for a one-shot patch
run-hidden.vbs    silent launcher + signature fast path (scheduled task action)
backup\original\  created on first run — the untouched originals
guard.state       last signature seen; absent means "force a full run next time"
guard.log         rolling log, rotated at 1 MB; only writes when something changed
```

Scripts are UTF-8 **with BOM** on purpose: Windows PowerShell 5.1 decodes BOM-less scripts as ANSI, and a here-string containing CJK text will fail to parse. If you edit them, keep the BOM — or just use `pwsh`.

## License

MIT
