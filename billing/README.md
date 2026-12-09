# PC Diagnostics sandbox billing

The two Stripe sandbox products and six CAD prices exist. The local Python server provides hosted test Checkout for monthly/yearly subscriptions and one-time lifetime purchases, reads current payment/subscription state from Stripe, opens the test customer portal for a verified owned order, and records signed sandbox webhook event IDs without issuing entitlements.

## Run locally (adult account owner / authorized test operator)
Use Python 3 and install billing/requirements.txt into a local virtual environment. Configure NDPC_STRIPE_TEST_KEY, NDPC_STRIPE_TEST_WEBHOOK_SECRET, NDPC_SANDBOX_SESSION_SECRET and NDPC_SANDBOX_ACCESS_CODE in the local environment only. The first two are from the dedicated sandbox; use distinct cryptographically random strings for the latter two (at least 32 and 16 characters). Never commit secrets. Run python billing/server.py. It binds to 127.0.0.1:8765, checks the Stripe account and every configured price, and rejects non-test keys. Use the Stripe CLI sandbox webhook forwarding to http://127.0.0.1:8765/webhook with its corresponding signing secret. Use Stripe test payment data, not real cards. Configure the portal in the sandbox dashboard before testing portal access.

The desktop edition screen can open this local test page. The public website does not offer checkout. Automatic tax is deliberately disabled in this local test harness because the sandbox tax setup is incomplete; prices are tax-exclusive. The actual tax registrations belong in the adult-owned live account.

## Limits
This is a loopback-only development harness using SQLite, not a public service or Neon implementation. Local session ownership is not a customer authentication system. Webhook records are audit-only; status reads Stripe directly and does not grant a license. Device activation, production entitlements, signed licenses, public hosting, live Stripe Tax, account authentication, comprehensive webhook lifecycle reconciliation and end-to-end sandbox testing are pending. No public checkout or real charges are enabled. Before deployment, implement and test authenticated customer ownership, durable server-side state, idempotent reconciliation of refunds/disputes/subscription changes, device activation limits and legal/tax policies. Do not deploy this harness publicly.

Run python -m unittest discover -s billing -p "test_*.py" for the catalog checks. These are not end-to-end payment tests.
