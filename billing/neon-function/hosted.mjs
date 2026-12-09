// Bundle this entry point for staging only after its integration tests pass.
import { Pool } from "pg";
import { stripeClient,verifyCatalog } from "./core.mjs";
import { postgresStore } from "./store.mjs";
import { authClient } from "./identity.mjs";
import { createRoutes } from "./routes.mjs";
const ORIGIN="https://br-plain-lake-bee3x111-pcdiagbilling.compute.c-9.us-east-2.aws.neon.tech";
let ready;
async function initialize(){
  const e=process.env;
  if(e.NDPC_HOSTED_STAGING_APPROVED!=="1")return createRoutes({enabled:false});
  const url=new URL(e.NDPC_SANDBOX_DATABASE_URL||"");
  if(url.protocol!=="postgresql:"||url.hostname!=="ep-delicate-snow-be8vl4oq.c-9.us-east-2.aws.neon.tech"||url.username!=="ndpc_sandbox_app"||url.pathname!=="/neondb"||!url.password||url.searchParams.get("sslmode")!=="verify-full")throw new Error("Restricted database configuration required");
  if([...url.searchParams.keys()].some(k=>k!=="sslmode"&&k!=="channel_binding"))throw new Error("Unexpected database option");
  const pool=new Pool({connectionString:url.toString(),max:2,connectionTimeoutMillis:10000,idleTimeoutMillis:10000,statement_timeout:15000});
  try{
    const r=await pool.query("SELECT current_user AS role, has_schema_privilege(current_user,'neon_auth','USAGE') AS auth_access");
    if(r.rows[0]?.role!=="ndpc_sandbox_app"||r.rows[0]?.auth_access!==false)throw new Error("Wrong role");
    const stripe=stripeClient(e.NDPC_STRIPE_TEST_KEY);
    await verifyCatalog(stripe);
    return createRoutes({stripe,store:postgresStore(pool),auth:authClient(ORIGIN),origin:ORIGIN,sessionSecret:e.NDPC_SANDBOX_SESSION_SECRET,accessCode:e.NDPC_SANDBOX_ACCESS_CODE,webhookSecret:e.NDPC_STRIPE_TEST_WEBHOOK_SECRET,enabled:true});
  }catch(err){await pool.end();throw err}
}
export default {async fetch(request){
  try{ready??=initialize();return await (await ready).fetch(request)}
  catch{ready=undefined;return Response.json({error:"Sandbox startup checks failed",checkoutEnabled:false},{status:503,headers:{"Cache-Control":"no-store"}})}
}};
