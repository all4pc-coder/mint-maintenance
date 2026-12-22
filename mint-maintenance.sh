#!/usr/bin/env bash
# ==============================================================================
# Linux Mint 22.3 Automated System Maintenance & Hygiene Script
# File: mint-maintenance.sh
# Purpose: Comprehensive package updates, Flatpak maintenance, trash purging,
#          thumbnail cache pruning, journal vacuuming, and SSD TRIM optimization.
# Safe for non-interactive execution via Systemd Timers or manual CLI.
# ==============================================================================

set -Eeuo pipefail
IFS=$'\n\t'

# ------------------------------------------------------------------------------
# Optional Timeshift Snapshot Integration
# ------------------------------------------------------------------------------
# Uncomment the block below to automatically create a system restore point
# prior to running upgrades and cleanups.
#
# if command -v timeshift >/dev/null 2>&1; then
#     echo "[INFO] Creating pre-maintenance Timeshift snapshot..."
#     timeshift --create --comments "Automated Pre-Maintenance Snapshot" --tags D || \
#         echo "[WARN] Timeshift snapshot creation skipped or failed. Continuing maintenance..."
# fi

DRY_RUN=0

# Terminal ANSI Color Codes
LIGHT_BLUE='\033[94m'
NC='\033[0m'

# ------------------------------------------------------------------------------
# 0. CLI Argument Parsing (--dry-run / -n / --help)
# ------------------------------------------------------------------------------
usage() {
    echo "Usage: sudo $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  -n, --dry-run    Simulate maintenance actions without making system changes."
    echo "  -h, --help       Display this help menu and exit."
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "ERROR: Unknown argument '$1'" >&2
            usage
            ;;
    esac
done

# ------------------------------------------------------------------------------
# 1. Environment & Non-Interactive Safety Setup
# ------------------------------------------------------------------------------
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
DPKG_OPTS=(
    -o DPkg::Lock::Timeout=60
    -o Dpkg::Options::="--force-confdef"
    -o Dpkg::Options::="--force-confold"
)

LOG_FILE="/var/log/mint-maintenance.log"
LOCK_FILE="/var/lock/mint-maintenance.lock"
MAX_LOG_LINES=1000
LOG_READY=0

# ------------------------------------------------------------------------------
# 2. Privilege Verification & Log Initialization (Before Trap Activation)
# ------------------------------------------------------------------------------
if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: This maintenance script must be executed as root (UID 0)." >&2
    exit 1
fi

if [[ "${DRY_RUN}" -eq 0 ]]; then
    mkdir -p "$(dirname "${LOG_FILE}")"
    touch "${LOG_FILE}"
    chmod 640 "${LOG_FILE}"
    LOG_READY=1
fi

# ------------------------------------------------------------------------------
# 3. Logging & Error Traps
# ------------------------------------------------------------------------------
log() {
    local level="$1"
    shift
    local msg="$*"
    local timestamp
    timestamp="$(date '+%Y-%m-%d %H:%M:%S')"

    if [[ "${DRY_RUN}" -eq 1 || "${LOG_READY}" -eq 0 ]]; then
        echo "[${timestamp}] $([[ "${DRY_RUN}" -eq 1 ]] && echo '[DRY-RUN] ')[${level}] ${msg}"
    else
        echo "[${timestamp}] [${level}] ${msg}" | tee -a "${LOG_FILE}"
    fi
}

# shellcheck disable=SC2317,SC2329
error_handler() {
    local exit_code="$?"
    local line_number="$1"
    local command="$2"
    log "ERROR" "Command '${command}' failed at line ${line_number} with exit code ${exit_code}."
    exit "${exit_code}"
}

trap 'error_handler ${LINENO} "$BASH_COMMAND"' ERR

# ------------------------------------------------------------------------------
# 4. Concurrency Locking & Initial Disk Space Snapshot
# ------------------------------------------------------------------------------
mkdir -p "$(dirname "${LOCK_FILE}")"
exec 200>"${LOCK_FILE}"
if ! flock -n 200; then
    log "WARN" "Another instance of mint-maintenance is currently running. Exiting cleanly."
    exit 0
fi

DISK_BEFORE="$(df -h / | awk 'NR==2 {print $4 " free of " $2 " (" $5 " used)"}')"

if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "INFO" "======================================================================"
    log "INFO" "STARTING DRY-RUN SIMULATION (NO PERMANENT CHANGES WILL BE MADE)"
    log "INFO" "Root Disk Before: ${DISK_BEFORE}"
    log "INFO" "======================================================================"
else
    log "INFO" "======================================================================"
    log "INFO" "Starting Linux Mint 22.3 System Maintenance Procedure"
    log "INFO" "Root Disk Before: ${DISK_BEFORE}"
    log "INFO" "======================================================================"
fi

# ------------------------------------------------------------------------------
# 5. Network Connectivity Verification
# ------------------------------------------------------------------------------
log "INFO" "Verifying Internet connectivity to update repositories..."
if ! ping -c 1 -W 5 1.1.1.1 >/dev/null 2>&1 && ! ping -c 1 -W 5 8.8.8.8 >/dev/null 2>&1 && ! getent hosts ubuntu.com >/dev/null 2>&1; then
    log "WARN" "Network connectivity check failed. Repository update might fail or be partial."
else
    log "INFO" "Network connection confirmed."
fi

# ------------------------------------------------------------------------------
# 6. APT Package Upgrades & Mint Policy Application
# ------------------------------------------------------------------------------
if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "INFO" "[SIMULATION] Refreshing APT package metadata (apt-get update)..."
    apt-get -o DPkg::Lock::Timeout=60 update -q >/dev/null 2>&1 || log "WARN" "APT update encountered warnings during simulation."

    log "INFO" "[SIMULATION] Simulating base system package upgrades (apt-get dist-upgrade -s)..."
    apt-get dist-upgrade -s "${DPKG_OPTS[@]}"

    if command -v mintupdate-cli >/dev/null 2>&1; then
        log "INFO" "[SIMULATION] Checking Mint native update policy via mintupdate-cli..."
        mintupdate-cli list 2>&1 || true
    fi
else
    log "INFO" "Refreshing APT package metadata..."
    apt-get -o DPkg::Lock::Timeout=60 update | tee -a "${LOG_FILE}"

    log "INFO" "Applying base system package upgrades..."
    apt-get dist-upgrade -y "${DPKG_OPTS[@]}" | tee -a "${LOG_FILE}"

    if command -v mintupdate-cli >/dev/null 2>&1; then
        log "INFO" "Applying Mint native Update Manager rules via mintupdate-cli..."
        mintupdate-cli upgrade -r -y 2>&1 | tee -a "${LOG_FILE}" || log "WARN" "mintupdate-cli completed with warnings."
    fi
fi

# ------------------------------------------------------------------------------
# 7. Flatpak Upgrades & Runtime Pruning
# ------------------------------------------------------------------------------
if command -v flatpak >/dev/null 2>&1; then
    if [[ "${DRY_RUN}" -eq 1 ]]; then
        log "INFO" "[SIMULATION] Checking available Flatpak updates..."
        flatpak remote-ls --updates 2>&1 || log "INFO" "No Flatpak updates pending or remote unreachable."

        log "INFO" "[SIMULATION] Checking unused Flatpak runtimes..."
        flatpak uninstall --unused < /dev/null >/dev/null 2>&1 || log "INFO" "No unused Flatpak runtimes found."
    else
        log "INFO" "Updating Flatpak applications and runtimes..."
        flatpak update -y | tee -a "${LOG_FILE}" || log "WARN" "Flatpak update encountered warnings."

        log "INFO" "Uninstalling unused Flatpak runtime dependencies..."
        flatpak uninstall --unused -y | tee -a "${LOG_FILE}" || log "WARN" "Flatpak prune encountered warnings."
    fi
fi

# ------------------------------------------------------------------------------
# 8. Package Cache & Residual Configuration Cleanup
# ------------------------------------------------------------------------------
if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "INFO" "[SIMULATION] Simulating autoremove of orphaned dependencies..."
    apt-get autoremove --purge -s "${DPKG_OPTS[@]}"

    log "INFO" "[SIMULATION] Checking obsolete cached package archives..."
    apt-get autoclean -s "${DPKG_OPTS[@]}"

    log "INFO" "[SIMULATION] Would clear downloaded .deb archives from cache (apt-get clean)."

    log "INFO" "[SIMULATION] Checking for residual configuration files ('rc' status)..."
    REMOVED_PKGS="$(dpkg -l | awk '/^rc/ { print $2 }')"
    if [[ -n "${REMOVED_PKGS}" ]]; then
        log "INFO" "[SIMULATION] Would purge residual configuration files for: ${REMOVED_PKGS}"
    else
        log "INFO" "[SIMULATION] No residual package configurations found."
    fi
else
    log "INFO" "Purging orphaned dependencies..."
    apt-get autoremove --purge -y "${DPKG_OPTS[@]}" | tee -a "${LOG_FILE}"

    log "INFO" "Pruning obsolete cached package archives..."
    apt-get autoclean -y "${DPKG_OPTS[@]}" | tee -a "${LOG_FILE}"

    log "INFO" "Clearing downloaded .deb archives from cache..."
    apt-get clean | tee -a "${LOG_FILE}"

    log "INFO" "Checking for residual configuration files ('rc' status)..."
    REMOVED_PKGS="$(dpkg -l | awk '/^rc/ { print $2 }')"
    if [[ -n "${REMOVED_PKGS}" ]]; then
        log "INFO" "Purging residual configuration files for: ${REMOVED_PKGS}"
        printf '%s\n' "${REMOVED_PKGS}" | xargs -r -d '\n' dpkg --purge 2>&1 | tee -a "${LOG_FILE}"
    else
        log "INFO" "No residual package configurations found."
    fi
fi

# ------------------------------------------------------------------------------
# 9. Multi-User Trash Purging (Dotfile-Safe) & Thumbnail Cache Pruning
# ------------------------------------------------------------------------------
log "INFO" "Evaluating Trash bins and thumbnail caches across system user accounts..."
ROOT_TRASH="/root/.local/share/Trash"
if [[ -d "${ROOT_TRASH}" ]]; then
    ROOT_TRASH_COUNT="$(find "${ROOT_TRASH}" -mindepth 2 -type f 2>/dev/null | wc -l || echo 0)"
    if [[ "${DRY_RUN}" -eq 1 ]]; then
        log "INFO" "[SIMULATION] Would empty root user trash (${ROOT_TRASH_COUNT} files)."
    else
        find "${ROOT_TRASH}/files" "${ROOT_TRASH}/info" "${ROOT_TRASH}/expunged" -mindepth 1 -delete 2>/dev/null || true
        log "INFO" "Emptied root user trash (${ROOT_TRASH_COUNT} files)."
    fi
fi
while IFS=: read -r username _ uid _ _ homedir _; do
if [[ "${uid}" -ge 1000 && "${uid}" -lt 60000 && -d "${homedir}" ]]; then
    user_trash="${homedir}/.local/share/Trash"
    if [[ -d "${user_trash}" ]]; then
        U_TRASH_COUNT="$(find "${user_trash}" -mindepth 2 -type f 2>/dev/null | wc -l || echo 0)"
        if [[ "${DRY_RUN}" -eq 1 ]]; then
            log "INFO" "[SIMULATION] Would empty trash for user '${username}' (${U_TRASH_COUNT} files)."
        else
            find "${user_trash}/files" "${user_trash}/info" "${user_trash}/expunged" -mindepth 1 -delete 2>/dev/null || true
            log "INFO" "Emptied trash for user '${username}' (${U_TRASH_COUNT} files)."
        fi
    fi
user_thumbnails="${homedir}/.cache/thumbnails"
    if [[ -d "${user_thumbnails}" ]]; then
        THUMB_COUNT="$(find "${user_thumbnails}" -type f \( -mtime +30 -o -atime +30 \) 2>/dev/null | wc -l || echo 0)"
        if [[ "${DRY_RUN}" -eq 1 ]]; then
            log "INFO" "[SIMULATION] Would prune ${THUMB_COUNT} thumbnail files (>30 days) for user '${username}'.  "
        else
            find "${user_thumbnails}" -type f \( -mtime +30 -o -atime +30 \) -delete 2>/dev/null || true
            log "INFO" "Pruned ${THUMB_COUNT} thumbnail files (>30 days) for user '${username}'."
        fi
    fi
fi
done < /etc/passwd

#------------------------------------------------------------------------------
# 10. Systemd Journal Vacuuming
#------------------------------------------------------------------------------

if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "INFO" "[SIMULATION] Would vacuum systemd journal logs (retaining 7 days, max 150MB)."
else
    log "INFO" "Vacuuming systemd journal logs (retaining 7 days, max 150MB)..."
    journalctl --vacuum-time=7d --vacuum-size=150M 2>&1 | tee -a "${LOG_FILE}"
fi

#------------------------------------------------------------------------------
# 11. Solid State Drive TRIM Optimization
#------------------------------------------------------------------------------

if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "INFO" "[SIMULATION] Simulating TRIM on mounted storage volumes (fstrim --dry-run -av)..."
    fstrim --dry-run -av 2>&1 || log "INFO" "fstrim dry-run completed or skipped."
else
    log "INFO" "Executing TRIM on all supported mounted storage volumes..."
    fstrim -av 2>&1 | tee -a "${LOG_FILE}" || log "WARN" "fstrim returned non-zero (non-SSD or unsupported partition)."
fi


#------------------------------------------------------------------------------
# 12. Health Checks, Disk Space Summary & Log Truncation
#------------------------------------------------------------------------------

FAILED_UNITS="$(systemctl --failed --no-legend --plain | awk '{print $1}' || true)"
if [[ -n "${FAILED_UNITS}" ]]; then
    log "WARN" "Failed systemd units detected: ${FAILED_UNITS}"
else
    log "INFO" "Systemd unit health check passed (0 failed units)."
fi
if [[ -f "/var/run/reboot-required" ]]; then
    log "WARN" "======================================================================"
    log "WARN" "ATTENTION: A system reboot is required to apply updates."
        if [[ -f "/var/run/reboot-required.pkgs" ]]; then
            log "WARN" "Packages triggering reboot:"
            while IFS= read -r pkg; do
            log "WARN" "  - ${pkg}"
            done < /var/run/reboot-required.pkgs
        fi
    log "WARN" "======================================================================"
else
    log "INFO" "No system reboot is currently required."
fi
DISK_AFTER="$(df -h / | awk 'NR==2 {print $4 " free of " $2 " (" $5 " used)"}')"
if [[ "${DRY_RUN}" -eq 0 && -f "${LOG_FILE}" ]]; then
    TOTAL_LINES="$(wc -l < "${LOG_FILE}" 2>/dev/null || echo 0)"
        if [[ "${TOTAL_LINES}" -gt "${MAX_LOG_LINES}" ]]; then
            TRUNCATED_LINES=$((TOTAL_LINES - MAX_LOG_LINES))
log "INFO" "[LOG_TRUNCATION] Log file ${LOG_FILE} (${TOTAL_LINES} lines) exceeds ${MAX_LOG_LINES} line threshold. Pruning ${TRUNCATED_LINES} oldest lines."
            TMP_LOG="$(mktemp)"
                if tail -n "${MAX_LOG_LINES}" "${LOG_FILE}" > "${TMP_LOG}" && [ -s "${TMP_LOG}" ]; then
                    cp "${TMP_LOG}" "${LOG_FILE}"
                fi
            rm -f "${TMP_LOG}"
            chmod 640 "${LOG_FILE}"
        fi
fi
if [[ "${DRY_RUN}" -eq 1 ]]; then
log "INFO" "======================================================================"
log "INFO" "DRY-RUN SIMULATION COMPLETED SUCCESSFULLY (NO CHANGES WERE MADE)"
log "INFO" "======================================================================"
else
log "INFO" "Root Disk After:  ${DISK_AFTER}"
log "INFO" "Linux Mint system maintenance procedure completed successfully."
log "INFO" "======================================================================"
echo -e "${LIGHT_BLUE}###################################################################################################${NC}" | tee -a "${LOG_FILE}"
fi
exit 0
