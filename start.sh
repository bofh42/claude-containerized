#!/usr/bin/env bash
# Start the container, or bring the window back if it's already running.
# Used by the desktop entry; also fine to run by hand.
#
# Usage: ./start.sh          start (or focus) Claude
#        ./start.sh --stop   stop the container
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")"

NAME=claude-desktop
LOG="${XDG_STATE_HOME:-$HOME/.local/state}/claude-desktop-container.log"
mkdir -p "$(dirname "$LOG")"

fail() {
    notify-send -a "Claude (containerized)" -i dialog-error "Claude (containerized)" "$1" 2>/dev/null || true
    echo "$1" >&2
    exit 1
}

env_value() { sed -n "s/^$1=//p" .env 2>/dev/null | tail -1; }

podman compose version >/dev/null 2>&1 \
    || fail "podman compose has no provider. On Fedora: sudo dnf install podman-compose"

# Values for compose.yaml. The current session wins over .env, the socket name can change.
export PUID=$(id -u) PGID=$(id -g)
if [[ -n ${WAYLAND_DISPLAY:-} ]]; then
    [[ $WAYLAND_DISPLAY == /* ]] && WAYLAND_SOCKET=$WAYLAND_DISPLAY || WAYLAND_SOCKET=$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY
fi
export WAYLAND_SOCKET=${WAYLAND_SOCKET:-$(env_value WAYLAND_SOCKET)}

# Projects folder: .env, else the parent of this folder. Never the whole home folder:
# Podman refuses to relabel it, and the app is not meant to see it.
home=$(readlink -f "$HOME")
PROJECTS_DIR=${PROJECTS_DIR:-$(env_value PROJECTS_DIR)}
PROJECTS_DIR=$(readlink -m "${PROJECTS_DIR:-$(dirname "$PWD")}")
[[ $home/ == "${PROJECTS_DIR%/}"/* ]] && PROJECTS_DIR=$home/projects
export PROJECTS_DIR

if [[ ${1:-} == --stop ]]; then
    podman compose down >>"$LOG" 2>&1 || fail "Could not stop the container. See $LOG"
    exit 0
fi

[[ -S $WAYLAND_SOCKET ]] || fail "No Wayland socket at '$WAYLAND_SOCKET'. Run this inside your Wayland session."
if [[ $(getenforce 2>/dev/null) == Enforcing ]] \
    && ! printf 'system_u:system_r:claude_desktop.process:s0' 2>/dev/null >/sys/fs/selinux/context; then
    fail "The SELinux policy is not loaded. Run ./selinux/install.sh once."
fi

[[ -f .env ]] || printf '%s\n' "PUID=$PUID" "PGID=$PGID" "WAYLAND_SOCKET=$WAYLAND_SOCKET" "PROJECTS_DIR=$PROJECTS_DIR" >.env

# Missing mount points are created by Podman as container root, then the app can't write
# to its own home ("Failed to get 'logs' path"). Repair that, then create them as you.
if [[ -n $(find claude-home -maxdepth 3 ! -uid "$PUID" -print -quit 2>/dev/null) ]]; then
    podman unshare chown -R 0:0 claude-home || fail "Could not repair the ownership of claude-home."
fi
mkdir -p claude-home/.config/Claude/claude-code-sessions claude-home/.claude/projects \
    "$HOME/.config/Claude/claude-code-sessions" "$HOME/.claude/projects" "$PROJECTS_DIR" \
    || fail "Could not create the shared folders."
# Holds your sign-in.
chmod 700 claude-home

if [[ -n $(podman ps -q --filter "name=^$NAME\$") ]]; then
    # Already running: the app is single-instance, so launching it again just
    # shows and focuses the existing window (e.g. after closing it to the tray).
    podman exec -d "$NAME" claude-desktop >>"$LOG" 2>&1 \
        || fail "Could not reach the running container. See $LOG"
else
    echo "Starting Claude (projects: $PROJECTS_DIR). The first start builds the image, that takes a few minutes. Log: $LOG"
    podman compose up -d >>"$LOG" 2>&1 || fail "Could not start the container. See $LOG"
fi
