"""Synthetic host trust checks; no changes to system users or systemd."""
import os
from pathlib import Path
from types import SimpleNamespace

import pytest


def user(name='chu-license', uid=987, gid=987, home='/nonexistent', shell='/usr/sbin/nologin'):
    return SimpleNamespace(pw_name=name, pw_uid=uid, pw_gid=gid, pw_dir=home, pw_shell=shell)


def group(name='chu-license', gid=987, members=()):
    return SimpleNamespace(gr_name=name, gr_gid=gid, gr_mem=list(members))


def test_dedicated_identity():
    from runtime import validate_identity
    service=user(); g=group(); other=user('unrelated',1000,1000)
    validate_identity(service,g,[service,other],[g,group('other',1000)],lambda name,gid:[gid])


@pytest.mark.parametrize('case',['uid_alias','primary_member','supplementary_member','group_member','gid_alias','login_shell','home','ordinary_uid','service_extra_group'])
def test_identity_collision_rejected(case):
    from runtime import HostCheckError, validate_identity
    service=user(); g=group(); other=user('unrelated',1000,1000); groups=[g,group('other',1000)]
    if case=='uid_alias': other.pw_uid=987
    if case=='primary_member': other.pw_gid=987
    if case=='group_member': g.gr_mem=['unrelated']
    if case=='gid_alias': groups.append(group('alias',987))
    if case=='login_shell': service.pw_shell='/bin/bash'
    if case=='home': service.pw_dir='/home/chu-license'
    if case=='ordinary_uid': service.pw_uid=1000
    def gids(name,gid):
        if case=='supplementary_member' and name=='unrelated': return [gid,987]
        if case=='service_extra_group' and name=='chu-license': return [gid,1000]
        return [gid]
    with pytest.raises(HostCheckError): validate_identity(service,g,[service,other],groups,gids)


def test_safe_node_rejects_writable_symlink_and_hardlink(tmp_path):
    from runtime import HostCheckError, safe_node
    owner=os.getuid(); p=tmp_path/'key'; p.write_text('synthetic'); p.chmod(0o600)
    safe_node(p, owner=owner, groups={os.getgid()}, modes={0o600})
    p.chmod(0o660)
    with pytest.raises(HostCheckError): safe_node(p, owner=owner)
    p.chmod(0o600); link=tmp_path/'link'; link.symlink_to(p)
    with pytest.raises(HostCheckError): safe_node(link, owner=owner)
    link.unlink(); os.link(p,link)
    with pytest.raises(HostCheckError): safe_node(p,owner=owner)


def test_acl_rejected(tmp_path,monkeypatch):
    from runtime import HostCheckError, safe_node
    p=tmp_path/'key'; p.touch(mode=0o600)
    monkeypatch.setattr(os,'listxattr',lambda *args,**kwargs:['system.posix_acl_access'])
    with pytest.raises(HostCheckError): safe_node(p,owner=os.getuid())


def test_package_owner_exact(monkeypatch):
    from runtime import HostCheckError, package_owns
    path=Path('/usr/lib/python3/dist-packages/cryptography/__init__.py')
    monkeypatch.setattr('runtime.command',lambda *args:f'python3-cryptography:amd64: {path}\n')
    package_owns(path)
    monkeypatch.setattr('runtime.command',lambda *args:f'other-package: {path}\n')
    with pytest.raises(HostCheckError): package_owns(path)


def test_origin_must_be_distribution(tmp_path):
    from runtime import HostCheckError, check_crypto_origin
    dist=tmp_path/'dist'; package=dist/'cryptography'; package.mkdir(parents=True)
    expected=package/'__init__.py'; expected.touch()
    check_crypto_origin(expected,dist)
    shadow=tmp_path/'cryptography.py'; shadow.touch()
    with pytest.raises(HostCheckError): check_crypto_origin(shadow,dist)


def test_local_nss_only():
    from runtime import HostCheckError, check_local_nss
    normal='passwd: files systemd\ngroup: files systemd\nshadow: files\n'
    check_local_nss(normal)
    for unsafe in (normal.replace('group: files systemd','group: files sss'),normal+'initgroups: files ldap\n',normal+'group: files\n'):
        with pytest.raises(HostCheckError): check_local_nss(unsafe)
