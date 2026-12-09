import unittest
from unittest.mock import Mock, patch
import server
class StorageTest(unittest.TestCase):
    def test_postgres_binding_and_conflict(self):
        conn=Mock()
        server.PgConnection(conn).execute("INSERT OR IGNORE INTO licenses(order_id,key_hash) VALUES(?,?)",("id","digest"))
        conn.execute.assert_called_once_with("INSERT INTO licenses(order_id,key_hash) VALUES(%s,%s) ON CONFLICT DO NOTHING",("id","digest"))
    def test_neon_tls_required(self):
        with patch.object(server,"NEON_URL","postgresql://ndpc_sandbox_app:example@ep-delicate-snow-be8vl4oq.c-9.us-east-2.aws.neon.tech/neondb"):
            with self.assertRaises(RuntimeError): server.validate_neon_url()
        with patch.object(server,"NEON_URL","postgresql://ndpc_sandbox_app:example@ep-delicate-snow-be8vl4oq.c-9.us-east-2.aws.neon.tech/neondb?sslmode=require"):
            server.validate_neon_url()
    def test_search_path_cannot_be_overridden(self):
        with patch.object(server,"NEON_URL","postgresql://ndpc_sandbox_app:example@ep-delicate-snow-be8vl4oq.c-9.us-east-2.aws.neon.tech/neondb?sslmode=require&options=bad"):
            with self.assertRaises(RuntimeError): server.validate_neon_url()
    def test_wrong_database_host_or_owner(self):
        for url in (
            "postgresql://ndpc_sandbox_app:example@other.neon.tech/neondb?sslmode=require",
            "postgresql://neondb_owner:example@ep-delicate-snow-be8vl4oq.c-9.us-east-2.aws.neon.tech/neondb?sslmode=require",
        ):
            with patch.object(server,"NEON_URL",url):
                with self.assertRaises(RuntimeError): server.validate_neon_url()
    def test_postgres_device_lock(self):
        c=Mock()
        with patch.object(server,"NEON_URL","test"):
            server.lock_license(c,"id")
        c.execute.assert_called_once_with("SELECT order_id FROM licenses WHERE order_id=? FOR UPDATE",("id",))
if __name__=="__main__": unittest.main()
