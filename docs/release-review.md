# Release review â€” 12 November 2026

Baseline: `fe22b59719891ae56b01ff64f5174f3fc63d5de9`.
The review did not change the revision that the machine cores use.

## Findings and corrections

Expanded two geometry straps to all four and added backend delay zero. This reproduced DRAIN deadlock when reset and an accepted media response coincide. Corrected that condition and added a negative restoring the old bug.

The package check also found an inherited broken license link; it now points
to the retained root COPYING file.

## Validation

509 cases, 8369534 checks, four geometries and backend delays 0/1/47; three compiled negatives detected.

[Exact results and hashes](../evidence/review-20261112/summary.json).
Failed baselines and full logs remain in the review build archive. Expected
negative failures are distinct from tool failures; no hardware expectation is
replaced with a DUT-generated answer.

## Fidelity and optimization boundaries

IBM/Xebec command-level compatibility, not original Amstrad SASI or physical MFM. ECC-byte/drive-diagnostic placeholders, unsupported FORMAT and fixed delays are explicitly documented.

Keep synchronous buffer inference and exact status/error semantics. Do not alter physical timing claims or fake FORMAT/ECC to shorten a test.

No new full-core fit, board timing, commercial BIOS/DOS boot or physical test
is claimed. Changed RTL needs host regression and fit/timing before adoption.
Unchanged logic does not imply every silicon behavior is known. No module is
removed merely to achieve an area target.

## Source-package preparation

README and current interface material are reviewed in English. New tests,
source lists where needed and limitations accompany the code. Historical
intake/provenance records are retained; additive maintenance records bind
changes to baseline/current hashes. Package checks verify file integrity,
local Markdown links, replacement characters and unexpected binary payloads.
Licenses, required reference records and reproducible audio originals are
intentional source-package contents, not temporary waste.

The review did not include a release, an update of the machine cores that use
the component, or any operation on a board (SD copy, JTAG, ARM or flash).
Primary recommendation: **correct incrementally**.
