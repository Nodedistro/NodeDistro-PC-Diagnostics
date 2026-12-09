"""Local Neon Auth adapter. No passwords or upstream tokens are written to disk."""
import hashlib
import secrets
import threading
import time
import requests

BASE="https://ep-delicate-snow-be8vl4oq.neonauth.c-9.us-east-2.aws.neon.tech/neondb/auth"
ORIGIN="http://127.0.0.1:8765"
TTL=3600
MAX_SESSIONS=64
_sessions={}
_lock=threading.RLock()

class AuthUnavailable(Exception):
    pass
class AuthDenied(Exception):
    pass

def _request(client,method,path,**kwargs):
    try:
        response=client.request(method,BASE+path,headers={"Origin":ORIGIN,"Accept":"application/json","Cache-Control":"no-cache"},timeout=10,allow_redirects=False,**kwargs)
    except requests.RequestException:
        raise AuthUnavailable() from None
    if response.status_code in (400,401,403,429): raise AuthDenied()
    if not 200<=response.status_code<300: raise AuthUnavailable()
    try: return response.json()
    except ValueError: raise AuthUnavailable() from None

def _identity(client):
    # Revalidate remotely on every protected browser request; no client-supplied user ID.
    result=_request(client,"GET","/get-session?disableCookieCache=true")
    if not isinstance(result,dict) or not isinstance(result.get("user"),dict) or not isinstance(result.get("session"),dict):
        raise AuthDenied()
    user=result["user"]
    uid=user.get("id")
    if not isinstance(uid,str) or not uid or len(uid)>256 or user.get("emailVerified") is not True:
        raise AuthDenied()
    if result["session"].get("userId")!=uid:
        raise AuthDenied()
    # A stable project-specific pseudonym; no email stored in billing tables.
    return "neon:"+hashlib.sha256(("ndpc-sandbox-user-v1:"+uid).encode()).hexdigest()

def _prune():
    now=time.monotonic()
    for handle,(client,expiry,identity) in list(_sessions.items()):
        if expiry<=now:
            _sessions.pop(handle,None)
            client.close()

def sign_in(email,password):
    if not isinstance(email,str) or not isinstance(password,str) or not 1<=len(email)<=254 or not 1<=len(password)<=1024:
        raise AuthDenied()
    client=requests.Session()
    client.trust_env=False
    try:
        _request(client,"POST","/sign-in/email",json={"email":email,"password":password,"rememberMe":False})
        identity=_identity(client)
        handle=secrets.token_urlsafe(32)
        with _lock:
            _prune()
            if len(_sessions)>=MAX_SESSIONS: raise AuthUnavailable()
            _sessions[handle]=(client,time.monotonic()+TTL,identity)
        return handle,identity
    except Exception:
        client.close()
        raise

def verify(handle):
    with _lock:
        _prune()
        item=_sessions.get(handle)
        if not item: raise AuthDenied()
        client,expiry,identity=item
        try: current=_identity(client)
        except AuthDenied:
            _sessions.pop(handle,None)
            client.close()
            raise
        if current!=identity:
            _sessions.pop(handle,None)
            client.close()
            raise AuthDenied()
        return current

def sign_out(handle):
    with _lock:
        item=_sessions.pop(handle,None)
        if not item: return
        client=item[0]
        try: _request(client,"POST","/sign-out",json={})
        except (AuthUnavailable,AuthDenied): pass
        finally: client.close()
