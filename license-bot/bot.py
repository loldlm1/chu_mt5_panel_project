"""Private Telegram long-polling issuer; no inbound server or database."""
import json
import logging
import os
import re
import time
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from http.client import HTTPException
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler, Request, build_opener

from licensing import LicenseError, MAX_ACCOUNT, MAX_TIME, issue, load_private

LOG = logging.getLogger('chu-license')
USAGE = 'Usage: /license <MT5 account|universal> [Nd|lifetime]\nExamples: /license 12345678, /licence universal 15d, /license universal lifetime'


def positive(text, maximum):
    if not isinstance(text, str) or not re.fullmatch(r'[1-9][0-9]{0,18}', text):
        raise LicenseError('invalid positive integer')
    value = int(text)
    if value > maximum:
        raise LicenseError('integer outside supported range')
    return value


@dataclass(frozen=True)
class Config:
    token: str = field(repr=False)
    owner_ids: frozenset[int] = field(repr=False)
    private_file: Path
    default_days: int

    @classmethod
    def from_env(cls, env, now=None):
        token = env.get('TELEGRAM_BOT_TOKEN', '')
        if (not re.fullmatch(r'[0-9]+:[A-Za-z0-9_-]+', token)
                or token.endswith(':REPLACE_WITH_BOTFATHER_TOKEN')):
            raise LicenseError('invalid Telegram token configuration')
        owners = frozenset(positive(x.strip(), MAX_ACCOUNT) for x in env.get('TELEGRAM_OWNER_IDS', '').split(','))
        private = env.get('LICENSE_PRIVATE_KEY_FILE', '')
        if not private or not Path(private).is_absolute():
            raise LicenseError('private key requires an absolute path')
        now = int(time.time()) if now is None else now
        if type(now) is not int or not 1 <= now <= MAX_TIME:
            raise LicenseError('invalid UTC clock')
        days = positive(env.get('LICENSE_DEFAULT_DAYS', '30'), (MAX_TIME - now) // 86400)
        return cls(token, owners, Path(private), days)


def reply_for(update, config, key, now):
    if not isinstance(update, dict):
        return None
    message = update.get('message')
    if not isinstance(message, dict):
        return None
    chat, sender = message.get('chat'), message.get('from')
    if not isinstance(chat, dict) or not isinstance(sender, dict):
        return None
    uid = sender.get('id')
    if (chat.get('type') != 'private' or type(uid) is not int or uid not in config.owner_ids
            or type(chat.get('id')) is not int or chat['id'] != uid or sender.get('is_bot')):
        return None
    text = message.get('text')
    if not isinstance(text, str):
        return None
    args = text.split()
    if not args or args[0] not in ('/license', '/licence', '/start', '/help'):
        return None
    result = {'chat_id': uid, 'text': USAGE + f'\nDefault: {config.default_days} days.'}
    if args[0] in ('/start', '/help') or len(args) not in (2, 3):
        return result
    try:
        account = None if args[1] == 'universal' else positive(args[1], MAX_ACCOUNT)
        if len(args) == 2 and not 1 <= config.default_days <= (MAX_TIME - now) // 86400:
            result['text'] = 'Default duration no longer fits the supported expiry range. Specify a valid duration or lifetime; update LICENSE_DEFAULT_DAYS.'
            return result
        duration = args[2] if len(args) == 3 else f'{config.default_days}d'
        if duration == 'lifetime':
            days = None
        elif duration.endswith('d'):
            days = positive(duration[:-1], MAX_TIME // 86400)
        else:
            raise LicenseError('invalid duration')
        token = issue(key, account, days, now)
    except LicenseError:
        return result
    def utc(timestamp):
        return datetime.fromtimestamp(timestamp, timezone.utc).strftime('%Y-%m-%d %H:%M:%S UTC')
    result['text'] = ('✅ License generated successfully\nCHU SNIPER MANAGER\n'
        f'Type: {"Universal" if account is None else "Account"}\n'
        f'Account: {"Any MT5 account" if account is None else account}\n'
        f'Validity: {"Lifetime" if days is None else str(days)+" days"}\n'
        f'Issued: {utc(now)}\nExpires: {"Lifetime" if days is None else utc(now+days*86400)}\n\n{token}')
    result['reply_markup'] = {'inline_keyboard': [[{'text': 'Copy License Key', 'copy_text': {'text': token}}]]}
    return result


class TelegramError(Exception):
    def __init__(self, retry_after=0, code=0):
        super().__init__('Telegram request failed')
        self.retry_after = retry_after if type(retry_after) is int and retry_after > 0 else 0
        self.code = code if type(code) is int else 0


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def read_response(response):
    raw = response.read(2_000_001)
    if len(raw) > 2_000_000:
        raise TelegramError()
    headers = getattr(response, 'headers', None)
    if headers is not None and not headers.get('Transfer-Encoding'):
        length = headers.get('Content-Length')
        # Bounded HTTPResponse.read(n) can return early EOF without raising.
        if length is not None and (not re.fullmatch(r'[0-9]{1,10}', length) or int(length) != len(raw)):
            raise TelegramError()
    return raw


class Telegram:
    def __init__(self, token):
        self._url = f'https://api.telegram.org/bot{token}/'
        self._opener = build_opener(NoRedirect())

    def call(self, method, body):
        if method not in ('getUpdates', 'sendMessage', 'getMe'):
            raise TelegramError()
        req = Request(self._url + method, data=json.dumps(body).encode(),
                      headers={'Content-Type': 'application/json'}, method='POST')
        status = 0
        try:
            try:
                with self._opener.open(req, timeout=45) as response:
                    raw = read_response(response)
            except HTTPError as exc:
                status = exc.code
                with exc:
                    raw = read_response(exc)
            try:
                obj = json.loads(raw)
            except (ValueError, RecursionError):
                # Preserve status for complete but unparseable error bodies.
                raise TelegramError(code=status) from None
            if not isinstance(obj, dict):
                # The complete error body has no Bot API object, but HTTP status is known.
                raise TelegramError(code=status)
            if status or obj.get('ok') is not True:
                params = obj.get('parameters')
                raise TelegramError(params.get('retry_after', 0) if isinstance(params, dict) else 0, status or obj.get('error_code', 0))
            if 'result' not in obj:
                raise TelegramError()
            return obj['result']
        except (URLError, OSError, HTTPException):
            # A truncated/error response remains a transport failure, never a permanent delivery rejection.
            raise TelegramError() from None
        except ValueError:
            # Preserve a known HTTP status for malformed error bodies; never log content.
            raise TelegramError(code=status) from None


@dataclass
class DeliveryFailures:
    """Only one head-of-queue update is tracked; transient failures never consume it."""
    update_id: int = -1
    count: int = 0

    def exhausted(self, uid):
        if self.update_id != uid:
            self.update_id, self.count = uid, 0
        self.count += 1
        return self.count >= 3

    def clear(self):
        self.update_id, self.count = -1, 0


def poll(api, config, key, offset, clock, delivery=None):
    if delivery is None:
        delivery = DeliveryFailures()
    updates = api.call('getUpdates', {'offset': offset, 'timeout': 30, 'allowed_updates': ['message']})
    if not isinstance(updates, list):
        raise TelegramError()
    for update in updates:
        if not isinstance(update, dict) or type(update.get('update_id')) is not int:
            raise TelegramError()
        uid = update['update_id']
        if uid < offset:
            continue
        reply = reply_for(update, config, key, clock())
        if reply is not None:
            try:
                api.call('sendMessage', reply)
            except TelegramError as exc:
                if exc.code == 403:
                    LOG.warning('Recipient unavailable; skipping blocked reply')
                elif exc.code == 400 and not exc.retry_after and delivery.exhausted(uid):
                    LOG.error('Telegram rejected this reply three times (400); skipping failed update; owner may retry command')
                else:
                    raise
        delivery.clear()
        offset = uid + 1
        yield offset


def retry_delay(failures, retry_after):
    return max(min(60, 2 ** min(failures, 6)), retry_after)


def load_configuration(env):
    config = Config.from_env(env)
    return config, load_private(config.private_file)


def main(check_only=False):
    logging.basicConfig(level=logging.INFO, format='%(levelname)s %(message)s')
    try:
        config, key = load_configuration(os.environ)
    except LicenseError:
        LOG.error('Invalid configuration or private key. Check protected configuration files.')
        return 2
    if check_only:
        LOG.info('Local configuration and private key preflight passed')
        return 0
    api = Telegram(config.token)
    delivery = DeliveryFailures()
    offset = failures = 0
    LOG.info('CHU License Bot v0.18.0 started')
    while True:
        try:
            for offset in poll(api, config, key, offset, lambda: int(time.time()), delivery):
                pass
            failures = 0
        except TelegramError as exc:
            if exc.code == 401:
                LOG.error('Telegram authentication rejected (401); check bot token and restart service')
                return 2
            if exc.code == 409:
                LOG.warning('Telegram polling conflict (409); check for another instance or webhook')
            elif exc.code == 400:
                LOG.warning('Telegram request rejected (400); check bot configuration or reply compatibility')
            delay = retry_delay(failures, exc.retry_after)
            failures = min(failures + 1, 6)
            LOG.warning('Telegram unavailable; retry in %s seconds', delay)
            time.sleep(delay)


if __name__ == '__main__':
    raise SystemExit(main())
