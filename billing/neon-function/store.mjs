// Adapter for a pg-compatible pool, supplied by the future bundled runtime.
export function postgresStore(pool){
  const run=(sql,values)=>pool.query(sql,values);
  const first=async(sql,values)=>(await run(sql,values)).rows[0];
  return {
    async takeRate(bucket,limit){
      // Fixed one-minute buckets use database time and atomic upsert, shared across instances.
      // Once a limit is reached the row is not incremented further.
      const r=await run("INSERT INTO ndpc_sandbox.rate_limits(bucket,window_start,attempts) VALUES($1,(floor(extract(epoch FROM now())/60)*60)::bigint,1) ON CONFLICT(bucket,window_start) DO UPDATE SET attempts=ndpc_sandbox.rate_limits.attempts+1 WHERE ndpc_sandbox.rate_limits.attempts<$2 RETURNING attempts",[bucket,limit]);
      return r.rowCount===1;
    },
    async reserveOrder(o){
      await run("INSERT INTO ndpc_sandbox.orders(id,owner,plan,created,origin) VALUES($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING",[o.id,o.owner,o.plan,o.created,o.origin]);
      return first("SELECT * FROM ndpc_sandbox.orders WHERE id=$1",[o.id]);
    },
    async saveCheckout(id,session,url){
      const r=await run("UPDATE ndpc_sandbox.orders SET stripe_session=$2,checkout_url=$3 WHERE id=$1 AND (stripe_session IS NULL OR stripe_session=$2)",[id,session,url]);
      if(r.rowCount!==1)throw new Error("Checkout conflict");
    },
    listOrders:async owner=>(await run("SELECT id,plan FROM ndpc_sandbox.orders WHERE owner=$1 ORDER BY created DESC LIMIT 100",[owner])).rows,
    getOwnedOrder:(owner,id)=>first("SELECT * FROM ndpc_sandbox.orders WHERE owner=$1 AND id=$2",[owner,id]),
    async ensureLicense(id,digest){
      await run("INSERT INTO ndpc_sandbox.licenses(order_id,key_hash) VALUES($1,$2) ON CONFLICT DO NOTHING",[id,digest]);
      return (await first("SELECT key_hash FROM ndpc_sandbox.licenses WHERE order_id=$1",[id]))?.key_hash;
    },
    getLicenseOrder:digest=>first("SELECT o.* FROM ndpc_sandbox.orders o JOIN ndpc_sandbox.licenses l ON l.order_id=o.id WHERE l.key_hash=$1",[digest]),
    async recordEvent(e){
      await run("INSERT INTO ndpc_sandbox.events(id,type,received) VALUES($1,$2,$3) ON CONFLICT DO NOTHING",[e.id,e.type,Math.floor(Date.now()/1000)]);
    },
    async changeDevice(id,device,limit,action){
      const client=await pool.connect();
      try{
        await client.query("BEGIN");
        const locked=await client.query("SELECT order_id FROM ndpc_sandbox.licenses WHERE order_id=$1 FOR UPDATE",[id]);
        if(locked.rowCount!==1)throw new Error("License missing");
        const exists=(await client.query("SELECT 1 FROM ndpc_sandbox.activations WHERE order_id=$1 AND device=$2",[id,device])).rowCount===1;
        let count=Number((await client.query("SELECT COUNT(*) AS count FROM ndpc_sandbox.activations WHERE order_id=$1",[id])).rows[0].count);
        let ok=false;
        if(action==="deactivate"){
          await client.query("DELETE FROM ndpc_sandbox.activations WHERE order_id=$1 AND device=$2",[id,device]);count-=Number(exists);ok=true;
        }else if(exists){ok=true}
        else if(action==="activate"&&count<limit){
          await client.query("INSERT INTO ndpc_sandbox.activations(order_id,device,created) VALUES($1,$2,$3)",[id,device,Math.floor(Date.now()/1000)]);count++;ok=true;
        }
        await client.query("COMMIT");
        return {ok,devices:count};
      }catch(e){await client.query("ROLLBACK");throw e}finally{client.release()}
    }
  };
}
