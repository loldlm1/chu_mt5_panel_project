"""Ubuntu trust boundary and isolated launcher for the license service.

Run with Python -I -S -B. Only the distribution package path is added; no
site initialization, user packages, .pth files, or inherited PYTHONPATH.
"""
import grp
import importlib.machinery
import importlib.util
import os
import pwd
import re
import stat
import subprocess
import sys
from pathlib import Path

NAME = 'chu-license'
CONFIG = Path('/etc/chu-license')
APP = Path('/opt/chu-license')
DIST = Path('/usr/lib/python3/dist-packages')
MIN_CRYPTO = '46.0.5-1ubuntu2.2'
UNIT = Path('/etc/systemd/system/chu-license-bot.service')
UNIT_CGROUP = '0::/system.slice/chu-license-bot.service'
MODULES = ('licensing', 'bot', 'setup_keys')


class HostCheckError(ValueError):
    pass


def validate_identity(service, group, users, groups, getgroups):
    # Standard Ubuntu system accounts, not normal login users or shared groups.
    if (service.pw_name != NAME or group.gr_name != NAME
            or not 0 < service.pw_uid < 1000 or not 0 < group.gr_gid < 1000
            or service.pw_gid != group.gr_gid or service.pw_dir != '/nonexistent'
            or service.pw_shell != '/usr/sbin/nologin'
            or set(group.gr_mem) - {NAME}
            or set(getgroups(NAME, group.gr_gid)) != {group.gr_gid}):
        raise HostCheckError('Service account is not dedicated; inspect account/group configuration.')
    for other in users:
        if other.pw_name != NAME and (other.pw_uid == service.pw_uid
                or group.gr_gid in getgroups(other.pw_name, other.pw_gid)):
            raise HostCheckError('Service UID or group is shared; resolve the collision before installing.')
    if any(other.gr_name != NAME and other.gr_gid == group.gr_gid for other in groups):
        raise HostCheckError('Service GID is shared; resolve the collision before installing.')


def check_local_nss(text):
    # Remote NSS can hide members when enumeration is disabled. This installer
    # supports the standard Ubuntu local files/systemd identity databases only.
    sources = {}
    for line in text.splitlines():
        name, sep, values = line.split('#', 1)[0].partition(':')
        name = name.strip()
        if sep and name in {'passwd', 'group', 'shadow', 'initgroups'}:
            if name in sources:
                raise HostCheckError('Duplicate NSS identity database configuration.')
            sources[name] = values.split()
    if (not {'passwd', 'group', 'shadow'} <= sources.keys()
            or any(not values or 'files' not in values or set(values) - {'files', 'systemd'}
                   for values in sources.values())):
        raise HostCheckError('Unsupported NSS identity sources; dedicated local accounts required.')


def check_process_credentials(uid, gid, proc=Path('/proc')):
    """Reject live credentials left behind by a previously shared UID/GID.

    Inspect threads as well as leaders, including saved and filesystem IDs.
    Only root and the dedicated systemd service may hold the identity. The
    installer assumes a trusted host administrator, not concurrent UID/GID
    changes; recovery from a known collision requires ending old sessions.
    """
    if not (proc / '1/task/1/status').is_file():
        raise HostCheckError('Cannot inspect host process credentials.')
    for process in proc.iterdir():
        if not process.name.isdecimal():
            continue
        try:
            threads = list((process / 'task').iterdir())
        except (FileNotFoundError, ProcessLookupError):
            continue  # Exited while enumerating /proc.
        for thread in threads:
            try:
                fields = dict(line.split(':', 1) for line in (thread / 'status').read_text().splitlines() if ':' in line)
                uids = set(map(int, fields['Uid'].split()))
                gids = set(map(int, fields['Gid'].split()))
                groups = set(map(int, fields['Groups'].split()))
                if len(fields['Uid'].split()) != 4 or len(fields['Gid'].split()) != 4:
                    raise HostCheckError('Cannot inspect host process credentials.')
                if uids == {0} or (uid not in uids and gid not in gids | groups):
                    continue
                if (uids == {uid} and gids == {gid} and groups <= {gid}
                        and UNIT_CGROUP in (thread / 'cgroup').read_text().splitlines()):
                    continue
                raise HostCheckError('Service credentials retained by another process; end stale sessions before installing.')
            except (FileNotFoundError, ProcessLookupError):
                continue
            except (KeyError, ValueError) as exc:
                if isinstance(exc, HostCheckError):
                    raise
                raise HostCheckError('Cannot inspect host process credentials.') from None


def check_identity():
    check_local_nss(Path('/etc/nsswitch.conf').read_text())
    service, group = pwd.getpwnam(NAME), grp.getgrnam(NAME)
    validate_identity(service, group, pwd.getpwall(), grp.getgrall(), os.getgrouplist)
    # Require the dedicated identity to be local and password locked.
    local_user = any(line.split(':', 1)[0] == NAME for line in Path('/etc/passwd').read_text().splitlines())
    local_group = any(line.split(':', 1)[0] == NAME for line in Path('/etc/group').read_text().splitlines())
    locked = any(parts[0] == NAME and parts[1].startswith(('!', '*'))
                 for line in Path('/etc/shadow').read_text().splitlines()
                 if len(parts := line.split(':')) >= 2)
    if not (local_user and local_group and locked):
        raise HostCheckError('Service identity must be local and password locked.')
    check_process_credentials(service.pw_uid, group.gr_gid)
    return group.gr_gid


def safe_node(path, *, directory=False, groups=None, modes=None, owner=0):
    path = Path(path)
    info = path.lstat()  # Never follow a symlink supplied in an install path.
    mode = stat.S_IMODE(info.st_mode)
    if (info.st_uid != owner or (groups is not None and info.st_gid not in groups)
            or not (stat.S_ISDIR(info.st_mode) if directory else stat.S_ISREG(info.st_mode))
            or mode & 0o7022 or (modes is not None and mode not in modes)
            or (not directory and info.st_nlink != 1)
            or set(os.listxattr(path, follow_symlinks=False)) & {'system.posix_acl_access', 'system.posix_acl_default'}):
        raise HostCheckError(f'Unsafe ownership, permissions, ACL or file type: {path.name}')


def safe_parents(path):
    for parent in path.parents:
        safe_node(parent, directory=True)


def existing(path, **kwargs):
    if os.path.lexists(path):
        safe_node(path, **kwargs)


def reject_mounts(roots, mountinfo):
    """Check mount paths, not device IDs: same-device bind mounts also count."""
    lines = mountinfo.splitlines()
    if not lines:
        raise HostCheckError('Cannot inspect mount inventory.')
    for line in lines:
        fields = line.split()
        if len(fields) < 10 or '-' not in fields[6:]:
            raise HostCheckError('Cannot inspect mount inventory.')
        path = Path(re.sub(r'\\(040|011|012|134)', lambda match: chr(int(match[1], 8)), fields[4]))
        if not path.is_absolute():
            raise HostCheckError('Cannot inspect mount inventory.')
        if any(path.is_relative_to(root) for root in roots):
            raise HostCheckError('Unexpected mount in application/runtime tree; inspect before reinstalling.')


def check_mounts(*roots):
    reject_mounts(tuple(Path(root) for root in roots), Path('/proc/self/mountinfo').read_text())


def check_install_paths(gid):
    # Before granting the service group access or writing any existing path.
    check_mounts(APP)
    for path in (CONFIG, APP, UNIT):
        safe_parents(path)
    existing(CONFIG, directory=True, groups={0, gid}, modes={0o700, 0o750})
    existing(CONFIG / '.env', groups={0}, modes={0o600})
    existing(CONFIG / 'private.pem', groups={0, gid}, modes={0o600, 0o640})
    existing(CONFIG / 'public.pem', groups={0, gid}, modes={0o600, 0o644})
    existing(APP, directory=True, groups={0}, modes={0o700, 0o755})
    if APP.exists():
        allowed = {f'{name}.py' for name in (*MODULES, 'runtime')} | {'venv', '__pycache__'}
        if {path.name for path in APP.iterdir()} - allowed:
            raise HostCheckError('Unexpected files in application directory; inspect before reinstalling.')
        for name in (*MODULES, 'runtime'):
            existing(APP / f'{name}.py', groups={0})
        for name in ('venv', '__pycache__'):
            existing(APP / name, directory=True, groups={0})
    existing(UNIT, groups={0})


def command(*args):
    result = subprocess.run(args, text=True, capture_output=True, check=False,
                            env={'PATH': '/usr/bin:/bin', 'LC_ALL': 'C'})
    if result.returncode:
        raise HostCheckError('Required distribution package check failed.')
    return result.stdout.strip()


def package_owns(path, expected="python3-cryptography"):
    answer = command('/usr/bin/dpkg-query', '-S', str(path))
    owners = [line.rsplit(': ', 1) for line in answer.splitlines()]
    if not owners or any(len(parts) != 2 or parts[1] != str(path)
            or (expected is not None and parts[0].split(':', 1)[0] != expected) for parts in owners):
        raise HostCheckError('Effective module is not owned by the expected Ubuntu package.')


def check_crypto_origin(path, dist=DIST):
    if Path(path).resolve() != (dist / 'cryptography' / '__init__.py').resolve():
        raise HostCheckError('Unexpected cryptography import origin.')


class DistributionImports:
    """Validate each imported distro file before its loader executes it.

    Trust the OS-owned standard library/native loader as part of the host.
    Check transitive Python/native extensions from DIST, not every unrelated
    installed package. The guard stays active for lazy imports after startup.
    """
    def __init__(self, dist):
        self.dist = Path(dist)

    def find_spec(self, fullname, path=None, target=None):
        spec = importlib.machinery.PathFinder.find_spec(fullname, path, target)
        if spec is None:
            return None
        origin = Path(spec.origin) if spec.origin else None
        if origin is not None and origin.is_relative_to(self.dist):
            safe_parents(origin)
            safe_node(origin)
            expected = 'python3-cryptography' if fullname == 'cryptography' or fullname.startswith('cryptography.') else None
            package_owns(origin, expected)
            # -B disables writing bytecode, not reading an existing cache.
            if spec.cached and os.path.lexists(spec.cached):
                cached = Path(spec.cached)
                safe_parents(cached)
                safe_node(cached)
        for location in spec.submodule_search_locations or ():
            directory = Path(location)
            if directory.is_relative_to(self.dist):
                safe_parents(directory)
                safe_node(directory, directory=True)
        return spec


def distribution_crypto():
    if not (sys.flags.isolated and sys.flags.no_site and sys.flags.dont_write_bytecode):
        raise HostCheckError('Use the isolated runtime launcher (-I -S -B).')
    safe_parents(DIST)
    safe_node(DIST, directory=True)
    package = DIST / 'cryptography'
    safe_node(package, directory=True)
    for path in package.rglob('*'):
        safe_node(path, directory=path.is_dir())
    package_owns(package / '__init__.py')
    version = command('/usr/bin/dpkg-query', '-W', '-f=${Version}', 'python3-cryptography')
    command('/usr/bin/dpkg', '--compare-versions', version, 'ge', MIN_CRYPTO)
    # Insert before PathFinder, after builtin/frozen importers. No site hooks.
    sys.meta_path.insert(sys.meta_path.index(importlib.machinery.PathFinder), DistributionImports(DIST))
    sys.path.append(str(DIST))
    import cryptography
    check_crypto_origin(cryptography.__file__)
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    # Verify the actual compiled backend as well as the Python package entry point.
    from cryptography.hazmat.bindings import _rust
    backend = Path(_rust.__file__)
    if not backend.resolve().is_relative_to(package):
        raise HostCheckError('Unexpected cryptography backend origin.')
    package_owns(backend)
    # Exercise generation, not just import; all data is synthetic and ephemeral.
    probe = Ed25519PrivateKey.generate()
    probe.public_key().verify(probe.sign(b'CHU runtime check'), b'CHU runtime check')
    return version, cryptography.__file__


def load_module(name, base):
    # Explicit file import: a sibling package or module on sys.path cannot shadow it.
    spec = importlib.util.spec_from_file_location(name, base / f'{name}.py')
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def check_installed_runtime(base):
    if base != APP or Path(sys.executable) != APP / 'venv/bin/python':
        raise HostCheckError('Unexpected service runtime path.')
    for path in (APP, APP / 'venv', APP / 'venv/bin'):
        safe_node(path, directory=True, groups={0})
    safe_node(APP / 'venv/pyvenv.cfg', groups={0})
    system_python = Path('/usr/bin/python3').resolve(strict=True)
    if Path(sys.executable).resolve(strict=True) != system_python:
        raise HostCheckError('Runtime interpreter does not resolve to Ubuntu Python.')
    safe_parents(system_python)
    safe_node(system_python, groups={0})
    for name in (*MODULES, 'runtime'):
        safe_node(APP / f'{name}.py', groups={0})


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else ''
    base = Path(__file__).resolve().parent
    try:
        if action == 'host-check':
            check_install_paths(check_identity())
            print('Dedicated service identity and install paths validated.')
            return 0
        if action == 'mount-check':
            if len(sys.argv) < 3 or any(not Path(arg).is_absolute() for arg in sys.argv[2:]):
                raise HostCheckError('Expected absolute runtime paths for mount check.')
            check_mounts(*sys.argv[2:])
            return 0
        if action == 'distribution-check':
            version, origin = distribution_crypto()
            print(f'Ubuntu package: {version}; cryptography: {origin}')
            return 0
        if action not in ('setup', 'export-public', 'check', 'run'):
            raise HostCheckError('Usage: runtime.py setup|export-public|check|run|host-check|mount-check|distribution-check')
        if action in ('check', 'run', 'export-public'):
            check_installed_runtime(base)
        if action == 'export-public':
            check_install_paths(check_identity())
        version, origin = distribution_crypto()
        load_module('licensing', base)
        bot = load_module('bot', base)
        if action in ('check', 'run'):
            service = pwd.getpwnam(NAME)
            if os.geteuid() != service.pw_uid or os.getegid() != service.pw_gid or set(os.getgroups()) - {service.pw_gid}:
                raise HostCheckError('Unexpected effective service identity.')
            safe_parents(CONFIG)
            safe_node(CONFIG, directory=True, groups={service.pw_gid}, modes={0o750})
            safe_node(CONFIG / 'private.pem', groups={service.pw_gid}, modes={0o640})
            if os.environ.get('LICENSE_PRIVATE_KEY_FILE') != str(CONFIG / 'private.pem'):
                raise HostCheckError('Unexpected configured private-key path.')
            if action == 'check':
                print(f'Runtime: {sys.executable}; cryptography: {origin}; Ubuntu package: {version}', flush=True)
            return bot.main(check_only=action == 'check')
        setup = load_module('setup_keys', base)
        return setup.main()
    except HostCheckError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    except (OSError, KeyError, ImportError, ValueError):
        # Do not log exceptions from dependency loading or config parsing.
        print('Host/runtime check failed. Verify dedicated account, paths and Ubuntu package; no secrets printed.', file=sys.stderr)
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
