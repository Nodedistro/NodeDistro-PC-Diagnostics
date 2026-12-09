// Internal sandbox service. No public routes are enabled by importing this module.
import { createHmac, createHash, timingSafeEqual } from "node:crypto";
import { ACCOUNT, PLANS } from "./catalog.mjs";

const API="https://api.stripe.com/v1";
const validOrder=id=>typeof id==="string" && /^[0-9a-f]{32}$/.test(id);
const validOwner=owner=>typeof owner==="string" && /^neon:[0-9a-f]{64}$/.test(owner);
const validKey=key=>typeof key==="string" && /^NDPC-TEST-[0-9A-F]{64}$/.test(key);
const validDevice=device=>typeof device==="string" && /^[0-9a-f]{64}$/.test(device);
const check=(condition,message)=>{if(!condition)throw new Error(message)};
export function hashKey(key){check(validKey(key),"Invalid test key");return createHash("sha256").update(key).digest("hex")}
export function deriveKey(orderId,secret){
  check(validOrder(orderId)&&typeof secret==="string"&&secret.length>=32,"Invalid license configuration");
  return "NDPC-TEST-"+createHmac("sha256",secret).update("ndpc-test-license-v1:"+orderId).digest("hex").toUpperCase();
}
function equal(a,b){
  if(typeof a!=="string"||typeof b!=="string")return false;
  const x=Buffer.from(a),y=Buffer.from(b);return x.length===y.length&&timingSafeEqual(x,y);
}
export function verifyWebhook(raw,signature,secret,now=Math.floor(Date.now()/1000)){
  check(typeof raw==="string"&&Buffer.byteLength(raw)<=1024*1024&&typeof signature==="string"&&signature.length<4096&&secret?.startsWith("whsec_"),"Invalid webhook");
  const parts=signature.split(",").map(x=>x.split("="));
  const times=parts.filter(x=>x[0]==="t").map(x=>x[1]);
  check(times.length===1&&/^\d{1,12}$/.test(times[0])&&Math.abs(now-Number(times[0]))<=300,"Expired signature");
  const expected=createHmac("sha256",secret).update(times[0]+"."+raw).digest("hex");
  check(parts.some(([k,v])=>k==="v1"&&equal(v,expected)),"Invalid signature");
  const event=JSON.parse(raw);
  check(event.livemode===false&&typeof event.id==="string"&&event.id.startsWith("evt_")&&typeof event.type==="string","Wrong event");
  return event;
}
export function stripeClient(secret,fetcher=fetch){
  check(typeof secret==="string"&&secret.startsWith("sk_test_"),"Test Stripe key required");
  return async function stripe(path,{method="GET",body,idempotency}={}){
    check(typeof path==="string"&&path.startsWith("/")&&!path.startsWith("//"),"Invalid Stripe path");
    const headers={Authorization:"Bearer "+secret, "Stripe-Version":"2025-09-30.clover"};
    if(idempotency)headers["Idempotency-Key"]=idempotency;
    if(body)headers["Content-Type"]="application/x-www-form-urlencoded";
    const response=await fetcher(API+path,{method,headers,body:body?new URLSearchParams(body):undefined,redirect:"error",signal:AbortSignal.timeout(15000)});
    if(!response.ok)throw new Error("Stripe sandbox request failed");
    const data=await response.json();
    if(data.livemode===true)throw new Error("Live object refused");
    return data;
  };
}
const idPath=id=>encodeURIComponent(id);
export async function verifyCatalog(stripe){
  const a=await stripe("/account");check(a.id===ACCOUNT,"Wrong Stripe account");
  for(const p of Object.values(PLANS)){
    const price=await stripe("/prices/"+idPath(p.price));
    const expected=p.term==="monthly"?"month":p.term==="yearly"?"year":null;
    check(price.id===p.price&&price.livemode===false&&price.active===true&&price.currency==="cad"&&price.unit_amount===p.amount&&price.product==="ndpc_"+p.edition&&price.tax_behavior==="exclusive","Price mismatch");
    check(expected?price.recurring?.interval===expected&&price.recurring?.interval_count===1:!price.recurring,"Billing interval mismatch");
  }
}
export async function checkout(stripe,store,{owner,plan,operation,origin}){
  check(validOwner(owner)&&validOrder(operation)&&Object.hasOwn(PLANS,plan),"Invalid checkout request");
  const u=new URL(origin);
  check(u.protocol==="https:"&&u.origin===origin&&!u.username&&!u.password,"HTTPS origin required");
  const p=PLANS[plan];
  // Store commits the operation before the provider call and preserves the exact origin.
  const row=await store.reserveOrder({id:operation,owner,plan,origin,created:Math.floor(Date.now()/1000)});
  check(row.owner===owner&&row.plan===plan&&row.origin===origin,"Order conflict");
  if(row.checkout_url)return row.checkout_url;
  check(Date.now()/1000-Number(row.created)<=3600,"Order expired");
  const body={mode:p.mode,"line_items[0][price]":p.price,"line_items[0][quantity]":"1",success_url:origin+"/status/"+operation,cancel_url:origin+"/status/"+operation,client_reference_id:operation,"metadata[ndpc_order]":operation,"metadata[environment]":"sandbox","automatic_tax[enabled]":"false"};
  if(p.mode==="payment")body.customer_creation="always";
  const s=await stripe("/checkout/sessions",{method:"POST",body,idempotency:"ndpc-neon-"+operation});
  check(s.livemode===false&&s.id?.startsWith("cs_test_")&&s.url?.startsWith("https://checkout.stripe.com/"),"Invalid checkout response");
  await store.saveCheckout(operation,s.id,s.url);
  return s.url;
}
async function confirmedCharge(stripe,pi,amount,customer){
  if(!pi)return false;
  const i=await stripe("/payment_intents/"+idPath(pi));
  if(i.livemode!==false||i.id!==pi||i.customer!==customer||i.currency!=="cad"||i.amount_received!==amount||i.status!=="succeeded"||!i.latest_charge)return false;
  const c=await stripe("/charges/"+idPath(i.latest_charge));
  return c.livemode===false&&c.id===i.latest_charge&&c.payment_intent===pi&&c.customer===customer&&c.currency==="cad"&&c.amount===amount&&c.paid===true&&c.refunded===false&&c.amount_refunded===0&&c.disputed===false;
}
export async function paymentValid(stripe,row){
  if(!row?.stripe_session||!Object.hasOwn(PLANS,row.plan))return false;
  const p=PLANS[row.plan],s=await stripe("/checkout/sessions/"+idPath(row.stripe_session));
  if(s.livemode!==false||s.id!==row.stripe_session||s.client_reference_id!==row.id||s.mode!==p.mode||s.currency!=="cad"||s.amount_total!==p.amount||s.status!=="complete"||s.payment_status!=="paid")return false;
  const items=await stripe("/checkout/sessions/"+idPath(s.id)+"/line_items?limit=10");
  if(items.has_more||items.data?.length!==1||items.data[0].quantity!==1||items.data[0].price?.id!==p.price)return false;
  if(p.mode==="payment")return confirmedCharge(stripe,s.payment_intent,p.amount,s.customer);
  const sub=await stripe("/subscriptions/"+idPath(s.subscription));
  if(sub.livemode!==false||sub.id!==s.subscription||sub.customer!==s.customer||sub.status!=="active"||sub.items?.has_more||sub.items?.data?.length!==1||sub.items.data[0].quantity!==1||sub.items.data[0].price?.id!==p.price||!sub.latest_invoice)return false;
  const invoice=await stripe("/invoices/"+idPath(sub.latest_invoice));
  if(invoice.livemode!==false||invoice.id!==sub.latest_invoice||invoice.customer!==s.customer||invoice.currency!=="cad"||invoice.status!=="paid"||invoice.amount_paid!==p.amount)return false;
  let pi=invoice.payment_intent;
  if(!pi){
    const payments=await stripe("/invoice_payments?invoice="+idPath(invoice.id)+"&limit=10");
    const paid=payments.data?.filter(x=>x.status==="paid"&&x.payment?.type==="payment_intent")||[];
    if(payments.has_more||paid.length!==1)return false;
    pi=paid[0].payment.payment_intent;
  }
  return confirmedCharge(stripe,pi,p.amount,s.customer);
}
export async function issueLicense(stripe,store,owner,orderId,secret){
  check(validOwner(owner)&&validOrder(orderId),"Invalid order request");
  const row=await store.getOwnedOrder(owner,orderId);
  if(!row||!await paymentValid(stripe,row))return null;
  const key=deriveKey(row.id,secret);
  const digest=hashKey(key);
  check(await store.ensureLicense(row.id,digest)===digest,"License secret mismatch");
  return key;
}
export async function deviceAction(stripe,store,{key,device,action}){
  check(validKey(key)&&validDevice(device)&&["activate","verify","deactivate"].includes(action),"Invalid activation request");
  const row=await store.getLicenseOrder(hashKey(key));
  if(!row)return {ok:false,message:"Unknown sandbox license"};
  if(action!=="deactivate"&&!await paymentValid(stripe,row))return {ok:false,message:"Test payment is not currently valid"};
  const p=PLANS[row.plan];
  const result=await store.changeDevice(row.id,device,p.devices,action);
  return {...result,environment:"sandbox",edition:p.edition,term:p.term,limit:p.devices};
}
