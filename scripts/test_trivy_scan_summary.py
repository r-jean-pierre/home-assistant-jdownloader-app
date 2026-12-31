#!/usr/bin/env python3
"""Focused tests for the Trivy GitHub Actions summary helper."""

import json
import tempfile
import unittest
from pathlib import Path

from trivy_scan_summary import render_summary


def report(vulnerabilities=None, components=None):
    return {
        "bomFormat": "CycloneDX",
        "specVersion": "1.7",
        "components": components if components is not None else [{"name": "fixture"}],
        "vulnerabilities": vulnerabilities if vulnerabilities is not None else [],
    }


class SummaryTests(unittest.TestCase):
    def render(
        self,
        document=None,
        install="success",
        scan="success",
        upload="success",
        artifact_id="fixture-artifact-id",
        architecture="amd64",
        raw=None,
    ):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.json"
            if raw is not None:
                path.write_text(raw, encoding="utf-8")
            elif document is not None:
                path.write_text(json.dumps(document), encoding="utf-8")
            return render_summary(install, scan, upload, path, architecture, artifact_id)

    def test_success_without_reported_findings(self):
        summary = self.render(document=report())
        self.assertIn("succeeded with no reported findings", summary)
        self.assertIn("Identified components: **1**", summary)
        self.assertIn("| Critical | 0 |", summary)
        self.assertIn("| Unknown | 0 |", summary)
        self.assertIn("`jdownloader-amd64-sbom`: **uploaded (artifact ID confirmed)**", summary)
        self.assertNotIn("fixture-artifact-id", summary)

    def test_aarch64_summary_uses_architecture_specific_labels(self):
        summary = self.render(architecture="aarch64", document=report())
        self.assertIn("## Trivy vulnerability scan (aarch64)", summary)
        self.assertIn("`jdownloader-aarch64-sbom`: **uploaded (artifact ID confirmed)**", summary)
        self.assertIn("Coverage: aarch64 only.", summary)

    def test_missing_or_invalid_architecture_is_rejected(self):
        for architecture in ("", None, "arm64", "amd64\n## forged"):
            with self.subTest(architecture=repr(architecture)):
                with self.assertRaisesRegex(ValueError, "architecture must be amd64 or aarch64"):
                    self.render(architecture=architecture)

    def test_successful_upload_without_artifact_id_is_not_confirmed(self):
        for artifact_id in ("", "   "):
            with self.subTest(artifact_id=repr(artifact_id)):
                summary = self.render(document=report(), artifact_id=artifact_id)
                self.assertIn("upload step succeeded; artifact ID unavailable", summary)

    def test_missing_report_with_successful_upload_and_no_id_never_reports_zero(self):
        summary = self.render(artifact_id="")
        self.assertIn("report missing", summary)
        self.assertIn("upload step succeeded; artifact ID unavailable", summary)
        self.assertIn("no zero count is inferred", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_mixed_severities_and_unrecognized_value(self):
        vulnerabilities = [
            {"id": "fixture-critical", "ratings": [{"severity": "critical"}]},
            {"id": "fixture-high", "ratings": [{"severity": "high"}]},
            {"id": "fixture-medium", "ratings": [{"severity": "medium"}]},
            {"id": "fixture-low", "ratings": [{"severity": "low"}]},
            {"id": "fixture-unknown", "ratings": [{"severity": "informational"}]},
        ]
        summary = self.render(document=report(vulnerabilities))
        for row in ("Critical | 1", "High | 1", "Medium | 1", "Low | 1", "Unknown | 1"):
            self.assertIn(row, summary)

    def test_multiple_ratings_count_entry_once_at_highest_severity(self):
        summary = self.render(document=report([{"id": "fixture-multiple-ratings", "ratings": [
            {"severity": "medium"}, {"severity": "high"}, {"severity": "low"}
        ]}]))
        self.assertIn("| High | 1 |", summary)
        self.assertIn("| Medium | 0 |", summary)
        self.assertIn("| Low | 0 |", summary)

    def test_missing_severity_is_unknown(self):
        summary = self.render(document=report([
            {"id": "fixture-empty-ratings", "ratings": []},
            {"id": "fixture-missing-ratings"},
        ]))
        self.assertIn("| Unknown | 2 |", summary)

    def test_empty_whitespace_or_invalid_spec_version_is_unusable(self):
        for version in ("", "   ", "v1.7", "1.7-beta"):
            with self.subTest(version=repr(version)):
                document = report()
                document["specVersion"] = version
                summary = self.render(document=document)
                self.assertIn("report unusable CycloneDX structure", summary)
                self.assertNotIn("| Critical | 0 |", summary)

    def test_empty_component_object_is_unusable(self):
        summary = self.render(document=report(components=[{}]))
        self.assertIn("report unusable CycloneDX structure", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_empty_component_inventory_is_unusable(self):
        summary = self.render(document=report(components=[]))
        self.assertIn("report unusable CycloneDX structure", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_empty_component_name_is_unusable(self):
        for name in ("", "   ", None, 42, []):
            with self.subTest(name=repr(name)):
                summary = self.render(document=report(components=[{"name": name}]))
                self.assertIn("report unusable CycloneDX structure", summary)
                self.assertNotIn("| Critical | 0 |", summary)

    def test_zero_findings_without_vulnerabilities_field_is_valid(self):
        document = report()
        del document["vulnerabilities"]
        summary = self.render(document=document)
        self.assertIn("succeeded with no reported findings", summary)
        self.assertIn("| Critical | 0 |", summary)

    def test_identifiable_vulnerability_without_ratings_is_unknown(self):
        summary = self.render(document=report([{"id": "fixture-unrated"}]))
        self.assertIn("succeeded with reported findings", summary)
        self.assertIn("| Unknown | 1 |", summary)

    def test_vulnerability_without_identifier_is_unusable(self):
        summary = self.render(document=report([{}]))
        self.assertIn("report unusable CycloneDX structure", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_malformed_ratings_structure_is_unusable(self):
        summary = self.render(document=report([{"id": "fixture-invalid", "ratings": "high"}]))
        self.assertIn("report unusable CycloneDX structure", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_missing_report_never_reports_zero(self):
        summary = self.render()
        self.assertIn("report missing", summary)
        self.assertIn("no zero count is inferred", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_malformed_json_never_reports_zero(self):
        summary = self.render(raw="{not-json")
        self.assertIn("report malformed JSON", summary)
        self.assertIn("no zero count is inferred", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_unusable_report_never_reports_zero(self):
        summary = self.render(document={"bomFormat": "CycloneDX", "components": "bad"})
        self.assertIn("report unusable CycloneDX structure", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_missing_cyclonedx_version_is_unusable(self):
        summary = self.render(document={"bomFormat": "CycloneDX", "components": [], "vulnerabilities": []})
        self.assertIn("report unusable CycloneDX structure", summary)
        self.assertNotIn("| Critical | 0 |", summary)

    def test_install_failure_does_not_parse_report_or_claim_zero(self):
        summary = self.render(document=report(), install="failure", scan="skipped", upload="skipped")
        self.assertIn("Trivy installation: **failure**", summary)
        self.assertIn("Scan: **not run", summary)
        self.assertIn("no zero count is inferred", summary)

    def test_install_skipped_is_distinct(self):
        summary = self.render(install="skipped", scan="skipped", upload="skipped")
        self.assertIn("Trivy installation: **skipped**", summary)
        self.assertIn("Scan: **not run", summary)

    def test_scan_failure_is_distinct(self):
        summary = self.render(document=report(), scan="failure", upload="skipped")
        self.assertIn("Scan: **failed**", summary)
        self.assertIn("no zero count is inferred", summary)

    def test_scan_skipped_is_distinct(self):
        summary = self.render(scan="skipped", upload="skipped")
        self.assertIn("Scan: **skipped**", summary)

    def test_artifact_upload_failure_does_not_hide_valid_scan(self):
        summary = self.render(
            document=report([{"id": "fixture-high", "ratings": [{"severity": "high"}]}]),
            upload="failure",
        )
        self.assertIn("succeeded with reported findings", summary)
        self.assertIn("`jdownloader-amd64-sbom`: **upload failed**", summary)
        self.assertIn("| High | 1 |", summary)


if __name__ == "__main__":
    unittest.main(verbosity=2)
