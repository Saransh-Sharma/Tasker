"""Synthetic arithmetic and pairing checks only. No model or network access."""
import unittest

from verify_offline import compare


def trials(ms=200, rate=20):
    return [dict(model_name="example", model_prepare_ms="500", first_token_ms=str(ms), generation_tokens="12",
                 end_to_end_tokens_per_second=str(rate), warm_repeat=str(bool(i % 2)).lower())
            for i in range(6)]


class OfflineComparison(unittest.TestCase):
    def test_both_exact_limits_pass(self):
        result = compare(trials(), trials(210, 19))
        self.assertTrue(all(row["passed"] for row in result.values()))

    def test_one_regression_in_either_phase_fails(self):
        for key, value in [("first_token_ms", "211"), ("end_to_end_tokens_per_second", "18.99")]:
            after = trials()
            for row in after[1::2]:
                row[key] = value
            result = compare(trials(), after)
            self.assertTrue(result["first"]["passed"])
            self.assertFalse(result["repeat"]["passed"])

    def test_reject_unmatched_or_incomplete_runs(self):
        for field, value in [("model_name", "other"), ("generation_tokens", "0"),
                             ("warm_repeat", "true"), ("end_to_end_tokens_per_second", "nan")]:
            rows = trials()
            rows[0][field] = value
            with self.assertRaises(ValueError):
                compare(trials(), rows)
        for rows in [trials()[:4], trials()[:-1], trials() * 2, [dict(r, model_name="other") for r in trials()]]:
            with self.assertRaises(ValueError):
                compare(trials(), rows)
