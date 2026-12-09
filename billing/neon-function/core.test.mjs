import assert from "node:assert/strict";
import {test} from "node:test";
import {createHmac} from "node:crypto";
import {PLANS} from "./catalog.mjs";
import {checkout, deriveKey, hashKey, issueLicense, deviceAction, paymentValid, verifyWebhook, stripeClient} from "./core.mjs";
const id="b".repeat(32),owner="neon:"+"a".repeat(64),secret="test-secret-".repeat(4),plan="premium_lifetime",p=PLANS[plan];
function fixture(){
  const row={id,owner,plan,stripe_session:"cs_test_demo"};
  const session={id:row.stripe_session,livemode:false,client_reference_id:id,mode:p.mode,currency:"cad",amount_total:p.amount,status:"complete",payment_status:"paid",customer:"cus_demo",payment_intent:"pi_demo"};
  const charge={id:"ch_demo",payment_intent:"pi_demo",customer:"cus_demo",currency:"cad",amount:p.amount,livemode:false,paid:true,refunded:false,amount_refunded:0,disputed:false};
  const objects={"/checkout/sessions/cs_test_demo":session,"/checkout/sessions/cs_test_demo/line_items?limit=10":{has_more:false,data:[{quantity:1,price:{id:p.price}}]},"/payment_intents/pi_demo":{id:"pi_demo",livemode:false,customer:"cus_demo",currency:"cad",amount_received:p.amount,status:"succeeded",latest_charge:"ch_demo"},"/charges/ch_demo":charge};
  const stripe=async path=>{assert.ok(Object.hasOwn(objects,path),path);return objects[path]};
  return {row,session,charge,stripe,objects};
}
test("sandbox key stable and hashed",()=>{const key=deriveKey(id,secret);assert.match(key,/^NDPC-TEST-[0-9A-F]{64}$/);assert.equal(key,deriveKey(id,secret));assert.equal(hashKey(key).length,64)});
test("lifetime eligibility fails on refund, dispute, pending and live objects",async()=>{
  const f=fixture();assert.equal(await paymentValid(f.stripe,f.row),true);
  f.charge.amount_refunded=1;assert.equal(await paymentValid(f.stripe,f.row),false);
  f.charge.amount_refunded=0;f.charge.disputed=true;assert.equal(await paymentValid(f.stripe,f.row),false);
  f.charge.disputed=false;f.session.payment_status="unpaid";assert.equal(await paymentValid(f.stripe,f.row),false);
  f.session.payment_status="paid";f.session.livemode=true;assert.equal(await paymentValid(f.stripe,f.row),false);
});
test("issue only to owning verified paid order",async()=>{
  const f=fixture();const store={getOwnedOrder:async(o,i)=>o===owner&&i===id?f.row:null,ensureLicense:async(i,d)=>d};
  assert.equal(await issueLicense(f.stripe,store,owner,id,secret),deriveKey(id,secret));
  assert.equal(await issueLicense(f.stripe,store,"neon:"+"c".repeat(64),id,secret),null);
  f.charge.refunded=true;assert.equal(await issueLicense(f.stripe,store,owner,id,secret),null);
});
test("checkout reserves before provider, retries reuse session and price",async()=>{
  let row,calls=0;
  const store={reserveOrder:async o=>row??=o,saveCheckout:async(i,s,u)=>{row.stripe_session=s;row.checkout_url=u}};
  const stripe=async(path,options)=>{calls++;assert.equal(options.body["line_items[0][price]"],p.price);assert.equal(options.idempotency,"ndpc-neon-"+id);assert.equal(row.id,id);return {livemode:false,id:"cs_test_demo",url:"https://checkout.stripe.com/demo"}};
  const args={owner,plan,operation:id,origin:"https://sandbox.example.com"};
  assert.equal(await checkout(stripe,store,args),"https://checkout.stripe.com/demo");
  assert.equal(await checkout(stripe,store,args),"https://checkout.stripe.com/demo");assert.equal(calls,1);
  await assert.rejects(checkout(stripe,store,{...args,owner:"neon:"+"c".repeat(64)}));
});
test("device actions check payment except deactivation",async()=>{
  const f=fixture();const store={getLicenseOrder:async()=>f.row,changeDevice:async(i,d,limit,action)=>({ok:true,devices:action==="deactivate"?0:1})};
  const args={key:deriveKey(id,secret),device:"a".repeat(64),action:"activate"};
  assert.equal((await deviceAction(f.stripe,store,args)).limit,1);
  f.charge.disputed=true;assert.equal((await deviceAction(f.stripe,store,args)).ok,false);
  assert.equal((await deviceAction(f.stripe,store,{...args,action:"deactivate"})).ok,true);
});
test("webhook raw signature, time, and sandbox enforcement",()=>{
  const now=1700000000,s="whsec_example",raw=JSON.stringify({id:"evt_demo",type:"invoice.paid",livemode:false});
  const sig="t="+now+",v1="+createHmac("sha256",s).update(now+"."+raw).digest("hex");
  assert.equal(verifyWebhook(raw,sig,s,now).id,"evt_demo");
  assert.throws(()=>verifyWebhook(raw+" ",sig,s,now));assert.throws(()=>verifyWebhook(raw,sig,s,now+301));
  const live=raw.replace("false","true"),liveSig="t="+now+",v1="+createHmac("sha256",s).update(now+"."+live).digest("hex");
  assert.throws(()=>verifyWebhook(live,liveSig,s,now));
});
test("live keys rejected before network access",()=>assert.throws(()=>stripeClient("sk_live_example")));
