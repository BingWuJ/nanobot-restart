---
name: nanobot-restart
description: >
  Restart the local nanobot gateway service on Windows with a verified stop-then-start cycle.
  Use when the user says "重启 nanobot", "restart nanobot", "nanobot 重启", "nanobot 挂了",
  "nanobot 卡住", "nanobot 没反应", "nanobot 没回应", "nanobot 不响应", "nanobot 起不来",
  "nanobot 报错", "nanobot 出错", "nanobot 连不上", "nanobot 异常", "nanobot 有问题",
  "bot 没反应", "bot 卡了", "重启 gateway", "gateway down", "gateway unresponsive",
  "reload nanobot config", "刷新配置", "更新配置", "配置生效", "重新加载配置",
  "看看 nanobot 在不在", "是不是挂了", or asks to fix/restart the nanobot gateway that is
  unresponsive, hung, or needs a config reload. Performs a safe stop-then-start cycle with health
  verification. Do NOT use for a cold start when no gateway is running — in that case just run the
  start script directly.
---

# Nanobot Restart

Restart the local nanobot gateway with a verified stop-then-start cycle, or diagnose whether a restart is needed.

The gateway runs as a long-lived local HTTP service on `http://127.0.0.1:18790`. `nanobot.exe` is a UV trampoline whose real worker is a `python.exe` child process, so stopping must catch both. The bundled start script `start-nanobot.ps1` is idempotent (only launches when no gateway process is found), therefore a correct restart **must stop the old processes first**, then start.

## Paths (resolved from environment, not hardcoded)

| Item | Path |
|------|------|
| Nanobot home | `$env:USERPROFILE\.nanobot\` |
| Start script | `$env:USERPROFILE\.nanobot\start-nanobot.ps1` |
| Config | `$env:USERPROFILE\.nanobot\config.json` |
| Stderr log | `$env:USERPROFILE\.nanobot\logs\gateway.stderr.log` |
| Health endpoint | `http://127.0.0.1:18790/health` |

All commands use **PowerShell** (user path contains spaces and parentheses; CMD/Git-Bash are unreliable).

## Quick Path: just call the bundled script

The entire restart cycle is encapsulated in a single script. Prefer calling it over transcribing individual steps:

```powershell
& "$env:USERPROFILE\.agents\skills\nanobot-restart\scripts\Restart-NanobotGateway.ps1"
```

The script handles: detect -> stop -> verify-stop -> start -> verify-start (with retry). It prints tagged output (`[Detect]`, `[Stop]`, `[Start]`, `[Verify]`, `[Result]`) so you can relay progress to the user. Exit code 0 = success, 1 = failure.

## Diagnostic mode (when user is unsure if restart is needed)

If the user says something like "看看是不是挂了" / "nanobot 好像卡住了" / "没反应" (uncertain, not a clear restart request), run in detect-only mode first:

```powershell
& "$env:USERPROFILE\.agents\skills\nanobot-restart\scripts\Restart-NanobotGateway.ps1" -DetectOnly
```

This checks process state + health endpoint and prints a diagnosis without stopping anything. Based on the result, decide whether a full restart is needed.

## What the script does (reference)

### Step 1 — Detect

Matches processes where name is `nanobot.exe` OR `python.exe`, and the command line contains both `gateway` and `config.json`. This filter avoids killing unrelated Python processes.

### Step 2 — Stop (with verification)

Stops all matched processes via `Stop-Process -Force`, then re-scans to confirm they are gone. If any survive (rare, e.g. protected process), falls back to `taskkill /F /T /PID` as a stronger measure. Aborts with exit code 1 if processes refuse to die, because starting a new gateway on an occupied port would fail.

Killing only `nanobot.exe` (the trampoline parent) is not enough because its `python.exe` children may survive as orphans, keeping port `18790` open and blocking the new instance.

### Step 3 — Start

Runs `$env:USERPROFILE\.nanobot\start-nanobot.ps1`. This script uses `Start-Process` internally (async), so it does not return a meaningful exit code — success is determined by Step 4 verification.

### Step 4 — Verify (with retry)

Waits for the new process to bind the port, then checks both process presence and the health endpoint. If the first health check fails, retries once after 5 seconds (slow-start tolerance). On final failure, prints the last 15 lines of the stderr log for diagnosis.

## After completion: report to the user

Tell the user clearly:

- **Success**: "nanobot gateway 已重启成功。新进程 PID: xxx, xxx。健康检查: 200 OK。"
- **Failure**: "重启失败。原因: [last error]。已输出 stderr 日志末尾供排查。"
- **Diagnostic (no restart)**: "Gateway 正在运行且健康，无需重启。如果 Telegram bot 仍然无响应，建议检查 bot token 或网络。"

## Troubleshooting

If the script fails, check these in order:

1. **Port 18790 occupied by a non-nanobot process**: `Get-NetTCPConnection -LocalPort 18790 | Select-Object OwningProcess` — if the owner is not nanobot/python, the user needs to free it manually.
2. **config.json syntax error**: `Get-Content "$env:USERPROFILE\.nanobot\config.json" -Raw | ConvertFrom-Json` — if this throws, the config is malformed.
3. **Missing API key env vars**: `Get-ItemProperty 'HKCU:\Environment' | Select-Object NANOBOT_TELEGRAM_TOKEN, ZHIPU_API_KEY` (checks existence only; values are read by the start script).
4. **PowerShell execution policy**: if the start script is blocked, use `powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.nanobot\start-nanobot.ps1"`.
5. **Zombie parent process**: if Step 1 finds `nanobot.exe` but no `python.exe` children, the gateway is effectively dead (trampoline alive, worker gone). The script will detect and handle this as a normal restart.

## Notes

- The start script is idempotent and will skip launching if it sees a `nanobot.exe` gateway process, so stopping first is not optional — it is required for a restart to actually happen.
- Match on command line (`gateway` + `config.json`), not just process name. Bare `python.exe` without those command-line tokens is a different process and must not be killed.
- For a cold start (no gateway running at all), just run the start script directly — no need for the full restart cycle.
