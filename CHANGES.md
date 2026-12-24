# Changes compared to the original

Forked from [jmevel/claude-containerized](https://github.com/jmevel/claude-containerized) at commit `d7c8432`.

Goal: works on a stock Fedora 44 Workstation (GNOME, SELinux enforcing).

## Fixed

| Problem | Change |
|---|---|
| `looking up compose provider failed` | `start.sh` says which package is missing; the README lists `podman-compose` |
| `SELinux relabeling of /home/… is not allowed` when cloned directly into the home folder | `start.sh` shares `~/projects` instead of the whole home folder |
| `Failed to get 'logs' path`, the container stops | `start.sh` creates the mount points first and repairs wrong ownership in `claude-home/` |
| The window stays white | `claude-start.sh` opens the keyring before the app, so its dialog isn't hidden behind the window |
| "Continue with Google" does nothing | The image contains Firefox for the sign-in |
| `claude://` links from the browser crash | `claude-desktop.sh` sets the launch flags on every start |
| The menu entry has no Claude icon | Fixed image name in `compose.yaml`; run `./start.sh` once before `./install-desktop-entry.sh` |

## Changed

- `start.sh` creates `.env` if it's missing and uses `PROJECTS_DIR` from it. Before, it always shared the parent folder.
- `start.sh` checks the Wayland socket and the SELinux policy before it starts.
- `claude-home/` is readable only by you (mode `700`).
- README: quick start for Fedora, signing in, more troubleshooting.
