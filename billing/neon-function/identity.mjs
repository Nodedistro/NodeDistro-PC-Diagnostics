import { createCipheriv, createDecipheriv, createHash, randomBytes, timingSafeEqual } from "node:crypto";
const AUTH="https://ep-delicate-snow-be8vl4oq.neonauth.c-9.us-east-2.aws.neon.tech/neondb/auth";
const COOKIE="__Host-ndpc_sandbox";
const TTL=3600;
const key=secret=>createHash("sha256").update("ndpc-hosted-session-v1:"+secret).digest();
export function same(a,b){
  if(typeof a!=="string"||typeof b!=="string")return false;
  const x=Buffer.from(a),y=Buffer.from(b);return x.length===y.length&&timingSafeEqual(x,y);
}
export function seal(value,secret,now=Date.now()){
  if(typeof secret!=="string"||secret.length<32)throw new Error("Session configuration");
  const iv=randomBytes(12),cipher=createCipheriv("aes-256-gcm",key(secret),iv);
  const body=Buffer.concat([cipher.update(JSON.stringify({...value,expires:now+TTL*1000})),cipher.final()]);
  return Buffer.concat([iv,cipher.getAuthTag(),body]).toString("base64url");
}
export function unseal(token,secret,now=Date.now()){
  try{
    if(typeof token!=="string"||token.length>3800||typeof secret!=="string"||secret.length<32)return null;
    const b=Buffer.from(token,"base64url");
    const d=createDecipheriv("aes-256-gcm",key(secret),b.subarray(0,12));d.setAuthTag(b.subarray(12,28));
    const obj=JSON.parse(Buffer.concat([d.update(b.subarray(28)),d.final()]).toString());
    if(!Number.isFinite(obj.expires)||obj.expires<=now||obj.expires>now+TTL*1000||typeof obj.upstream!=="string"||obj.upstream.length>2000)return null;
    return obj;
  }catch{return null}
}
export const cookieHeader=token=>COOKIE+"="+token+"; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age="+TTL;
export const clearCookie=()=>COOKIE+"=; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=0";
export function readCookie(request){
  const matches=(request.headers.get("cookie")||"").split(";").map(x=>x.trim()).filter(x=>x.startsWith(COOKIE+"="));
  return matches.length===1?matches[0].slice(COOKIE.length+1):null;
}
export function verifiedOwner(data){
  const uid=data?.user?.id;
  if(typeof uid!=="string"||!uid||uid.length>256||data.user.emailVerified!==true||data.session?.userId!==uid)return null;
  return "neon:"+createHash("sha256").update("ndpc-sandbox-user-v1:"+uid).digest("hex");
}
export function authClient(origin,fetcher=fetch){
  async function call(path,{method="GET",upstream,body}={}){
    const headers={Origin:origin,Accept:"application/json","Cache-Control":"no-cache"};
    if(upstream)headers.Cookie=upstream;
    if(body)headers["Content-Type"]="application/json";
    const res=await fetcher(AUTH+path,{method,headers,body:body?JSON.stringify(body):undefined,redirect:"error",signal:AbortSignal.timeout(10000)});
    return res;
  }
  async function verify(upstream){
    const res=await call("/get-session?disableCookieCache=true",{upstream});
    if([400,401,403].includes(res.status))return null;
    if(!res.ok)throw new Error("Auth unavailable");
    return verifiedOwner(await res.json());
  }
  return {
    verify,
    async signIn(email,password){
      if(typeof email!=="string"||email.length<1||email.length>254||typeof password!=="string"||password.length<1||password.length>1024)return null;
      const res=await call("/sign-in/email",{method:"POST",body:{email,password,rememberMe:false}});
      if([400,401,403,429].includes(res.status))return null;
      if(!res.ok)throw new Error("Auth unavailable");
      // Forward only session-token cookies issued by the fixed Neon Auth origin.
      const cookies=res.headers.getSetCookie().map(x=>x.split(";")[0]).filter(x=>/^(?:__Secure-)?(?:better-auth|neon-auth)\.session_token=[^;\r\n]+$/.test(x));
      if(cookies.length!==1||cookies[0].length>2000)return null;
      const upstream=cookies[0],owner=await verify(upstream);
      if(!owner)return null;
      return {owner,upstream};
    },
    async signOut(upstream){
      const res=await call("/sign-out",{method:"POST",upstream,body:{}});
      return res.ok;
    }
  };
}
