"""Validate the signed native-runner fixtures independently of MQL5 execution."""
import base64
import re
from pathlib import Path

import pytest
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from licensing import LicenseError, MAGIC, MAX_ACCOUNT, MAX_TIME, PAYLOAD, verify

KEY=Ed25519PrivateKey.from_private_bytes(bytes.fromhex('9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60'))
NOW=1796600000
RUNNER=Path(__file__).resolve().parents[2]/'Scripts/Chu_License_Tests.mq5'


def test_signed_invalid_native_claims():
    expected={
        'wrong signed product':(b'XX\x01',0,NOW,0),
        'wrong signed version':(b'CH\x02',0,NOW,0),
        'signed account overflow':(MAGIC,MAX_ACCOUNT+1,NOW,0),
        'signed zero issuance':(MAGIC,0,0,0),
        'signed issuance overflow':(MAGIC,0,MAX_TIME+1,0),
        'signed expiry equals issuance':(MAGIC,0,NOW,NOW),
        'signed expiry before issuance':(MAGIC,0,NOW,NOW-1),
        'signed expiry overflow':(MAGIC,0,NOW,MAX_TIME+1),
    }
    found=dict((label,token) for token,label in re.findall(r'Check\(ChuVerifyLicense\("(CHU1\.[A-Za-z0-9_-]+)",publicKey,claims\)==CHU_LICENSE_INVALID,"([^"]+)"\);',RUNNER.read_text()))
    assert found.keys()==expected.keys()
    for label,fields in expected.items():
        token=found[label]; raw=base64.urlsafe_b64decode(token[5:]+'==')
        assert len(raw)==91 and PAYLOAD.unpack(raw[:27])==fields
        KEY.public_key().verify(raw[27:],raw[:27])
        with pytest.raises(LicenseError,match='invalid signed fields'):
            verify(KEY.public_key(),token,7,NOW)


def test_native_noncanonical_tail_is_same_bytes_but_rejected():
    token=re.search(r'string temporal="(CHU1\.[A-Za-z0-9_-]+)";',RUNNER.read_text()).group(1)
    assert token.endswith('Q')
    altered=token[:-1]+'R'
    assert base64.urlsafe_b64decode(token[5:]+'==')==base64.urlsafe_b64decode(altered[5:]+'==')
    with pytest.raises(LicenseError,match='noncanonical'):
        verify(KEY.public_key(),altered,12345678,NOW)
