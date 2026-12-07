import base64
import pytest
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from licensing import issue, verify, LicenseError, export_public, load_private, create_keys, MAX_TIME

NOW=1796600000
KEY=Ed25519PrivateKey.from_private_bytes(bytes.fromhex('9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60'))

@pytest.mark.parametrize('account,days',[(None,30),(12345678,15),(None,None),(9223372036854775807,None)])
def test_roundtrip(account,days):
    token=issue(KEY,account,days,NOW)
    assert len(token)==127
    result=verify(KEY.public_key(),token,account or 7,NOW)
    assert result.account==account
    assert result.issued==NOW
    assert result.expires==(NOW+days*86400 if days is not None else None)

def test_temporal_boundaries():
    token=issue(KEY,123,1,NOW)
    for t in (NOW-1,NOW+86400):
        with pytest.raises(LicenseError): verify(KEY.public_key(),token,123,t)
    assert verify(KEY.public_key(),token,123,NOW+86399).account==123
    with pytest.raises(LicenseError): verify(KEY.public_key(),token,124,NOW)

@pytest.mark.parametrize('account,days,now',[(0,1,NOW),(-1,1,NOW),(True,1,NOW),(2**63,1,NOW),(1,0,NOW),(1,-1,NOW),(1,True,NOW),(1,1,MAX_TIME),(1,1,0),(1,1,MAX_TIME+1)])
def test_bad_issue(account,days,now):
    with pytest.raises(LicenseError): issue(KEY,account,days,now)

def test_tamper_encoding_wrong_key():
    token=issue(KEY,None,30,NOW)
    raw=bytearray(base64.urlsafe_b64decode(token[5:]+'='*2))
    for pos in (0,8,24,26,89):
        changed=raw.copy(); changed[pos]^=1
        altered='CHU1.'+base64.urlsafe_b64encode(changed).decode().rstrip('=')
        with pytest.raises(LicenseError): verify(KEY.public_key(),altered,7,NOW)
    for bad in (token+'=',token+'\n','CHU2.'+token[5:],token[:-1],token.replace('CHU1.','chu1.'),'',token[:6]+'!'+token[7:]):
        with pytest.raises(LicenseError): verify(KEY.public_key(),bad,7,NOW)
    with pytest.raises(LicenseError): verify(Ed25519PrivateKey.generate().public_key(),token,7,NOW)

def test_rfc8032_vector():
    assert KEY.public_key().public_bytes_raw().hex()=='d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a'
    assert KEY.sign(b'').hex()=='e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b'

def test_key_lifecycle(tmp_path):
    private=tmp_path/'private.pem'; public=tmp_path/'public.pem'
    create_keys(private,public)
    original=private.read_bytes(); key=load_private(private)
    assert private.stat().st_mode & 0o777==0o600
    assert export_public(public)==key.public_key().public_bytes_raw().hex()
    create_keys(private,public)
    assert private.read_bytes()==original
    private.unlink()
    with pytest.raises(LicenseError): create_keys(private,public)
    assert not private.exists()
