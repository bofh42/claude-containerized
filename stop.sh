#!/usr/bin/env bash
# Stop the container. Your data stays in CLAUDE_HOME.
exec "$(dirname "$(readlink -f "$0")")/start.sh" --stop
