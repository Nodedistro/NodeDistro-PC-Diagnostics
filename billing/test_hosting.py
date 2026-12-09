import unittest
from hosting import origin_for, verify_hosted

class HostedTest(unittest.TestCase):
    def test_local_origin_fixed(self):
        self.assertEqual(origin_for(False,"https://example.com"),"http://127.0.0.1:8765")
    def test_https_origin(self):
        self.assertEqual(origin_for(True,"https://sandbox.example.com/"),"https://sandbox.example.com")
    def test_invalid_origins(self):
        for invalid in ("","http://sandbox.example.com","https://localhost","https://127.0.0.1","https://sandbox.example.com:8765","https://a.example.com/path","https://a.example.com?x=y","https://user@a.example.com","https://example.local"):
            with self.subTest(invalid=invalid), self.assertRaises(RuntimeError):
                origin_for(True,invalid)
    def test_hosted_requires_auth_db_and_approval(self):
        for auth,db,approved in ((False,"db","1"),(True,"","1"),(True,"db","0")):
            with self.assertRaises(RuntimeError): verify_hosted(True,auth,db,approved)
        verify_hosted(True,True,"db","1")
if __name__=="__main__": unittest.main()
