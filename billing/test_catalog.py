import json, unittest
from pathlib import Path
class CatalogTest(unittest.TestCase):
    def test_approved_catalog(self):
        c=json.loads((Path(__file__).parent/"catalog.json").read_text())
        self.assertEqual(c["environment"],"sandbox")
        self.assertEqual(c["currency"],"cad")
        expected={"premium_monthly":499,"premium_yearly":3999,"premium_lifetime":9999,"business_monthly":1999,"business_yearly":17999,"business_lifetime":39999}
        self.assertEqual({k:v["amount"] for k,v in c["plans"].items()},expected)
        self.assertEqual(len({v["price"] for v in c["plans"].values()}),6)
        for k,v in c["plans"].items():
            self.assertEqual(v["mode"],"payment" if k.endswith("lifetime") else "subscription")
            self.assertEqual(v["devices"],1 if k.startswith("premium") else 5)
if __name__=="__main__": unittest.main()
