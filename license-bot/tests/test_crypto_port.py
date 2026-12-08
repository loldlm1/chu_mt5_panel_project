"""Additional arithmetic check, NOT a native MQL5 compiler or runner."""
import ctypes
import re
import shutil
import subprocess
from pathlib import Path

import pytest
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey


def test_cpp_syntax_adaptation(tmp_path):
    compiler = shutil.which('g++')
    if not compiler:
        pytest.skip('g++ unavailable; native MQL5 QA still required')
    source = Path(__file__).resolve().parents[2] / 'Experts/ChuSniper/LicenseEd25519.mqh'
    adapted = re.sub(r'\b(uchar|long)\s+&(\w+)\[\]', r'\1 *\2', source.read_text())
    cpp = tmp_path / 'check.cpp'
    cpp.write_text('using uchar=unsigned char; using ulong=unsigned long;\n'
        'static_assert(sizeof(long)==8 && sizeof(ulong)==8);\n' + adapted +
        '\nextern "C" bool check(const uchar *k,const uchar *s,const uchar *m,int n){return ChuEdVerify(k,s,m,n);}\n')
    so = tmp_path / 'check.so'
    subprocess.run([compiler, '-std=c++17', '-O2', '-Wall', '-Wextra', '-Werror', '-shared', '-fPIC', str(cpp), '-o', str(so)], check=True)
    check = ctypes.CDLL(str(so)).check
    check.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int]
    check.restype = ctypes.c_bool
    for i in range(100):
        key = Ed25519PrivateKey.generate()
        msg = bytes([i]) * (i % 48)
        public = key.public_key().public_bytes_raw()
        sig = key.sign(msg)
        assert check(public, sig, msg, len(msg))
        changed = bytes([sig[0] ^ 1]) + sig[1:]
        assert not check(public, changed, msg, len(msg))
        order = 2**252 + 27742317777372353535851937790883648493
        noncanonical = sig[:32] + (int.from_bytes(sig[32:], 'little') + order).to_bytes(32, 'little')
        assert not check(public, noncanonical, msg, len(msg))
        assert not check(b'\x01' + b'\x00' * 31, sig, msg, len(msg))
