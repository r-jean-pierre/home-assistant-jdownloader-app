#!/usr/bin/env python3
"""Render a safe GitHub Actions summary for a Trivy CycloneDX scan."""

import json
import os
import re
from pathlib import Path

SEVERITIES = ("critical", "high", "medium", "low")
ARCHITECTURES = ("amd64", "aarch64")
SEVERITY_RANK = {severity: rank for rank, severity in enumerate(reversed(SEVERITIES))}


def load_report(path):
    """Return component and vulnerability counts, or a static error label."""
    try:
        with Path(path).open(encoding="utf-8") as report_file:
            document = json.load(report_file)
    except FileNotFoundError:
        return None, "missing"
    except json.JSONDecodeError:
        return None, "malformed JSON"
    except (OSError, UnicodeError, TypeError, ValueError):
        return None, "unreadable report"

    if not isinstance(document, dict) or document.get("bomFormat") != "CycloneDX":
        return None, "unusable CycloneDX structure"

    spec_version = document.get("specVersion")
    if not isinstance(spec_version, str) or not re.fullmatch(r"[0-9]+\.[0-9]+", spec_version):
        return None, "unusable CycloneDX structure"

    components = document.get("components")
    vulnerabilities = document.get("vulnerabilities", [])
    if (
        not isinstance(components, list)
        or not components
        or any(
            not isinstance(component, dict)
            or not isinstance(component.get("name"), str)
            or not component["name"].strip()
            for component in components
        )
        or not isinstance(vulnerabilities, list)
        or any(not isinstance(vulnerability, dict) for vulnerability in vulnerabilities)
    ):
        return None, "unusable CycloneDX structure"

    counts = {severity: 0 for severity in (*SEVERITIES, "unknown")}
    for vulnerability in vulnerabilities:
        identifier = vulnerability.get("id")
        if not isinstance(identifier, str) or not identifier.strip():
            return None, "unusable CycloneDX structure"

        ratings = vulnerability.get("ratings", [])
        if not isinstance(ratings, list) or any(not isinstance(rating, dict) for rating in ratings):
            return None, "unusable CycloneDX structure"

        known = []
        for rating in ratings:
            severity = rating.get("severity")
            if isinstance(severity, str):
                severity = severity.strip().lower()
                if severity in SEVERITY_RANK:
                    known.append(severity)

        severity = max(known, key=SEVERITY_RANK.__getitem__) if known else "unknown"
        counts[severity] += 1

    return (len(components), counts), None


def outcome(value):
    return value.strip().lower() if isinstance(value, str) else ""


def upload_label(upload_outcome, artifact_id):
    if upload_outcome == "success":
        if isinstance(artifact_id, str) and artifact_id.strip():
            return "uploaded (artifact ID confirmed)"
        return "upload step succeeded; artifact ID unavailable"
    return {
        "failure": "upload failed",
        "skipped": "not uploaded (upload step skipped)",
        "cancelled": "not uploaded (upload step cancelled)",
    }.get(upload_outcome, "availability unknown")


def render_summary(install_outcome, scan_outcome, upload_outcome, report_path, architecture, artifact_id=""):
    """Build Markdown without including data from untrusted report strings."""
    if not isinstance(architecture, str) or architecture not in ARCHITECTURES:
        raise ValueError("architecture must be amd64 or aarch64")

    install = outcome(install_outcome)
    scan = outcome(scan_outcome)
    upload = outcome(upload_outcome)
    artifact_name = f"jdownloader-{architecture}-sbom"
    lines = [f"## Trivy vulnerability scan ({architecture})", ""]
    lines.append(f"- Trivy installation: **{install or 'outcome unavailable'}**.")

    report_result = None
    report_error = None
    if install != "success":
        scan_label = f"not run (Trivy installation {install or 'outcome unavailable'})"
        unavailable_reason = "Trivy installation did not succeed"
    elif scan == "failure":
        scan_label = "failed"
        unavailable_reason = "Trivy scan failed"
    elif scan == "skipped":
        scan_label = "skipped"
        unavailable_reason = "Trivy scan was skipped"
    elif scan == "cancelled":
        scan_label = "cancelled"
        unavailable_reason = "Trivy scan was cancelled"
    elif scan != "success":
        scan_label = "outcome unavailable"
        unavailable_reason = "Trivy scan outcome is unavailable"
    else:
        report_result, report_error = load_report(report_path)
        if report_error:
            scan_label = f"completed, but report {report_error}"
            unavailable_reason = f"CycloneDX report {report_error}"
        else:
            component_count, counts = report_result
            finding_count = sum(counts.values())
            scan_label = "succeeded with reported findings" if finding_count else "succeeded with no reported findings"
            unavailable_reason = None

    lines.append(f"- Scan: **{scan_label}**.")
    lines.append(f"- SBOM artifact `{artifact_name}`: **{upload_label(upload, artifact_id)}**.")

    if report_result is None:
        lines.append(f"- Identified components: **unavailable** ({unavailable_reason}).")
        lines.append("")
        lines.append("Vulnerabilities by severity: **unavailable; no zero count is inferred**.")
    else:
        lines.append(f"- Identified components: **{component_count}** (CycloneDX top-level component entries).")
        lines.append("")
        lines.append("Vulnerability entries reported by Trivy:")
        lines.append("")
        lines.extend(("| Severity | Count |", "| --- | ---: |"))
        lines.extend(f"| {severity.title()} | {counts[severity]} |" for severity in (*SEVERITIES, "unknown"))

    lines.extend(
        (
            "",
            "Counts are per CycloneDX vulnerability entry. If an entry has multiple ratings, it is counted once at its highest recognized severity; absent or unrecognized ratings count as unknown.",
            "",
            f"Coverage: {architecture} only. Embedded Java dependencies and runtime-downloaded components may be absent from this inventory.",
            "",
        )
    )
    return "\n".join(lines)


def main():
    print(
        render_summary(
            os.environ.get("TRIVY_INSTALL_OUTCOME", ""),
            os.environ.get("TRIVY_SCAN_OUTCOME", ""),
            os.environ.get("SBOM_UPLOAD_OUTCOME", ""),
            os.environ.get("SBOM_REPORT_PATH", ""),
            os.environ.get("TRIVY_ARCH", ""),
            os.environ.get("SBOM_ARTIFACT_ID", ""),
        ),
        end="",
    )


if __name__ == "__main__":
    main()
