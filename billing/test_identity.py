import unittest
from unittest.mock import Mock, patch
import neon_identity as auth

class IdentityTest(unittest.TestCase):
    def tearDown(self):
        with auth._lock:
            for client,_,_ in auth._sessions.values(): client.close()
            auth._sessions.clear()
    def valid(self):
        return {"user":{"id":"user-test","emailVerified":True},"session":{"userId":"user-test"}}
    def test_stable_identity_and_revocation(self):
        with patch.object(auth,"_request",side_effect=[{},self.valid(),self.valid(),None]) as request:
            handle,identity=auth.sign_in("test@example.invalid","local-test-password")
            self.assertTrue(identity.startswith("neon:"))
            self.assertEqual(auth.verify(handle),identity)
            with self.assertRaises(auth.AuthDenied): auth.verify(handle)
            with self.assertRaises(auth.AuthDenied): auth.verify(handle)
            self.assertEqual(request.call_count,4)
    def test_unverified_email_denied(self):
        response=self.valid();response["user"]["emailVerified"]=False
        with patch.object(auth,"_request",side_effect=[{},response]):
            with self.assertRaises(auth.AuthDenied): auth.sign_in("test@example.invalid","test-password")
        self.assertFalse(auth._sessions)
    def test_wrong_session_owner_denied(self):
        response=self.valid();response["session"]["userId"]="different"
        with patch.object(auth,"_request",side_effect=[{},response]):
            with self.assertRaises(auth.AuthDenied): auth.sign_in("test@example.invalid","test-password")
    def test_outage_fails_closed(self):
        with patch.object(auth,"_request",side_effect=[{},self.valid(),auth.AuthUnavailable()]):
            handle,_=auth.sign_in("test@example.invalid","test-password")
            with self.assertRaises(auth.AuthUnavailable): auth.verify(handle)
    def test_logout(self):
        with patch.object(auth,"_request",side_effect=[{},self.valid(),{}]):
            handle,_=auth.sign_in("test@example.invalid","test-password")
            auth.sign_out(handle)
            with self.assertRaises(auth.AuthDenied): auth.verify(handle)

if __name__=="__main__": unittest.main()
