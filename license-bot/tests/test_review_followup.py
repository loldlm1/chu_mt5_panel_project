"""SR-02 regressions: synthetic HTTP, process credentials and host boundaries."""
import io
import json
import os
from importlib.machinery import ModuleSpec, SourceFileLoader
from pathlib import Path
from urllib.error import HTTPError
from http.client import IncompleteRead

import pytest
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

import runtime
from bot import Config, DeliveryFailures, Telegram, TelegramError, poll

NOW = 1796600000
ENV = {'TELEGRAM_BOT_TOKEN': '12345:synthetic_token', 'TELEGRAM_OWNER_IDS': '42,43',
       'LICENSE_PRIVATE_KEY_FILE': '/tmp/not-used'}


def update(uid, seq):
    return {'update_id': seq, 'message': {'chat': {'id': uid, 'type': 'private'},
            'from': {'id': uid}, 'text': '/license universal'}}


class Response(io.BytesIO):
    pass


class AdapterFake:
    def __init__(self, body, status=400, truncated=False):
        self.body, self.status, self.truncated = body, status, truncated
        self.attempted = []

    def open(self, request, timeout):
        if request.full_url.endswith('/getUpdates'):
            return Response(json.dumps({'ok': True, 'result': [update(42, 5), update(43, 6)]}).encode())
        uid = json.loads(request.data)['chat_id']
        self.attempted.append(uid)
        if uid == 42:
            body = Response(self.body)
            if self.truncated:
                def read(*_):
                    raise IncompleteRead(b'partial', 9)
                body.read = read
            raise HTTPError(request.full_url, self.status, 'synthetic', {}, body)
        return Response(b'{"ok":true,"result":{}}')


@pytest.mark.parametrize('body', [b'[]', b'null', b'42', b'"unexpected"', b'not JSON', b'{"ok":false}'])
def test_known_permanent_400_does_not_stall_second_owner(body):
    api = Telegram(ENV['TELEGRAM_BOT_TOKEN']); fake = AdapterFake(body); api._opener = fake
    config = Config.from_env(ENV, NOW); key = Ed25519PrivateKey.generate(); delivery = DeliveryFailures()
    offset = 0
    for _ in range(3):
        try:
            for offset in poll(api, config, key, offset, lambda: NOW, delivery):
                pass
        except TelegramError:
            pass
    assert offset == 7 and fake.attempted == [42, 42, 42, 43]


@pytest.mark.parametrize('status,body,expected,retry,truncated', [
    (401, b'[]', 401, 0, False), (409, b'null', 409, 0, False),
    (429, b'{"ok":false,"parameters":{"retry_after":90}}', 429, 90, False),
    (429, b'[]', 429, 0, False), (503, b'[]', 503, 0, False),
    (400, b'[]', 0, 0, True), (401, b'[]', 0, 0, True),
])
def test_adapter_preserves_status_only_when_complete(status, body, expected, retry, truncated):
    api = Telegram(ENV['TELEGRAM_BOT_TOKEN']); api._opener = AdapterFake(body, status, truncated)
    with pytest.raises(TelegramError) as caught:
        api.call('sendMessage', {'chat_id': 42})
    assert (caught.value.code, caught.value.retry_after) == (expected, retry)
    assert ENV['TELEGRAM_BOT_TOKEN'] not in str(caught.value)


@pytest.mark.parametrize('status,body,truncated', [(401,b'[]',False), (409,b'null',False),
        (429,b'{"parameters":{"retry_after":90}}',False), (503,b'[]',False), (400,b'[]',True)])
def test_global_and_transient_errors_never_consume_head(status, body, truncated):
    api = Telegram(ENV['TELEGRAM_BOT_TOKEN']); fake = AdapterFake(body, status, truncated); api._opener = fake
    config = Config.from_env(ENV, NOW); key = Ed25519PrivateKey.generate(); delivery = DeliveryFailures()
    for _ in range(4):
        with pytest.raises(TelegramError):
            next(poll(api, config, key, 0, lambda: NOW, delivery))
    assert fake.attempted == [42] * 4 and delivery.count == 0


def task(proc, pid, tid, uids, gids, groups, cgroup='0::/user.slice/user-1000.slice/session.scope\n'):
    p = proc / str(pid) / 'task' / str(tid)
    p.mkdir(parents=True)
    p.joinpath('status').write_text('Uid:\t' + '\t'.join(map(str,uids)) + '\nGid:\t' + '\t'.join(map(str,gids)) + '\nGroups:\t' + ' '.join(map(str,groups)) + '\n')
    p.joinpath('cgroup').write_text(cgroup)
    return p


@pytest.mark.parametrize('uids,gids,groups,cgroup', [
    ([1000]*4,[1000]*4,[987], '0::/user.slice/session.scope\n'),
    ([1000]*4,[1000,1000,987,1000],[], '0::/user.slice/session.scope\n'),
    ([1000,1000,987,1000],[1000]*4,[], '0::/user.slice/session.scope\n'),
    ([987]*4,[987]*4,[987], '0::/user.slice/session.scope\n'),
    ([987]*4,[987]*4,[987,1000], '0::/system.slice/chu-license-bot.service\n'),
])
def test_stale_credentials_including_nonleader_threads(tmp_path, uids, gids, groups, cgroup):
    task(tmp_path, 1, 1, [0]*4, [0]*4, [])
    task(tmp_path, 8, 8, [1000]*4, [1000]*4, [])
    task(tmp_path, 8, 9, uids, gids, groups, cgroup)
    with pytest.raises(runtime.HostCheckError, match='credentials'):
        runtime.check_process_credentials(987, 987, tmp_path)


def test_only_root_and_dedicated_unit_may_hold_identity(tmp_path):
    task(tmp_path, 1, 1, [0]*4, [0]*4, [987])
    task(tmp_path, 8, 8, [987]*4, [987]*4, [987], '0::/system.slice/chu-license-bot.service\n')
    task(tmp_path, 9, 9, [1000]*4, [1000]*4, [1000])
    runtime.check_process_credentials(987, 987, tmp_path)


def mount(path):
    # Same device as root, including bind mounts; do not rely on st_dev.
    return f'51 29 8:1 /somewhere {path} rw,relatime - ext4 /dev/sda1 rw\n'


@pytest.mark.parametrize('path', ['/opt/chu-license/venv', '/opt/chu-license/venv/bin/other',
        '/opt/chu-license/__pycache__', '/opt/chu-license', '/opt/chu-license/venv/a\\040b'])
def test_mount_guard_rejects_root_descendant_and_same_device_bind(path):
    with pytest.raises(runtime.HostCheckError, match='mount'):
        runtime.reject_mounts((Path('/opt/chu-license'),), mount('/') + mount(path))


def test_mount_guard_allows_ancestor_and_sibling():
    runtime.reject_mounts((Path('/opt/chu-license'),), mount('/') + mount('/opt') + mount('/opt/chu-license-other'))


def test_mount_guard_decodes_escaped_root():
    with pytest.raises(runtime.HostCheckError, match='mount'):
        runtime.reject_mounts((Path('/opt/chu license'),), mount('/opt/chu\\040license/venv'))


def test_mount_guard_refuses_unreadable_inventory():
    with pytest.raises(runtime.HostCheckError, match='mount'):
        runtime.reject_mounts((Path('/opt/chu-license'),), 'unexpected')


def test_distribution_guard_checks_transitive_file_before_loading(tmp_path, monkeypatch):
    dist = tmp_path / 'dist'; dist.mkdir()
    source = dist / 'transitive.py'; source.write_text('raise RuntimeError("must not execute")')
    source.chmod(0o666)
    spec = ModuleSpec('transitive', SourceFileLoader('transitive', str(source)), origin=str(source))
    monkeypatch.setattr(runtime, 'safe_parents', lambda path: None)
    safe_node = runtime.safe_node
    monkeypatch.setattr(runtime, 'safe_node', lambda path, **kwargs: safe_node(path, owner=os.getuid(), **kwargs))
    monkeypatch.setattr(runtime, 'package_owns', lambda *args: None)
    monkeypatch.setattr(runtime.importlib.machinery.PathFinder, 'find_spec', lambda *args: spec)
    with pytest.raises(runtime.HostCheckError):
        runtime.DistributionImports(dist).find_spec('transitive')
    source.chmod(0o644)
    assert runtime.DistributionImports(dist).find_spec('transitive') is spec


def test_distribution_guard_checks_existing_cached_bytecode(tmp_path, monkeypatch):
    dist = tmp_path / 'dist'; dist.mkdir()
    source = dist / 'transitive.py'; source.write_text('')
    cache = dist / 'untrusted.pyc'; cache.write_bytes(b'fake'); cache.chmod(0o666)
    spec = ModuleSpec('transitive', SourceFileLoader('transitive', str(source)), origin=str(source))
    spec.cached = str(cache)
    monkeypatch.setattr(runtime, 'safe_parents', lambda path: None)
    safe_node = runtime.safe_node
    monkeypatch.setattr(runtime, 'safe_node', lambda path, **kwargs: safe_node(path, owner=os.getuid(), **kwargs))
    monkeypatch.setattr(runtime, 'package_owns', lambda *args: None)
    monkeypatch.setattr(runtime.importlib.machinery.PathFinder, 'find_spec', lambda *args: spec)
    with pytest.raises(runtime.HostCheckError):
        runtime.DistributionImports(dist).find_spec('transitive')


def test_short_http_error_body_is_transport_failure():
    api = Telegram(ENV['TELEGRAM_BOT_TOKEN'])
    class ShortBody:
        def open(self, request, timeout):
            raise HTTPError(request.full_url, 400, 'synthetic', {'Content-Length': '20'}, Response(b'[]'))
    api._opener = ShortBody()
    with pytest.raises(TelegramError) as caught:
        api.call('sendMessage', {'chat_id': 42})
    assert caught.value.code == 0


def test_deep_complete_http_error_body_preserves_status():
    api = Telegram(ENV['TELEGRAM_BOT_TOKEN'])
    api._opener = AdapterFake(b'[' * 2000 + b']' * 2000, 400)
    with pytest.raises(TelegramError) as caught:
        api.call('sendMessage', {'chat_id': 42})
    assert caught.value.code == 400
