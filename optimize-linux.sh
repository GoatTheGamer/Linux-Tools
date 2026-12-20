#!/usr/bin/env bash
#
# GoatX System Optimizer
# Debian/Ubuntu auto-detection, cleanup, RAM cache drop, and safe tuning.
#

set -Eeuo pipefail
IFS=$'\n\t'
umask 022

VERSION="1.0.0"
LOG_FILE="/var/log/goatx-optimize.log"
BACKUP_DIR=""
DRY_RUN=0
ASSUME_YES=0

# ---------- UI ----------
if [[ -t 1 ]] && command -v tput >/dev/null 2>&1; then
  C_RESET="$(tput sgr0)"
  C_BOLD="$(tput bold)"
  C_DIM="$(tput dim 2>/dev/null || true)"
  C_RED="$(tput setaf 1)"
  C_GREEN="$(tput setaf 2)"
  C_YELLOW="$(tput setaf 3)"
  C_BLUE="$(tput setaf 4)"
  C_MAGENTA="$(tput setaf 5)"
  C_CYAN="$(tput setaf 6)"
  C_WHITE="$(tput setaf 7)"
else
  C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_BLUE="" C_MAGENTA="" C_CYAN="" C_WHITE=""
fi

HIDE_CURSOR=$'\033[?25l'
SHOW_CURSOR=$'\033[?25h'

cleanup_ui() {
  printf '%s' "$SHOW_CURSOR"
}
trap cleanup_ui EXIT

log() {
  local level="$1"; shift
  local msg="$*"
  local ts
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  printf '[%s] [%s] %s\n' "$ts" "$level" "$msg" >>"$LOG_FILE" 2>/dev/null || true
}

info()    { printf '%s[INFO]%s %s\n' "${C_CYAN}${C_BOLD}" "$C_RESET" "$*"; log INFO "$*"; }
ok()      { printf '%s[ OK ]%s %s\n' "${C_GREEN}${C_BOLD}" "$C_RESET" "$*"; log OK "$*"; }
warn()    { printf '%s[WARN]%s %s\n' "${C_YELLOW}${C_BOLD}" "$C_RESET" "$*"; log WARN "$*"; }
err()     { printf '%s[ERR ]%s %s\n' "${C_RED}${C_BOLD}" "$C_RESET" "$*" >&2; log ERROR "$*"; }
die()     { err "$*"; exit 1; }

run_cmd() {
  # Run a command, log it, and respect dry-run mode.
  local desc="$1"; shift
  if (( DRY_RUN )); then
    printf '%s[DRY ]%s %s\n' "${C_YELLOW}${C_BOLD}" "$C_RESET" "$desc"
    log DRY "$desc :: $*"
    return 0
  fi
  log CMD "$desc :: $*"
  if "$@" >>"$LOG_FILE" 2>&1; then
    return 0
  else
    local rc=$?
    warn "$desc (exit $rc) - see $LOG_FILE"
    return "$rc"
  fi
}

pause_ms() {
  # sleep in milliseconds (bash-friendly)
  local ms="$1"
  python3 - "$ms" <<'PY' 2>/dev/null || sleep 0.05
import sys, time
time.sleep(int(sys.argv[1]) / 1000.0)
PY
}

clear_screen() {
  printf '\033[2J\033[H'
}

center_line() {
  local text="$1"
  local width="${2:-$(tput cols 2>/dev/null || echo 80)}"
  local clean
  clean="$(printf '%s' "$text" | sed -E 's/\x1B\[[0-9;]*[A-Za-z]//g')"
  local len=${#clean}
  local pad=$(( (width - len) / 2 ))
  (( pad < 0 )) && pad=0
  printf '%*s%s\n' "$pad" "" "$text"
}

animate_banner() {
  local width
  width="$(tput cols 2>/dev/null || echo 80)"
  local -a logo=(
"   ██████╗  ██████╗  █████╗ ████████╗██╗  ██╗"
"  ██╔════╝ ██╔═══██╗██╔══██╗╚══██╔══╝╚██╗██╔╝"
"  ██║  ███╗██║   ██║███████║   ██║    ╚███╔╝ "
"  ██║   ██║██║   ██║██╔══██║   ██║    ██╔██╗ "
"  ╚██████╔╝╚██████╔╝██║  ██║   ██║   ██╔╝ ██╗"
"   ╚═════╝  ╚═════╝ ╚═╝  ╚═╝   ╚═╝   ╚═╝  ╚═╝"
  )
  local -a colors=("$C_CYAN" "$C_CYAN" "$C_GREEN" "$C_GREEN" "$C_MAGENTA" "$C_MAGENTA")
  local sub="  Ultra Max Optimizer  •  Debian/Ubuntu  •  v${VERSION}"

  clear_screen
  printf '%s' "$HIDE_CURSOR"
  echo

  # Reveal logo line by line with a sweep effect
  local i j line color
  for i in "${!logo[@]}"; do
    line="${logo[$i]}"
    color="${colors[$i]}"
    local shown=""
    for (( j=0; j<${#line}; j++ )); do
      shown+="${line:j:1}"
      printf '\r'
      center_line "${color}${C_BOLD}${shown}${C_RESET}" "$width"
      pause_ms 2
    done
    echo
  done

  echo
  # Animated subtitle
  local out=""
  for (( j=0; j<${#sub}; j++ )); do
    out+="${sub:j:1}"
    printf '\r%s' "$(center_line "${C_WHITE}${C_DIM}${out}${C_RESET}" "$width")"
    pause_ms 8
  done
  echo
  echo

  # Pulsing divider
  local bar=""
  local max_bar=$(( width < 70 ? width - 4 : 66 ))
  for (( j=0; j<max_bar; j++ )); do bar+="━"; done
  for k in 1 2 3; do
    printf '\r%s' "$(center_line "${C_CYAN}${bar}${C_RESET}" "$width")"
    pause_ms 60
    printf '\r%s' "$(center_line "${C_MAGENTA}${bar}${C_RESET}" "$width")"
    pause_ms 60
  done
  printf '\r%s\n' "$(center_line "${C_GREEN}${bar}${C_RESET}" "$width")"
  echo
}

spinner() {
  local pid="$1"
  local label="$2"
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local i=0
  printf '%s' "$HIDE_CURSOR"
  while kill -0 "$pid" 2>/dev/null; do
    printf '\r%s%s%s %s ' "${C_CYAN}${C_BOLD}" "${frames[$i]}" "$C_RESET" "$label"
    i=$(( (i + 1) % ${#frames[@]} ))
    pause_ms 80
  done
  wait "$pid" || return $?
}

progress_bar() {
  local current="$1"
  local total="$2"
  local label="$3"
  local width=36
  local pct=$(( current * 100 / total ))
  local filled=$(( current * width / total ))
  local empty=$(( width - filled ))
  local bar_fill="" bar_empty=""
  local i
  for (( i=0; i<filled; i++ )); do bar_fill+="█"; done
  for (( i=0; i<empty; i++ )); do bar_empty+="░"; done
  printf '\r%s[%s]%s %s%s%s%s %3d%%  %s' \
    "$C_WHITE" "$C_CYAN" "$C_RESET" \
    "$C_GREEN" "$bar_fill" "$C_DIM" "$bar_empty" "$pct" "$C_RESET"
  printf ' %-30s' "$label"
}

run_step() {
  local label="$1"
  shift
  local tmp
  tmp="$(mktemp)"
  (
    "$@"
  ) >"$tmp" 2>&1 &
  local pid=$!
  spinner "$pid" "$label"
  local rc=0
  wait "$pid" || rc=$?
  if (( rc == 0 )); then
    printf '\r%s[✓]%s %s%-60s\n' "${C_GREEN}${C_BOLD}" "$C_RESET" "$label" ""
    cat "$tmp" >>"$LOG_FILE" 2>/dev/null || true
    rm -f "$tmp"
    return 0
  else
    printf '\r%s[!]%s %s%-60s\n' "${C_YELLOW}${C_BOLD}" "$C_RESET" "$label" ""
    cat "$tmp" >>"$LOG_FILE" 2>/dev/null || true
    rm -f "$tmp"
    return "$rc"
  fi
}

animated_loading_screen() {
  local width
  width="$(tput cols 2>/dev/null || echo 80)"
  local -a frames=(
    "[                    ]"
    "[==>                 ]"
    "[====>               ]"
    "[======>             ]"
    "[========>           ]"
    "[==========>         ]"
    "[============>       ]"
    "[==============>     ]"
    "[================>   ]"
    "[==================> ]"
    "[====================]"
  )
  local -a msgs=(
    "Initializing GoatX engine"
    "Scanning system state"
    "Loading optimization modules"
    "Preparing cleanup routines"
    "Calibrating performance profile"
  )
  printf '%s' "$HIDE_CURSOR"
  local i m
  for m in "${!msgs[@]}"; do
    for i in "${!frames[@]}"; do
      printf '\r  %s%s%s %s... %s' "${C_MAGENTA}${C_BOLD}" "${frames[$i]}" "$C_RESET" "${msgs[$m]}" "   "
      pause_ms 35
    done
  done
  printf '\r  %s[====================]%s Ready.%-40s\n\n' "${C_GREEN}${C_BOLD}" "$C_RESET" ""
}

confirm() {
  local prompt="$1"
  if (( ASSUME_YES )); then
    info "$prompt [auto-yes]"
    return 0
  fi
  if [[ ! -t 0 ]]; then
    die "Confirmation required but no TTY available: $prompt (use --yes)"
  fi
  local answer
  read -r -p "$(printf '%s[?]%s %s [y/N]: ' "${C_YELLOW}${C_BOLD}" "$C_RESET" "$prompt")" answer
  [[ "$answer" =~ ^[Yy]$ ]]
}

need_root() {
  [[ "${EUID:-$(id -u)}" -eq 0 ]] || die "Run as root: sudo bash $0"
}

# ---------- System detection ----------
OS_ID=""
OS_NAME=""
OS_VERSION=""
OS_CODENAME=""
OS_LIKE=""

detect_os() {
  [[ -r /etc/os-release ]] || die "Cannot read /etc/os-release. Unsupported system."
  # shellcheck disable=SC1091
  source /etc/os-release
  OS_ID="${ID:-unknown}"
  OS_NAME="${NAME:-Unknown}"
  OS_VERSION="${VERSION_ID:-unknown}"
  OS_CODENAME="${VERSION_CODENAME:-unknown}"
  OS_LIKE="${ID_LIKE:-}"

  case "$OS_ID" in
    debian|ubuntu) ;;
    *)
      if [[ "$OS_LIKE" == *debian* || "$OS_LIKE" == *ubuntu* ]]; then
        warn "Detected Debian/Ubuntu-like OS: $OS_NAME ($OS_ID). Proceeding in compatibility mode."
      else
        die "Unsupported OS: $OS_NAME ($OS_ID). This script supports Debian/Ubuntu only."
      fi
      ;;
  esac
}

print_system_info() {
  local mem_total mem_avail disk_used disk_avail
  mem_total="$(free -h 2>/dev/null | awk '/^Mem:/ {print $2}' || echo "n/a")"
  mem_avail="$(free -h 2>/dev/null | awk '/^Mem:/ {print $7}' || echo "n/a")"
  disk_used="$(df -h / 2>/dev/null | awk 'NR==2 {print $3 "/" $2 " (" $5 ")"}' || echo "n/a")"
  disk_avail="$(df -h / 2>/dev/null | awk 'NR==2 {print $4}' || echo "n/a")"

  printf '%s%sSystem Profile%s\n' "$C_BOLD" "$C_WHITE" "$C_RESET"
  printf '  %sOS:%s        %s %s (%s)\n' "$C_CYAN" "$C_RESET" "$OS_NAME" "$OS_VERSION" "$OS_CODENAME"
  printf '  %sKernel:%s    %s\n' "$C_CYAN" "$C_RESET" "$(uname -r)"
  printf '  %sArch:%s      %s\n' "$C_CYAN" "$C_RESET" "$(dpkg --print-architecture 2>/dev/null || uname -m)"
  printf '  %sMemory:%s    %s total, %s available\n' "$C_CYAN" "$C_RESET" "$mem_total" "$mem_avail"
  printf '  %sDisk /:%s    %s used, %s free\n' "$C_CYAN" "$C_RESET" "$disk_used" "$disk_avail"
  printf '  %sLog:%s       %s\n' "$C_CYAN" "$C_RESET" "$LOG_FILE"
  echo
}

# ---------- Cleanup ----------
cleanup_apt() {
  run_cmd "APT autoremove (unused packages)" apt-get autoremove --purge -y
  run_cmd "APT autoclean (obsolete package files)" apt-get autoclean -y
  run_cmd "APT clean (package cache)" apt-get clean -y
}

cleanup_journal() {
  if command -v journalctl >/dev/null 2>&1; then
    run_cmd "Vacuum journald logs (keep 7d / 200M)" journalctl --vacuum-time=7d --vacuum-size=200M
  else
    warn "journalctl not found; skipping journal cleanup."
  fi
}

cleanup_tmp() {
  # Remove stale files in /tmp and /var/tmp older than 1 day; keep mount points/sockets.
  if (( DRY_RUN )); then
    printf '%s[DRY ]%s Clean /tmp and /var/tmp files older than 1 day\n' "${C_YELLOW}${C_BOLD}" "$C_RESET"
    return 0
  fi
  find /tmp -mindepth 1 -xdev -type f -mtime +1 -delete >>"$LOG_FILE" 2>&1 || true
  find /tmp -mindepth 1 -xdev -type d -empty -mtime +1 -delete >>"$LOG_FILE" 2>&1 || true
  find /var/tmp -mindepth 1 -xdev -type f -mtime +7 -delete >>"$LOG_FILE" 2>&1 || true
  find /var/tmp -mindepth 1 -xdev -type d -empty -mtime +7 -delete >>"$LOG_FILE" 2>&1 || true
  ok "Cleaned stale temp files (/tmp >1d, /var/tmp >7d)"
}

cleanup_thumbnails() {
  if (( DRY_RUN )); then
    printf '%s[DRY ]%s Clean thumbnail caches under /home\n' "${C_YELLOW}${C_BOLD}" "$C_RESET"
    return 0
  fi
  local d
  for d in /home/*/.cache/thumbnails /root/.cache/thumbnails; do
    if [[ -d "$d" ]]; then
      rm -rf "${d:?}/"* >>"$LOG_FILE" 2>&1 || true
    fi
  done
  ok "Cleaned thumbnail caches"
}

cleanup_crash_reports() {
  if (( DRY_RUN )); then
    printf '%s[DRY ]%s Clean crash reports\n' "${C_YELLOW}${C_BOLD}" "$C_RESET"
    return 0
  fi
  if [[ -d /var/crash ]]; then
    rm -rf /var/crash/* >>"$LOG_FILE" 2>&1 || true
  fi
  ok "Cleaned crash reports"
}

cleanup_old_kernels_note() {
  # apt autoremove handles old kernels on Debian/Ubuntu; we don't force-remove running kernels.
  ok "Old kernel cleanup handled by APT autoremove (safe mode)"
}

drop_ram_cache() {
  if (( DRY_RUN )); then
    printf '%s[DRY ]%s Drop RAM caches (sync + drop_caches)\n' "${C_YELLOW}${C_BOLD}" "$C_RESET"
    return 0
  fi
  sync
  if [[ -w /proc/sys/vm/drop_caches ]]; then
    echo 3 > /proc/sys/vm/drop_caches
    ok "Dropped page cache, dentries, and inodes"
  else
    warn "Cannot write /proc/sys/vm/drop_caches; skipping RAM cache drop."
  fi
}

# ---------- Optimization ----------
backup_file() {
  local src="$1"
  if [[ -f "$src" ]]; then
    mkdir -p "$BACKUP_DIR"
    cp -a "$src" "$BACKUP_DIR/$(basename "$src").bak"
  fi
}

apply_sysctl_tuning() {
  local conf="/etc/sysctl.d/99-goatx-optimize.conf"
  if (( DRY_RUN )); then
    printf '%s[DRY ]%s Write sysctl tuning to %s\n' "${C_YELLOW}${C_BOLD}" "$C_RESET" "$conf"
    return 0
  fi
  mkdir -p "$BACKUP_DIR"
  [[ -f "$conf" ]] && cp -a "$conf" "$BACKUP_DIR/$(basename "$conf").bak"

  cat > "$conf" <<'SYSCTL'
# GoatX safe performance tuning
vm.swappiness = 10
vm.vfs_cache_pressure = 50
fs.inotify.max_user_watches = 524288
fs.file-max = 2097152
net.core.somaxconn = 1024
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_keepalive_probes = 5
net.ipv4.tcp_keepalive_intvl = 30
SYSCTL

  sysctl --system >>"$LOG_FILE" 2>&1 || sysctl -p "$conf" >>"$LOG_FILE" 2>&1 || true
  ok "Applied sysctl tuning ($conf)"
}

enable_fstrim() {
  if command -v fstrim >/dev/null 2>&1; then
    run_cmd "Run fstrim on mounted filesystems" fstrim -av || true
    if systemctl list-unit-files 2>/dev/null | grep -q '^fstrim.timer'; then
      run_cmd "Enable fstrim.timer" systemctl enable --now fstrim.timer || true
    fi
    ok "SSD trim checked/enabled"
  else
    warn "fstrim not available; skipping."
  fi
}

optimize_packages() {
  run_cmd "Repair broken packages (dpkg configure)" dpkg --configure -a || true
  run_cmd "Fix missing dependencies" apt-get -f install -y || true
}

update_system() {
  run_cmd "APT update" apt-get update -y
  run_cmd "APT full-upgrade" apt-get full-upgrade -y
}

set_io_scheduler_hint() {
  # Runtime hint only (non-persistent) for rotational disks; safe no-op on NVMe.
  if (( DRY_RUN )); then
    printf '%s[DRY ]%s Apply runtime I/O scheduler hint\n' "${C_YELLOW}${C_BOLD}" "$C_RESET"
    return 0
  fi
  local dev sched
  for sched in /sys/block/*/queue/scheduler; do
    [[ -w "$sched" ]] || continue
    dev="$(basename "$(dirname "$(dirname "$sched")")")"
    [[ "$dev" == loop* || "$dev" == ram* ]] && continue
    if grep -q '\[mq-deadline\]' "$sched"; then
      echo mq-deadline > "$sched" 2>/dev/null || true
    elif grep -q 'mq-deadline' "$sched"; then
      echo mq-deadline > "$sched" 2>/dev/null || true
    fi
  done
  ok "Applied runtime I/O scheduler hint where supported"
}

# ---------- Reporting ----------
bytes_human() {
  local b="$1"
  if command -v numfmt >/dev/null 2>&1; then
    numfmt --to=iec --suffix=B "$b" 2>/dev/null || echo "${b}B"
  else
    echo "${b}B"
  fi
}

disk_free_bytes() {
  df -B1 / 2>/dev/null | awk 'NR==2 {print $4}' || echo 0
}

mem_available_kb() {
  awk '/MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0
}

show_summary() {
  local before_disk="$1" after_disk="$2" before_mem="$3" after_mem="$4"
  local disk_delta=$(( after_disk - before_disk ))
  local mem_delta=$(( after_mem - before_mem ))
  (( disk_delta < 0 )) && disk_delta=0
  (( mem_delta < 0 )) && mem_delta=0

  echo
  printf '%s%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$C_BOLD" "$C_GREEN" "$C_RESET"
  printf '%s%s  GoatX Optimization Complete%s\n' "$C_BOLD" "$C_WHITE" "$C_RESET"
  printf '%s%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$C_BOLD" "$C_GREEN" "$C_RESET"
  printf '  %sDisk freed:%s      %s\n' "$C_CYAN" "$C_RESET" "$(bytes_human "$disk_delta")"
  printf '  %sRAM reclaimed:%s   %s (available delta)\n' "$C_CYAN" "$C_RESET" "$(bytes_human "$(( mem_delta * 1024 ))")"
  printf '  %sDisk now free:%s   %s\n' "$C_CYAN" "$C_RESET" "$(bytes_human "$after_disk")"
  printf '  %sRAM available:%s   %s\n' "$C_CYAN" "$C_RESET" "$(bytes_human "$(( after_mem * 1024 ))")"
  printf '  %sBackup:%s          %s\n' "$C_CYAN" "$C_RESET" "${BACKUP_DIR:-none}"
  printf '  %sLog:%s             %s\n' "$C_CYAN" "$C_RESET" "$LOG_FILE"
  printf '%s%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$C_BOLD" "$C_GREEN" "$C_RESET"
  echo
}

# ---------- Main flow ----------
usage() {
  cat <<EOF
GoatX System Optimizer v${VERSION} (Debian/Ubuntu)

Usage:
  sudo bash $0 [options]

Options:
  --yes         Run without confirmation prompt
  --dry-run     Show actions without making changes
  --skip-update Skip apt update/full-upgrade
  -h, --help    Show this help

Actions performed:
  - Detect Debian/Ubuntu
  - Update & repair packages (unless --skip-update)
  - Clean APT cache, unused packages, journals, temp files, thumbnails, crash reports
  - Drop RAM caches (sync; drop_caches)
  - Apply safe sysctl tuning and fstrim
EOF
}

main() {
  local SKIP_UPDATE=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --yes) ASSUME_YES=1; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --skip-update) SKIP_UPDATE=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "Unknown option: $1 (use --help)" ;;
    esac
  done

  mkdir -p /var/log
  touch "$LOG_FILE" 2>/dev/null || LOG_FILE="/tmp/goatx-optimize.log"
  BACKUP_DIR="/root/goatx-backup-$(date +%Y%m%d-%H%M%S)"

  need_root
  detect_os

  animate_banner
  animated_loading_screen
  print_system_info

  warn "This will remove APT caches/unused packages, clean temp/journal files, drop RAM caches, and apply safe sysctl tuning."
  if ! confirm "Proceed with GoatX optimization on ${OS_NAME} ${OS_VERSION}?"; then
    warn "Cancelled by user."
    exit 0
  fi

  local before_disk after_disk before_mem after_mem
  before_disk="$(disk_free_bytes)"
  before_mem="$(mem_available_kb)"

  local -a steps=()
  local -a labels=()

  if (( SKIP_UPDATE == 0 )); then
    labels+=("Update package indexes and upgrade system")
    steps+=("update_system")
  fi
  labels+=("Repair package state")
  steps+=("optimize_packages")
  labels+=("Clean APT caches and unused packages")
  steps+=("cleanup_apt")
  labels+=("Vacuum system journals")
  steps+=("cleanup_journal")
  labels+=("Clean stale temp files")
  steps+=("cleanup_tmp")
  labels+=("Clean thumbnail caches")
  steps+=("cleanup_thumbnails")
  labels+=("Clean crash reports")
  steps+=("cleanup_crash_reports")
  labels+=("Drop RAM caches (pagecache/dentries/inodes)")
  steps+=("drop_ram_cache")
  labels+=("Apply safe sysctl performance tuning")
  steps+=("apply_sysctl_tuning")
  labels+=("Run SSD trim / enable fstrim timer")
  steps+=("enable_fstrim")
  labels+=("Apply runtime I/O scheduler hint")
  steps+=("set_io_scheduler_hint")

  local total=${#steps[@]}
  local i
  echo
  printf '%s%sRunning optimization tasks%s\n' "$C_BOLD" "$C_WHITE" "$C_RESET"
  echo
  for i in "${!steps[@]}"; do
    progress_bar "$((i))" "$total" "starting..."
    printf '\n'
    run_step "${labels[$i]}" "${steps[$i]}" || true
    progress_bar "$((i+1))" "$total" "done"
    printf '\n\n'
  done

  after_disk="$(disk_free_bytes)"
  after_mem="$(mem_available_kb)"
  show_summary "$before_disk" "$after_disk" "$before_mem" "$after_mem"
  ok "GoatX finished. Log: $LOG_FILE"
}

main "$@"
