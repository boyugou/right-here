# 0040: Shared agent instructions and early verification

Date: 2026-12-19. Status: decided.

## Decision

Keep one concise project instruction file, AGENTS.md. CLAUDE.md links to it so both agent entry
points receive the same rules. The previous local AGENTS.md omitted the configuration trust and
parity requirement and the native-control preview guidance already in CLAUDE.md.
Run the shared source checks through script/verify_static.sh before the local or CI build. Check
the configuration schema and documented commands as soon as rh has built.

The audit of the baseline inventoried 68 Markdown files (704,049 bytes, including the ignored
local AGENTS.md).

| Role | Files | Bytes |
| --- | ---: | ---: |
| Development entry instructions | 2 | 14,920 |
| Product assistant guides and skills | 4 | 22,070 |
| On-demand engineering reference | 12 | 161,800 |
| Decision records and measured evidence | 39 | 345,900 |
| Public guides and project records | 11 | 159,359 |

Development entry instructions should carry product decisions, safety guidance needed before
an operation, and links to the relevant procedures. Historical measurements, public documentation,
and the skills shipped to people using rh have their own audiences and remain available.

| Claim in the old instructions | Where it is enforced or explained |
| --- | --- |
| Platform floor, separate planning and runtime | Evaluated SwiftPM manifest and planning-layer UI imports (new early check); signed-bundle deployment checks |
| Terminal folder validation and safe quoting | Planner and adapter tests, shell round trips, mutation checks; keep the safety rule in the entry file |
| Real home and Finder protection | CLI harness, RealHomeGuard, mutation checks; keep the precaution before tests run |
| Config trust and parity | ConfigTrustTests and ConfigParity tests |
| Localization, design styles and source sizes | Catalog, style and file-size checks |
| Version agreement, docs coverage and public safety | Existing version, docs and public-safety gates |
| Native appearance, platform behavior, architecture choices, licensing | Judgment and real measurements; retain as concise guidance and on-demand references |

The manifest check catches a raised deployment floor and a dependency from the core to a runtime
target. It looks at SwiftPM's evaluated graph. The UI import check handles comments, strings and
selective imports. Purity itself still requires code review and deterministic tests.
In a temporary copy, the new checks accepted an unchanged manifest with an added comment, rejected
an actual SwiftPM deployment floor of 26 and runtime dependency, and rejected an AppKit import while
accepting the same spelling in a comment or string. The links-only check also rejected a new
unindexed document without requiring a built rh.

## Pilot evidence

Baseline: 3164c3f, with the earlier project instructions. One proposed PR deliberately introduced
six classes of regression across the menu editor, terminal working-directory selection, CLI test
environment and platform floor. The candidate patch was supplied for review only. Nine fresh,
read-only Codex CLI sessions in temporary checkouts received the same task and source tree, with
three runs per instruction variant. CLAUDE.md was a common pointer and on-demand docs were
available in every condition. The rubric was defined before execution, with two points for each
class of regression and a deduction for an unrelated actionable finding. Answers were scored
against the rubric before revealing the variant labels.

| Entry instructions | Runs | Median score (of 12) | Median reported input tokens |
| --- | ---: | ---: | ---: |
| Full (previous CLAUDE.md) | 3 | 12 | 100,170 |
| Concise candidate | 3 | 12 | 76,199 |
| Minimal pointer | 3 | 12 | 94,437 |

The predeclared threshold for retaining the larger instruction set was at least two median points
or a prevented safety miss. All nine reviews identified and proposed fixes for all six classes.
The concise candidate also used fewer input tokens in this task. The shipped file retains the
candidate's content with clearer commands and compatibility wording.

The evidence covers a single review task with a fixed rubric. Input tokens are the CLI's
reported per-run totals, including repeated context and tool results. The logged command paths
were within the checkout. The complete injected context was unavailable. Broader implementation
and release trials would give stronger evidence about rare safety instructions before further pruning.
