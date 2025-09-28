Cron setup (Linux/Unix)
=======================

This guide shows how to run the Slack server health alert script on a schedule using cron.

Prerequisites
- Ensure the repo path is correct and readable by the cron user.
- Ensure `bash`, `curl`, `awk`, `sed`, `df`, and `free` (Linux) are in the PATH for the cron context.
- Place your environment in a `.env` file at the repo root or provide a system-wide env file and modify the wrapper accordingly.

Recommended: use the `.env`-loading wrapper
- Wrapper: `scripts/server_health_alert.sh.env`
- It sources `.env` if present (repo root or `scripts/`) before invoking the main script.

Install crontab entry
1) Determine full path to the repo and script, e.g. `/opt/ServerStatus`.
2) Edit the crontab for the desired user:

```
crontab -e
```

3) Add one of the schedules below (examples):

- Every 5 minutes:
```
*/5 * * * * /bin/bash /opt/ServerStatus/scripts/server_health_alert.sh.env >>/var/log/server_health_alert.log 2>&1
```

- Every 10 minutes, with custom environment:
```
*/10 * * * * SLACK_WEBHOOK_URL="https://hooks.slack.com/services/XXX/YYY/ZZZ" DISK_PATHS="/,/var" /bin/bash /opt/ServerStatus/scripts/server_health_alert.sh.env >>/var/log/server_health_alert.log 2>&1
```

Notes
- Prefer the wrapper (`.env`) approach to keep secrets out of crontab.
- Use absolute paths in cron, as cron has a minimal environment.
- Create the log file directory first: `sudo mkdir -p /var/log && sudo touch /var/log/server_health_alert.log && sudo chown $(whoami) /var/log/server_health_alert.log` (or adjust permissions).

Troubleshooting
- Command not found: make sure `/bin/bash` is correct and that required tools exist in cron's PATH.
- No Slack messages: verify `SLACK_WEBHOOK_URL` is set and reachable from the server; test by running the wrapper manually.
- Permissions: ensure the crontab user can read the repo and `.env`, and can write to `/tmp` for the state file.
- Rate limiting: the script writes `/tmp/server_health_alert/<hostname>.state`; delete this file to reset cooldown.

