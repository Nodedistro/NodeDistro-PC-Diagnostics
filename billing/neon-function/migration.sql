-- Non-destructive addition for stable hosted checkout retries.
ALTER TABLE ndpc_sandbox.orders ADD COLUMN IF NOT EXISTS origin text;

CREATE TABLE IF NOT EXISTS ndpc_sandbox.rate_limits (bucket text NOT NULL, window_start bigint NOT NULL, attempts integer NOT NULL CHECK (attempts > 0), PRIMARY KEY(bucket,window_start));
GRANT SELECT, INSERT, UPDATE, DELETE ON ndpc_sandbox.rate_limits TO ndpc_sandbox_app;
