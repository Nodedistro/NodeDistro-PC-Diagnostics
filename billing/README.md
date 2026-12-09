# Billing implementation requirements — not active

Approved catalog: CAD cents; all prices exclude applicable taxes.

| Product | Monthly | Annual | Lifetime | Planned PC activations |
|---|---:|---:|---:|---:|
| Premium | 499 | 3999 | 9999 | 1 |
| Business | 1999 | 17999 | 39999 | 5 |

Free is zero cost. No products or prices have been created in a payment account. No live charges, payment links, credentials, or license activation are configured. Keep preview access unlocked.

## Sandbox acceptance criteria
- Use a dedicated, authorized PC Diagnostics Stripe sandbox and separate test configuration.
- Confirm payment integration architecture using official Stripe guidance before implementing it.
- Use a server-side catalog of immutable price identifiers, not prices provided by a browser or desktop application.
- Subscription checkout for recurring plans, one-time checkout for lifetime plans.
- Validate signed webhook events and payment/subscription status; handle retries idempotently, refunds, disputes and subscription changes.
- Server-side entitlement and device activation limits; never trust client-side edition selection as entitlement.
- Keep provider credentials out of the Windows executable, GitHub Pages site, and source control. Do not put payment credentials into logs.
- Test success, decline, cancellation, renewal, refund, duplicate events, failed webhook delivery, and activation/deactivation limits without real payments.
- Live billing is a separate adult account-owner approval and compliance gate, including tax, business terms, cancellation and refund policies.
