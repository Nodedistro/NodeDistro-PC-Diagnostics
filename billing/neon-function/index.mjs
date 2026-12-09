// NodeDistro PC Diagnostics - Neon Functions sandbox foundation.
// No payment or database mutation is exposed by this deployment.
const plans = {
  "premium_monthly": {
    "edition": "premium",
    "term": "monthly",
    "amount": 499,
    "devices": 1,
    "mode": "subscription"
  },
  "premium_yearly": {
    "edition": "premium",
    "term": "yearly",
    "amount": 3999,
    "devices": 1,
    "mode": "subscription"
  },
  "premium_lifetime": {
    "edition": "premium",
    "term": "lifetime",
    "amount": 9999,
    "devices": 1,
    "mode": "payment"
  },
  "business_monthly": {
    "edition": "business",
    "term": "monthly",
    "amount": 1999,
    "devices": 5,
    "mode": "subscription"
  },
  "business_yearly": {
    "edition": "business",
    "term": "yearly",
    "amount": 17999,
    "devices": 5,
    "mode": "subscription"
  },
  "business_lifetime": {
    "edition": "business",
    "term": "lifetime",
    "amount": 39999,
    "devices": 5,
    "mode": "payment"
  }
};
function json(value,status=200){
  return new Response(JSON.stringify(value),{status,headers:{"Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff","Referrer-Policy":"no-referrer","Content-Security-Policy":"default-src 'none'; frame-ancestors 'none'"}});
}
export default {
  async fetch(request){
    const path=new URL(request.url).pathname.replace(/\/$/,"")||"/";
    if(request.method==="GET" && (path==="/"||path==="/healthz")){
      return json({service:"NodeDistro PC Diagnostics",environment:"sandbox",runtime:"neon-functions",stage:"foundation",checkoutEnabled:false,licenseActivationEnabled:false,productionPayments:false});
    }
    if(request.method==="GET" && path==="/catalog"){
      return json({currency:"CAD",taxIncluded:false,checkoutEnabled:false,plans});
    }
    if(["/checkout","/login","/logout","/orders","/portal","/webhook"].includes(path)||path.startsWith("/status/")||path.startsWith("/api/test-license/")){
      return json({error:"Sandbox migration in progress",checkoutEnabled:false},503);
    }
    return json({error:"Not found"},404);
  }
};
