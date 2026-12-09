// Dependency-injected HTTP routes. Hosting entry point enables only after configuration checks.
import { randomBytes } from "node:crypto";
import { PLANS } from "./catalog.mjs";
import { checkout, issueLicense, deviceAction, verifyWebhook } from "./core.mjs";
import { same,seal,unseal,readCookie,cookieHeader,clearCookie } from "./identity.mjs";
const headers={"Cache-Control":"no-store","Referrer-Policy":"no-referrer","X-Content-Type-Options":"nosniff","X-Frame-Options":"DENY","Content-Security-Policy":"default-src 'none'; style-src 'unsafe-inline'; form-action 'self' https://checkout.stripe.com; frame-ancestors 'none'; base-uri 'none'"};
const json=(body,status=200,extra={})=>new Response(JSON.stringify(body),{status,headers:{...headers,"Content-Type":"application/json; charset=utf-8",...extra}});
const html=(body,status=200,extra={})=>new Response('<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>PC Diagnostics test billing</title><style>body{font:16px system-ui;max-width:760px;margin:40px auto;padding:20px}form,article{padding:12px;border:1px solid #aaa;margin:12px 0}input,button{padding:8px}code{overflow-wrap:anywhere}</style><h1>NodeDistro PC Diagnostics</h1><p><strong>SANDBOX ONLY — no real payments or production licenses.</strong></p>'+body+'</html>',{status,headers:{...headers,"Content-Type":"text/html; charset=utf-8",...extra}});
const esc=x=>String(x).replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const redir=(url,extra={})=>new Response(null,{status:303,headers:{...headers,Location:url,...extra}});
const loginForm='<form method="post" action="/login"><p><label>Test access code <input type="password" name="code" required></label></p><p><label>Verified test account email <input type="email" name="email" required></label></p><p><label>Password <input type="password" name="password" required></label></p><button>Sign in</button></form>';
async function limitedText(req,max){
  if(Number(req.headers.get("content-length")||0)>max)throw new Error("Request too large");
  const reader=req.body?.getReader();if(!reader)return "";
  const chunks=[];let total=0;
  try{while(true){const {done,value}=await reader.read();if(done)break;total+=value.byteLength;if(total>max){await reader.cancel();throw new Error("Request too large")}chunks.push(Buffer.from(value))}}
  finally{reader.releaseLock()}
  return Buffer.concat(chunks).toString("utf8");
}
export function createRoutes({stripe,store,auth,origin,sessionSecret,accessCode,webhookSecret,enabled=false}){
  if(enabled&&(!stripe||!store||typeof store.takeRate!=="function"||!auth||!origin?.startsWith("https://")||typeof sessionSecret!=="string"||sessionSecret.length<32||typeof accessCode!=="string"||accessCode.length<24||same(sessionSecret,accessCode)||!webhookSecret?.startsWith("whsec_")))throw new Error("Incomplete staging configuration");
  return {async fetch(req){
    const u=new URL(req.url),path=u.pathname.replace(/\/$/,"")||"/";
    if(path==="/healthz"&&req.method==="GET")return json({environment:"sandbox",stage:enabled?"restricted-staging":"foundation",checkoutEnabled:enabled,productionPayments:false});
    if(path==="/catalog"&&req.method==="GET")return json({currency:"CAD",taxIncluded:false,checkoutEnabled:enabled,plans:Object.fromEntries(Object.entries(PLANS).map(([k,{price,...v}])=>[k,v]))});
    if(!enabled)return path==="/"&&req.method==="GET"?json({environment:"sandbox",checkoutEnabled:false,productionPayments:false}):json({error:"Sandbox checkout not enabled"},503);
    if(u.origin!==origin)return json({error:"Unexpected host"},403);
    try{
      if(req.method==="POST"&&path==="/webhook"){
        const raw=await limitedText(req,1024*1024);
        let event;try{event=verifyWebhook(raw,req.headers.get("stripe-signature"),webhookSecret)}catch{return json({error:"Invalid signature"},400)}
        await store.recordEvent(event);return json({received:true});
      }
      if(req.method==="POST"&&path.startsWith("/api/test-license/")){
        if(!await store.takeRate("license:global",120))return json({error:"Try again later"},429,{"Retry-After":"60"});
        if(req.headers.get("origin")||!req.headers.get("content-type")?.startsWith("application/json"))return json({error:"Invalid request"},403);
        const action=path.split("/").pop(),body=JSON.parse(await limitedText(req,4096));
        const result=await deviceAction(stripe,store,{key:body.key,device:body.device,action});return json(result,result.ok?200:403);
      }
      if(req.method==="POST"&&req.headers.get("origin")!==origin)return json({error:"Invalid request origin"},403);
      if(req.method==="POST"&&path==="/login"){
        if(!await store.takeRate("login:global",20))return json({error:"Try again later"},429,{"Retry-After":"60"});
        const form=new URLSearchParams(await limitedText(req,8192));
        if(!same(form.get("code"),accessCode))return html("<p>Sign-in failed.</p>"+loginForm,403);
        const user=await auth.signIn(form.get("email"),form.get("password"));
        if(!user)return html("<p>Verified test account required.</p>"+loginForm,403);
        const token=seal(user,sessionSecret);
        if(token.length>3800)throw new Error("Session too large");
        return redir("/",{"Set-Cookie":cookieHeader(token)});
      }
      const local=unseal(readCookie(req),sessionSecret);
      if(!local)return path==="/"&&req.method==="GET"?html(loginForm):json({error:"Sign in required"},401);
      if(req.method==="POST"&&path==="/logout"){
        try{await auth.signOut(local.upstream)}catch{}
        return redir("/",{"Set-Cookie":clearCookie()});
      }
      if(!await store.takeRate("session:global",180))return json({error:"Try again later"},429,{"Retry-After":"60"});
      const owner=await auth.verify(local.upstream);
      if(!owner||owner!==local.owner)return html("<p>Session expired.</p>"+loginForm,401,{"Set-Cookie":clearCookie()});
      if(req.method==="GET"&&path==="/"){
        const orders=await store.listOrders(owner);
        return html('<form method="post" action="/logout"><button>Sign out</button></form>'+Object.entries(PLANS).map(([k,p])=>'<article><b>'+esc(p.edition+" "+p.term)+'</b><p>CAD '+(p.amount/100).toFixed(2)+'</p><form method="post" action="/checkout"><input type="hidden" name="plan" value="'+k+'"><input type="hidden" name="operation" value="'+randomBytes(16).toString("hex")+'"><button>Test checkout</button></form></article>').join("")+'<h2>My orders</h2>'+orders.map(o=>'<p><a href="/status/'+esc(o.id)+'">'+esc(o.plan)+'</a></p>').join(""));
      }
      if(req.method==="POST"&&path==="/checkout"){
        if(!await store.takeRate("checkout:"+owner,6))return json({error:"Try again later"},429,{"Retry-After":"60"});
        const f=new URLSearchParams(await limitedText(req,4096));
        const url=await checkout(stripe,store,{owner,plan:f.get("plan"),operation:f.get("operation"),origin});
        return redir(url);
      }
      if(req.method==="GET"&&/^\/status\/[0-9a-f]{32}$/.test(path)){
        if(!await store.takeRate("status:"+owner,20))return json({error:"Try again later"},429,{"Retry-After":"60"});
        const id=path.split("/").pop();
        if(!await store.getOwnedOrder(owner,id))return json({error:"Order not found"},404);
        const license=await issueLicense(stripe,store,owner,id,sessionSecret);
        return html(license?'<h2>Your test license</h2><p><code>'+esc(license)+'</code></p><p>Keep this key private.</p><p><a href="/">Back to plans</a></p>':'<p>No verified payment yet.</p><p><a href="/">Back to plans</a></p>');
      }
      return json({error:"Not found"},404);
    }catch{return json({error:"Sandbox request could not be verified"},503)}
  }};
}
