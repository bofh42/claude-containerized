#!/bin/sh
# Installed as /usr/local/bin/claude-desktop, before the real one in PATH. Every start needs
# these flags, also the claude:// link that the browser opens at the end of the sign-in.
# --password-store: without it Electron uses "basic_text" and does not keep you signed in.
exec /usr/bin/claude-desktop --ozone-platform=wayland --no-sandbox --password-store=gnome-libsecret "$@"
