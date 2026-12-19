"""Verify that a checkout contains the evaluation setup and cited evidence."""
import hashlib
import json
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
REPORTS = ROOT / "docs" / "reports"


class EvaluationEvidenceTests(unittest.TestCase):
    def test_report_links_and_json(self):
        for page in REPORTS.rglob("*.md"):
            for link in re.findall(r"\]\(([^)]+)\)", page.read_text(encoding="utf-8")):
                path = link.split("#", 1)[0]
                if not path or "://" in path:
                    continue
                with self.subTest(page=page.name, link=link):
                    target = page.parent / path
                    self.assertTrue(target.is_file(), f"Missing evidence: {target}")
                    if target.suffix == ".json":
                        json.loads(target.read_text(encoding="utf-8"))

    def test_evaluation_pins_are_hash_locked(self):
        training = ROOT / "training"
        pins = (training / "requirements-evaluation.txt").read_text().splitlines()
        lock = (training / "requirements-evaluation.lock").read_text()
        packages = set(re.findall(r"^([\w.-]+==\S+) ", lock, re.MULTILINE))
        hashed = set(re.findall(r"^([\w.-]+==\S+) .*\n +--hash=sha256:[0-9a-f]{64}", lock, re.MULTILINE))
        direct = {line for line in pins if "==" in line}
        self.assertTrue(any(pin.startswith("torch==") for pin in direct))
        self.assertEqual(direct - packages, set())
        self.assertEqual(packages, hashed)

    def test_archived_review_matches_the_baseline_and_source_reports(self):
        evaluation = REPORTS / "evaluation"
        baseline = json.loads((evaluation / "2026-11-27/baseline.json").read_text())
        final = evaluation / "2026-12-12/human-judgments-batch-5.json"
        review = json.loads(final.read_text())
        self.assertEqual(review["archive_sha256"], baseline["archive_sha256"])
        for source in review["sign_off"]["source_reports"]:
            raw = (final.parent / source["file"]).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), source["sha256"])
        signed = [item for row in review["reviews"] for item in row["judgments"] if item.get("reviewer")]
        self.assertEqual(len(signed), baseline["critical_review_items"])
        self.assertEqual(sum(item["outcome"] == "fail" for item in signed), 162)
