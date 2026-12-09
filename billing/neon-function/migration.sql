-- Non-destructive addition for stable hosted checkout retries.
ALTER TABLE ndpc_sandbox.orders ADD COLUMN IF NOT EXISTS origin text;
