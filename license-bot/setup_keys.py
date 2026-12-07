"""Owner-host setup; no shell evaluation or replacement of existing secrets."""
import argparse
import getpass
import hashlib
import sys
from pathlib import Path

from bot import Config
from licensing import LicenseError, create_keys, export_public, _write_new

FIELDS = ('TELEGRAM_BOT_TOKEN', 'TELEGRAM_OWNER_IDS', 'LICENSE_PRIVATE_KEY_FILE', 'LICENSE_DEFAULT_DAYS')


def read_env(path):
    if path.is_symlink() or not path.is_file():
        raise LicenseError('invalid configuration file')
    values = {}
    for line in path.read_text(encoding='utf-8').splitlines():
        if not line.strip() or line.lstrip().startswith('#'):
            continue
        key, sep, value = line.partition('=')
        if not sep or key not in FIELDS or key in values:
            raise LicenseError('invalid configuration field')
        values[key] = value.strip()
    return values


def provision(directory, supplied=None):
    env = directory / '.env'
    private, public = directory / 'private.pem', directory / 'public.pem'
    if directory.is_symlink() or not directory.is_dir() or env.is_symlink():
        raise LicenseError('invalid configuration directory')
    existing = env.exists()
    if existing:
        if supplied is not None:
            raise LicenseError('existing configuration will not be overwritten')
        values = read_env(env)
        if not private.is_file() or not public.is_file():
            raise LicenseError('existing key pair missing: restore from backup')
    elif supplied is None:
        raise LicenseError('initial configuration required')
    else:
        values = dict(supplied)
        values.setdefault('LICENSE_PRIVATE_KEY_FILE', str(private))
        values.setdefault('LICENSE_DEFAULT_DAYS', '30')
    config = Config.from_env(values)
    if config.private_file != private or set(values) - set(FIELDS):
        raise LicenseError('unsupported configuration path or field')
    create_keys(private, public)
    if not existing:
        data = (''.join(f'{name}={values[name]}\n' for name in FIELDS)).encode('utf-8')
        _write_new(env, data, 0o600)


def public_include(public):
    key = export_public(public)
    fingerprint = hashlib.sha256(bytes.fromhex(key)).hexdigest()
    return ('#ifndef CHU_LICENSE_PUBLIC_KEY_MQH\n#define CHU_LICENSE_PUBLIC_KEY_MQH\n'
            f'// SHA256 public key: {fingerprint}\n#define CHU_LICENSE_PUBLIC_KEY "{key}"\n#endif\n')


def main():
    parser = argparse.ArgumentParser(description='CHU license configuration and public-key export')
    parser.add_argument('action', choices=('setup', 'export-public'))
    parser.add_argument('--config-dir', type=Path, default=Path('/etc/chu-license'))
    parser.add_argument('--env', type=Path)
    args = parser.parse_args()
    try:
        if args.action == 'export-public':
            print(public_include(args.config_dir / 'public.pem'), end='')
            return 0
        if (args.config_dir / '.env').exists():
            supplied = read_env(args.env) if args.env else None
        elif args.env:
            supplied = read_env(args.env)
        else:
            supplied = {'TELEGRAM_BOT_TOKEN': getpass.getpass('Telegram BotFather token: '),
                        'TELEGRAM_OWNER_IDS': input('Authorized numeric Telegram user IDs (comma-separated): '),
                        'LICENSE_DEFAULT_DAYS': input('Default license days [30]: ').strip() or '30'}
        provision(args.config_dir, supplied)
        print('Configuration and key pair validated.')
        return 0
    except (LicenseError, OSError, UnicodeError, EOFError, KeyboardInterrupt):
        print('Setup failed. Check configuration and restore any missing keys; existing files are not replaced.', file=sys.stderr)
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
