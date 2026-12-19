# Preprocessing verification — 25 November 2026

| Source | Raw rows | Accepted rows | Rejected rows | Language exclusions | Accepted examples |
|---|---:|---:|---:|---:|---:|
| EmpatheticDialogues | 19,532 | 19,530 | 2 | 0 | 19,530 |
| EmoBench EA | 400 | 200 | 0 | 200 | 200 |
| EmoBench EU | 400 | 200 | 0 | 200 | 400 |
| ESConv | 908 | 421 | 487 | 0 | 421 |

Total: **20,551 examples**, split into **18,500 training / 2,051 validation**. All 200 eligible EU rows now produce both nonempty targets; the old formatter produced 200 empty targets. EA stays at 200 accepted examples. Two EmpatheticDialogues rows lack assistant supervision. The 487 rejected ESConv rows violate role ordering; their loss is material and must be considered when comparing training runs. A future corpus-quality task can define a reviewed normalization policy to recover appropriate rows without inventing user turns.

Every saved example was checked with the production `AssistantOnlyDataCollator`: all 20,551 retain supervised tokens after truncation. Source groups are disjoint across train/validation. Code and raw-source hashes match the saved manifest. The [saved verification summary](verification.json) records these checks. Full processed artifacts remain local in `output/preprocessed_287_2026-11-25/`. No model training was performed.

See the [preprocessing guide](../../../training/preprocessing.md) for commands and schema semantics.
