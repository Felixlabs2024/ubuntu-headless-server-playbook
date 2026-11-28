#!/usr/bin/env bash
# server-opt.sh - Runtime audit + optimization for a headless Ubuntu server.
#
#   The box "works" but silently wastes time and memory at every boot:
#
#     1. boot stall  - systemd-networkd-wait-online waits 120 s for a NIC that
#                      is not plugged in (netplan pins it to one interface)
#     2. dead weight - packages that only make sense on cloud images,
#                      VMware guests or SAN-attached storage
#     3. disk churn  - unbounded apt cache and journal
#     4. open door   - password auth with no rate limit
#
# Run on the server:
#   sudo bash server-opt.sh                # interactive, every step confirmed
#   sudo bash server-opt.sh --dry-run      # print what would change, change nothing
#   sudo bash server-opt.sh --yes          # non-interactive
#   sudo bash server-opt.sh --rollback     # revert the config-only changes
#
# BEFORE RUNNING: set LAN_CIDR to your own LAN. It is the fail2ban whitelist;
# get it wrong and a few typos will lock you out of your own box.
#
# See docs/11-healthcheck-optimize.md for the full story behind each step.
set -uo pipefail

# ---------------------------------------------------------------- configuration
LAN_CIDR="${LAN_CIDR:-<YOUR_LAN_CIDR>}"     # e.g. 192.168.1.0/24
# packagekit is deliberately NOT here: it drags software-properties-common with
# it, which is where add-apt-repository lives.
PURGE_PKGS="open-vm-tools cloud-init pollinate modemmanager open-iscsi multipath-tools apport"
# Everything below is an auto-installed dependency of the ubuntu-server
# metapackage. Purging the list above removes that metapackage, which would turn
# these into orphans - and the next "apt autoremove" would delete git, curl, vim
# and friends. Pinning them manual first makes that impossible.
KEEP_TOOLS="bcache-tools btrfs-progs byobu cloud-guest-utils
cloud-initramfs-copymods cloud-initramfs-dyn-netconf curl dirmngr
fonts-ubuntu-console git gnupg htop lvm2 lxd-installer mdadm
motd-news-config overlayroot patch screen software-properties-common
sosreport tmux update-notifier-common vim xfsprogs"

WAIT_DROPIN=/etc/systemd/system/systemd-networkd-wait-online.service.d/99-wait-any.conf
JOURNAL_CONF=/etc/systemd/journald.conf.d/99-size.conf
F2B_CONF=/etc/fail2ban/jail.d/sshd-local.conf

DRY=0
ASSUME_YES=0
ROLLBACK=0

usage() {
    cat <<'USAGE'
server-opt.sh - runtime audit + optimization for a headless Ubuntu server

  -n, --dry-run    print what would change, change nothing (no root needed)
  -y, --yes        non-interactive, assume yes
      --rollback   revert the config-only changes (boot fix, journal cap, fail2ban)
  -h, --help       this text

Set LAN_CIDR to your own LAN before applying, e.g.
  sudo LAN_CIDR=192.168.1.0/24 bash server-opt.sh
USAGE
}

for arg in "$@"; do
    case "$arg" in
        --dry-run)  DRY=1 ;;
        --yes|-y)   ASSUME_YES=1 ;;
        --rollback) ROLLBACK=1 ;;
        -h|--help)  usage; exit 0 ;;
        *) echo "unknown argument: $arg" >&2; exit 1 ;;
    esac
done

# --dry-run only reads, so it does not require root; everything else does.
if [ "$(id -u)" -ne 0 ] && [ "$DRY" != 1 ]; then
    echo "Run as root: sudo bash $0   (add --dry-run to preview without root)" >&2
    exit 1
fi

# --------------------------------------------------------------------- helpers
say() { printf '\n=== %s ===\n' "$*"; }

# run <cmd...>  - execute, or just print under --dry-run
run() {
    if [ "$DRY" = 1 ]; then
        printf '  [dry-run] %s\n' "$*"
    else
        "$@"
    fi
}

# put_file <path>  (content on stdin) - write, or preview under --dry-run
put_file() {
    local path=$1
    if [ "$DRY" = 1 ]; then
        echo "  [dry-run] would write $path:"
        sed 's/^/    | /'
    else
        mkdir -p "$(dirname "$path")"
        cat > "$path"
        echo "  wrote $path"
    fi
}

confirm() {
    [ "$ASSUME_YES" = 1 ] && return 0
    local ans
    read -rp "$1 [y/N] " ans
    [ "${ans,,}" = "y" ]
}

# ------------------------------------------------------------------- rollback
if [ "$ROLLBACK" = 1 ]; then
    say "rollback (config-only changes)"
    if [ -f "$WAIT_DROPIN" ]; then
        rm -f "$WAIT_DROPIN"
        rmdir --ignore-fail-on-non-empty "$(dirname "$WAIT_DROPIN")" 2>/dev/null || true
        systemctl daemon-reload
        echo "  removed $WAIT_DROPIN"
    fi
    rm -f "$JOURNAL_CONF" && echo "  removed $JOURNAL_CONF"
    systemctl restart systemd-journald
    if [ -f "$F2B_CONF" ]; then
        rm -f "$F2B_CONF"
        systemctl restart fail2ban 2>/dev/null || true
        echo "  removed $F2B_CONF (fail2ban package left installed)"
    fi
    echo
    echo "Not reversible: purged packages and vacuumed journals."
    echo "Reinstall what you need with apt; boot fix simply goes back to waiting"
    echo "for the interface netplan pins."
    exit 0
fi

say "pre-flight"
echo "  host      : $(hostname)"
echo "  kernel    : $(uname -r)"
echo "  uptime    : $(uptime -p 2>/dev/null || uptime)"
echo "  LAN whitelist (fail2ban): $LAN_CIDR"
echo "  mode      : $([ "$DRY" = 1 ] && echo 'DRY-RUN (nothing changes)' || echo 'APPLY')"
case "$LAN_CIDR" in
    "<YOUR_LAN_CIDR>"|"")
        echo
        echo "  !! LAN_CIDR is still the placeholder."
        echo "     Set it first, e.g.:  sudo LAN_CIDR=192.168.1.0/24 bash $0"
        if [ "$DRY" = 1 ]; then
            echo "     (dry-run: continuing with the placeholder)"
        elif [ "$ASSUME_YES" = 1 ]; then
            exit 1
        else
            confirm "  Continue anyway (fail2ban will have no LAN whitelist)?" || exit 1
        fi
        ;;
esac

# ------------------------------------------------- 1. boot stall: wait-online
say "1/4  boot stall - systemd-networkd-wait-online"
echo "  current ExecStart chain:"
systemctl cat systemd-networkd-wait-online 2>/dev/null | grep -E '^ExecStart=' | sed 's/^/    /'
echo
echo "  If netplan pins a single interface (-i ethX) and that cable is unplugged,"
echo "  this unit times out after 120 s and blocks remote-fs/multi-user with it."
echo "  Fix: wait for ANY interface. The override must sort after netplan's"
echo "  10-netplan.conf and must blank ExecStart first, or both lines run."
echo
if confirm "Apply the --any override?"; then
    put_file "$WAIT_DROPIN" <<'EOF'
# Wait for ANY interface to become routable instead of one pinned NIC.
# Named 99-* so it is applied after netplan's generated 10-netplan.conf;
# the empty ExecStart= clears the inherited command line.
[Service]
ExecStart=
ExecStart=/lib/systemd/systemd-networkd-wait-online --any
EOF
    if [ "$DRY" != 1 ]; then
        systemctl daemon-reload
        echo "  effective now:"
        systemctl cat systemd-networkd-wait-online 2>/dev/null | grep -E '^ExecStart=' | sed 's/^/    /'
        echo "  timing a restart (should be 0-3 s, was up to 120 s):"
        t0=$(date +%s%N)
        systemctl restart systemd-networkd-wait-online && echo "    OK" || echo "    FAILED - revert with --rollback"
        t1=$(date +%s%N)
        echo "    took $(((t1 - t0) / 1000000)) ms"
    fi
fi

# ----------------------------------------------------- 2. package dead weight
say "2/4  packages that make no sense on this box"
echo "  candidates: $PURGE_PKGS"
echo "  kept on purpose: packagekit (owns software-properties-common ->"
echo "                   add-apt-repository)"
echo
echo "  pinning ubuntu-server dependencies as manual so a later autoremove"
echo "  cannot take git/curl/htop/tmux/vim with it:"
pinned=0
for p in $KEEP_TOOLS; do
    if dpkg -s "$p" >/dev/null 2>&1; then
        run apt-mark manual "$p" >/dev/null 2>&1 && pinned=$((pinned + 1))
    fi
done
echo "    $pinned packages pinned"

to_rm=""
for p in $PURGE_PKGS; do
    dpkg -s "$p" >/dev/null 2>&1 && to_rm="$to_rm $p"
done

if [ -z "$to_rm" ]; then
    echo "  nothing to remove, already clean"
else
    echo "  would remove:$to_rm"
    echo "  preview (simulation):"
    DEBIAN_FRONTEND=noninteractive apt-get -s purge -y $to_rm 2>&1 \
        | grep -E '^(Purg|The following)' | sed 's/^/    /' | head -20
    if confirm "Purge these packages?"; then
        DEBIAN_FRONTEND=noninteractive run apt-get purge -y $to_rm
        if [ "$DRY" != 1 ]; then
            echo "  post-check - these must all still exist:"
            for c in git curl htop tmux vim ssh add-apt-repository; do
                command -v "$c" >/dev/null 2>&1 \
                    && printf '    OK      %s\n' "$c" \
                    || printf '    MISSING %s  <-- investigate now\n' "$c"
            done
            printf '    ssh: %s | route: %s\n' \
                "$(systemctl is-active ssh)" "$(ip route show default | head -1)"
            echo "  orphan deps left behind (safe to autoremove):"
            apt-get -s autoremove --purge 2>/dev/null | grep -E '^Remv' | sed 's/^/    /' || echo "    none"
        fi
    fi
fi

# ------------------------------------------------------- 3. cache and journal
say "3/4  apt cache and journal size"
du -sh /var/cache/apt/archives /var/log 2>/dev/null | sed 's/^/  /'
journalctl --disk-usage 2>/dev/null | sed 's/^/  /'
if confirm "Clean apt cache and cap the journal at 200M?"; then
    run apt-get clean
    put_file "$JOURNAL_CONF" <<'EOF'
# Keep the journal bounded; a home server does not need unbounded logs.
[Journal]
SystemMaxUse=200M
SystemMaxFileSize=50M
EOF
    if [ "$DRY" != 1 ]; then
        systemctl restart systemd-journald
        # NB: vacuuming to a size LARGER than the current usage frees nothing.
        # This is why the cap alone does not reclaim the backlog.
        journalctl --vacuum-size=200M 2>&1 | tail -2 | sed 's/^/  /'
        du -sh /var/cache/apt/archives /var/log 2>/dev/null | sed 's/^/  /'
        journalctl --disk-usage 2>/dev/null | sed 's/^/  /'
    fi
fi

# --------------------------------------------------------------- 4. fail2ban
say "4/4  SSH brute-force protection (password auth stays ON)"
cat <<'EOF'
  Policy: 3 failures in 10 min -> 30 min ban
          repeat offender        -> doubles: 1h, 2h, 4h ... capped at 1 year
          whitelist              -> loopback + your LAN, never banned

  Password auth is intentionally left enabled: on a remotely maintained box a
  key-only policy is one broken key away from a lockout. Rate limiting gives
  the same protection without that risk.
EOF
echo "  whitelist: 127.0.0.1/8 ::1 $LAN_CIDR"
echo
if confirm "Install and configure fail2ban?"; then
    if ! dpkg -s fail2ban >/dev/null 2>&1; then
        DEBIAN_FRONTEND=noninteractive run apt-get install -y fail2ban
    fi
    put_file "$F2B_CONF" <<EOF
# Generated by server-opt.sh - see docs/11-healthcheck-optimize.md
[DEFAULT]
maxretry = 3
findtime = 10m
bantime  = 30m
bantime.increment = true
bantime.factor    = 2
bantime.maxtime   = 8760h
# Your own LAN must be here or a few typos will lock you out.
ignoreip = 127.0.0.1/8 ::1 $LAN_CIDR

[sshd]
enabled = true
EOF
    if [ "$DRY" != 1 ]; then
        fail2ban-client -t 2>&1 | tail -2 | sed 's/^/  /'
        systemctl enable fail2ban >/dev/null 2>&1
        systemctl restart fail2ban
        sleep 2
        systemctl is-active fail2ban | sed 's/^/  service: /'
        fail2ban-client status sshd 2>&1 | sed 's/^/  /'
        fail2ban-client get sshd ignoreip 2>&1 | sed 's/^/  /'
        echo
        echo "  sanity check - the filter must match a failure line."
        echo "  (the systemd backend rebuilds 'ts host sshd[pid]: msg', so the"
        echo "   test line needs that prefix; a bare message will not match)"
        tmp=$(mktemp)
        printf '%s\n' "Jan  1 00:00:00 host sshd[1234]: Failed password for <user> from 203.0.113.9 port 55555 ssh2" > "$tmp"
        fail2ban-regex "$tmp" /etc/fail2ban/filter.d/sshd.conf 2>&1 | grep -E '^Lines' | sed 's/^/  /'
        rm -f "$tmp"
    fi
fi

say "done"
echo "  verify boot time after the next reboot:  systemd-analyze"
echo "  banned IPs:      sudo fail2ban-client banned"
echo "  unban one:       sudo fail2ban-client set sshd unbanip <ip>"
echo "  revert configs:  sudo bash $0 --rollback"
echo
echo "  Reaching this box from outside? Add that egress IP to the fail2ban"
echo "  whitelist first, or three typos cost you half an hour."
