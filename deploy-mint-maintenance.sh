#!/usr/bin/env bash
# =======================================================================================#
# Script Name: deploy-mint-maintenance.sh                                                #
# Description: Automated deployment script for Linux Mint Maintenance Service & Timer    #
# Usage:       sudo ./deploy-mint-maintenance.sh                                         #
# =======================================================================================#

set -euo pipefail

# 1. Privileges check
if [ "$EUID" -ne 0 ]; then
    echo "ERROR: Deployment script must be run as root. Try: sudo $0" >&2
    exit 1
fi

# Resolve script directory so deployment works from any working path
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "====================================================================================="
echo " Starting Linux Mint Maintenance Deployment (Source: $SCRIPT_DIR)"
echo "====================================================================================="

REQUIRED_FILES=(
    "mint-maintenance.sh"
    "mint-maintenance.service"
    "mint-maintenance.timer"
)

# 2. Check for required files
MISSING=0
for FILE in "${REQUIRED_FILES[@]}"; do
    if [ ! -f "$FILE" ]; then
        echo "[ERROR] Required deployment file '$FILE' not found in $SCRIPT_DIR."
        MISSING=1
    fi
done

if [ "$MISSING" -eq 1 ]; then
    echo "Deployment aborted due to missing files."
    exit 1
fi

echo "All required deployment files located."

# 3. Pre-flight Bash syntax and shellcheck before overwriting /usr/local/bin
if ! { bash -n mint-maintenance.sh && shellcheck mint-maintenance.sh; }; then
    echo "[ERROR] Bash syntax or shellcheck failed for the script. Deployment aborted."
    exit 1
fi
echo "Bash syntax and shellcheck passed."

# 4. Copy executable script to /usr/local/bin
echo "Installing mint-maintenance.sh to /usr/local/bin/..."
cp mint-maintenance.sh /usr/local/bin/mint-maintenance.sh
chmod 755 /usr/local/bin/mint-maintenance.sh

# 5. Run dry-run simulation pre-check
echo "-------------------------------------------------------------------------------"
echo " Running dry-run verification check on /usr/local/bin/mint-maintenance.sh      "
echo "-------------------------------------------------------------------------------"
if /usr/local/bin/mint-maintenance.sh --dry-run; then
    echo "---------------------------------------------------------------------------"
    echo "[SUCCESS] Dry-run verification passed!"
    echo "---------------------------------------------------------------------------"
else
    echo "[ERROR] Dry-run verification failed. Aborting systemd service installation."
    exit 1
fi

# 6. Copy systemd unit files to /etc/systemd/system
echo "Installing systemd service and timer files to /etc/systemd/system/..."
cp mint-maintenance.service /etc/systemd/system/mint-maintenance.service
cp mint-maintenance.timer /etc/systemd/system/mint-maintenance.timer
chmod 644 /etc/systemd/system/mint-maintenance.service
chmod 644 /etc/systemd/system/mint-maintenance.timer

# 7. Reload systemd daemon & verify units
echo "Reloading systemd daemon..."
systemctl daemon-reload
systemd-analyze verify /etc/systemd/system/mint-maintenance.service /etc/systemd/system/mint-maintenance.timer || true

# 8. Enable and start timer
echo "Enabling and starting mint-maintenance.timer..."
systemctl enable --now mint-maintenance.timer

echo "====================================================================================="
echo " Deployment Finished Successfully!"
echo "====================================================================================="
echo "Timer Schedule Status:"
systemctl list-timers --all | grep mint-maintenance || true
echo ""
echo "Useful Commands:"
echo "  - Run dry-run preview:    sudo /usr/local/bin/mint-maintenance.sh --dry-run"
echo "  - Test manual execution:  sudo systemctl start mint-maintenance.service"
echo "  - Check schedule status:  sudo systemctl status mint-maintenance.timer"
echo "  - Inspect log journal:    sudo journalctl -u mint-maintenance.service -e --no-pager"
echo "  - View log file output:   sudo cat /var/log/mint-maintenance.log"
echo "====================================================================================="
