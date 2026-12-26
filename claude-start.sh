#!/bin/sh
# Runs inside the container. Sets light or dark, then opens the keyring before the app: otherwise the app's maximized
# window hides the password dialog and stays white.
claude-theme "${CLAUDE_THEME:-dark}"
printf ok | secret-tool store --label='Claude container keyring check' app claude-desktop-container || true
exec claude-desktop
