# dotfiles

> Here be dragons 🐉

My personal dotfiles, including my system setup and the recipes and aliases I
use day to day. macOS is the primary workstation target, Ubuntu workstations use Homebrew
for the same CLI tools.

## Setup

### New device

Run [`bootstrap/install.sh`](./bootstrap/install.sh). It will:

1. Clone this repo from Forgejo to `~/workspace/self/dotfiles` using the existing SSH setup
2. Install Homebrew (if missing) and `brew install mise`
3. Link the device file to `~/.config/mise/miserc.toml`, seed local overrides, and link the runtime Mise config and global tasks
4. Run `mise bootstrap --yes --force-dotfiles` (packages, symlinks, tools, login shell, macOS defaults, extras)

### Devices and modules

Each device has a file in [`devices/`](./devices), named after its short hostname
(pick another with `DEVICE=<name> bootstrap/install.sh`). It turns on `auto_env`,
so the OS module loads by itself, and lists the device's machine modules:

```toml
# devices/sagittarius-a.toml
auto_env = true
env = ["ubuntu-26.04", "linux-desktop", "computer-use"]
```

| Module | Loaded | Covers |
|--------|--------|--------|
| [base](./mise.toml) | inside this repo | Dotfiles, Homebrew formulae and fonts for every device |
| [`macos`](./mise.macos.toml) | on macOS | macOS formulae and app casks, macOS defaults, [`bootstrap/tasks/setup/macos`](./bootstrap/tasks/setup/macos) |
| [`linux`](./mise.linux.toml) | on Linux | apt basics (zsh, build libraries), login shell |
| [`ubuntu-26.04`](./mise.ubuntu-26.04.toml) | device file, Ubuntu 26.04 only | Links the [runtime Erlang settings](./mise/config.ubuntu-26.04.toml); source fallback stays enabled |
| [`linux-desktop`](./mise.linux-desktop.toml) | device file | Tailscale, Cursor, Helium (apt), Zen, Obsidian, Smile, Secrets, KeePassXC (Flatpak), automatic light/dark mode (Night Theme Switcher), T3 Code (pinned so it updates itself), Docker (apt), Claude Code, Codex, Cursor CLI and Zed (Homebrew casks), Mac-style keyboard (xremap + GNOME shortcuts + Mac layouts), lid and sleep policy, via [`bootstrap/tasks/setup/linux`](./bootstrap/tasks/setup/linux) |
| [`computer-use`](./mise.computer-use.toml) | device file | An agent desktop for AI agents next to GNOME: headless Sway, VNC on localhost, the Cua Driver daemon and its MCP server for Claude Code and Codex, agent-only Zen and Helium profiles, via [`agent-desktop/`](./agent-desktop) and [`bootstrap/tasks/setup/computer-use`](./bootstrap/tasks/setup/computer-use). Needs `linux-desktop` (`env = ["linux-desktop", "computer-use"]`) |

The root `mise.toml` and `mise.<module>.toml` files describe setup. They load
inside this repo, or with `mise -C "$DOTFILES_PATH" ...`. The files under
[`mise/`](./mise) provide runtime tools, settings, environment variables, and
hooks in every directory through links in `~/.config/mise/`.

The Linux desktop module also links `mise/config.linux-desktop.toml`, which
keeps xremap available outside this repo.

All tasks are executable files. Global tasks live in `mise/tasks/`, linked to
`~/.config/mise/tasks`. Repo tasks live in `bootstrap/tasks/`, selected by
`[task_config].includes`. Each setup module calls its own `setup:*` task from
its final hook. These setup tasks run only inside this repo. `setup:atlas` is
the exception: you run it yourself, and it sets up Atlas over SSH (see
[Atlas](#atlas-minimal-setup)).

Select `ubuntu-26.04` only for devices that run Ubuntu 26.04. Remove or review
this module when the device changes OS release. Mise does not detect this
[Erlang binary target](https://mise.jdx.dev/lang/erlang.html#how-mise-installs-erlang)
automatically. Other Linux releases keep Mise's default target selection.

Machine-specific values in the `linux-desktop` module, to adjust for another machine or place:

- **Keyboard device.** The keyboard service pins the internal keyboard by its
  `/dev/input/by-path` name in [`xremap/mac-keyboard.service`](./xremap/mac-keyboard.service).
  Never select it by device name (the trackpad shares it).
- **Location.** GNOME needs a location for sunrise and sunset (Night Theme Switcher's light/dark
  switching and Night Light). Macs have no GPS, and the Wi-Fi lookup (beaconDB) may find no
  match; its IP-based guess is too coarse for GNOME. Give geoclue a fixed location in a
  git-ignored `.geolocation.local` at the repo root, four lines: latitude, longitude, altitude
  and accuracy in metres (`#` comments allowed). The extras install it as `/etc/geolocation`.
- **Docker.** Docker Engine comes from Docker's apt repository as a system service, and
  the extras add you to the `docker` group, so `docker` works without `sudo` after the next login.
- **Updates that bypass Homebrew.** xremap is a mise tool from the module (update it with
  `mise up -C ~/workspace/self/dotfiles`; the keyboard service runs mise's `latest`).
  GNOME Shell updates the xremap and Night Theme Switcher extensions. T3 Code updates
  itself; its cask is pinned so `brew upgrade` leaves it alone.

Sagittarius A* has an opt-in [local battery reserve policy](./bootstrap/linux/battery-reserve/README.md)
for closed-lid server use: suspend at 20% on battery, preserving the GNOME session.
Its root lid guard blocks ordinary sleep and sleep-key handling while closed;
the reserve policy keeps its explicit inhibitor bypass. Opening releases the guard.
The Linux desktop bootstrap maintains an existing installation; opt in on a fresh
MacBookPro16,1 with `DOTFILES_BATTERY_RESERVE=1` (or explicitly skip with `0`).
Its reviewed installer, configuration, measured hardware test and rollback live there.

The same hardware can opt in to the [Quiet fan adapter](./bootstrap/linux/mac-quiet-fans/README.md)
with `DOTFILES_MAC_QUIET_FANS=1`. It adapts neofand's selected Quiet curve to
`macsmc_hwmon`; it is separate from the battery policy. Default bootstrap only
maintains an already enabled installation. Its live installation is verified;
reboot and suspend behavior remain untested.

#### Password managers (Linux desktop)

The desktop extras install GNOME Secrets and KeePassXC as user Flatpaks from
Flathub, the Linux install method recommended by both upstream projects.
Open Secrets from the app launcher or run `flatpak run --user org.gnome.World.Secrets`.
Secrets does not support passkey authentication.

The whole KeePassXC app is installed to get its official bundled `keepassxc-cli`.
The Linux desktop extras copy [the shell launcher](./bootstrap/linux/bin/keepassxc-cli)
into `~/.local/bin/keepassxc-cli`; run `keepassxc-cli --help` to see its commands.
This is not the third-party Python `kpxc-cli`. macOS keeps its native CLI.
Both apps update through the existing `m update:all` Flatpak step.

#### Sagittarius A*: network and LUKS remote unlock

Host `sagittarius-a` runs Ubuntu 26.04.1 with T2 kernel `7.3.0-3-t2-resolute`
as of 2026-10-23. Its root filesystem is inside LUKS; `/boot` is separate and
unencrypted. The configuration below lives on the host. The dotfiles bootstrap
does not provision it.

**Network configuration.** Normal Ubuntu uses NetworkManager with Netplan
integration. Wi-Fi profile `p` (UUID `746ba88f-c43b-4285-9a6c-70f1984ee477`)
uses interface `wlp5s0`, autoconnect, and persistent manual IPv4 settings.
Read the saved profile and its Netplan sources for the current address, gateway,
and DNS; do not assume DHCP.

Early boot has a separate address source:
`/etc/systemd/network/20-initrd-unlock.network` (mode `0644`). It configures
`wlp5s0` with static IPv4, gateway, and DNS, with `DHCP=no`,
`IPv6AcceptRA=no`, and `LinkLocalAddressing=no`. Keep these values consistent
with the normal Wi-Fi profile. There is no shared configuration source yet.
When the address changes, update both sources and rebuild the applicable
initramfs images. Use `<unlock-ip>` below for the address in the early network
configuration; the deployment address is not a fixed property of this host.

**Before disk unlock.** Dracut starts Wi-Fi and OpenSSH before LUKS unlock.
Root SSH listens on port `2222`, accepts public keys only, and forces
`/usr/bin/systemd-tty-ask-password-agent --query`. Forwarding is disabled.
Replace `<unlock-ip>` with that configured address and connect with an authorized key:

```bash
ssh -p 2222 'root@<unlock-ip>'
```

Enter the disk passphrase at the forced prompt. Normal SSH and Tailscale are
separate services that run after unlock. Tailscale has not been verified as a
pre-unlock transport. This setup uses Dracut and OpenSSH, not
`dropbear-initramfs`.

Persistent Dracut configuration is `/etc/dracut.conf.d/90-remote-unlock.conf`.
The modules are `46sshd`, `/usr/lib/dracut/modules.d/47unlock-wifi`, and
`/usr/lib/dracut/modules.d/99zzunlock-sanitize`. Wi-Fi settings are in
`/etc/dracut-sshd/initrd-wifi.conf` (mode `0600`), and its service source is
`/etc/dracut-sshd/initrd-wifi.service` (mode `0644`). The Wi-Fi credential must
be in the unencrypted boot image so Wi-Fi can connect before encrypted root is
available. Do not copy the credential into this repo or logs.

**Repair completed on 2026-10-23.** The early Wi-Fi settings still selected an
old network. The early network file had mode `0600`, which caused
systemd-networkd to report `Permission denied`. The repair selected SSID `p`
with its saved credential, set the early static network values to match the
normal profile, and corrected the network and Wi-Fi service file permissions.
Normal Ubuntu's saved manual IPv4 configuration, active address, route, and SSH
access were verified. SSH policy, authorized keys, disk credentials, and LUKS
slots did not change.

Both `/boot/initrd.img-7.2.11-3-t2-resolute` and
`/boot/initrd.img-7.3.0-3-t2-resolute` were rebuilt. Each candidate was unpacked
and checked before atomic replacement. Checks passed for Wi-Fi and static
network settings, networkd-readable files, private credential permissions,
unchanged SSH policy and keys, enabled SSH/Wi-Fi/networkd units, required
executables and Broadcom firmware, sanitized account password fields, crypttab
without a key file, and SSH daemon syntax. The generic fallback image was not
modified.

Root-only backups of the source configuration and original T2 images are in
`/var/backups/remote-unlock-20261023T121516Z`. Host-local evidence is in
`/home/oji/audit-remote-unlock.py` and `/home/oji/audit-remote-unlock.log`, plus
`/home/oji/repair-remote-unlock.py` and `/home/oji/repair-remote-unlock.log`.
The repair log ends in `SUCCESS`; no repair processes or temporary candidate
images remained. The repair helper contains one-time deployment settings. It
is not a configurable provisioning tool.

**Reboot test pending.** Image checks passed, but no reboot was performed after
the repair. End-to-end remote unlock is not yet proven. Keep a local-unlock
recovery path available, then check:

1. Check the router's DHCP exclusion or reservation for the configured static
   address. This was not configured or verified. A ping/neighbor probe found no
   responding host at that address at the time; it does not prevent a later
   address conflict.
2. Reboot and verify early Wi-Fi association and public-key SSH authentication
   on port `2222` at `<unlock-ip>`.
3. Enter the LUKS passphrase through the forced prompt and verify the transition
   to normal Ubuntu, including normal SSH and the saved network configuration.

#### Sagittarius A*: Forgejo runner

Sagittarius A* runs a Forgejo runner from [Island](https://forge.ojizero.dev/ojizero/island)
(Compose project `forge`, profile `sagittarius-a`, Docker context `default`).
Docker starts its containers at boot through their `restart: unless-stopped`
policy, so there is no unit or autostart entry for it. It needs:

- Docker enabled, from the `linux-desktop` module.
- The machine kept awake: the closed-lid guard (`DOTFILES_BATTERY_RESERVE=1`
  in `mise/config.local.toml`) holds a system inhibitor with no login.
- The disk unlocked after each power-on (`mise linux:unlock sagittarius-a`).
  Until then, nothing starts.

A container stopped with `docker stop` or `docker compose stop` stays stopped
at boot. Start it again with `docker --context default compose up -d` in
`~/.local/share/island/forge`.

#### The computer-use module

AI agents keep running in GNOME (for example in T3 Code). They drive apps in a second
desktop, a headless Sway that only they use, through the [Cua Driver](https://cua.ai/docs/cua-driver).
GNOME stays your desktop, and its screen can stay locked. Four systemd user services run it
while your user manager runs (that is, while you are logged in to GNOME):

| Service | Runs |
|---------|------|
| `agent-desktop` | Headless Sway, 1920x1080, no XWayland, software rendering ([`sway.conf`](./agent-desktop/sway.conf)) |
| `agent-desktop-bus` | A private D-Bus session bus for everything in the agent desktop |
| `agent-desktop-vnc` | wayvnc on `127.0.0.1:5900` |
| `agent-desktop-cua` | `cua-driver serve` on `$XDG_RUNTIME_DIR/agent-desktop/cua-driver.sock` |

`systemctl --user restart agent-desktop` restarts all four; `stop` and `start` work the same way.

- **Connect an agent.** Agents use the daemon's socket:
  `cua-driver mcp --socket /run/user/$UID/agent-desktop/cua-driver.sock`. The setup registers this
  MCP server as `cua-driver` for Claude Code (user scope) and Codex. Do not use a bare
  `cua-driver mcp`: on Linux it starts its own runtime in the agent's environment, which is GNOME.
- **Watch it, or sign in to sites.** Tunnel VNC over SSH or Tailscale, then open a VNC viewer on
  `localhost:5900`: `ssh -L 5900:localhost:5900 <this machine>`.
- **Run an app in the agent desktop yourself.**
  `~/.config/agent-desktop/run <command>` runs a command with the agent desktop's environment.
- **Clean environment.** [`agent-desktop/run`](./agent-desktop/run) starts every service from an
  empty environment, so nothing leaks in from GNOME or T3 Code (`DISPLAY`, GNOME's bus,
  `ELECTRON_RUN_AS_NODE`). It gives the services the Sway display, the private bus, their own
  runtime directory (`$XDG_RUNTIME_DIR/agent-desktop/runtime`) and agent-only XDG folders in
  `~/.agent-desktop`. On GNOME's bus the driver's accessibility signal would start Orca, and in the
  shared runtime directory the agent desktop's document portal, gvfs and keyring would collide with
  GNOME's. Never import the agent desktop's variables into the user manager
  (`systemctl --user import-environment`): GNOME shares it.
- **Separate profiles.** Native apps get their own profiles from the agent XDG folders, so one copy
  can run in each desktop at the same time. dconf and the keyring are separate too. Flatpak apps
  ignore these folders, so the agent desktop has launchers first on its `PATH`, plus matching
  desktop entries: `zen` opens the profile `~/.var/app/app.zen_browser.zen/agent-desktop`, and
  `helium` opens `~/.agent-desktop/config/net.imput.helium` and keeps passwords in the profile.
  Your GNOME profiles stay untouched.
- **Flatpak apps and accessibility.** AT-SPI knows a Flatpak app (Zen) by the pid of its
  `xdg-dbus-proxy`, not the pid that owns its window. Pass the proxy's pid (from `list_apps`) with
  the window's `window_id` to `get_window_state` and element actions, and the window's own pid to
  typing and keys (`delivery_mode: "foreground"`).
- **Recordings.** Over one MCP connection, `start_recording` with `record_video: true` writes an
  H.264 `recording.mp4` and per-step evidence; `cua-driver recording render <dir> <out.mp4>` makes a
  zoom-on-click video. Recording stops when the MCP client disconnects.
- **Updates.** The apt packages update with the system. The Cua Driver has no apt package or Homebrew
  formula: the setup installs it once into `~/.cua-driver` (`~/.local/bin/cua-driver`), and
  `cua-driver update --apply` updates it (`cua-driver check-update` checks; every release is marked
  pre-release on GitHub, and releases come often). The daemon service restarts on the new version.
  Telemetry is off (`cua-driver telemetry disable`).
- **Not covered yet.** Snap apps (Firefox, Thunderbird) only start on a private bus inside a systemd
  scope named `snap.<snap>.<app>-<uuid>`, so they do not run in the agent desktop. Sway uses software
  rendering, because the GPU render node is only granted to the active seat. After a reboot nothing
  starts until you log in to GNOME: the disk is encrypted and auto-login and linger are off.

### Atlas (minimal setup)

Atlas, the Synology NAS (SSH host `atlas`), has no Homebrew, apt, git, or
systemd user manager, so the device modules do not apply. Instead,
[`devices/atlas/`](./devices/atlas) holds a minimal setup: mise, the shared
bash, oh-my-posh and Rex configs, and a Rex server. Run it from this repo on
another machine:

```bash
mise run setup:atlas
```

The task installs mise on Atlas with [mise.run](https://mise.run) into
`~/.local/bin/mise`, then runs `mise bootstrap remote atlas`. That sends
`devices/atlas/` and the shared `bash/`, `oh-my-posh/` and `rex/` (tracked
files only), not the repo, and applies
[`devices/atlas/mise.toml`](./devices/atlas/mise.toml) there. The task does
not use the mise on this machine, because a Homebrew mise cannot run on Atlas.
Atlas keeps copies, not links, so run the task again after you change a shared
file.

| On Atlas | From |
|----------|------|
| `~/.bashrc` | [`devices/atlas/bashrc`](./devices/atlas/bashrc): starts full bash, then loads the shared bashrc |
| `~/.local/share/dotfiles/{bash,oh-my-posh}` | Copies of [`bash/`](./bash) and [`oh-my-posh/`](./oh-my-posh) |
| `~/.config/rex` | A copy of [`rex/`](./rex) |
| `~/.config/mise/config.toml` | [`devices/atlas/config.toml`](./devices/atlas/config.toml): zoxide, oh-my-posh and Rex, nothing else |
| `~/.local/bin/rex-server` | [`devices/atlas/rex-server`](./devices/atlas/rex-server): starts Rex on the tailnet as `atlas-rex` |

Rex comes from mise's `http` backend, because the Rex installer stops on DSM,
which has no `/etc/os-release`. Update the tools on Atlas with `mise up`. A
running Rex server keeps its version until it restarts.

[`devices/atlas/bashrc`](./devices/atlas/bashrc) handles two DSM limits before
and after it loads the shared bashrc:

- DSM gives `/bin/sh` as the login shell and has no `chsh` to change it. That
  is bash, which turns on POSIX mode after it reads the startup files. So an
  interactive `sh` starts `/bin/bash -l` instead. Rex terminals start the login
  shell too, so they get full bash the same way.
- DSM has bash 4.4, which runs only the first entry of the `PROMPT_COMMAND`
  array, and oh-my-posh adds its prompt hook as a second entry. So the wrapper
  joins the entries into one command.

Rex needs one manual step to start at boot: add
[`devices/atlas/rex-server`](./devices/atlas/rex-server) to DSM Task Scheduler
(Control Panel > Task Scheduler > Create > Triggered Task > User-defined
script). Use user `oji`, event Boot-up, and the script
`/var/services/homes/oji/.local/bin/rex-server`. Run the same script over SSH to
start a server that stopped.

On its first start, the server asks to join the tailnet as `atlas-rex`. Approve
it with the link from `rex server tailscale login` on Atlas. Then add Atlas to
your Rex hosts once, from any of your devices:

```bash
rex hosts add atlas https://atlas-rex.<tailnet>.ts.net
```

Your tailnet login is the credential: the server admits only its owner. Atlas
skips `rex terminfo setup`, because its OpenSSH 8.2 is too old for Rex's ssh
guard. Rex terminals on Atlas use `xterm-256color` instead.

### Homebrew

Homebrew packages are declared in `[bootstrap.packages]` (`brew:` formulae,
`brew-cask:` casks), not in a Brewfile. mise installs them itself into Homebrew's
prefix during bootstrap; after that `brew` manages them as usual (on macOS,
`homebrew_metadata` hands mise-installed casks to `brew upgrade`). Install
anything not needed at bootstrap with `brew` directly. Never run
`mise bootstrap packages prune`: it uninstalls every formula the configs don't declare.

Homebrew itself still installs the casks mise can't: app casks on Linux (mise
only installs fonts there) and third-party tap casks on macOS, from the OS extras.

### Existing device

Devices set up before `devices/` (with `MISE_ENV`, dotted `.mise.*` paths and a Brewfile)
migrate once after pulling. The pull breaks the `~/.config/mise/tasks` link, so run the task directly:

```bash
zsh "${DOTFILES_PATH}/mise/tasks/dotfiles/migrate-devices" [device]
```

It moves existing `mise.local.toml` or `.mise.local.toml` overrides to
`mise/config.local.toml`, links the device file and runtime config, and applies
the dotfile links. It removes the old `~/.Brewfile` link, but it does not move
`.local/Brewfile` entries. Add the packages that bootstrap must install to a
setup module such as `mise.macos.toml`, and manage the others with `brew`.
It does not migrate the contents of `~/.local`; see Local configurations below.

After pulling changes, converge with:

```bash
m dotfiles:sync
```

Or step through the migration runbook:

```bash
m dotfiles:pull
mise bootstrap dotfiles apply --dry-run
mise bootstrap dotfiles apply --yes
mise bootstrap --skip repos --yes
m dotfiles:status
```

Do not use `--force-dotfiles` on existing machines unless `mise bootstrap dotfiles status` reports conflicts.

### Fresh VM test (manual)

On a clean macOS VM:

1. Install Xcode CLI tools: `xcode-select --install`
2. Verify SSH access to Forgejo and GitHub, then run `bootstrap/install.sh`
3. Open a new shell and verify:
   - `echo $DOTFILES_PATH` → `~/workspace/self/dotfiles`
   - `m dotfiles:status` exits 0
   - `mise doctor` — no config conflicts
   - Spot-check: `m dns:list`, `ls -la ~/.zshrc` (symlink into repo)

## Usage

### Repo path

All personal repos live under `~/workspace/`. Dotfiles are cloned to:

```
~/workspace/self/dotfiles
```

This path is declared in `mise/config.toml` as `[env].DOTFILES_PATH` and in
`mise.toml` as `[bootstrap.repos]`. The shell files `zsh/zshrc` and `bash/bashrc`
export it too. The installer uses the same path.

### Local configurations

`~/.local` is a real directory owned by the machine. Bootstrap does not link or
replace it. Git reads machine settings from `~/.local/.gitconfig`, and zsh
reads `~/.local/.zprofile` when that file exists.

Older machines can still have `~/.local` linked to this repo's `.local/`.
Before replacing that link, copy all contents, including hidden files, state,
permissions, and internal links, into a new directory. Check the copy and any
active writers before switching paths. Keep the original repo directory as a
backup. It remains gitignored. Bootstrap does not perform this data migration.

AWS config and Homebrew aliases are no longer managed by this repo. Preserve
any machine files behind their old repo links before removing those links.

Per-machine Mise overrides live in `mise/config.local.toml` (gitignored).
Copy from [`mise/config.local.toml.sample`](./mise/config.local.toml.sample), or
let bootstrap seed it. The seed task preserves overrides from the old paths.

Tools that one workspace needs go in that workspace's `mise.toml`, for
example `~/workspace/<org>/mise.toml`. These files are not in this repo.
Mise loads them only under that folder and merges them with the global
and local configs. When two configs set the same tool, the nearer config
wins and its version list replaces the other one. Run
`mise trust` on a new workspace file once. Do not use `~/mise.toml`: it
is a second global config that this repo does not manage.

Shared agent instructions, skill sources, and the Cursor instruction template
live together in [`agents/`](./agents): `AGENTS.md`, `agents.toml`, and
`cursor.mdc.tera`. App-specific settings remain in their app folders.

Private skill sources and trust entries go in `agents/agents.local.toml`
(gitignored, optional). Mise renders `~/.agents/agents.toml` from both files
with [`agents/merge-config.ts`](./agents/merge-config.ts): local values win,
tables merge by key, and arrays concatenate without duplicates. Edit the repo
files, not `~/.agents/agents.toml`, then run `m dotfiles:sync` or
`mise dot apply && m dotfiles:agents`. A mutating `dotagents` command such as
`dotagents add` edits the rendered file, and the next apply overwrites it.

Codex execution-policy rules live under [`codex/rules`](./codex/rules).
Mise links them into `~/.codex/rules` without replacing Codex's machine-local
configuration, credentials, plugins, or runtime state.

### Dotfiles tasks

| Task | Description |
|------|-------------|
| `m dotfiles:pull` | Pull latest changes |
| `m dotfiles:sync` | Pull + apply dotfiles + install tools + packages if configs changed |
| `m dotfiles:status` | Show bootstrap and dotfiles drift |
| `m dotfiles:bootstrap` | Full `mise bootstrap --yes` |
| `m dotfiles:migrate-devices` | One-time move to a `devices/` file and mise-managed packages |
| `m dotfiles:edit` | Open dotfiles repo in `$EDITOR` |

`m dns:*` and `m update:*` work on both macOS and Ubuntu (systemd-resolved; apt, snap, Flatpak and firmware).

### Remote Linux unlock

```sh
mise linux:unlock sagittarius-a
```

Uses the SSH alias `<device>-unlock` for the interactive LUKS passphrase prompt,
then waits for normal SSH through `<device>`. If neither endpoint is ready yet,
it retries within the timeout. A closed unlock connection does not count as
success; only a working normal SSH connection advances to desktop startup.
Hosts, addresses, ports and keys
belong in `~/.ssh/config`; this task has no device IPs. Normal SSH probes use
batch mode, so load passphrase-protected login keys into your SSH agent first.
Use `--timeout 300` to change the default 180-second connection retry window.
An already-unlocked host skips the LUKS step. An existing GNOME session is reused,
and the task avoids starting another inhibitor if its own is already running.

The remote host must run Linux with GDM/GNOME, Python 3 and
`gnome-session-inhibit`. Its account must have sudo access. From GDM's login
screen, the task temporarily enables automatic login for the SSH user, restarts
GDM, and restores the previous runtime configuration after GNOME starts. It
leaves existing desktops on seat0 untouched and does not enable permanent
automatic login. Select GNOME as that user's normal GDM session beforehand.

The task installs and enables the `gnome-inhibit-and-lock` systemd user unit.
It starts with each GNOME session, inhibits suspend, then locks the screen.
Idle is not inhibited, so GNOME still blanks the screen after its idle delay.
Other autostart apps continue starting behind the lock. It verifies the suspend
inhibitor and the screen lock before returning;
`systemctl --user stop gnome-inhibit-and-lock` releases the inhibitor. There is
a brief unlocked desktop during startup. Automatic login does not unlock the
login keyring, so apps using saved credentials may still need its password. Headless Sway is not
part of this flow. If desktop startup fails, the temporary GDM override is restored;
the task does not reboot or change LUKS credentials.

Run `systemctl --user disable --now gnome-inhibit-and-lock` on the remote host
to disable the inhibitor and screen-lock behavior on future GNOME logins.

The task also installs and enables the `gnome-lid-screen-off` user unit. While
the lid is closed, it keeps the internal screen off: when Mutter's
`PowerSaveMode` changes or the lid closes, it sets `PowerSaveMode` back to 3
(off). GNOME does not blank the screen again when something wakes it without
input, and a lit panel keeps the dGPU power and the fans high. It does nothing
while the lid is open. Run `systemctl --user disable --now gnome-lid-screen-off`
to disable it.
