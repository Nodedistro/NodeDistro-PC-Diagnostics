import tempfile, unittest
from pathlib import Path
from unittest.mock import patch
from contextlib import ExitStack
import server

class AuthRoutesTest(unittest.TestCase):
    def setUp(self):
        self.stack=ExitStack(); self.addCleanup(self.stack.close)
        temp=self.stack.enter_context(tempfile.TemporaryDirectory())
        self.stack.enter_context(patch.object(server,"DB",Path(temp)/"test.sqlite3"))
        self.stack.enter_context(patch.object(server,"NEON_URL",""))
        self.stack.enter_context(patch.object(server,"AUTH_REQUIRED",True))
        self.stack.enter_context(patch.object(server,"TEST_CODE","local-test-code"))
        server.init()
        self.client=server.app.test_client()
        with self.client.session_transaction(base_url=server.BASE) as sess: sess["csrf"]="csrf"
    def test_login_and_logout(self):
        with patch.object(server.neon_identity,"sign_in",return_value=("opaque","neon:user")),patch.object(server.neon_identity,"verify",return_value="neon:user"),patch.object(server.neon_identity,"sign_out") as logout:
            r=self.client.post("/login",data={"csrf":"csrf","code":"local-test-code","email":"test@example.invalid","password":"test-password"},base_url=server.BASE)
            self.assertEqual(r.status_code,302)
            self.assertEqual(self.client.get("/",base_url=server.BASE).status_code,200)
            with self.client.session_transaction(base_url=server.BASE) as sess:
                self.assertEqual(sess["owner"],"neon:user")
                self.assertNotIn("password",sess)
                csrf=sess["csrf"]
            self.assertEqual(self.client.post("/logout",data={"csrf":csrf},base_url=server.BASE).status_code,302)
            logout.assert_called_once_with("opaque")
    def test_revoked_session_blocks_order_access(self):
        with self.client.session_transaction(base_url=server.BASE) as sess:
            sess["owner"]="neon:user"; sess["auth_handle"]="revoked"
        with patch.object(server.neon_identity,"verify",side_effect=server.neon_identity.AuthDenied()):
            self.assertEqual(self.client.get("/",base_url=server.BASE).status_code,403)
    def test_access_code_still_required(self):
        with patch.object(server.neon_identity,"sign_in") as signin:
            self.assertEqual(self.client.post("/login",data={"csrf":"csrf","code":"wrong"},base_url=server.BASE).status_code,403)
            signin.assert_not_called()
if __name__=="__main__": unittest.main()
