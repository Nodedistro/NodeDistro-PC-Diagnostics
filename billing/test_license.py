import tempfile, unittest
from pathlib import Path
from unittest.mock import patch
import server
class LicenseTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.old=server.DB
        self.old_neon=server.NEON_URL
        server.NEON_URL=""
        server.DB=Path(self.temp.name)/"test.sqlite3"
        server.init()
        self.client=server.app.test_client()
        self.client.environ_base["HTTP_HOST"]="127.0.0.1:8765"
        self.client.environ_base["SERVER_NAME"]="127.0.0.1"
        self.client.environ_base["SERVER_PORT"]="8765"
        self.order="a"*32
        with server.db() as c:
            c.execute("INSERT INTO orders(id,owner,plan,created) VALUES(?,?,?,?)",(self.order,"owner","premium_monthly",0))
            self.row=c.execute("SELECT * FROM orders").fetchone()
        self.key=server.issue_license(self.row)
    def tearDown(self):
        server.DB=self.old
        server.NEON_URL=self.old_neon
        self.temp.cleanup()
    def call(self,action,device,key=None):
        return self.client.post("/api/test-license/"+action,json={"key":key or self.key,"device":device*64},base_url=server.BASE)
    def test_stable_key(self):
        self.assertEqual(self.key,server.issue_license(self.row))
        self.assertTrue(self.key.startswith("NDPC-TEST-"))
    def test_premium_limit_and_deactivate(self):
        with patch.object(server,"payment_state",return_value=("active","cus_test",True)):
            self.assertEqual(self.call("activate","a").status_code,200)
            self.assertEqual(self.call("activate","a").json["devices"],1)
            self.assertEqual(self.call("activate","b").status_code,409)
            self.assertEqual(self.call("verify","b").status_code,409)
            self.assertEqual(self.call("deactivate","a").status_code,200)
            self.assertEqual(self.call("activate","b").status_code,200)
    def test_business_five(self):
        with server.db() as c:
            c.execute("UPDATE orders SET plan='business_yearly' WHERE id=?",(self.order,))
        with patch.object(server,"payment_state",return_value=("active","cus_test",True)):
            for x in "abcde": self.assertEqual(self.call("activate",x).status_code,200)
            self.assertEqual(self.call("activate","f").status_code,409)
    def test_no_payment_no_activation(self):
        with patch.object(server,"payment_state",return_value=("unpaid",None,False)):
            self.assertEqual(self.call("activate","a").status_code,403)
            self.assertEqual(self.call("verify","a").status_code,403)
    def test_invalid_key(self):
        self.assertEqual(self.call("activate","a","NDPC-TEST-"+"A"*64).status_code,404)
    def test_browser_origin_blocked(self):
        r=self.client.post("/api/test-license/activate",json={"key":self.key,"device":"a"*64},headers={"Origin":"https://example.com"},base_url=server.BASE)
        self.assertEqual(r.status_code,403)
    def test_key_issued_only_after_valid_checkout(self):
        with server.db() as c:
            c.execute("DELETE FROM licenses")
        with self.client.session_transaction(base_url=server.BASE) as session: session["owner"]="owner"
        with patch.object(server,"payment_state",return_value=("unpaid",None,False)):
            self.assertNotIn(b"NDPC-TEST-",self.client.get("/status/"+self.order,base_url=server.BASE).data)
        with server.db() as c: self.assertEqual(c.execute("SELECT COUNT(*) FROM licenses").fetchone()[0],0)
        with patch.object(server,"payment_state",return_value=("paid","cus_test",True)):
            self.assertIn(self.key.encode(),self.client.get("/status/"+self.order,base_url=server.BASE).data)
if __name__=="__main__": unittest.main()
