#!/usr/bin/env bash
set -euo pipefail
umask 077
fail() { printf '%s\n' "$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || fail 'Run sudo bash install.sh'
source /etc/os-release
[[ $ID == ubuntu && $VERSION_ID == 26.04 ]] || fail 'Supported host: Ubuntu 26.04.'
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
source_dir=$PWD
config=/etc/chu-license
app=/opt/chu-license
install_deps=false
env_file=''
while (($#)); do
  case $1 in
    --env) [[ $# -ge 2 ]] || fail '--env requires a file'; env_file=$(realpath -- "$2"); shift 2 ;;
    --install-system-deps) install_deps=true; shift ;;
    *) fail 'Usage: sudo bash install.sh [--env /absolute/path] [--install-system-deps]' ;;
  esac
done
for f in bot.py licensing.py setup_keys.py chu-license-bot.service; do [[ -f $source_dir/$f ]] || fail "Missing $f"; done
command -v flock >/dev/null || fail 'flock is required.'
exec 9>/run/lock/chu-license-install.lock
flock -n 9 || fail 'An installation is already running.'
state=$(systemctl is-system-running 2>/dev/null || true)
[[ $state == running || $state == degraded ]] || fail 'An active systemd host is required.'
packages=(python3 python3-venv python3-cryptography ca-certificates)
need=false
for pkg in "${packages[@]}"; do
  [[ $(dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null || true) == installed ]] || need=true
done
version=$(dpkg-query -W -f='${Version}' python3-cryptography 2>/dev/null || true)
if [[ -z $version ]] || ! dpkg --compare-versions "$version" ge 46.0.5-1ubuntu2.2; then need=true; fi
if $need; then
  if ! $install_deps; then
    read -r -p 'Install/update required Ubuntu packages (including security-fixed cryptography)? [y/N] ' answer
    [[ $answer == y || $answer == Y ]] || fail 'Dependencies not changed.'
  fi
  apt-get update
  apt-get install -y --no-install-recommends "${packages[@]}"
fi
version=$(dpkg-query -W -f='${Version}' python3-cryptography)
dpkg --compare-versions "$version" ge 46.0.5-1ubuntu2.2 || fail 'Required security-fixed cryptography package unavailable.'
[[ ! -L $config && ! -L $app ]] || fail 'Unexpected symbolic link in install paths.'
if ! getent group chu-license >/dev/null; then groupadd --system chu-license; fi
if ! id chu-license >/dev/null 2>&1; then
  useradd --system --gid chu-license --home-dir /nonexistent --shell /usr/sbin/nologin chu-license
fi
[[ $(id -u chu-license) != 0 && $(id -gn chu-license) == chu-license ]] || fail 'Unexpected service account.'
install -d -o root -g chu-license -m 0750 "$config"
install -d -o root -g root -m 0755 "$app"
# Validate/create keys before updating running application. Never overwrite existing configuration.
args=(setup --config-dir "$config")
if [[ -e $app/bot.py || -e /etc/systemd/system/chu-license-bot.service ]]; then args+=(--existing-install); fi
[[ -z $env_file ]] || args+=(--env "$env_file")
/usr/bin/python3 -s -E -B "$source_dir/setup_keys.py" "${args[@]}"
chown root:root "$config/.env"
chmod 0600 "$config/.env"
chown root:chu-license "$config/private.pem" "$config/public.pem"
chmod 0640 "$config/private.pem"
chmod 0644 "$config/public.pem"
# Runtime files are public code, not secrets. Keep umask 077 for configuration.
(umask 022; /usr/bin/python3 -m venv --system-site-packages --without-pip "$app/venv")
# Repair restrictive permissions from earlier installations, without touching /etc.
chmod -R a+rX "$app/venv"
runuser -u chu-license -- "$app/venv/bin/python" -s -E -B -c 'from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey' || fail 'Service account cannot execute the Python runtime.'
for f in bot.py licensing.py setup_keys.py; do install -o root -g root -m 0644 "$source_dir/$f" "$app/$f"; done
install -o root -g root -m 0644 "$source_dir/chu-license-bot.service" /etc/systemd/system/chu-license-bot.service
systemctl daemon-reload
systemctl enable chu-license-bot.service
systemctl restart chu-license-bot.service
systemctl is-active --quiet chu-license-bot.service || fail 'Service failed; inspect journalctl -u chu-license-bot.'
printf '\nService started. Test /license universal in your private Telegram chat.\nExport the PUBLIC include: sudo /opt/chu-license/venv/bin/python /opt/chu-license/setup_keys.py export-public > LicensePublicKey.mqh\nBack up /etc/chu-license securely; never share private.pem or .env.\n'
