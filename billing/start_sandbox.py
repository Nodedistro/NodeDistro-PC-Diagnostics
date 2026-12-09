"""Interactive local startup. Secrets are entered locally, never echoed or saved."""
import getpass
import os
import secrets
import sys

def prompt(name, message, prefix=None, minimum=1):
    value=os.environ.get(name) or getpass.getpass(message+" ").strip()
    if len(value)<minimum or (prefix and not value.startswith(prefix)):
        raise RuntimeError("Invalid configuration")
    os.environ[name]=value

def main():
    print("Local sandbox only. Authorized operator setup. No live keys or real cards.")
    print("Use the dedicated PC Diagnostics sandbox and ndpc_sandbox_app Neon role.")
    prompt("NDPC_SANDBOX_DATABASE_URL","Neon restricted-role connection URL:")
    prompt("NDPC_STRIPE_TEST_KEY","Stripe sandbox secret API key:", "sk_test_")
    prompt("NDPC_STRIPE_TEST_WEBHOOK_SECRET","Stripe sandbox webhook signing secret:", "whsec_")
    print("Use a persistent random session secret (32+ characters) from your local password manager.")
    print("Changing it makes existing test license keys unrecoverable.")
    prompt("NDPC_SANDBOX_SESSION_SECRET","Persistent local session secret:", minimum=32)
    prompt("NDPC_SANDBOX_ACCESS_CODE","Local checkout access code (16+ characters):", minimum=16)
    if secrets.compare_digest(os.environ["NDPC_SANDBOX_SESSION_SECRET"],os.environ["NDPC_SANDBOX_ACCESS_CODE"]):
        raise RuntimeError("Session secret and test access code must differ.")
    os.environ["NDPC_NEON_AUTH_REQUIRED"]="1"
    import server
    server.verify_account()
    server.init()
    print("Neon and Stripe sandbox checks passed.")
    print("Open http://127.0.0.1:8765/ in your browser or desktop application.")
    server.app.run(host="127.0.0.1",port=8765,debug=False,use_reloader=False)

if __name__=="__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
    except Exception as exc:
        print("Startup failed ("+type(exc).__name__+"). Check local sandbox configuration.",file=sys.stderr)
        sys.exit(1)
