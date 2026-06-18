<p align="center">
  <strong>Nanobot Restart Skill</strong>
</p>

<p align="center">
  <em>Safe, verified restart of the local nanobot gateway for AI agents.<br/>
  Detect → Stop → Verify-stop → Start → Verify-start — one command, zero guesswork.</em>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-Windows%20Only-0078D4?logo=windows11" alt="Windows Only" />
  <img src="https://img.shields.io/badge/type-Agent%20Skill-8B5CF6" alt="Agent Skill" />
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT License" />
</p>

---

## Quick Start

### For AI Agents

Install the skill by cloning it into your shared skills directory:

```bash
git clone https://github.com/BingWuJ/nanobot-restart.git ~/.agents/skills/nanobot-restart
```

If you use Claude Code, create a Junction so the skill is visible there too:

```powershell
New-Item -ItemType Junction `
  -Path "$HOME\.claude\skills\nanobot-restart" `
  -Target "$HOME\.agents\skills\nanobot-restart" -Force
```

After installation, your agent understands requests like:

```
重启 nanobot                              # Full restart
nanobot 卡住了，帮我看看是不是挂了          # Diagnostic mode (detect only)
我刚改了 config.json，帮我重新加载配置      # Restart to reload config
```

### For Humans

Run the restart script directly (Windows PowerShell 5.1+ required):

```powershell
& "$env:USERPROFILE\.agents\skills\nanobot-restart\scripts\Restart-NanobotGateway.ps1"
```

---

## What is this?

**Nanobot Restart Skill** is a reliability tool that restarts the local nanobot gateway
with a verified stop-then-start cycle. The gateway runs as a long-lived local HTTP service
on `http://127.0.0.1:18790`; `nanobot.exe` is a UV trampoline whose real worker is a
`python.exe` child process, so stopping must catch **both**. The bundled `start-nanobot.ps1`
script is idempotent (it only launches when no gateway process is found), so a correct
restart **must stop the old processes first**, then start.

It is designed primarily as an **AI Agent Skill** (for Pi, Claude Code, and similar agents),
but the underlying PowerShell script works standalone for human users too.

Key design decisions:

- **Stop-before-start, always** — The start script is idempotent and skips launching if it
  sees an existing gateway process, so the restart only happens if the old processes are
  stopped first.
- **Match on command line, not process name** — Only `nanobot.exe` / `python.exe` whose
  command line contains both `gateway` and `config.json` are touched; unrelated Python
  processes are never killed.
- **Health-verified completion** — Success is only reported when the health endpoint returns
  `200 OK`; on failure the last 15 lines of the stderr log are printed for diagnosis.
- **Optional diagnostic mode** — When the user is unsure whether a restart is needed, the
  script can detect-only and report without stopping anything.

---

## Usage

### Full restart (default)

```powershell
& "$env:USERPROFILE\.agents\skills\nanobot-restart\scripts\Restart-NanobotGateway.ps1"
```

Runs the complete cycle: detect → stop → verify-stop → start → verify-start (with retry).
Exit code `0` = success, `1` = failure.

### Diagnostic mode (detect only)

```powershell
& "$env:USERPROFILE\.agents\skills\nanobot-restart\scripts\Restart-NanobotGateway.ps1" -DetectOnly
```

Checks process state and the health endpoint, then prints a diagnosis without stopping
anything. Use this when the user says things like "看看是不是挂了" / "好像卡住了" / "没反应".

### Parameters

| Parameter | Default | Description |
|:---|:---|:---|
| `-DetectOnly` | *(switch)* | Report process + health state, then exit without restarting. |
| `-HealthTimeout` | `5` | Seconds to wait for each health-endpoint HTTP call. |
| `-StartWaitSeconds` | `4` | Seconds to wait for the new process to bind port `18790` before verifying. |

### Output tags

The script prints tagged progress lines so an agent can relay them to the user:

`[Detect]` · `[Stop]` · `[Start]` · `[Verify]` · `[Diagnosis]` · `[Result]`

---

## Directory Structure

```
nanobot-restart/
├── SKILL.md                                 # Skill definition (read by agents)
├── README.md                                # This file
├── LICENSE                                  # MIT
├── scripts/
│   └── Restart-NanobotGateway.ps1           # Core restart cycle script
└── evals/
    └── evals.json                           # Evaluation test cases
```

---

## Requirements

- Windows 10/11
- PowerShell 5.1+ (the user path contains spaces and parentheses; CMD/Git-Bash are unreliable)
- A working nanobot gateway installation at `$env:USERPROFILE\.nanobot\`
  (including the bundled `start-nanobot.ps1` start script)

---

## License

[MIT](./LICENSE) © [BingWuJ](https://github.com/BingWuJ)
