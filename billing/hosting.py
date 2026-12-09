import re
from urllib.parse import urlsplit

def origin_for(hosted, supplied):
    if not hosted:
        return "http://127.0.0.1:8765"
    u=urlsplit(supplied)
    if (u.scheme!="https" or not u.hostname or u.netloc!=u.hostname or
        u.path not in ("","/") or u.query or u.fragment or
        not re.fullmatch(r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62}",u.hostname) or
        u.hostname.endswith((".localhost",".local",".internal",".invalid"))):
        raise RuntimeError("Invalid HTTPS staging hostname.")
    return "https://"+u.hostname

def verify_hosted(hosted,auth,db,enabled):
    if hosted and (not auth or not db or enabled!="1"):
        raise RuntimeError("Hosted sandbox requires verified account auth, Neon and explicit staging approval.")
