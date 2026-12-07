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
for f in bot.py licensing.py setup_keys.py runtime.py chu-license-bot.service; do [[ -f $source_dir/$f ]] || fail "Missing $f"; done
command -v flock >/dev/null || fail 'flock is required.'
[[ ! -L /run/chu-license-install.lock ]] || fail 'Unexpected installation lock path.'
exec 9>/run/chu-license-install.lock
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
if getent group chu-license >/dev/null; then
  id chu-license >/dev/null 2>&1 || fail 'Existing service group without its dedicated account; resolve collision.'
elif id chu-license >/dev/null 2>&1; then
  fail 'Existing service account without its dedicated group; resolve collision.'
else
  groupadd --system chu-license
  useradd --system --gid chu-license --home-dir /nonexistent --shell /usr/sbin/nologin chu-license
fi
/usr/bin/python3 -I -S -B "$source_dir/runtime.py" host-check
install -d -o root -g root -m 0755 "$app"
# Prepare a clean runtime on the same filesystem BEFORE stopping the service.
# The staging directory is newly created by this invocation, not reused.
stage=$(mktemp -d -- "$app-stage.XXXXXX")
cleanup_stage() {
  local result=$?
  trap - EXIT
  if [[ -d $stage && ! -L $stage ]] && /usr/bin/python3 -I -S -B "$source_dir/runtime.py" mount-check "$stage"; then
    rm -rf --one-file-system -- "$stage" || printf 'Could not clean staging directory: %s\n' "$stage" >&2
  elif [[ -e $stage || -L $stage ]]; then
    printf 'Staging directory preserved; inspect manually: %s\n' "$stage" >&2
  fi
  exit "$result"
}
trap cleanup_stage EXIT
[[ $(stat -c %d -- "$stage") == $(stat -c %d -- "$app") ]] || fail 'Runtime staging is not on the application filesystem.'
(umask 022; /usr/bin/python3 -I -S -B -m venv --without-pip "$stage/venv") || fail 'Could not prepare runtime; existing service not stopped.'
[[ $(readlink -f -- "$stage/venv/bin/python") == $(readlink -f -- /usr/bin/python3) ]] || fail 'Unexpected staged interpreter.'
"$stage/venv/bin/python" -I -S -B "$source_dir/runtime.py" distribution-check || fail 'Staged runtime failed validation; existing service not stopped.'
/usr/bin/python3 -I -S -B "$source_dir/runtime.py" host-check
install -d -o root -g chu-license -m 0750 "$config"
# Validate/create keys before updating running application. Never overwrite existing configuration.
args=(setup --config-dir "$config")
if [[ -e $app/bot.py || -e $app/venv || -e $app/runtime.py || -e /etc/systemd/system/chu-license-bot.service ]]; then args+=(--existing-install); fi
[[ -z $env_file ]] || args+=(--env "$env_file")
/usr/bin/python3 -I -S -B "$source_dir/runtime.py" "${args[@]}"
chown root:root "$config/.env"
chmod 0600 "$config/.env"
chown root:chu-license "$config/private.pem" "$config/public.pem"
chmod 0640 "$config/private.pem"
chmod 0644 "$config/public.pem"
# Only after successful preparation, verify mount boundaries and stop our service.
/usr/bin/python3 -I -S -B "$source_dir/runtime.py" host-check
/usr/bin/python3 -I -S -B "$source_dir/runtime.py" mount-check "$app" "$stage"
if [[ -e /etc/systemd/system/chu-license-bot.service ]]; then
  systemctl stop chu-license-bot.service
fi
# Same-device bind mounts cannot be detected by rm --one-file-system alone.
/usr/bin/python3 -I -S -B "$source_dir/runtime.py" mount-check "$app" "$stage"
rm -rf --one-file-system -- "$app/venv" "$app/__pycache__"
[[ ! -e $app/venv && ! -L $app/venv && ! -e $app/__pycache__ && ! -L $app/__pycache__ ]] || fail 'Old runtime could not be removed safely; inspect and retry without replacing keys.'
mv -T -- "$stage/venv" "$app/venv" || fail 'Runtime activation failed; retry installation without replacing keys.'
for f in bot.py licensing.py setup_keys.py runtime.py; do install -o root -g root -m 0644 "$source_dir/$f" "$app/$f"; done
install -o root -g root -m 0644 "$source_dir/chu-license-bot.service" /etc/systemd/system/chu-license-bot.service
systemctl daemon-reload
systemctl enable chu-license-bot.service
systemctl restart chu-license-bot.service
systemctl is-active --quiet chu-license-bot.service || fail 'Service failed; inspect journalctl -u chu-license-bot.'
printf '\nLocal configuration/runtime preflight passed; service active. Verify Telegram separately with /license universal.\nExport the PUBLIC include: sudo /opt/chu-license/venv/bin/python -I -S -B /opt/chu-license/runtime.py export-public > LicensePublicKey.mqh\nBack up /etc/chu-license securely; never share private.pem or .env.\n'
