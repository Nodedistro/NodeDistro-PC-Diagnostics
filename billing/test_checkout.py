"""Mocked Stripe integration tests: no API credentials or network calls."""
import tempfile, unittest, time
from pathlib import Path
from types import SimpleNamespace as NS
from unittest.mock import patch
from contextlib import ExitStack
from concurrent.futures import ThreadPoolExecutor
import server

class Obj(dict):
    __getattr__=dict.__getitem__

class CheckoutTest(unittest.TestCase):
    def setUp(self):
        self.stack=ExitStack()
        self.addCleanup(self.stack.close)
        temp=self.stack.enter_context(tempfile.TemporaryDirectory())
        self.stack.enter_context(patch.object(server,"DB",Path(temp)/"billing.sqlite3"))
        self.stack.enter_context(patch.object(server,"NEON_URL",""))
        server.init()
        self.client=server.app.test_client()
        self.op="b"*32
        self.owner="local-test-owner"
        self.form={"csrf":"local-csrf","plan":"premium_monthly","operation":self.op}
        with self.client.session_transaction(base_url=server.BASE) as sess:
            sess["owner"]=self.owner
            sess["csrf"]="local-csrf"
        self.plan=server.PLANS[self.form["plan"]]
        self.session=NS(id="cs_test_demo",livemode=False,client_reference_id=self.op,
            mode="subscription",currency="cad",amount_total=499,status="complete",
            payment_status="paid",customer="cus_demo",subscription="sub_demo",payment_intent="pi_demo",
            url="https://checkout.stripe.com/c/pay/cs_test_demo")
        self.line=NS(price=NS(id=self.plan["price"]),quantity=1)
        self.subscription=Obj(id="sub_demo",livemode=False,customer="cus_demo",
            items=NS(data=[self.line]),status="active",cancel_at_period_end=False,latest_invoice="in_demo")
        self.invoice=Obj(id="in_demo",livemode=False,customer="cus_demo",currency="cad",
            status="paid",amount_paid=499,payment_intent="pi_demo")
        self.intent=NS(id="pi_demo",livemode=False,currency="cad",customer="cus_demo",
            amount_received=499,status="succeeded",latest_charge="ch_demo")
        self.charge=NS(id="ch_demo",payment_intent="pi_demo",customer="cus_demo",
            currency="cad",amount=499,livemode=False,paid=True,refunded=False,amount_refunded=0,disputed=False)
        self.create=self.stack.enter_context(patch.object(server.stripe.checkout.Session,"create",return_value=self.session))
        self.stack.enter_context(patch.object(server.stripe.checkout.Session,"retrieve",return_value=self.session))
        self.stack.enter_context(patch.object(server.stripe.checkout.Session,"list_line_items",return_value=NS(has_more=False,data=[self.line])))
        self.stack.enter_context(patch.object(server.stripe.Subscription,"retrieve",return_value=self.subscription))
        self.stack.enter_context(patch.object(server.stripe.Invoice,"retrieve",return_value=self.invoice))
        self.stack.enter_context(patch.object(server.stripe.PaymentIntent,"retrieve",return_value=self.intent))
        self.stack.enter_context(patch.object(server.stripe.Charge,"retrieve",return_value=self.charge))

    def checkout(self):
        return self.client.post("/checkout",data=self.form,base_url=server.BASE)

    def status(self):
        return self.client.get("/status/"+self.op,base_url=server.BASE)

    def activate(self,device="a",action="activate"):
        return self.client.post("/api/test-license/"+action,json={"key":server.license_key(self.op),"device":device*64},base_url=server.BASE)

    def test_purchase_and_retry(self):
        response=self.checkout()
        self.assertEqual(response.status_code,303)
        self.assertEqual(response.headers["Location"],self.session.url)
        self.assertEqual(self.checkout().status_code,303)
        self.create.assert_called_once()
        args=self.create.call_args.kwargs
        self.assertEqual(args["line_items"],[{"price":self.plan["price"],"quantity":1}])
        self.assertEqual(args["idempotency_key"],"ndpc-"+self.op)
        self.assertFalse(args["automatic_tax"]["enabled"])
        self.assertIn(server.license_key(self.op).encode(),self.status().data)
        self.assertEqual(self.status().headers["Cache-Control"],"no-store")
        self.assertEqual(self.activate().status_code,200)
        self.assertEqual(self.activate("b").status_code,409)
        self.assertEqual(self.activate(action="verify").status_code,200)

    def test_pending_then_paid(self):
        self.checkout()
        self.session.payment_status="unpaid"
        self.assertNotIn(b"NDPC-TEST-",self.status().data)
        self.assertEqual(self.activate().status_code,404)
        self.session.payment_status="paid"
        self.assertIn(b"NDPC-TEST-",self.status().data)

    def test_subscription_renewal_and_failure(self):
        self.checkout()
        self.status()
        self.assertEqual(self.activate().status_code,200)
        self.subscription["status"]="past_due"
        self.assertEqual(self.activate(action="verify").status_code,403)
        self.subscription["status"]="active"
        self.invoice["status"]="open"
        self.assertEqual(self.activate(action="verify").status_code,403)
        self.invoice["status"]="paid"
        self.assertEqual(self.activate(action="verify").status_code,200)
        self.subscription["cancel_at_period_end"]=True
        self.assertEqual(self.activate(action="verify").status_code,200)
        self.subscription["status"]="canceled"
        self.assertEqual(self.activate(action="verify").status_code,403)
        self.assertEqual(self.activate(action="deactivate").status_code,200)

    def test_refund_or_dispute_blocks_license(self):
        self.checkout()
        self.status()
        self.charge.amount_refunded=1
        self.assertEqual(self.activate().status_code,403)
        self.charge.amount_refunded=0
        self.charge.disputed=True
        self.assertEqual(self.activate().status_code,403)

    def test_wrong_price_or_live_session(self):
        self.checkout()
        self.line.price.id="price_wrong"
        self.assertEqual(self.status().status_code,502)
        self.line.price.id=self.plan["price"]
        self.session.livemode=True
        self.assertEqual(self.status().status_code,502)

    def test_lifetime_payment(self):
        self.form["plan"]="premium_lifetime"
        self.plan=server.PLANS[self.form["plan"]]
        self.session.mode="payment"
        self.session.amount_total=self.plan["amount"]
        self.line.price.id=self.plan["price"]
        self.intent.amount_received=self.plan["amount"]
        self.charge.amount=self.plan["amount"]
        self.assertEqual(self.checkout().status_code,303)
        self.assertEqual(self.create.call_args.kwargs["mode"],"payment")
        self.assertIn(b"NDPC-TEST-",self.status().data)
        self.assertEqual(self.activate().status_code,200)
        self.charge.refunded=True
        self.assertEqual(self.activate(action="verify").status_code,403)

    def test_owner_isolation_and_csrf(self):
        self.checkout()
        with self.client.session_transaction(base_url=server.BASE) as sess:
            sess["owner"]="other-owner"
        self.assertEqual(self.status().status_code,404)
        self.assertEqual(self.checkout().status_code,409)
        self.form["csrf"]="wrong"
        self.assertEqual(self.checkout().status_code,403)

    def test_concurrent_device_cap(self):
        self.checkout()
        self.status()
        with ThreadPoolExecutor(max_workers=8) as pool:
            results=list(pool.map(lambda n:server.change_device(self.op,format(n,"064x"),1,"activate"),range(8)))
        self.assertEqual(sum(ok for ok,count in results),1)

    def test_webhook_duplicate_and_live_rejected(self):
        event=NS(id="evt_demo",type="invoice.paid",livemode=False)
        with patch.object(server.stripe.Webhook,"construct_event",return_value=event):
            for _ in range(2):
                self.assertEqual(self.client.post("/webhook",data=b"{}",base_url=server.BASE).status_code,200)
            event.livemode=True
            self.assertEqual(self.client.post("/webhook",data=b"{}",base_url=server.BASE).status_code,400)
        with server.db() as c:
            self.assertEqual(c.execute("SELECT COUNT(*) FROM events").fetchone()[0],1)

if __name__=="__main__": unittest.main()
