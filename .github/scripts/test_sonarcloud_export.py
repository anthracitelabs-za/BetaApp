import unittest
from sonarcloud_export import pages, chunks, ApiError


class ExportTests(unittest.TestCase):
    def test_all_pages(self):
        calls = []
        def fetch(endpoint, params):
            calls.append(params["p"])
            return {"paging": {"total": 205, "pageSize": 100},
                    "issues": [params["p"]]}
        result, complete = pages(fetch, "issues/search", {"componentKeys": "sample"})
        self.assertEqual(calls, [1, 2, 3])
        self.assertEqual(len(result), 3)
        self.assertTrue(complete)

    def test_result_cap_is_not_silently_complete(self):
        def fetch(endpoint, params):
            return {"paging": {"total": 250, "pageSize": 100}}
        result, complete = pages(fetch, "issues/search", {}, limit=200)
        self.assertEqual(len(result), 2)
        self.assertFalse(complete)

    def test_missing_paging_fails(self):
        with self.assertRaises(ApiError):
            pages(lambda *_: {}, "issues/search", {})

    def test_metric_batches(self):
        self.assertEqual(list(chunks(list(range(31)))), [list(range(15)), list(range(15, 30)), [30]])


if __name__ == "__main__":
    unittest.main()
