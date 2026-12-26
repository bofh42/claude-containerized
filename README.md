# Claude Desktop in a container

Run the Claude Desktop app in a rootless Podman container while its window shows up on your host's Wayland desktop.

See [CHANGES.md](CHANGES.md) for the changes compared to [jmevel/claude-containerized](https://github.com/jmevel/claude-containerized), which this repo is forked from.

On SELinux systems (Fedora, RHEL), SELinux stays **enforcing** the whole time.

The app sees only these parts of your machine:

- its own home folder, `~/claude-desktop-home`
- your projects folder, only if you set one, mounted at the same path as on the host
- your Code tab sessions and their transcripts, shared with the host app, but only without a [profile](#profiles) (see [Your data](#your-data))

Everything else in your home folder stays out of reach.

```
┌──────────────── host (Fedora, SELinux enforcing) ────────────────┐
│                                                                  │
│  KWin / GNOME compositor  ◄── Wayland socket ──┐                 │
│  (unconfined_t)        /run/user/1000/wayland-1│                 │
│                                                │                 │
│  ┌──── container (claude_desktop.process) ─────┴─────────────┐   │
│  │  claude-desktop  (Electron, --ozone-platform=wayland)     │   │
│  │                                                           │   │
│  │  /home/claude         ◄── ~/claude-desktop-home           │   │
│  │    .config/Claude/claude-code-sessions ◄── same on host * │   │
│  │    .claude/projects    ◄── ~/.claude/projects *           │   │
│  │  $PROJECTS_DIR        ◄── same path as on host, if set    │   │
│  └───────────────────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────────────────┘
```

\* Not with a profile such as `frontend`: the container then keeps its own sessions in `~/claude-desktop-home`.

---

## Requirements

- A Linux desktop running a **Wayland** session
- `podman` and a provider for `podman compose`. Fedora installs only `podman`, so add one: `sudo dnf install podman-compose`. On AlmaLinux and RHEL, see [EL10](#on-almalinux-10-and-rhel-10).

Only if SELinux is enforcing (Fedora, RHEL, CentOS; check with `getenforce`):

- `udica`, for its policy templates: `sudo dnf install udica`
- `sudo`, once, to load the SELinux module

### Without SELinux

On a distro without SELinux (Ubuntu, Debian, Arch, …), skip `selinux/install.sh` entirely. `compose.yaml` works unchanged: Podman ignores the `label=type:…` option and the `:Z` volume suffixes when SELinux is off.

On Ubuntu and Debian, Podman applies its default AppArmor profile instead. That profile isn't known to block the Wayland socket, but this setup has only been tested on Fedora and AlmaLinux.

You do lose a layer of protection. Without SELinux, the container is held back only by namespaces, dropped capabilities and the volumes you mount, with no second barrier if the app escaped the container.

## Files

| Path | Purpose |
|---|---|
| `Dockerfile` | Debian 12 image with Claude Desktop from Anthropic's official APT repository |
| `compose.yaml` | Container definition: Wayland socket, volumes, SELinux label, dropped capabilities |
| `compose.projects.yaml` | Shares `PROJECTS_DIR`. `start.sh` adds it if that is set |
| `compose.sessions.yaml` | Shares the Code tab sessions with the host app. `start.sh` adds it if no profile is set |
| `profiles/` | Optional settings that are built into the image, see [Profiles](#profiles) |
| `.env.example` | Template for `.env`: your folders and the profile. `.env` itself is git-ignored. |
| `selinux/claude_desktop.cil` | The SELinux policy for the container |
| `selinux/install.sh` | Loads (or reloads) that policy |
| `claude-start.sh` | Runs inside the container: opens the keyring, then the app |
| `claude-desktop.sh` | Runs inside the container: starts the app with the flags it needs |
| `claude-theme.sh` | Runs inside the container: sets light or dark |
| `start.sh` | Starts the container, or brings the window back if it's already running |
| `stop.sh` | Stops the container |
| `install-desktop-entry.sh` | Adds a "Claude (containerized)" launcher to your application menu |

---

## Quick start on Fedora

```bash
sudo dnf install podman-compose udica
```

```bash
./selinux/install.sh
```

```bash
./start.sh
```

`start.sh` creates `.env` and all shared folders, builds the image on the first run (a few minutes) and opens the window. The steps below are the same thing by hand.

### On AlmaLinux 10 and RHEL 10

`podman-compose` isn't in the distribution's own repositories. Add this one, then follow the quick start above:

```bash
sudo dnf install https://bofh42.de/repos/redhat/bofh42-release.el10.noarch.rpm
```

Or use [EPEL](https://docs.fedoraproject.org/en-US/epel/), which also has `podman-compose`.

A stock Workstation has no Podman either; `podman-compose` installs it as a dependency.

Tested on AlmaLinux 10.3 with GNOME, not on RHEL itself.

### Folders

| On the host | In the container | |
|---|---|---|
| this clone | not mounted | only code, safe to delete and clone again |
| `~/claude-desktop-home` (`CLAUDE_HOME`) | `/home/claude` | permanent: sign-in, settings, keyring, SSH key, Firefox profile. Keep it private. |
| `PROJECTS_DIR`, for example `~/claude-desktop-projects` | same path as on the host | your projects, shared only if you set it |
| – | everything else | gone after `./stop.sh` |

Set both in `.env`, the paths may start with `~`. `start.sh` refuses combinations that would break the isolation: your whole home folder, folders that contain this clone, or one folder inside the other.

**Copy files into the shared folder, don't move them.** A moved file keeps its old SELinux label, and the container can't read it until the next start.

---

## Setup

### 1. Configure `.env`

`.env` holds your own values, so it's git-ignored. It's optional: without it, no profile is set and no projects folder is shared. To change something, create it from the template and edit it:

```bash
cp .env.example .env
```

| Variable | What it is |
|---|---|
| `CLAUDE_HOME` | Home folder of the container. Default: `~/claude-desktop-home` |
| `PROJECTS_DIR` | Your projects folder, for example `~/claude-desktop-projects`. It's mounted at the same path inside the container, so Code tab sessions point to the same folders on both sides. Empty: not shared. |
| `CLAUDE_PROFILE` | Empty, or a [profile](#profiles) such as `frontend` |
| `CLAUDE_THEME` | `dark` or `light`. Empty: like your desktop, or dark if it doesn't report a setting. |

`start.sh` adds the rest (`PUID`, `PGID`, `WAYLAND_SOCKET`), but always takes those from your current session. Restart after a change: `./stop.sh`, then `./start.sh`.

**The Wayland socket can have another name on the host** (KDE often uses `wayland-1`). `compose.yaml` mounts it as `wayland-0` inside the container. Don't change the `wayland-0` there.

**Light or dark:** `start.sh` asks your desktop and passes the answer to the container, which has no access to your desktop's settings itself. If you switch while Claude is running, click the menu entry (or run `./start.sh`) again.

### 2. Load the SELinux policy (SELinux systems only)

```bash
./selinux/install.sh
```

Run it again whenever you edit `selinux/claude_desktop.cil`.

### 3. Build and start

```bash
./start.sh
```

The first start builds the image. The Claude window opens on your desktop once you've answered the keyring dialog. Stop it with:

```bash
./stop.sh
```

Use `start.sh` rather than `podman compose up`: it adds the shared folders that you configured, and creates them first. If a mount point is missing, Podman creates it as the container's root user, and the app fails with `Failed to get 'logs' path`. A plain `podman compose up` shares only `CLAUDE_HOME`.

### 4. Add a launcher to your desktop (optional)

```bash
./install-desktop-entry.sh
```

This adds **Claude (containerized)** to your application menu, with the official Claude icon taken from the image. To put it in your favorites:

- **KDE Plasma:** right-click it in the menu, then choose **Pin to Task Manager** or **Add to Favorites**.
- **GNOME:** right-click it, then choose **Pin to Dash**.

What a click does (it runs `start.sh`):

- **Container stopped:** starts it in the background.
- **Container already running:** asks the app to show its window again, for example after you closed it to the tray. The app allows only one instance, so this never opens a second copy.
- **Right-click → Stop container:** stops and removes the container. Your data stays in `~/claude-desktop-home`.

Output goes to `~/.local/state/claude-desktop-container.log`. If something fails, you get a desktop notification pointing to that log.

The launcher stores this folder's absolute path, so run the script again if you move the folder. To remove the launcher:

```bash
./install-desktop-entry.sh --uninstall
```

**If you also have the regular Claude app installed on the host:** both report the same window ID (`com.anthropic.Claude`). Your taskbar may therefore show the container's window under the host app's icon. It still works; it's just labeled as the host app.

---

## How the SELinux part works

By default, a Podman container runs as `container_t`, and that type is not allowed to talk to your desktop's Wayland compositor. The two usual workarounds are both bad:

- `--security-opt label=disable` turns off SELinux protection for the container.
- `setenforce 0` turns SELinux off for the whole system.

Instead, `compose.yaml` runs the container under a custom type:

```yaml
security_opt:
  - label=type:claude_desktop.process
```

That type is defined in `selinux/claude_desktop.cil`. It starts from udica's `container` template, so it keeps everything a normal container has:

- MCS category separation, so it can't touch other containers' files
- no access to host files beyond its volumes

On top of that it adds only what the app needs:

| Rule | Why |
|---|---|
| `user_tmp_t` sock_file write | Open the Wayland socket in `/run/user/$UID` |
| `unconfined_t` unix_stream_socket connectto | Connect to the compositor process |
| `tmpfs_t` / `user_tmp_t` file open/read/write/map | Shared-memory buffers (window pixels, keymaps, cursors) and Chromium's memfd regions. Needed because the `domain_can_mmap_files` boolean is off. |
| `net_container` | The same network access a normal Podman container has (HTTPS, QUIC over UDP) |
| `dri_device_t` | GPU acceleration. Only used if you pass `/dev/dri` into the container. |
| `container_file_t` | Read/write the mounted volumes, which `:Z`/`:z` relabel |

For tighter network access (HTTP/HTTPS only), see the comment at the top of the `.cil` file. Be aware this breaks `git` over SSH and MCP servers on other ports.

### When something is denied

```bash
sudo ausearch -m avc -ts recent | grep claude_desktop
```

Each line names the permission (`{ open }`), the source type (`claude_desktop.process`) and the target type (`tcontext=…:tmpfs_t`). Add the narrowest matching `allow` rule to `selinux/claude_desktop.cil`, then rerun `./selinux/install.sh`.

### Launch flags

The image starts the app with these flags (in `claude-desktop.sh`, which every start goes through):

| Flag | Why |
|---|---|
| `--ozone-platform=wayland` | Draw through Wayland directly, without needing XWayland |
| `--no-sandbox` | Chromium's own sandbox needs user namespaces and capabilities that a rootless, `cap_drop: ALL` container doesn't give it. The container and its SELinux domain take its place. |
| `--password-store=gnome-libsecret` | Keep your sign-in in the container's keyring. See [The keyring catch](#the-keyring-catch). |

After changing them, run `podman compose build`.

---

## Profiles

A profile builds enforced Claude Desktop settings into the image. They belong to root in `/etc`, so neither the app nor a setting in its home folder can change them. Without a profile, nothing is enforced.

### `frontend`: Chat and Code only over SSH

In `.env`:

```ini
CLAUDE_PROFILE=frontend
```

Then restart. The first start with a new profile builds its image.

```bash
./stop.sh
```

```bash
./start.sh
```

| Off | On |
|---|---|
| Code sessions in the container | Chat |
| Cowork on this computer | Code sessions on other machines over SSH |
| Desktop extensions and local MCP servers | |
| Computer use, quick write, Remote Control | |
| Built-in browser in chat, external sites in the Browser pane | |

It doesn't share the Code tab sessions and transcripts of the host. A projects folder is normally not needed; if you do set `PROJECTS_DIR`, it's shared, for example to attach files in chat.

**SSH key:** the app uses `~/claude-desktop-home/.ssh/`, not your own `~/.ssh`. Create a key for it, with a passphrase, and add the public key to `~/.ssh/authorized_keys` on the server:

```bash
podman exec -it claude-desktop ssh-keygen -t ed25519
```

```bash
podman exec claude-desktop cat /home/claude/.ssh/id_ed25519.pub
```

**Not covered:** cloud sessions and Cowork in the cloud. Only an admin of your Claude organization can turn those off.

### Good to know

- **After editing a profile,** run `podman compose build`, then restart.
- **Your own profile:** create `profiles/<name>/etc/`. Its content is copied to `/etc` in the image: `claude-desktop/managed-settings.json` for the app, `claude-code/managed-settings.json` for the Code tab. An optional `profiles/<name>/compose.yaml` can add mounts.

---

## Signing in

The sign-in with Google or your company's SSO opens a browser; the one with email starts in the app itself. The container can't open your host's browser, so the image contains Firefox. It opens inside the container; when it asks to open the link with Claude, allow it. Its profile is in `~/claude-desktop-home/`, separate from your own Firefox. Links in the app open there too.

Security keys and passkeys of your host don't work in this Firefox.

---

## The keyring catch

Keeping you signed in across restarts hits two separate problems. Both come from the same thing: the container has no desktop session. The first is handled for you; the second needs one manual step.

### 1. Without a flag, the app doesn't use the keyring at all (handled)

**Symptom without the fix:** you have to sign in again every time the container starts. `~/claude-desktop-home/.config/Claude/logs/main.log` shows:

```
[safeStorage] isEncryptionAvailable=false on linux at startup (backend=basic_text) — session will not persist
[oauth-v2] safeStorage not available, tokens will not persist
```

**Why:** Electron chooses where to store secrets based on the `XDG_CURRENT_DESKTOP` variable (GNOME uses the keyring, KDE uses KWallet). That variable isn't set inside the container, so Electron falls back to `basic_text`: plaintext with a fixed, publicly known key. Claude refuses to store sign-ins that way, so it keeps you signed in only until the app closes.

**Fix:** `claude-desktop.sh` launches the app with `--password-store=gnome-libsecret`, which tells Electron to use the container's GNOME keyring. Nothing to do, unless your image was built before this flag was added. Then rebuild it:

```bash
podman compose build
```

### 2. The keyring asks for its password on every start (one manual step)

**Symptom:** every time the container starts, a dialog asks for the password of your **keyring**. The Claude app on your host never asks.

**Why:**

- **On the host:** the app stores its sign-in token in your desktop's secret store (KWallet or GNOME Keyring). Your login password unlocks that store automatically when you log in.
- **In the container:** the Debian package pulls in `gnome-keyring`. The container's private D-Bus session starts it on demand. Nothing unlocks it, because there's no desktop login inside the container. So it asks you every time.

The dialog comes up before the Claude window, which opens once you answer it.

If you cancel the dialog, the keyring stays locked and the app can't read or save your sign-in.

**Fix:** give the container's keyring an **empty password**. gnome-keyring then unlocks it without asking.

1. Stop the container:

   ```bash
   ./stop.sh
   ```

2. Delete the existing keyring. You'll sign in to Claude once more afterwards.

   ```bash
   rm ~/claude-desktop-home/.local/share/keyrings/*.keyring ~/claude-desktop-home/.local/share/keyrings/default
   ```

3. Start the container, with the launcher or with:

   ```bash
   ./start.sh
   ```

   Sign in to Claude. When it asks you to choose a password for the new keyring, leave both fields **empty** and confirm storing it unencrypted.

**What you give up:** the token is then stored unencrypted in `~/claude-desktop-home/.local/share/keyrings/`. It's protected by:

- the folder's `700` permissions (readable only by you)
- the container's SELinux label
- your disk encryption, if you have it

That's about the same protection the token has on your host: any program running as your user can already ask your unlocked KWallet for it.

**Alternatives that are worse:**

- **Forwarding your host's D-Bus session so the app uses your real KWallet.** This would also let the container read every other secret you've stored, which undoes the isolation.
- **Electron's `--password-store=basic` flag.** This is the `basic_text` fallback from problem 1. It only scrambles the token with a fixed, publicly known key, and Claude refuses to keep you signed in with it.

---

## Updating Claude Desktop

The app may say an update is available. **Don't use the in-app update button.** The package is installed by apt as root, and the app runs as an unprivileged user, so the update either fails or is lost the next time the container is recreated.

`stable` in the Dockerfile is a release channel, not a fixed version. The image contains whatever was newest when it was built. A plain rebuild reuses Podman's cached `apt-get` step, so rebuild without the cache:

```bash
podman compose build --no-cache
```

```bash
./stop.sh && ./start.sh
```

You stay signed in across the rebuild: your sign-in lives in `~/claude-desktop-home/`, not in the image.

After updating this repo with `git pull`, rebuild the image too; `start.sh` only builds it if it's missing:

```bash
podman compose build && ./stop.sh && ./start.sh
```

To see the installed version while Claude is running:

```bash
podman exec claude-desktop dpkg-query -W claude-desktop
```

---

## Your data

The container has its own app data, separate from the host app's, except for Code tab sessions: without a [profile](#profiles), both share them.

| | Host | Container (on disk) |
|---|---|---|
| Desktop app data, settings, MCP config | `~/.config/Claude/` | `~/claude-desktop-home/.config/Claude/` |
| Code tab session list | `~/.config/Claude/claude-code-sessions/` | **shared:** the host folder, mounted. Not with a profile. |
| Claude Code transcripts | `~/.claude/projects/` | **shared:** the host folder, mounted. Not with a profile. |
| Claude Code settings, skills | `~/.claude/` | `~/claude-desktop-home/.claude/` |
| App logs | `~/.config/Claude/logs/` | `~/claude-desktop-home/.config/Claude/logs/` |

- **Chat tab conversations** live on Anthropic's servers. They appear in both apps as soon as you sign in with the same account.
- **Code tab sessions** are stored locally. Without a profile, `compose.sessions.yaml` mounts the host's session folders into the container, so both apps see the same list, and a session started in one can be continued in the other.

Sessions work on both sides because the projects folder is mounted at the same path as on the host (`PROJECTS_DIR`). A session records its folder as an absolute path, and Claude Code names a session's transcript folder after that path.

Things to know:

- **Don't open the same session in both apps at the same time.** Both would write to the same files.
- **Some sessions open on one side only.** Both apps list all sessions, but the container can't open a session whose folder is outside `PROJECTS_DIR`, and the host can't open a session without a project folder (a "scratch" session) started in the container: its folder is in `~/claude-desktop-home/`.

---

## Security notes

- **Volumes:** `CLAUDE_HOME` uses `:Z`, a label private to this container. `PROJECTS_DIR` also uses `:Z`, which relabels your **whole projects folder** for this container only. If other containers mount anything from that folder, switch it to `:z` (lowercase, shared label).
- **Shared sessions (only without a profile):** `~/.config/Claude/claude-code-sessions` and `~/.claude/projects` use `:z`, a shared label, so the host app keeps working with them. The container can read and write **all** your Code tab sessions and Claude Code transcripts, including those of projects outside `PROJECTS_DIR`. With a profile such as `frontend`, neither folder is mounted and the container has its own sessions in `~/claude-desktop-home/`. For the same without a profile, remove the two lines from `compose.sessions.yaml`.
- **Capabilities:** the container runs with `cap_drop: ALL` and `userns_mode: keep-id`. Inside it you are your own UID, never root.
- **Socket mount:** the Wayland socket is mounted read-only. Clients can still connect, but can't replace or remove the socket.

## Troubleshooting

| Problem | Check |
|---|---|
| Nothing happens when the sign-in should open a browser (Google, company SSO) | The image has no browser. Rebuild it: `podman compose build` |
| The window stays white | The keyring dialog is hidden behind it: press Alt+Tab. Images built with `claude-start.sh` ask before the window opens. |
| `looking up compose provider failed` | `sudo dnf install podman-compose`. On AlmaLinux and RHEL, [add a repository](#on-almalinux-10-and-rhel-10) first. |
| `SELinux relabeling of /home/you is not allowed` | A folder in `.env` is your home folder. `./start.sh` checks that. |
| `Failed to get 'logs' path` | Parts of `~/claude-desktop-home` belong to the container's root user. `./start.sh` repairs that. |
| The window never appears | `WAYLAND_SOCKET` in `.env` points at the right socket; `sudo ausearch -m avc -ts recent \| grep claude_desktop` |
| `Failed to connect to Wayland display` | The socket path is wrong, or the policy isn't loaded: `sudo semodule -l \| grep claude_desktop` |
| Can't sign in or reach claude.ai | Look for `name_connect` denials. Make sure `net_container` is in the policy and was installed. |
| Asks for the keyring password on every start | See [The keyring catch](#the-keyring-catch) |
| Signed out on every restart | Look for `backend=basic_text` in `~/claude-desktop-home/.config/Claude/logs/main.log`: the image lacks `--password-store=gnome-libsecret`, so rebuild it. See [The keyring catch](#the-keyring-catch). |
| "Update available" | Rebuild with `--no-cache` (see [Updating](#updating-claude-desktop)) |
| Clicking the launcher does nothing | Check `~/.local/state/claude-desktop-container.log`. On Wayland, the desktop may only highlight the window in the taskbar instead of bringing it to the front. |
| The launcher points to the wrong folder | You moved the project. Run `./install-desktop-entry.sh` again. |
| The window appears under the host Claude app's icon | Expected when the regular Claude app is also installed: both use the same window ID. |
