Systemd timer setup (Linux)
=================================

These unit files run the alert script on a schedule using the installed wrapper binary.

Tip: You can have the installer do this automatically:

  sudo ./scripts/install.sh --with-systemd

Manual setup
1) Unit file: /etc/systemd/system/server-health-alert.service

--------------------------------
[Unit]
Description=Server CPU/RAM health Slack alert
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
EnvironmentFile=-/etc/default/server-health-alert
ExecStart=/bin/bash /usr/local/bin/server-health-alert

[Install]
WantedBy=multi-user.target
--------------------------------

2) Timer file: /etc/systemd/system/server-health-alert.timer

--------------------------------
[Unit]
Description=Run server health alert every 5 minutes

[Timer]
OnCalendar=*:0/5
Persistent=true

[Install]
WantedBy=timers.target
--------------------------------

3) Environment file (webhook and thresholds): /etc/default/server-health-alert

--------------------------------
# SLACK_WEBHOOK_URL="https://hooks.slack.com/services/XXX/YYY/ZZZ"
# CPU_THRESHOLD=85
# RAM_THRESHOLD=90
# DISK_THRESHOLD=90
# DISK_PATHS="/,/var"
# SLACK_MENTION=''
# ALERT_COOLDOWN_MIN=30
--------------------------------

4) Enable and start

sudo systemctl daemon-reload
sudo systemctl enable --now server-health-alert.timer

Check status/logs

sudo systemctl status server-health-alert.timer
sudo journalctl -u server-health-alert.service --since "1 hour ago"
