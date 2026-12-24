#!/bin/sh
# Runs inside the container. Opens the keyring before the app: otherwise the app's maximized
# window hides the password dialog and stays white.
printf ok | secret-tool store --label='Claude container keyring check' app claude-desktop-container || true
exec claude-desktop
