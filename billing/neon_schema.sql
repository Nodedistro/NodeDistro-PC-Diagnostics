CREATE SCHEMA IF NOT EXISTS ndpc_sandbox;
CREATE TABLE IF NOT EXISTS ndpc_sandbox.orders (
  id text PRIMARY KEY CHECK (id ~ '^[0-9a-f]{32}$'),
  owner text NOT NULL, plan text NOT NULL CHECK (plan IN ('premium_monthly','premium_yearly','premium_lifetime','business_monthly','business_yearly','business_lifetime')),
  created bigint NOT NULL, stripe_session text UNIQUE, checkout_url text
);
CREATE TABLE IF NOT EXISTS ndpc_sandbox.licenses (
  order_id text PRIMARY KEY REFERENCES ndpc_sandbox.orders(id),
  key_hash text UNIQUE NOT NULL CHECK (key_hash ~ '^[0-9a-f]{64}$')
);
CREATE TABLE IF NOT EXISTS ndpc_sandbox.activations (
  order_id text NOT NULL REFERENCES ndpc_sandbox.licenses(order_id),
  device text NOT NULL CHECK (device ~ '^[0-9a-f]{64}$'),
  created bigint NOT NULL, PRIMARY KEY(order_id,device)
);
CREATE TABLE IF NOT EXISTS ndpc_sandbox.events (id text PRIMARY KEY, type text NOT NULL, received bigint NOT NULL);
CREATE INDEX IF NOT EXISTS ndpc_sandbox_orders_owner_idx ON ndpc_sandbox.orders(owner,created DESC);
