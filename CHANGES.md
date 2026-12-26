# Changes compared to the original

Forked from [jmevel/claude-containerized](https://github.com/jmevel/claude-containerized) at commit `d7c8432`.

Goal: works on a stock Fedora 44 Workstation (GNOME, SELinux enforcing). Also tested on AlmaLinux 10.3.

## Fixed

| Problem | Change |
|---|---|
| `looking up compose provider failed` | `start.sh` says which package is missing; the README lists `podman-compose` |
| `SELinux relabeling of /home/… is not allowed` when cloned directly into the home folder | `start.sh` never shares the whole home folder |
| `Failed to get 'logs' path`, the container stops | `start.sh` creates the mount points first and repairs wrong ownership |
| The window stays white | `claude-start.sh` opens the keyring before the app, so its dialog isn't hidden behind the window |
| Sign-in that needs a browser does nothing (Google, company SSO) | The image contains Firefox for the sign-in |
| `claude://` links from the browser crash | `claude-desktop.sh` sets the launch flags on every start |
| GNOME shows a "SELinux security alert" for `nft` at the start | `start.sh` writes its log through a pipe, so `nft` no longer inherits the log file |
| Starting a second time while the keyring dialog is open signs you out | `start.sh` waits for the keyring dialog before it starts the app again |
| The menu entry has no Claude icon | Fixed image name `localhost/claude-desktop`; run `./start.sh` once before `./install-desktop-entry.sh` |

## Added

- **Profiles:** `CLAUDE_PROFILE` in `.env` builds enforced Claude Desktop settings into the image. First one: `frontend`, Chat and Code only over SSH.
- `stop.sh` stops the container, instead of `start.sh --stop`. The old way still works.
- **Light or dark:** the app, Firefox and the keyring dialog follow your desktop, or `CLAUDE_THEME` in `.env`.

## Changed

- **Home folder:** `~/claude-desktop-home` (`CLAUDE_HOME`) instead of `claude-home/` in the clone, readable only by you.
- **Projects folder:** shared only if `PROJECTS_DIR` is set. Before, the parent folder of the clone was always shared.
- `start.sh` refuses folders that would break the isolation, checks the Wayland socket and the SELinux policy, and fills in missing values in `.env`.
- The shared folders moved from `compose.yaml` to `compose.projects.yaml` and `compose.sessions.yaml`. `start.sh` adds them when needed.
- README: quick start for Fedora, AlmaLinux 10 and RHEL 10, folders, signing in, more troubleshooting.
