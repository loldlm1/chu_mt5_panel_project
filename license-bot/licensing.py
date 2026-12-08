"""Provisional CHU1 wire contract, pending native MQL5 qualification."""
import base64
import binascii
import os
import re
import struct
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import (
    Ed25519PrivateKey, Ed25519PublicKey,
)

MAX_TIME = int(datetime(3000, 12, 31, 23, 59, 59, tzinfo=timezone.utc).timestamp())
MAX_ACCOUNT = (1 << 63) - 1
MAGIC = b'CH\x01'
PAYLOAD = struct.Struct('>3sQQQ')
TOKEN_PATTERN = re.compile(r'CHU1\.[A-Za-z0-9_-]{122}', re.ASCII)


class LicenseError(ValueError):
    """Invalid license, input, or key configuration."""


@dataclass(frozen=True)
class License:
    account: int | None
    issued: int
    expires: int | None


def _in_range(value, minimum, maximum):
    return type(value) is int and minimum <= value <= maximum


def _encode(raw):
    return 'CHU1.' + base64.urlsafe_b64encode(raw).decode('ascii').rstrip('=')


def issue(key: Ed25519PrivateKey, account: int | None, days: int | None, now: int) -> str:
    if account is not None and not _in_range(account, 1, MAX_ACCOUNT):
        raise LicenseError('invalid account')
    if not _in_range(now, 1, MAX_TIME):
        raise LicenseError('invalid issue time')
    if days is not None and not _in_range(days, 1, (MAX_TIME - now) // 86400):
        raise LicenseError('invalid duration')
    expires = 0 if days is None else now + days * 86400
    payload = PAYLOAD.pack(MAGIC, account or 0, now, expires)
    return _encode(payload + key.sign(payload))


def verify(key: Ed25519PublicKey, token: str, account: int, now: int) -> License:
    if not isinstance(token, str) or not TOKEN_PATTERN.fullmatch(token):
        raise LicenseError('invalid license format')
    try:
        raw = base64.b64decode(token[5:] + '==', altchars=b'-_', validate=True)
    except (ValueError, binascii.Error):
        raise LicenseError('invalid encoding') from None
    if len(raw) != PAYLOAD.size + 64 or _encode(raw) != token:
        raise LicenseError('noncanonical license')
    payload, signature = raw[:PAYLOAD.size], raw[PAYLOAD.size:]
    try:
        key.verify(signature, payload)
    except InvalidSignature:
        raise LicenseError('invalid signature') from None
    magic, bound, issued, expires = PAYLOAD.unpack(payload)
    if (magic != MAGIC or bound > MAX_ACCOUNT or not _in_range(issued, 1, MAX_TIME)
            or (expires and not issued < expires <= MAX_TIME)):
        raise LicenseError('invalid signed fields')
    if not _in_range(account, 1, MAX_ACCOUNT) or (bound and bound != account):
        raise LicenseError('account mismatch')
    if expires and (not _in_range(now, 1, MAX_TIME) or not issued <= now < expires):
        raise LicenseError('license not currently valid')
    return License(bound or None, issued, expires or None)


def load_private(path: Path) -> Ed25519PrivateKey:
    try:
        key = serialization.load_pem_private_key(path.read_bytes(), password=None)
    except (ValueError, TypeError, OSError):
        raise LicenseError('invalid or unavailable private key') from None
    if not isinstance(key, Ed25519PrivateKey):
        raise LicenseError('expected Ed25519 private key')
    return key


def export_public(path: Path) -> str:
    try:
        key = serialization.load_pem_public_key(path.read_bytes())
    except (ValueError, TypeError, OSError):
        raise LicenseError('invalid or unavailable public key') from None
    if not isinstance(key, Ed25519PublicKey):
        raise LicenseError('expected Ed25519 public key')
    return key.public_bytes_raw().hex()


def _write_new(path: Path, data: bytes, mode: int):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, mode)
    with os.fdopen(fd, 'wb') as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())


def create_keys(private: Path, public: Path):
    """Create once in a trusted directory; fail closed on partial/mismatched pair."""
    if private.resolve() == public.resolve() or private.is_symlink() or public.is_symlink():
        raise LicenseError('invalid key paths')
    if private.exists() or public.exists():
        if not (private.is_file() and public.is_file()):
            raise LicenseError('incomplete key pair: restore existing files')
        if load_private(private).public_key().public_bytes_raw().hex() != export_public(public):
            raise LicenseError('key pair mismatch: restore existing files')
        return
    key = Ed25519PrivateKey.generate()
    try:
        _write_new(private, key.private_bytes(serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8, serialization.NoEncryption()), 0o600)
        _write_new(public, key.public_key().public_bytes(serialization.Encoding.PEM,
            serialization.PublicFormat.SubjectPublicKeyInfo), 0o644)
    except OSError:
        raise LicenseError('key creation failed: inspect existing files before retrying') from None
