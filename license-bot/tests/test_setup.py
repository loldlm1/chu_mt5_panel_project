import pytest
from licensing import LicenseError, export_public
from setup_keys import provision, public_include, read_env


def config(directory):
    return {'TELEGRAM_BOT_TOKEN':'12345:synthetic_token','TELEGRAM_OWNER_IDS':'42,43','LICENSE_PRIVATE_KEY_FILE':str(directory/'private.pem'),'LICENSE_DEFAULT_DAYS':'30'}


def test_first_and_reinstall(tmp_path):
    provision(tmp_path, config(tmp_path))
    original=(tmp_path/'private.pem').read_bytes()
    env=(tmp_path/'.env').read_bytes()
    provision(tmp_path, None)
    assert (tmp_path/'private.pem').read_bytes()==original
    assert (tmp_path/'.env').read_bytes()==env
    assert (tmp_path/'.env').stat().st_mode & 0o777==0o600
    assert export_public(tmp_path/'public.pem') in public_include(tmp_path/'public.pem')
    assert 'PRIVATE KEY' not in public_include(tmp_path/'public.pem')


def test_missing_both_is_not_first_install(tmp_path):
    provision(tmp_path, config(tmp_path))
    (tmp_path/'private.pem').unlink(); (tmp_path/'public.pem').unlink()
    with pytest.raises(LicenseError): provision(tmp_path,None)
    assert not (tmp_path/'private.pem').exists()


def test_partial_key_and_invalid_env(tmp_path):
    (tmp_path/'public.pem').write_text('not a key')
    with pytest.raises(LicenseError): provision(tmp_path,config(tmp_path))
    assert not (tmp_path/'private.pem').exists()
    (tmp_path/'public.pem').unlink()
    bad=dict(config(tmp_path),TELEGRAM_OWNER_IDS='bad')
    with pytest.raises(LicenseError): provision(tmp_path,bad)
    assert not (tmp_path/'.env').exists()


def test_no_shell_eval_and_no_overwrite(tmp_path):
    p=tmp_path/'env';p.write_text('TELEGRAM_OWNER_IDS=$(touch nope)\n')
    with pytest.raises(LicenseError): provision(tmp_path,read_env(p))
    assert not (tmp_path/'private.pem').exists()
    provision(tmp_path,config(tmp_path))
    with pytest.raises(LicenseError): provision(tmp_path,dict(config(tmp_path),TELEGRAM_OWNER_IDS='9'))
    assert '42,43' in (tmp_path/'.env').read_text()


def test_previous_installation_without_any_config(tmp_path):
    with pytest.raises(LicenseError):
        provision(tmp_path, config(tmp_path), existing_install=True)
    assert not list(tmp_path.iterdir())


def test_export_checks_pair(tmp_path):
    from setup_keys import owner_public_include
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    from cryptography.hazmat.primitives import serialization
    provision(tmp_path,config(tmp_path))
    assert export_public(tmp_path/'public.pem') in owner_public_include(tmp_path)
    (tmp_path/'public.pem').write_bytes(Ed25519PrivateKey.generate().public_key().public_bytes(serialization.Encoding.PEM,serialization.PublicFormat.SubjectPublicKeyInfo))
    with pytest.raises(LicenseError): owner_public_include(tmp_path)


def test_owner_discovery_only_private_start():
    from setup_keys import discover_owner_ids
    def message(uid,kind='private',text='/start',sender=None):
        return {'message':{'chat':{'type':kind,'id':uid},'from':{'id':uid if sender is None else sender},'text':text}}
    class Fake:
        def call(self,method,body):
            assert method=='getUpdates' and body['timeout']==0
            return [message(42),message(42),message(8,'group'),message(9,text='hello'),message(10,sender=11)]
    assert discover_owner_ids(Fake()) == [42]
