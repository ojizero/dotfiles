#!/usr/bin/env bash
# Remote helper for linux:unlock. Invoked as the normal desktop user over SSH.
set -euo pipefail

fail() { printf '%s\n' "$*" >&2; exit 1; }
[[ $(uname -s) == Linux && $EUID != 0 ]] || fail 'Connect as the normal Linux desktop user, not root.'
for cmd in gnome-session-inhibit gdbus python3 flock systemctl; do
  command -v "$cmd" >/dev/null || fail "Missing required desktop command: $cmd"
done
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$UID}
export DBUS_SESSION_BUS_ADDRESS=${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}
exec 9>"$XDG_RUNTIME_DIR/dotfiles-gnome-login.lock"
flock -n 9 || fail 'Another GNOME login task is already running.'

unit_dir=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
lib_dir=$(dirname -- "${BASH_SOURCE[0]}")
mkdir -p "$HOME/.local/bin" "$unit_dir"
cat > "$HOME/.local/bin/gnome-inhibit-and-lock" <<'INHIBIT'
#!/usr/bin/env bash
set -euo pipefail
echo 'Keeping GNOME awake behind the lock screen.'
# The child runs after the GNOME inhibitor is acquired. Only suspend is
# inhibited, so GNOME can still blank the screen after idle-delay. A lit
# panel keeps the dGPU memory clock high and the fans loud.
exec gnome-session-inhibit --app-id=local.gnome-inhibit-and-lock \
  --reason='Keep remote GNOME apps running behind a locked screen' \
  --inhibit=suspend \
  bash -c '
    locked() {
      gdbus call --session --timeout 3 --dest org.gnome.ScreenSaver \
        --object-path /org/gnome/ScreenSaver --method org.gnome.ScreenSaver.GetActive \
        2>/dev/null | grep -q "(true,)"
    }
    if ! locked; then
      # GNOME can lock successfully without replying to Lock. Verify state below.
      gdbus call --session --timeout 5 --dest org.gnome.ScreenSaver \
        --object-path /org/gnome/ScreenSaver --method org.gnome.ScreenSaver.Lock \
        >/dev/null 2>&1 || true
    fi
    deadline=$((SECONDS + 15))
    until locked; do
      if (( SECONDS >= deadline )); then
        echo "GNOME screen lock could not be verified; releasing inhibitor." >&2
        exit 1
      fi
      sleep 1
    done
    exec sleep infinity
  '
INHIBIT
chmod 755 "$HOME/.local/bin/gnome-inhibit-and-lock"
# systemd starts the helper with each GNOME session and keeps one instance.
cat > "$unit_dir/gnome-inhibit-and-lock.service" <<'UNIT'
[Unit]
Description=Keep GNOME awake behind the lock screen
After=gnome-session.target
PartOf=gnome-session.target

[Service]
ExecStart=%h/.local/bin/gnome-inhibit-and-lock
Restart=on-failure
RestartSec=5

[Install]
WantedBy=gnome-session.target
UNIT
# Earlier versions started the helper in a Ghostty window from autostart.
rm -f "$HOME/.config/autostart/gnome-inhibit-and-lock.desktop"
# This unit keeps the internal screen off while the lid is closed.
install -m 755 "$lib_dir/gnome-lid-screen-off" "$HOME/.local/bin/gnome-lid-screen-off"
install -m 644 "$lib_dir/gnome-lid-screen-off.service" "$unit_dir/gnome-lid-screen-off.service"
systemctl --user daemon-reload
systemctl --user enable gnome-inhibit-and-lock.service gnome-lid-screen-off.service

session_call() {
  local method=$1
  shift
  gdbus call --session --timeout 3 --dest org.gnome.SessionManager \
    --object-path /org/gnome/SessionManager --method "org.gnome.SessionManager.$method" "$@"
}
gnome_running() {
  session_call IsSessionRunning 2>/dev/null | grep -q '(true,)'
}
screen_call() {
  gdbus call --session --timeout 5 --dest org.gnome.ScreenSaver \
    --object-path /org/gnome/ScreenSaver --method "org.gnome.ScreenSaver.$1"
}

runtime_dir=
runtime_changed=false
cleanup() {
  if [[ -n $runtime_dir ]]; then
    if [[ $runtime_changed == true ]]; then
      if sudo test -f "$runtime_dir/original"; then
        sudo cp -p "$runtime_dir/original" "$gdm_runtime/custom.conf"
      else
        sudo rm -f "$gdm_runtime/custom.conf"
      fi
    fi
    sudo rm -rf -- "$runtime_dir"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

if ! gnome_running; then
  # Only start the local GNOME desktop from GDM's greeter. Do not interrupt an
  # existing desktop, including Sway on seat0 or a session for another user.
  for session in $(loginctl list-sessions --no-legend | awk '{print $1}'); do
    seat=$(loginctl show-session "$session" -p Seat --value)
    class=$(loginctl show-session "$session" -p Class --value)
    [[ $seat != seat0 || $class != user ]] || fail 'An existing seat0 desktop is active; leaving it untouched.'
  done
  if [[ -d /etc/gdm3 ]]; then
    gdm_runtime=/run/gdm3
  elif [[ -d /etc/gdm ]]; then
    gdm_runtime=/run/gdm
  else
    fail 'GDM configuration not found; this task requires a GNOME/GDM host.'
  fi
  echo 'Starting GNOME through a temporary GDM automatic login; sudo may request your account password.'
  sudo -v
  sudo install -d -m 755 "$gdm_runtime"
  runtime_dir=$(sudo mktemp -d "$gdm_runtime/dotfiles-login.XXXXXX")
  if sudo test -e "$gdm_runtime/custom.conf"; then
    sudo cp -p "$gdm_runtime/custom.conf" "$runtime_dir/original"
  fi
  runtime_changed=true
  sudo python3 - "$gdm_runtime/custom.conf" "$(id -un)" <<'PY'
import configparser
import os
from pathlib import Path
import sys
p = Path(sys.argv[1])
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str
if p.exists():
    c.read(p)
if not c.has_section('daemon'):
    c.add_section('daemon')
c['daemon']['AutomaticLoginEnable'] = 'True'
c['daemon']['AutomaticLogin'] = sys.argv[2]
with p.open('w') as f:
    c.write(f)
os.chmod(p, 0o644)
PY
  sudo systemctl restart display-manager.service
  deadline=$((SECONDS + 90))
  until gnome_running; do
    (( SECONDS < deadline )) || fail 'GNOME did not start within 90 seconds; restoring GDM configuration.'
    sleep 2
  done
  cleanup
  runtime_dir=
fi

# GDM autologin unlocks the login keyring only while systemd-cryptsetup still
# caches the LUKS passphrase. Ask for it here when that cache had expired.
# Report a locked keyring only after the screen is locked.
keyring_unlocked=true
python3 "$lib_dir/unlock-login-keyring.py" || keyring_unlocked=false

# The enabled unit starts with a new GNOME session. If GNOME was already
# running, start it here. An inhibitor from an earlier version also counts.
inhibitor_running() {
  pgrep -u "$UID" -f '(^|/)gnome-session-inhibit --app-id=local.gnome-inhibit-and-lock' >/dev/null
}
if ! inhibitor_running; then
  systemctl --user start gnome-inhibit-and-lock.service
fi
# Restart so that a new version of the script takes effect.
systemctl --user restart gnome-lid-screen-off.service
deadline=$((SECONDS + 30))
until inhibitor_running && session_call IsInhibited 4 2>/dev/null | grep -q '(true,)'; do
  (( SECONDS < deadline )) || fail 'GNOME started, but suspend inhibition could not be verified.'
  sleep 1
done
screen_locked() {
  screen_call GetActive 2>/dev/null | grep -q '(true,)'
}
if ! screen_locked; then
  # Lock is not reliably idempotent: an already locked GNOME can time out on a
  # redundant request. Even a timed-out request may have locked successfully.
  screen_call Lock >/dev/null 2>&1 || true
fi
deadline=$((SECONDS + 15))
until screen_locked; do
  (( SECONDS < deadline )) || fail 'GNOME screen lock could not be verified.'
  sleep 1
done
echo 'GNOME is running with suspend inhibited and the screen locked.'
echo 'Stop the inhibitor with: systemctl --user stop gnome-inhibit-and-lock'
[[ $keyring_unlocked == true ]] || fail 'The login keyring is still locked. Run this task again to retry.'
echo 'The login keyring is unlocked.'
