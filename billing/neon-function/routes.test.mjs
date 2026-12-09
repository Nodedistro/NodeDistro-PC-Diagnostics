import assert from "node:assert/strict";
import {test} from "node:test";
import {seal,unseal,verifiedOwner} from "./identity.mjs";
import {createRoutes} from "./routes.mjs";
const origin="https://example.invalid",secret="secret".repeat(8),owner="neon:"+"a".repeat(64);
test("encrypted session expires and rejects modification",()=>{
 const token=seal({owner,upstream:"better-auth.session_token=example"},secret,1000);
 assert.equal(unseal(token,secret,1001).owner,owner);
 assert.equal(unseal(token,secret,3601001),null);
 assert.equal(unseal(token,"different".repeat(8),1001),null);
 const b=Buffer.from(token,"base64url");b[20]^=1;assert.equal(unseal(b.toString("base64url"),secret,1001),null);
});
test("identity requires verified email and matching session",()=>{
 assert.equal(verifiedOwner({user:{id:"x",emailVerified:false},session:{userId:"x"}}),null);
 assert.equal(verifiedOwner({user:{id:"x",emailVerified:true},session:{userId:"y"}}),null);
 assert.match(verifiedOwner({user:{id:"x",emailVerified:true},session:{userId:"x"}}),/^neon:[0-9a-f]{64}$/);
});
test("disabled routes cannot start checkout",async()=>{
 const r=createRoutes({enabled:false});
 assert.equal((await r.fetch(new Request(origin+"/checkout",{method:"POST"}))).status,503);
});
test("configured routes require origin, access code and verified auth",async()=>{
 let calls=0;
 const auth={signIn:async()=>{calls++;return {owner,upstream:"better-auth.session_token=mock"}},verify:async()=>owner,signOut:async()=>true};
 const r=createRoutes({enabled:true,origin,stripe:async()=>{},store:{listOrders:async()=>[],takeRate:async()=>true},auth,sessionSecret:secret,accessCode:"test-access-code".repeat(2),webhookSecret:"whsec_mock"});
 const login=(code,o=origin)=>r.fetch(new Request(origin+"/login",{method:"POST",headers:{Origin:o},body:new URLSearchParams({code,email:"test@example.invalid",password:"mock"})}));
 assert.equal((await login("wrong")).status,403);assert.equal((await login("test-access-code".repeat(2),"https://other.invalid")).status,403);assert.equal(calls,0);
 const res=await login("test-access-code".repeat(2));assert.equal(res.status,303);
 const cookie=res.headers.get("set-cookie").split(";")[0];assert.match(res.headers.get("set-cookie"),/Secure; HttpOnly/);
 assert.equal((await r.fetch(new Request(origin+"/",{headers:{Cookie:cookie}}))).status,200);
 auth.verify=async()=>null;
 assert.equal((await r.fetch(new Request(origin+"/",{headers:{Cookie:cookie}}))).status,401);
});

test("rate limit blocks login before provider call",async()=>{
 let calls=0;
 const auth={signIn:async()=>{calls++;return null}};
 const r=createRoutes({enabled:true,origin,stripe:async()=>{},store:{takeRate:async()=>false},auth,sessionSecret:secret,accessCode:"test-access-code".repeat(2),webhookSecret:"whsec_mock"});
 const response=await r.fetch(new Request(origin+"/login",{method:"POST",headers:{Origin:origin},body:new URLSearchParams({code:"test-access-code".repeat(2),email:"test@example.invalid",password:"mock"})}));
 assert.equal(response.status,429);assert.equal(response.headers.get("retry-after"),"60");assert.equal(calls,0);
});
test("missing hosted secrets fail closed",()=>{
 assert.throws(()=>createRoutes({enabled:true,origin,stripe:async()=>{},store:{takeRate:async()=>true},auth:{},webhookSecret:"whsec_mock"}));
});
