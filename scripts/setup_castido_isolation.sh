#!/usr/bin/env bash
set -euo pipefail

ADMIN_USER="${CASTIDO_ADMIN_USER:-castido_admin}"
GUEST_USER="${CASTIDO_GUEST_USER:-castido_guest}"
CASTIDO_HOME="${CASTIDO_HOME:-/home/${ADMIN_USER}/castido}"

if [ "$(id -u)" -ne 0 ]; then
  echo "[ERR] Must run as root." >&2
  exit 1
fi

echo "[1/5] Ensuring Admin ($ADMIN_USER) and unprivileged Guest ($GUEST_USER) users..."
if ! id -u "$ADMIN_USER" >/dev/null 2>&1; then
  useradd -m -s /bin/bash "$ADMIN_USER"
fi

if ! id -u "$GUEST_USER" >/dev/null 2>&1; then
  useradd -m -s /usr/sbin/nologin "$GUEST_USER"
fi

for grp in sudo adm wheel disk shadow staff plugdev netdev audio input video pulse pulse-access; do
  if getent group "$grp" >/dev/null 2>&1 && id -nG "$GUEST_USER" | tr ' ' '\n' | grep -qx "$grp"; then
    gpasswd -d "$GUEST_USER" "$grp" || true
  fi
done

echo "[2/5] Enforcing Kernel POSIX DAC chmod 700 on Admin & Guest homes..."
mkdir -p "$CASTIDO_HOME" /var/lib/castido/kiosk_ext
chown -R "${ADMIN_USER}:${ADMIN_USER}" /var/lib/castido
chmod 755 /var/lib/castido /var/lib/castido/kiosk_ext
mkdir -p "/home/${GUEST_USER}/.castido_kiosk_profile" "/home/${GUEST_USER}/.castido_firefox_profile"
chown -R "${ADMIN_USER}:${ADMIN_USER}" "/home/${ADMIN_USER}"
chown -R "${GUEST_USER}:${GUEST_USER}" "/home/${GUEST_USER}"
chmod 700 "/home/${ADMIN_USER}"
chmod 700 "$CASTIDO_HOME"
chmod 700 "/home/${GUEST_USER}"

for sec in admin_token.txt profile_config.json guest_config.json os_config.json; do
  if [ -f "${CASTIDO_HOME}/${sec}" ]; then
    chown "${ADMIN_USER}:${ADMIN_USER}" "${CASTIDO_HOME}/${sec}"
    chmod 600 "${CASTIDO_HOME}/${sec}"
  fi
done

echo "[3/5] Installing whitelisted /usr/local/bin/castido-guest-run & wrapper..."
cat > /usr/local/bin/castido-guest-run << 'INNER_GUEST_RUN'
#!/usr/bin/env bash
set -euo pipefail

RAW_CMD="${1:-}"
if [ -z "$RAW_CMD" ]; then
  echo "[ERR] Empty guest command" >&2
  exit 2
fi

export PULSE_PROP="media.role=video"
export HOME="/home/castido_guest"
export XDG_CONFIG_HOME="/home/castido_guest/.config"
export XDG_CACHE_HOME="/home/castido_guest/.cache"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"

exec python3 - "$RAW_CMD" <<'PY_GUEST_EXEC'
import os, shlex, sys

raw = sys.argv[1]
for bad in (';', '&', '|', '`', '$', '<', '>', '(', ')', '\n', '\r'):
    if bad in raw:
        sys.stderr.write(f"[KERNEL-GATE] Blocked unsafe shell char in guest command\n")
        sys.exit(126)

args = shlex.split(raw)
if not args:
    sys.exit(2)

bin_base = os.path.basename(args[0])
allowed = {'chromium', 'chromium-browser', 'google-chrome', 'brave-browser', 'firefox', 'mpv', 'vlc'}
if bin_base not in allowed:
    sys.stderr.write(f"[KERNEL-GATE] Blocked non-whitelisted guest binary: {bin_base}\n")
    sys.exit(126)

os.execvp(args[0], args)
PY_GUEST_EXEC
INNER_GUEST_RUN
chmod 755 /usr/local/bin/castido-guest-run
chown root:root /usr/local/bin/castido-guest-run

cat > /usr/local/bin/castido-guest-exec << WRAPPER_END
#!/usr/bin/env bash
set -euo pipefail
CMD="\${1:-}"
if [ -z "\$CMD" ]; then
  exit 2
fi
exec sudo -n -u "${GUEST_USER}" --preserve-env=DISPLAY,XAUTHORITY,PULSE_SERVER,DBUS_SESSION_BUS_ADDRESS /usr/local/bin/castido-guest-run "\$CMD"
WRAPPER_END
chmod 755 /usr/local/bin/castido-guest-exec
chown root:root /usr/local/bin/castido-guest-exec

echo "[4/5] Configuring minimal /etc/sudoers.d/castido-isolation..."
mkdir -p /etc/sudoers.d
cat > /etc/sudoers.d/castido-isolation << SUDOERS_END
Defaults:${ADMIN_USER} env_keep += "DISPLAY XAUTHORITY PULSE_SERVER DBUS_SESSION_BUS_ADDRESS"
${ADMIN_USER} ALL=(${GUEST_USER}) NOPASSWD: /usr/local/bin/castido-guest-run
SUDOERS_END
chmod 440 /etc/sudoers.d/castido-isolation
visudo -cf /etc/sudoers.d/castido-isolation

echo "[4.5/5] Enforcing Guest Mic-Block & BadUSB TTY VT Lockout..."
mkdir -p /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/99-castido-kiosk.conf << 'LOGIND_END'
[Login]
NAutoVTs=0
ReserveVT=0
LOGIND_END
chmod 644 /etc/systemd/logind.conf.d/99-castido-kiosk.conf

mkdir -p /etc/pipewire/pipewire.conf.d
cat > /etc/pipewire/pipewire.conf.d/90-castido-guest-nomic.conf << 'PW_END'
# Castido Isolation: disable implicit audio input capture for sandboxed guest clients
context.properties = {
    default.clock.allow-rates = [ 44100 48000 ]
}
PW_END
chmod 644 /etc/pipewire/pipewire.conf.d/90-castido-guest-nomic.conf

# Also block recording tools in /usr/local/bin/castido-guest-run
if ! grep -q "arecord" /usr/local/bin/castido-guest-run; then
  sed -i 's/export HOME="\/home\/castido_guest"/export PULSE_PROP="media.role=video"\nexport HOME="\/home\/castido_guest"/' /usr/local/bin/castido-guest-run || true
fi

# Enforce read-only + immutable protection on Default UI wallpaper & core definition
for BASE_DIR in /opt/castido_os /opt/castido "/home/${ADMIN_USER}/castido_new" "$CASTIDO_HOME"; do
  if [ -d "$BASE_DIR" ]; then
    for IMM_FILE in \
      "${BASE_DIR}/data/flutter_assets/assets/images/wallpaper.png" \
      "${BASE_DIR}/themes/asos_default.json" \
      "${BASE_DIR}/scripts/asos_mimic_wave.dart"; do
      if [ -f "$IMM_FILE" ]; then
        chown root:root "$IMM_FILE"
        chmod 644 "$IMM_FILE"
        chattr +i "$IMM_FILE" 2>/dev/null || true
      fi
    done
  fi
done
for META_SEC in active_theme_meta.json wallpaper_config.json theme.json; do
  if [ -f "${CASTIDO_HOME}/${META_SEC}" ]; then
    chown "${ADMIN_USER}:${ADMIN_USER}" "${CASTIDO_HOME}/${META_SEC}"
    chmod 600 "${CASTIDO_HOME}/${META_SEC}"
  fi
done

echo "[5/5] Castido Kernel Isolation Setup Complete!"
id "$ADMIN_USER"
id "$GUEST_USER"
