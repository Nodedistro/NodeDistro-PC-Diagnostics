"""Local-only Stripe sandbox checkout and device licenses. Never grants production licenses."""
import json, os, secrets, sqlite3, time, hashlib, hmac, re
from pathlib import Path
from contextlib import contextmanager
from urllib.parse import urlparse, parse_qs
from werkzeug.middleware.proxy_fix import ProxyFix
from hosting import origin_for, verify_hosted
from threading import Lock
from collections import defaultdict, deque
import stripe
from flask import Flask, request, session, abort, redirect, render_template_string, url_for, jsonify

ROOT = Path(__file__).resolve().parent
CAT = json.loads((ROOT / "catalog.json").read_text())
PLANS = CAT["plans"]
HOSTED = os.environ.get("NDPC_HOSTED_SANDBOX", "") == "1"
BASE = origin_for(HOSTED, os.environ.get("NDPC_SANDBOX_ORIGIN",""))
DB = ROOT / "sandbox.sqlite3"
NEON_URL = os.environ.get("NDPC_SANDBOX_DATABASE_URL", "")
KEY = os.environ.get("NDPC_STRIPE_TEST_KEY", "")
SIGNING = os.environ.get("NDPC_SANDBOX_SESSION_SECRET", "")
WEBHOOK = os.environ.get("NDPC_STRIPE_TEST_WEBHOOK_SECRET", "")
TEST_CODE = os.environ.get("NDPC_SANDBOX_ACCESS_CODE", "")
AUTH_REQUIRED = os.environ.get("NDPC_NEON_AUTH_REQUIRED", "0") == "1"
import neon_identity
neon_identity.ORIGIN = BASE
app = Flask(__name__)
app.secret_key = SIGNING or secrets.token_hex(32)
app.config.update(SESSION_COOKIE_HTTPONLY=True, SESSION_COOKIE_SAMESITE="Lax",
                  MAX_CONTENT_LENGTH=1024*1024, TRUSTED_HOSTS=[urlparse(BASE).hostname],
                  SESSION_COOKIE_SECURE=HOSTED, SESSION_COOKIE_NAME="__Host-ndpc-sandbox" if HOSTED else "ndpc-local")
if HOSTED:
    verify_hosted(HOSTED,AUTH_REQUIRED,NEON_URL,os.environ.get("NDPC_HOSTED_STAGING_APPROVED",""))
    app.wsgi_app=ProxyFix(app.wsgi_app,x_for=1,x_proto=1)
_attempts=defaultdict(deque)
_rate_lock=Lock()
stripe.api_key = KEY
stripe.max_network_retries = 2

class PgConnection:
    """Translate only the application's fixed parameterized SQL statements."""
    def __init__(self, conn):
        self.conn = conn

    def execute(self, sql, params=()):
        if sql.startswith("INSERT OR IGNORE INTO "):
            sql = sql.replace("INSERT OR IGNORE INTO ", "INSERT INTO ", 1) + " ON CONFLICT DO NOTHING"
        # All callers use fixed SQL strings; user input only travels as bound values.
        return self.conn.execute(sql.replace("?", "%s"), params)

def validate_neon_url():
    u = urlparse(NEON_URL)
    q = parse_qs(u.query)
    if (u.scheme not in ("postgres","postgresql") or u.hostname not in ("ep-delicate-snow-be8vl4oq.c-9.us-east-2.aws.neon.tech","ep-delicate-snow-be8vl4oq-pooler.c-9.us-east-2.aws.neon.tech") or u.path != "/neondb" or u.username != "ndpc_sandbox_app" or not u.password or u.port not in (None,5432) or u.fragment):
        raise RuntimeError("Expected the dedicated PC Diagnostics Neon endpoint and ndpc_sandbox_app role.")
    if q.get("sslmode") not in (["require"],["verify-ca"],["verify-full"]):
        raise RuntimeError("Neon TLS is required.")
    # Do not permit URL-supplied options to replace the dedicated search path.
    if any(k not in ("sslmode","channel_binding") for k in q):
        raise RuntimeError("Unexpected Neon connection parameter.")

@contextmanager
def db():
    if NEON_URL:
        import psycopg
        from psycopg.rows import dict_row
        validate_neon_url()
        with psycopg.connect(NEON_URL, connect_timeout=10, row_factory=dict_row,
                             options="-c search_path=ndpc_sandbox,pg_catalog -c statement_timeout=15000") as conn:
            yield PgConnection(conn)
        return
    conn = sqlite3.connect(DB, timeout=15)
    conn.row_factory = sqlite3.Row
    try:
        conn.execute("PRAGMA foreign_keys=ON")
        with conn:
            yield conn
    finally:
        conn.close()

def lock_license(c,order_id):
    if NEON_URL:
        c.execute("SELECT order_id FROM licenses WHERE order_id=? FOR UPDATE",(order_id,)).fetchone()
    else:
        c.execute("BEGIN IMMEDIATE")

def init():
    if NEON_URL:
        with db() as c:
            role=c.execute("SELECT current_user AS role, has_schema_privilege(current_user, 'neon_auth', 'USAGE') AS auth_access").fetchone()
            if role["role"] != "ndpc_sandbox_app" or role["auth_access"]:
                raise RuntimeError("Restricted Neon billing role is required.")
            # Schema is provisioned separately by the database administrator.
            for table in ("orders","licenses","activations","events"):
                c.execute("SELECT 1 FROM ndpc_sandbox."+table+" LIMIT 0")
        return
    with db() as c:
        c.executescript("""
        CREATE TABLE IF NOT EXISTS orders(
          id TEXT PRIMARY KEY, owner TEXT NOT NULL, plan TEXT NOT NULL,
          created INTEGER NOT NULL, stripe_session TEXT UNIQUE,
          checkout_url TEXT);
        CREATE TABLE IF NOT EXISTS licenses(
          order_id TEXT PRIMARY KEY REFERENCES orders(id), key_hash TEXT UNIQUE NOT NULL);
        CREATE TABLE IF NOT EXISTS activations(
          order_id TEXT NOT NULL REFERENCES licenses(order_id),
          device TEXT NOT NULL, created INTEGER NOT NULL, PRIMARY KEY(order_id,device));
        CREATE TABLE IF NOT EXISTS events(
          id TEXT PRIMARY KEY, type TEXT NOT NULL, received INTEGER NOT NULL);
        """)

def verify_account():
    if not KEY.startswith("sk_test_") or not WEBHOOK.startswith("whsec_"):
        raise RuntimeError("A test API key and sandbox webhook signing secret are required.")
    if len(SIGNING)<32 or len(TEST_CODE)<16 or secrets.compare_digest(SIGNING,TEST_CODE):
        raise RuntimeError("Configure distinct random local session and access secrets.")
    if stripe.Account.retrieve().id != CAT["account"]:
        raise RuntimeError("Wrong Stripe sandbox account.")
    for plan in PLANS.values():
        p = stripe.Price.retrieve(plan["price"])
        recurring = p.recurring
        expected = {"monthly":"month","yearly":"year"}.get(plan["term"])
        if (p.livemode or not p.active or p.currency != "cad" or
            p.unit_amount != plan["amount"] or p.product != "ndpc_"+plan["edition"] or
            p.tax_behavior != "exclusive" or
            (expected and (not recurring or recurring.interval != expected or recurring.interval_count != 1)) or
            (not expected and recurring)):
            raise RuntimeError("Sandbox price mismatch.")

@app.before_request
def local_only():
    if HOSTED:
        if not request.is_secure or request.host!=urlparse(BASE).hostname:
            abort(403)
        if request.method=="POST" and request.endpoint in {"login","checkout","test_license","portal"}:
            limit=10 if request.endpoint=="login" else 60
            now=time.monotonic()
            with _rate_lock:
                for key,queue in list(_attempts.items()):
                    while queue and now-queue[0]>60: queue.popleft()
                    if not queue: del _attempts[key]
                key=(request.remote_addr,request.endpoint)
                if key not in _attempts and len(_attempts)>=4096: abort(429)
                q=_attempts[key]
                if len(q)>=limit: abort(429)
                q.append(now)
    elif request.remote_addr != "127.0.0.1":
        abort(403)

@app.get("/healthz")
def health():
    return jsonify(status="ok",environment="sandbox",hosted=HOSTED)

@app.after_request
def private_response(response):
    response.headers["Cache-Control"]="no-store"
    response.headers["Referrer-Policy"]="no-referrer"
    response.headers["X-Content-Type-Options"]="nosniff"
    response.headers["X-Frame-Options"]="DENY"
    response.headers["Content-Security-Policy"]="default-src 'none'; style-src 'unsafe-inline'; form-action 'self' https://checkout.stripe.com https://billing.stripe.com; frame-ancestors 'none'; base-uri 'none'"
    if HOSTED: response.headers["Strict-Transport-Security"]="max-age=31536000"
    return response

def csrf():
    if not session.get("csrf"):
        session["csrf"] = secrets.token_urlsafe(32)
    return session["csrf"]

def require_csrf():
    if not secrets.compare_digest(request.form.get("csrf",""),session.get("csrf","!")):
        abort(403)
    if request.headers.get("Origin") not in (None, BASE):
        abort(403)

def owner():
    if not session.get("owner"): abort(403)
    if AUTH_REQUIRED:
        try: current=neon_identity.verify(session.get("auth_handle",""))
        except neon_identity.AuthDenied:
            session.clear()
            abort(403)
        except neon_identity.AuthUnavailable:
            abort(503)
        if current!=session["owner"]:
            session.clear()
            abort(403)
    return session["owner"]

def get_order(order_id):
    with db() as c:
        row=c.execute("SELECT * FROM orders WHERE id=? AND owner=?",(order_id,owner())).fetchone()
    if not row: abort(404)
    return row

PAGE="""<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>NodeDistro sandbox billing</title>
<style>body{font:16px system-ui;background:#101b2e;color:#eaf1ff;max-width:900px;margin:40px auto;padding:20px}a{color:#a8ccff}button{padding:10px;background:#a8ccff;color:#102034;border:0;border-radius:6px}article{padding:15px;margin:12px 0;border:1px solid #536985;border-radius:8px}input{padding:8px}small{color:#bdcce0}</style>
<h1>NodeDistro PC Diagnostics</h1><p><strong>RESTRICTED SANDBOX — TEST DATA ONLY</strong></p>
<p>No real purchases, production licenses or tax collection. All desktop preview tools remain unlocked.</p>
{% if not signed %}
<form method="post" action="/login"><input type="hidden" name="csrf" value="{{ csrf }}"><p><label>Local test access code <input type="password" name="code" required></label></p>{% if auth_required %}<p><label>Verified Neon Auth email <input type="email" name="email" autocomplete="username" required maxlength="254"></label></p><p><label>Password <input type="password" name="password" autocomplete="current-password" required maxlength="1024"></label></p>{% endif %}<button>Sign in to test</button></form>
{% else %}
<form method="post" action="/logout"><input type="hidden" name="csrf" value="{{csrf}}"><button>Sign out</button></form>
{% for key,p in plans.items() %}<article><strong>{{p.edition|title}} — {{p.term|title}}</strong><p>CAD {{'%.2f'|format(p.amount/100)}} · {{p.devices}} test PC activation(s)</p><form method="post" action="/checkout"><input type="hidden" name="csrf" value="{{csrf}}"><input type="hidden" name="plan" value="{{key}}"><input type="hidden" name="operation" value="{{operations[key]}}"><button>Test checkout</button></form></article>{% endfor %}
<h2>My sandbox orders</h2>{% for o in orders %}<p><a href="{{url_for('status',order_id=o.id)}}">{{o.plan}} — check current Stripe status</a></p>{% else %}<p>No sandbox orders.</p>{% endfor %}
{% endif %}</html>"""

@app.get("/")
def home():
    signed=bool(session.get("owner"))
    orders=[]
    if signed:
        who=owner()
        with db() as c:
            orders=c.execute("SELECT * FROM orders WHERE owner=? ORDER BY created DESC",(who,)).fetchall()
    return render_template_string(PAGE,signed=signed,csrf=csrf(),plans=PLANS,orders=orders,
                                  operations={k:secrets.token_hex(16) for k in PLANS},auth_required=AUTH_REQUIRED)

@app.post("/login")
def login():
    require_csrf()
    if not TEST_CODE or not secrets.compare_digest(request.form.get("code",""),TEST_CODE): abort(403)
    if AUTH_REQUIRED:
        try:
            handle,identity=neon_identity.sign_in(request.form.get("email",""),request.form.get("password",""))
        except neon_identity.AuthDenied:
            return "Sign-in failed. A verified Neon Auth account is required.",403
        except neon_identity.AuthUnavailable:
            return "Neon Auth is unavailable.",503
        old=session.get("auth_handle")
        if old: neon_identity.sign_out(old)
        session.clear()
        session["owner"]=identity
        session["auth_handle"]=handle
    elif not session.get("owner"):
        session["owner"]=secrets.token_hex(32)
    return redirect("/")

@app.post("/logout")
def logout():
    require_csrf()
    if session.get("auth_handle"): neon_identity.sign_out(session["auth_handle"])
    session.clear()
    return redirect("/")

@app.post("/checkout")
def checkout():
    require_csrf()
    who=owner()
    plan_id=request.form.get("plan","")
    op=request.form.get("operation","")
    if plan_id not in PLANS or len(op)!=32 or any(x not in "0123456789abcdef" for x in op): abort(400)
    p=PLANS[plan_id]
    with db() as c:
        c.execute("INSERT OR IGNORE INTO orders(id,owner,plan,created) VALUES(?,?,?,?)",(op,who,plan_id,int(time.time())))
        row=c.execute("SELECT * FROM orders WHERE id=?",(op,)).fetchone()
        if row["owner"]!=who or row["plan"]!=plan_id: abort(409)
    if row["checkout_url"]: return redirect(row["checkout_url"],303)
    if time.time()-row["created"]>3600: abort(409,"Expired test request; return to the plan page.")
    params=dict(mode=p["mode"],line_items=[{"price":p["price"],"quantity":1}],
        success_url=BASE+"/status/"+op,cancel_url=BASE+"/status/"+op,
        client_reference_id=op,metadata={"ndpc_order":op,"environment":"sandbox"},
        automatic_tax={"enabled":False})
    if p["mode"]=="payment": params["customer_creation"]="always"
    try:
        result=stripe.checkout.Session.create(**params,idempotency_key="ndpc-"+op)
        if result.livemode or not result.id.startswith("cs_test_") or not result.url or not result.url.startswith("https://checkout.stripe.com/"): abort(502)
        with db() as c:
            saved=c.execute("UPDATE orders SET stripe_session=?, checkout_url=? WHERE id=? AND (stripe_session IS NULL OR stripe_session=?)",(result.id,result.url,op,result.id))
            if saved.rowcount!=1: abort(409)
        return redirect(result.url,303)
    except stripe.StripeError:
        return "Sandbox checkout unavailable; repeat the same request to retry safely.",502

def read_status(row):
    result, customer, _ = payment_state(row)
    return result, customer

def payment_state(row):
    if not row["stripe_session"]: return "Not started",None,False
    p=PLANS[row["plan"]]
    s=stripe.checkout.Session.retrieve(row["stripe_session"])
    if s.livemode or s.id!=row["stripe_session"] or s.client_reference_id!=row["id"] or s.mode!=p["mode"] or s.currency!="cad":
        raise ValueError("Session mismatch")
    items=stripe.checkout.Session.list_line_items(s.id,limit=10)
    if items.has_more or len(items.data)!=1 or items.data[0].price.id!=p["price"] or items.data[0].quantity!=1 or s.amount_total!=p["amount"]:
        raise ValueError("Price mismatch")
    if s.status!="complete" or s.payment_status!="paid":
        return "Checkout: "+str(s.status)+" / payment: "+str(s.payment_status),None,False
    if p["mode"]=="subscription":
        sub=stripe.Subscription.retrieve(s.subscription)
        if sub.livemode or sub.id!=s.subscription or sub.customer!=s.customer or len(sub["items"].data)!=1 or sub["items"].data[0].price.id!=p["price"]:
            raise ValueError("Subscription mismatch")
        if sub["items"].data[0].quantity!=1:
            raise ValueError("Subscription quantity mismatch")
        result="Stripe subscription status: "+str(sub.status)+(" (cancels at period end)" if sub.cancel_at_period_end else "")
        if sub.status!="active" or not sub.latest_invoice:
            return result,s.customer,False
        invoice=stripe.Invoice.retrieve(sub.latest_invoice)
        if invoice.livemode or invoice.id!=sub.latest_invoice or invoice.customer!=s.customer or invoice.currency!="cad" or invoice.status!="paid" or invoice.amount_paid!=p["amount"]:
            return result+"; latest invoice not confirmed",s.customer,False
        # Support the legacy single PaymentIntent field and newer InvoicePayment objects.
        pi=invoice.get("payment_intent")
        if not pi:
            payments=stripe.InvoicePayment.list(invoice=invoice.id,limit=10)
            paid=[x for x in payments.data if x.status=="paid" and x.payment.type=="payment_intent"]
            if payments.has_more or len(paid)!=1:
                return result+"; invoice payment not confirmed",s.customer,False
            pi=paid[0].payment.payment_intent
        return result,s.customer,confirmed_charge(pi,p["amount"],s.customer)
    valid=confirmed_charge(s.payment_intent,p["amount"],s.customer)
    return ("Sandbox lifetime payment confirmed" if valid else "Lifetime payment not confirmed or refunded/disputed"),s.customer,valid

def confirmed_charge(pi,amount,customer):
    if not pi: return False
    intent=stripe.PaymentIntent.retrieve(pi)
    if (intent.livemode or intent.id!=pi or intent.currency!="cad" or intent.customer!=customer or
        intent.amount_received!=amount or intent.status!="succeeded" or not intent.latest_charge):
        return False
    charge=stripe.Charge.retrieve(intent.latest_charge)
    return charge.id==intent.latest_charge and charge.payment_intent==pi and charge.customer==customer and charge.currency=="cad" and charge.amount==amount and not charge.livemode and charge.paid and not charge.refunded and not charge.amount_refunded and not charge.disputed

def license_key(order_id):
    # Stable random-looking test key; only its digest is stored. Requires persistent session secret.
    digest=hmac.new(app.secret_key.encode(),("ndpc-test-license-v1:"+order_id).encode(),hashlib.sha256).hexdigest()
    return "NDPC-TEST-"+digest.upper()

def key_hash(key):
    return hashlib.sha256(key.encode("ascii")).hexdigest()

def issue_license(row):
    key=license_key(row["id"])
    with db() as c:
        c.execute("INSERT OR IGNORE INTO licenses(order_id,key_hash) VALUES(?,?)",(row["id"],key_hash(key)))
        existing=c.execute("SELECT key_hash FROM licenses WHERE order_id=?",(row["id"],)).fetchone()
        if not secrets.compare_digest(existing["key_hash"],key_hash(key)):
            raise ValueError("Local signing secret changed; restore the original test configuration")
    return key

def change_device(order_id,device,limit,action):
    # BEGIN IMMEDIATE serializes the count and insert even across concurrent requests.
    with db() as c:
        lock_license(c,order_id)
        exists=c.execute("SELECT 1 FROM activations WHERE order_id=? AND device=?",(order_id,device)).fetchone()
        count=c.execute("SELECT COUNT(*) AS count FROM activations WHERE order_id=?",(order_id,)).fetchone()["count"]
        if action=="deactivate":
            c.execute("DELETE FROM activations WHERE order_id=? AND device=?",(order_id,device))
            return True,count-int(bool(exists))
        if action=="verify": return bool(exists),count
        if exists: return True,count
        if count>=limit: return False,count
        c.execute("INSERT INTO activations VALUES(?,?,?)",(order_id,device,int(time.time())))
        return True,count+1

@app.post("/api/test-license/<action>")
def test_license(action):
    # No browser cross-origin requests; native desktop client sends JSON.
    if action not in ("activate","verify","deactivate") or request.headers.get("Origin") or not request.is_json:
        abort(403)
    data=request.get_json(silent=True)
    if not isinstance(data,dict): abort(400)
    key=data.get("key","")
    device=data.get("device","")
    if not isinstance(key,str) or not re.fullmatch(r"NDPC-TEST-[0-9A-F]{64}",key) or not isinstance(device,str) or not re.fullmatch(r"[0-9a-f]{64}",device):
        return jsonify(ok=False,message="Invalid test key or device identifier"),400
    with db() as c:
        row=c.execute("SELECT orders.* FROM orders JOIN licenses ON licenses.order_id=orders.id WHERE licenses.key_hash=?",(key_hash(key),)).fetchone()
    if not row: return jsonify(ok=False,message="Test license not found"),404
    p=PLANS[row["plan"]]
    # Deactivation remains possible even when payment is no longer valid.
    if action!="deactivate":
        try:
            _,_,valid=payment_state(row)
        except (stripe.StripeError,ValueError,AttributeError):
            return jsonify(ok=False,message="Stripe status could not be verified"),503
        if not valid: return jsonify(ok=False,message="Payment or subscription is not currently valid"),403
    ok,count=change_device(row["id"],device,p["devices"],action)
    return jsonify(ok=ok,environment="sandbox",edition=p["edition"],term=p["term"],devices=count,limit=p["devices"],message=("Test device "+("deactivated" if action=="deactivate" else "verified") if ok else "Device limit reached or device not activated")),(200 if ok else 409)

@app.post("/deactivate-all/<order_id>")
def deactivate_all(order_id):
    require_csrf()
    row=get_order(order_id)
    with db() as c:
        lock_license(c,row["id"])
        c.execute("DELETE FROM activations WHERE order_id=?",(row["id"],))
    return redirect(url_for("status",order_id=order_id))

@app.get("/status/<order_id>")
def status(order_id):
    row=get_order(order_id)
    try:
        result,customer,valid=payment_state(row)
        key=issue_license(row) if valid else None
        with db() as c:
            count=c.execute("SELECT COUNT(*) AS count FROM activations WHERE order_id=?",(row["id"],)).fetchone()["count"]
    except (stripe.StripeError,ValueError,AttributeError): return "Unable to verify Stripe status. No license granted.",502
    return render_template_string("""<h1>Sandbox payment status</h1><p>{{result}}</p><p>No production license granted.</p>{% if key %}<h2>Your test license</h2><p><code style="overflow-wrap:anywhere">{{key}}</code></p><p>Copy this key into the desktop Test license screen. Keep it private.</p><p>Activated devices: {{count}} / {{limit}}</p><form method="post" action="{{url_for('deactivate_all',order_id=oid)}}"><input type="hidden" name="csrf" value="{{csrf}}"><button>Deactivate all test devices</button></form>{% endif %}{% if customer %}<form method="post" action="{{url_for('portal',order_id=oid)}}"><input type="hidden" name="csrf" value="{{csrf}}"><button>Test billing portal</button></form>{% endif %}<p><a href="/">Back to plans</a></p>""",result=result,customer=customer,oid=order_id,csrf=csrf(),key=key,count=count,limit=PLANS[row["plan"]]["devices"])

@app.post("/portal/<order_id>")
def portal(order_id):
    require_csrf()
    row=get_order(order_id)
    try:
        _,customer=read_status(row)
        if not customer: abort(409)
        result=stripe.billing_portal.Session.create(customer=customer,return_url=BASE+"/status/"+order_id)
        if not result.url.startswith("https://billing.stripe.com/"): abort(502)
        return redirect(result.url,303)
    except (stripe.StripeError,ValueError,AttributeError):
        return "Sandbox portal unavailable. Configure it in the test dashboard.",502

@app.post("/webhook")
def webhook():
    # Audit only: current Stripe objects are used for status. Never issue licenses here.
    try:
        event=stripe.Webhook.construct_event(request.get_data(),request.headers.get("Stripe-Signature",""),WEBHOOK)
    except (ValueError,stripe.SignatureVerificationError): return "",400
    if event.livemode: return "",400
    if event.type not in {"checkout.session.completed","checkout.session.async_payment_succeeded","checkout.session.async_payment_failed","invoice.paid","invoice.payment_failed","customer.subscription.updated","customer.subscription.deleted","charge.refunded","charge.dispute.created"}: return "",200
    with db() as c:
        c.execute("INSERT OR IGNORE INTO events(id,type,received) VALUES(?,?,?)",(event.id,event.type,int(time.time())))
    return "",200

if __name__=="__main__":
    if HOSTED: raise RuntimeError("Use the hosted WSGI entry point, not the development server.")
    verify_account()
    init()
    print("Sandbox storage: "+("Neon ndpc_sandbox" if NEON_URL else "local SQLite"))
    app.run(host="127.0.0.1",port=8765,debug=False,use_reloader=False)
