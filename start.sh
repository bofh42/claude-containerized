#!/usr/bin/env bash
# Start the container, or bring the window back if it's already running.
# Used by the desktop entry; also fine to run by hand.
#
# Usage: ./start.sh   start (or focus) Claude
#        ./stop.sh    stop the container (calls this script with --stop)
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
# Path from the environment or .env, may start with ~, returned as an absolute path.
path_value() {
    local v=${!1-$(env_value "$1")}
    v=${v/#\~/$HOME}
    [[ -z $v ]] || readlink -m "$v"
}
# inside A B: is A the folder B, or somewhere below it?
inside() { [[ $1/ == "${2%/}"/* ]]; }

podman compose version >/dev/null 2>&1 \
    || fail "podman compose has no provider. On Fedora: sudo dnf install podman-compose"

# Values for compose.yaml. The current session wins over .env, the socket name can change.
export PUID=$(id -u) PGID=$(id -g)
if [[ -n ${WAYLAND_DISPLAY:-} ]]; then
    [[ $WAYLAND_DISPLAY == /* ]] && WAYLAND_SOCKET=$WAYLAND_DISPLAY || WAYLAND_SOCKET=$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY
fi
export WAYLAND_SOCKET=${WAYLAND_SOCKET:-$(env_value WAYLAND_SOCKET)}

# CLAUDE_HOME is /home/claude in the container. PROJECTS_DIR is shared only if it is set.
CLAUDE_HOME=$(path_value CLAUDE_HOME)
export CLAUDE_HOME=$(readlink -m "${CLAUDE_HOME:-$HOME/claude-desktop-home}")
PROJECTS_DIR=$(path_value PROJECTS_DIR)
export PROJECTS_DIR
# Profile with enforced settings, built into the image.
export CLAUDE_PROFILE=${CLAUDE_PROFILE-$(env_value CLAUDE_PROFILE)}

# compose.yaml alone shares nothing but CLAUDE_HOME and the Wayland socket.
export COMPOSE_FILE=compose.yaml
SHARED=()
if [[ -n $PROJECTS_DIR ]]; then
    COMPOSE_FILE+=:compose.projects.yaml
    SHARED+=("$PROJECTS_DIR")
fi
if [[ -z $CLAUDE_PROFILE ]]; then
    COMPOSE_FILE+=:compose.sessions.yaml
    SHARED+=("$HOME/.config/Claude/claude-code-sessions" "$HOME/.claude/projects")
elif [[ -f profiles/$CLAUDE_PROFILE/compose.yaml ]]; then
    COMPOSE_FILE+=:profiles/$CLAUDE_PROFILE/compose.yaml
fi

# Log through a pipe: nft would inherit the open log file, and SELinux reports that as an alert.
if [[ ${1:-} == --stop ]]; then
    podman compose down 2>&1 | cat >>"$LOG" || fail "Could not stop the container. See $LOG"
    exit 0
fi

[[ -S $WAYLAND_SOCKET ]] || fail "No Wayland socket at '$WAYLAND_SOCKET'. Run this inside your Wayland session."
if [[ $(getenforce 2>/dev/null) == Enforcing ]] \
    && ! printf 'system_u:system_r:claude_desktop.process:s0' 2>/dev/null >/sys/fs/selinux/context; then
    fail "The SELinux policy is not loaded. Run ./selinux/install.sh once."
fi

[[ -z $CLAUDE_PROFILE || -d profiles/$CLAUDE_PROFILE/etc ]] \
    || fail "Unknown CLAUDE_PROFILE '$CLAUDE_PROFILE', see the folders in profiles/."

# Podman refuses to relabel your home folder. The other folders must not contain each other:
# the app could reach your sign-in and SSH key, or change start.sh, which runs on the host.
home=$(readlink -f "$HOME")
inside "$home" "$CLAUDE_HOME" && fail "CLAUDE_HOME can't be your home folder or above it: $CLAUDE_HOME"
inside "$PWD" "$CLAUDE_HOME" && fail "CLAUDE_HOME must not contain this clone: $CLAUDE_HOME"
if [[ -n $PROJECTS_DIR ]]; then
    inside "$home" "$PROJECTS_DIR" && fail "PROJECTS_DIR can't be your home folder or above it: $PROJECTS_DIR"
    inside "$PWD" "$PROJECTS_DIR" && fail "PROJECTS_DIR must not contain this clone: $PROJECTS_DIR"
    if inside "$CLAUDE_HOME" "$PROJECTS_DIR" || inside "$PROJECTS_DIR" "$CLAUDE_HOME"; then
        fail "PROJECTS_DIR and CLAUDE_HOME must be separate folders: $PROJECTS_DIR, $CLAUDE_HOME"
    fi
fi

# Up to December 2026 the home folder was claude-home/ in this clone.
[[ -d claude-home/.config && ! -e $CLAUDE_HOME ]] \
    && fail "Your sign-in is still in the old place. Move it: mv $PWD/claude-home $CLAUDE_HOME"

# Add missing values to .env, for podman compose commands run by hand.
[[ -s .env && -n $(tail -c1 .env) ]] && echo >>.env
for v in PUID PGID WAYLAND_SOCKET CLAUDE_HOME PROJECTS_DIR CLAUDE_PROFILE; do
    grep -q "^$v=" .env 2>/dev/null || echo "$v=${!v}" >>.env
done

# Missing mount points are created by Podman as container root, then the app can't write
# to its own home ("Failed to get 'logs' path"). Repair that, then create them as you.
if [[ -n $(find "$CLAUDE_HOME" -maxdepth 3 ! -uid "$PUID" -print -quit 2>/dev/null) ]]; then
    podman unshare chown -R 0:0 "$CLAUDE_HOME" || fail "Could not repair the ownership of $CLAUDE_HOME."
fi
mkdir -p "$CLAUDE_HOME/.config/Claude/claude-code-sessions" "$CLAUDE_HOME/.claude/projects" \
    "${SHARED[@]}" || fail "Could not create the shared folders."
# Holds your sign-in.
chmod 700 "$CLAUDE_HOME"

# Light or dark: from .env, else what your desktop reports, else dark.
CLAUDE_THEME=${CLAUDE_THEME-$(env_value CLAUDE_THEME)}
if [[ -z $CLAUDE_THEME ]]; then
    case $(gdbus call --session --timeout 3 --dest org.freedesktop.portal.Desktop \
        --object-path /org/freedesktop/portal/desktop --method org.freedesktop.portal.Settings.Read \
        org.freedesktop.appearance color-scheme 2>/dev/null) in
        *"uint32 0"* | *"uint32 2"*) CLAUDE_THEME=light ;;
        *) CLAUDE_THEME=dark ;;
    esac
fi
[[ $CLAUDE_THEME == dark || $CLAUDE_THEME == light ]] || fail "CLAUDE_THEME must be dark, light or empty: $CLAUDE_THEME"
export CLAUDE_THEME

RUNNING=$(podman ps --filter "name=^$NAME\$" --format '{{.Image}}')
if [[ -n $RUNNING ]]; then
    [[ $RUNNING == *:${CLAUDE_PROFILE:-latest} ]] \
        || fail "Claude still runs with another profile (${RUNNING##*:}). Stop it first: ./stop.sh"
    # The keyring dialog is still open: an app started now couldn't decrypt its cookies and
    # would delete them, also the sign-in.
    if ! podman exec "$NAME" pgrep -f '^/usr/lib/claude-desktop/' >/dev/null; then
        notify-send -a "Claude (containerized)" "Claude (containerized)" "Answer the keyring dialog first." 2>/dev/null || true
        echo "Claude waits for the keyring dialog. Answer that first."
        exit 0
    fi
    podman exec "$NAME" claude-theme "$CLAUDE_THEME" >>"$LOG" 2>&1 || true
    # Already running: the app is single-instance, so launching it again just
    # shows and focuses the existing window (e.g. after closing it to the tray).
    podman exec -d "$NAME" claude-desktop >>"$LOG" 2>&1 \
        || fail "Could not reach the running container. See $LOG"
else
    echo "Starting Claude (profile: ${CLAUDE_PROFILE:-none}, home: $CLAUDE_HOME, projects: ${PROJECTS_DIR:-not shared})."
    echo "The first start builds the image, that takes a few minutes. Log: $LOG"
    podman compose up -d 2>&1 | cat >>"$LOG" || fail "Could not start the container. See $LOG"
fi
