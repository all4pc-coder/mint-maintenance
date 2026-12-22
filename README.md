# Automated Linux Mint 22.3 System Maintenance (`systemd` + `bash`) [![ShellCheck Lint](https://github.com/all4pc-coder/mint-maintenance/actions/workflows/lint.yml/badge.svg)](https://github.com/all4pc-coder/mint-maintenance/actions/workflows/lint.yml)

A self-contained, production-hardened system maintenance and hygiene utility for Linux Mint 22.3. Designed to run unattended via weekly `systemd` timers or on demand from the command line, complete with a non-destructive `--dry-run` simulation mode, concurrency locking, and self-pruning logs.

---

## Features

- **Resilient Connectivity & Log Pruning:** Verifies network reachability using ICMP and raw DNS resolution (`getent hosts ubuntu.com`).
- **Full Package & Flatpak Updates:** Refreshes APT metadata, applies non-interactive `dist-upgrade` and Mint Update Manager policy rules (`mintupdate-cli`), updates Flatpak applications, and removes unused runtimes.
- **Deep Cache & Residual Cleanup:** Purges orphaned dependencies (`autoremove --purge`), clears obsolete `.deb` archives (`autoclean` / `clean`), and strips residual configuration files (`rc` status).
- **Multi-User Trash & Thumbnail Hygiene:** Empties Trash bins (including hidden dotfiles) and prunes thumbnail cache files older than 30 days across `root` and standard user accounts (`UID >= 1000`).
- **Journal & SSD Optimization:** Vacuums `systemd` journal logs (retaining up to 7 days / 150 MB) and executes `fstrim` across supported mounted volumes.
- **Strict Pre-Flight Linting:** `deploy-mint-maintenance.sh` verifies both Bash syntax (`bash -n`) and static analysis (`shellcheck`) before installing any script to `/usr/local/bin/`.
- **Safe Dry-Run Simulation (`--dry-run`):** Previews every maintenance step without modifying packages, caches, or log files.
- **Laptop & Concurrency Aware:** Uses `flock` process locking, waits gracefully on `dpkg` locks, skips scheduled runs when running on battery power (`ConditionACPower=true`), and checks whether a system reboot is required.
- **Self-Maintaining Logs:** Writes timestamped output to `/var/log/mint-maintenance.log` and `journald`, automatically prunes `/var/log/mint-maintenance.log` in-place once it exceeds 1,000 lines while preserving `0640` permissions.

---

## Repository Structure

```text
.
├── mint-maintenance.sh          # Core maintenance script (supports --dry-run and --help)
├── mint-maintenance.service     # Systemd oneshot service unit (AC-power guarded)
├── mint-maintenance.timer       # Systemd weekly timer (Sundays at 14:00, Persistent=true)
├── deploy_mint_maintenance.sh   # Automated syntax check, dry-run gate, and installer
└── README.md                    # Project documentation
```

---

## Installation & Deployment

Run the automated deployment script from anywhere on your system:

```bash
chmod +x deploy_mint_maintenance.sh
sudo ./deploy_mint_maintenance.sh
```

The installer automatically:

1. Verifies all required files exist in the repository directory.
2. Validates Bash syntax (`bash -n`) and shellchecks before copying.
3. Installs `mint-maintenance.sh` to `/usr/local/bin/` (`chmod 755`).
4. Executes a mandatory `--dry-run` pre-check before touching `systemd` units.
5. Installs `.service` and `.timer` units to `/etc/systemd/system/` (`chmod 644`), reloads `systemd`, and enables the weekly timer.

---

## Standalone CLI Usage

You can run the maintenance script directly from the terminal at any time:

```bash
# Simulate all maintenance actions without making changes
sudo /usr/local/bin/mint-maintenance.sh --dry-run

# Run full maintenance immediately
sudo /usr/local/bin/mint-maintenance.sh

# Display CLI options
sudo /usr/local/bin/mint-maintenance.sh --help
```

_(Optional: Uncomment the Timeshift block near the top of `mint-maintenance.sh` if you want an automatic system snapshot created before every maintenance run.)_

---

## Everyday `systemd` Management & Monitoring

### Check Timer Schedule

```bash
sudo systemctl list-timers | grep mint-maintenance
sudo systemctl status mint-maintenance.timer
```

### Trigger a Manual Run via `systemd`

```bash
sudo systemctl start mint-maintenance.service
```

### Inspect Logs (`journalctl` or Persistent Log)

```bash
# View systemd journal output
sudo journalctl -u mint-maintenance.service -e --no-pager

# View persistent maintenance log
sudo cat /var/log/mint-maintenance.log
```
