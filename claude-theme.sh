#!/bin/sh
# Runs inside the container: claude-theme dark|light. The app and Firefox read this setting
# through the desktop portal, the keyring dialog needs GTK_THEME.
BUS=$XDG_RUNTIME_DIR/claude-bus
if [ -n "$DBUS_SESSION_BUS_ADDRESS" ]; then
    echo "$DBUS_SESSION_BUS_ADDRESS" >"$BUS"
else
    # Called with podman exec, which doesn't know the session bus of the app.
    DBUS_SESSION_BUS_ADDRESS=$(cat "$BUS")
    export DBUS_SESSION_BUS_ADDRESS
fi
case $1 in light) GTK=Adwaita ;; *) GTK=Adwaita:dark ;; esac
dbus-update-activation-environment "GTK_THEME=$GTK"
dconf write /org/gnome/desktop/interface/color-scheme "'prefer-$1'"
