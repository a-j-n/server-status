# ServerStatus

Lightweight server health alerts to Slack using a Bash script.

Monitors CPU, RAM and disk usage for specified mount points. Sends a Slack message when thresholds are exceeded, with simple rate limiting to avoid noise.

## Contents
- `scripts/server_health_alert.sh` – main script
- `scripts/server_health_alert.sh.env` – wrapper that loads `.env` then calls the script
- `docs/systemd.md` – systemd timer/service example
- `docs/cron.md` – cron schedule example

## Requirements
- Bash (tested with bash 4+)
- `curl`, `awk`, `sed`, `df`, `free` (on Linux) available in PATH

## Quick Start
1) Configure environment variables (either `.env` in repo root, or system-wide):

Create `.env` in the repository root:

```
SLACK_WEBHOOK_URL="https://hooks.slack.com/services/XXX/YYY/ZZZ"

# Optional overrides (defaults shown)
CPU_THRESHOLD=85
RAM_THRESHOLD=90
DISK_THRESHOLD=90
DISK_PATHS="/"           # Comma-separated list, e.g. "/,/var,/data"
SLACK_MENTION=''          # e.g. '<!here>' or '<@U123456>'
ALERT_COOLDOWN_MIN=30     # Minimum minutes between alerts of equal/lower severity
```

2) Test locally:

```
bash scripts/server_health_alert.sh.env
```

If thresholds are exceeded, a message posts to Slack. Otherwise, the script is silent.

## Install
- Make the installer executable and run it (sudo recommended for `/usr/local/bin`):

```
chmod +x scripts/install.sh
sudo ./scripts/install.sh
```

This installs the wrapper as `/usr/local/bin/server-health-alert`. Adjust target with `--bin-dir`.

On macOS (no `free` command by default):

```
sudo ./scripts/install.sh --no-free-check
```

To install systemd service + timer (Linux):

```
sudo ./scripts/install.sh --with-systemd
```

This drops unit files under `/etc/systemd/system/` and enables `server-health-alert.timer`.

Then you can schedule or run `server-health-alert` directly.

## Scheduling Options

Pick one of the following to run the script periodically.

- systemd timer (recommended on Linux servers): see `docs/systemd.md` for unit and timer files and enable with `systemctl`.
- cron: add an entry to run every 5 minutes, for example:

```
*/5 * * * * /bin/bash /path/to/ServerStatus/scripts/server_health_alert.sh.env
```

## How It Works
- Samples CPU and RAM usage from common Linux tools.
- Checks disk usage for each path in `DISK_PATHS`.
- If any metric exceeds its threshold, builds a Slack payload and posts to `SLACK_WEBHOOK_URL`.
- Stores a small state file in `/tmp/server_health_alert/<hostname>.state` to rate‑limit alerts using `ALERT_COOLDOWN_MIN`.

## Environment Variables
- `SLACK_WEBHOOK_URL` (required): Slack incoming webhook URL.
- `CPU_THRESHOLD` (int, default 85): percentage.
- `RAM_THRESHOLD` (int, default 90): percentage.
- `DISK_THRESHOLD` (int, default 90): percentage.
- `DISK_PATHS` (string, default `/`): comma-separated paths to check.
- `SLACK_MENTION` (string, optional): prepend to the message (e.g., `<!here>`).
- `ALERT_COOLDOWN_MIN` (int, default 30): minutes between alerts unless severity increases.

## Notes
- The script is conservative: if tools like `free` are unavailable, it skips that metric.
- Works best on Linux. On macOS, `free` may be missing; install equivalents or adapt the script.

## License
Add your preferred license here.
