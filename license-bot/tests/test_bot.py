import pytest
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from licensing import verify, LicenseError
from bot import Config, reply_for, poll, TelegramError, retry_delay

KEY=Ed25519PrivateKey.generate()
NOW=1796600000
ENV={'TELEGRAM_BOT_TOKEN':'12345:synthetic_token','TELEGRAM_OWNER_IDS':'1234567890123,42','LICENSE_PRIVATE_KEY_FILE':'/tmp/not-used'}


def update(text='/license universal',uid=42,kind='private'):
    return {'update_id':5,'message':{'chat':{'id':uid,'type':kind},'from':{'id':uid},'text':text}}


@pytest.mark.parametrize('command,account,days',[('/license universal',None,30),('/licence 12345678',12345678,30),('/license universal 15d',None,15),('/licence 12345678 lifetime',12345678,None),('/license universal lifetime',None,None)])
def test_commands(command,account,days):
    cfg=Config.from_env(ENV)
    reply=reply_for(update(command),cfg,KEY,NOW)
    key=reply['reply_markup']['inline_keyboard'][0][0]['copy_text']['text']
    assert key in reply['text'] and len(key)<=256
    result=verify(KEY.public_key(),key,account or 7,NOW)
    assert result.account==account
    assert result.expires==(NOW+days*86400 if days is not None else None)
    assert reply['chat_id']==42


@pytest.mark.parametrize('u',[update(uid=43),update(kind='group'),update(kind='supergroup'),{'channel_post':{}},{'inline_query':{}},update(uid=True),{'message':{'chat':{'type':'private','id':42},'text':'/license universal'}}])
def test_unauthorized(u):
    assert reply_for(u,Config.from_env(ENV),KEY,NOW) is None


@pytest.mark.parametrize('command',['/license','/license 0','/license universal 0d','/license universal -1d','/license universal 999999999999999999999999999d','/license universal 2h','/license universal 2d extra','/license 9223372036854775808','/help','/start'])
def test_usage(command):
    r=reply_for(update(command),Config.from_env(ENV),KEY,NOW)
    assert '/license' in r['text'] and 'reply_markup' not in r


@pytest.mark.parametrize('name,value',[('TELEGRAM_OWNER_IDS',''),('TELEGRAM_OWNER_IDS','42,bad'),('TELEGRAM_OWNER_IDS','0'),('TELEGRAM_BOT_TOKEN',''),('LICENSE_PRIVATE_KEY_FILE',''),('LICENSE_DEFAULT_DAYS','0'),('LICENSE_DEFAULT_DAYS','abc')])
def test_invalid_config(name,value):
    with pytest.raises(LicenseError): Config.from_env(dict(ENV,**{name:value}))


def test_default_override_and_big_id():
    cfg=Config.from_env(dict(ENV,LICENSE_DEFAULT_DAYS='9'))
    r=reply_for(update(uid=1234567890123),cfg,KEY,NOW)
    key=r['reply_markup']['inline_keyboard'][0][0]['copy_text']['text']
    assert verify(KEY.public_key(),key,99,NOW).expires==NOW+9*86400
    assert cfg.token not in repr(cfg)


def test_poll_retry_and_offset():
    class Fake:
        def __init__(self):self.calls=[];self.fail=True
        def call(self,method,body):
            self.calls.append((method,body))
            if method=='getUpdates':return [update(uid=43),dict(update(),update_id=6)]
            if self.fail:raise TelegramError(9)
            return {}
    fake=Fake();cfg=Config.from_env(ENV)
    # The generator yields the acknowledged offset before handling next update.
    offsets=poll(fake,cfg,KEY,0,lambda:NOW)
    assert next(offsets)==6
    with pytest.raises(TelegramError):next(offsets)
    fake.fail=False
    assert list(poll(fake,cfg,KEY,6,lambda:NOW))==[7]
    assert fake.calls[-2][1]['offset']==6
    assert retry_delay(0,0)==1 and retry_delay(10,9)==60 and retry_delay(0,90)==90


def test_blocked_recipient_does_not_stall_other_owners():
    class Fake:
        def call(self,method,body):
            if method=='getUpdates':return [update(),dict(update(uid=1234567890123),update_id=6)]
            if body['chat_id']==42:raise TelegramError(code=403)
            return {}
    assert list(poll(Fake(),Config.from_env(ENV),KEY,0,lambda:NOW)) == [6,7]


def test_permanent_delivery_failure_is_bounded(caplog):
    from bot import DeliveryFailures
    class Fake:
        def __init__(self): self.recipients=[]
        def call(self,method,body):
            if method=='getUpdates': return [update(),dict(update(uid=1234567890123),update_id=6)]
            self.recipients.append(body['chat_id'])
            if body['chat_id']==42: raise TelegramError(code=400)
            return {}
    fake=Fake(); cfg=Config.from_env(ENV); failures=DeliveryFailures()
    for _ in range(2):
        with pytest.raises(TelegramError): list(poll(fake,cfg,KEY,0,lambda:NOW,failures))
    assert list(poll(fake,cfg,KEY,0,lambda:NOW,failures))==[6,7]
    assert fake.recipients==[42,42,42,1234567890123]
    assert cfg.token not in caplog.text and 'CHU1.' not in caplog.text


@pytest.mark.parametrize('code',[0,401,409,429,500])
def test_global_or_transient_delivery_not_skipped(code):
    from bot import DeliveryFailures
    class Fake:
        def call(self,method,body):
            if method=='getUpdates': return [update()]
            raise TelegramError(code=code)
    failures=DeliveryFailures(); cfg=Config.from_env(ENV)
    for _ in range(4):
        with pytest.raises(TelegramError): list(poll(Fake(),cfg,KEY,0,lambda:NOW,failures))


def test_truncated_response_is_normalized():
    from bot import Telegram
    from http.client import IncompleteRead
    class Response:
        def __enter__(self): return self
        def __exit__(self,*args): pass
        def read(self,n): raise IncompleteRead(b'synthetic secret',9)
    class Opener:
        def open(self,*args,**kwargs): return Response()
    api=Telegram(ENV['TELEGRAM_BOT_TOKEN']); api._opener=Opener()
    with pytest.raises(TelegramError) as caught: api.call('getUpdates',{})
    assert 'synthetic secret' not in str(caught.value)


@pytest.mark.parametrize('failure',[OSError('synthetic secret'),ValueError('synthetic secret')])
def test_transport_normalization(failure):
    from bot import Telegram
    class Opener:
        def open(self,*args,**kwargs): raise failure
    api=Telegram(ENV['TELEGRAM_BOT_TOKEN']); api._opener=Opener()
    with pytest.raises(TelegramError): api.call('getUpdates',{})


def test_default_remaining_limit():
    from licensing import MAX_TIME
    limit=(MAX_TIME-NOW)//86400
    cfg=Config.from_env(dict(ENV,LICENSE_DEFAULT_DAYS=str(limit)),now=NOW)
    assert 'reply_markup' in reply_for(update(),cfg,KEY,NOW)
    with pytest.raises(LicenseError): Config.from_env(dict(ENV,LICENSE_DEFAULT_DAYS=str(limit+1)),now=NOW)
    result=reply_for(update(),cfg,KEY,MAX_TIME-limit*86400+1)
    assert 'Default duration no longer fits' in result['text'] and 'reply_markup' not in result
    assert 'reply_markup' in reply_for(update('/license universal lifetime'),cfg,KEY,MAX_TIME)


def test_example_token_is_rejected():
    with pytest.raises(LicenseError): Config.from_env(dict(ENV,TELEGRAM_BOT_TOKEN='123456:REPLACE_WITH_BOTFATHER_TOKEN'))


def test_local_preflight_requires_readable_key(tmp_path):
    from bot import load_configuration
    from licensing import create_keys
    private=tmp_path/'private.pem'; public=tmp_path/'public.pem'
    env=dict(ENV,LICENSE_PRIVATE_KEY_FILE=str(private))
    with pytest.raises(LicenseError): load_configuration(env)
    create_keys(private,public)
    cfg,key=load_configuration(env)
    assert cfg.private_file==private and key.public_key().public_bytes_raw().hex()==public_key_hex(public)


def public_key_hex(path):
    from licensing import export_public
    return export_public(path)


def test_400_from_getupdates_is_not_a_delivery_failure():
    from bot import DeliveryFailures
    class Fake:
        def call(self,method,body):
            assert method=='getUpdates'
            raise TelegramError(code=400)
    failures=DeliveryFailures()
    for _ in range(4):
        with pytest.raises(TelegramError): list(poll(Fake(),Config.from_env(ENV),KEY,0,lambda:NOW,failures))
    assert failures.count==0


def test_authentication_failure_has_actionable_diagnostic(monkeypatch,caplog):
    from bot import main
    class Fake:
        def __init__(self,token): pass
        def call(self,method,body): raise TelegramError(code=401)
    monkeypatch.setattr('bot.Telegram',Fake)
    monkeypatch.setattr('bot.load_configuration',lambda env:(Config.from_env(ENV),KEY))
    assert main()==2
    assert 'authentication rejected (401)' in caplog.text and ENV['TELEGRAM_BOT_TOKEN'] not in caplog.text


def test_polling_conflict_and_rate_limit_backoff(monkeypatch,caplog):
    from bot import main
    class Fake:
        def __init__(self,token): self.errors=iter([TelegramError(code=409),TelegramError(90,429),TelegramError(code=401)])
        def call(self,method,body): raise next(self.errors)
    delays=[]
    monkeypatch.setattr('bot.Telegram',Fake)
    monkeypatch.setattr('bot.load_configuration',lambda env:(Config.from_env(ENV),KEY))
    monkeypatch.setattr('bot.time.sleep',delays.append)
    assert main()==2 and delays==[1,90]
    assert 'polling conflict (409)' in caplog.text
