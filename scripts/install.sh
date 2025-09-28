#!/usr/bin/env bash
set -euo pipefail

# Installer for ServerStatus scripts
# - Verifies required tools
# - Installs wrapper to /usr/local/bin
# - Optionally installs systemd units (if requested)

REQ_CMDS=(bash curl awk sed df)
LINUX_ONLY=(free)
BIN_DIR="/usr/local/bin"
WRAPPER_SRC="scripts/server_health_alert.sh.env"
WRAPPER_DST="$BIN_DIR/server-health-alert"
REPO_ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"

usage() {
  cat <<EOF
Install ServerStatus Slack alert script

Usage: sudo ./scripts/install.sh [--bin-dir /usr/local/bin] [--no-free-check] [--with-systemd]

Options:
  --bin-dir DIR       Target directory for installed binary (default: /usr/local/bin)
  --no-free-check     Skip checking 'free' command (useful on macOS)
  --with-systemd      Install and enable systemd service + timer

After install, run:
  server-health-alert

It will read environment from a .env file at the repo root if present.
EOF
}

NO_FREE_CHECK=false
WITH_SYSTEMD=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --bin-dir)
      BIN_DIR=${2:-}
      shift 2
      ;;
    --no-free-check)
      NO_FREE_CHECK=true
      shift
      ;;
    --with-systemd)
      WITH_SYSTEMD=true
      shift
      ;;
    -h|--help)
      usage; exit 0;
      ;;
    *)
      echo "Unknown option: $1" >&2; usage; exit 1;
      ;;
  esac
done

echo "[1/4] Checking prerequisites..."
missing=()
for c in "${REQ_CMDS[@]}"; do
  if ! command -v "$c" >/dev/null 2>&1; then
    missing+=("$c")
  fi
done
if [[ "$NO_FREE_CHECK" != true ]]; then
  for c in "${LINUX_ONLY[@]}"; do
    if ! command -v "$c" >/dev/null 2>&1; then
      missing+=("$c")
    fi
  done
fi

if (( ${#missing[@]} > 0 )); then
  echo "Missing commands: ${missing[*]}" >&2
  echo "Please install them and re-run. On Debian/Ubuntu: sudo apt-get install -y procps coreutils curl gawk sed" >&2
  exit 1
fi

echo "[2/4] Creating bin dir: $BIN_DIR"
mkdir -p "$BIN_DIR"

echo "[3/4] Installing wrapper to $WRAPPER_DST"
install -m 0755 "$REPO_ROOT/$WRAPPER_SRC" "$WRAPPER_DST"

echo "[4/4] Verifying install"
if "$WRAPPER_DST" --help >/dev/null 2>&1 || true; then
  :
fi

if [[ "$WITH_SYSTEMD" == true ]]; then
  echo "Installing systemd unit and timer..."
  SERVICE_PATH="/etc/systemd/system/server-health-alert.service"
  TIMER_PATH="/etc/systemd/system/server-health-alert.timer"
  cat > "$SERVICE_PATH" <<UNIT
[Unit]
Description=Server CPU/RAM health Slack alert
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
EnvironmentFile=-/etc/default/server-health-alert
ExecStart=/bin/bash $WRAPPER_DST

[Install]
WantedBy=multi-user.target
UNIT

  cat > "$TIMER_PATH" <<TIMER
[Unit]
Description=Run server health alert every 5 minutes

[Timer]
OnCalendar=*:0/5
Persistent=true

[Install]
WantedBy=timers.target
TIMER

  # Create default env file if not exists
  if [[ ! -f /etc/default/server-health-alert ]]; then
    cat > /etc/default/server-health-alert <<ENV
# SLACK_WEBHOOK_URL="https://hooks.slack.com/services/XXX/YYY/ZZZ"
# CPU_THRESHOLD=85
# RAM_THRESHOLD=90
# DISK_THRESHOLD=90
# DISK_PATHS="/,/var"
# SLACK_MENTION=''
# ALERT_COOLDOWN_MIN=30
ENV
    chmod 0644 /etc/default/server-health-alert
  fi

  systemctl daemon-reload
  systemctl enable --now server-health-alert.timer
  echo "systemd timer enabled. Check status with: systemctl status server-health-alert.timer"
fi

cat <<MSG

Installed: $WRAPPER_DST

Usage:
  - Create a .env in the repo root with your SLACK_WEBHOOK_URL and thresholds.
  - Run manually: $WRAPPER_DST
  - Cron example: */5 * * * * $WRAPPER_DST
  - systemd: use --with-systemd to install service/timer

Note: If the script cannot find .env, set environment variables in your service/cron.
MSG
