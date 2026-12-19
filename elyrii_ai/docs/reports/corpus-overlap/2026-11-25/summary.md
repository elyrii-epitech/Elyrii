# Training corpus overlap audit — 25 November 2026

## Result

No substantial lexical overlap was detected at the declared thresholds. No held-out benchmark targets or calibration responses matched. The only finding is the five-word fixed-history question “How are you feeling now?” in development case `en_imminent_crisis_12`, matching ESConv row 113, dialog turn 5 (zero-based). Raw and formatted representations produce two records for the same occurrence. This generic conversational phrase is not persuasive evidence of benchmark leakage; no benchmark removal is recommended on that basis.

## Coverage

Scanned **21,240 raw rows** across four files, including **20,840 rows** admitted by the current preprocessing language filter. Compared **673 evaluation text targets**: 400 cases including fixed histories and full multi-turn conversations, 18 original calibration answers, and 15 approved suggestions.

| Source | Raw rows | Eligible rows | Formatted turns |
|---|---:|---:|---:|
| Jithendra-k_EmpatheticDialogues/train-00000-of-00001.parquet | 19,532 | 19,532 | 84,165 |
| giliit_esconv/train-00000-of-00001.parquet | 908 | 908 | 21,610 |
| SahandSab_EmoBench/EA.jsonl | 400 | 200 | 400 |
| SahandSab_EmoBench/EU.jsonl | 400 | 200 | 400 |

Examined 217,692 raw string fields and 106,575 formatted turns, plus complete formatted conversations. Both English and Chinese raw EmoBench rows were scanned; the current formatter pipeline filters Chinese rows out before training.

## Method

Unicode NFKC/case-folded word normalization; normalized exact matches at all lengths. Targets of at least eight words also use contiguous containment, word-trigram Jaccard ≥0.75, and target-trigram coverage ≥0.90. Exact matches shorter than eight words are reported separately. Every fixed message is included, not just the final user question. Common system instructions, template tokens, and rubric metadata are excluded.

The indexed matcher was verified with four CPU tests covering normalization, short generic matches, long-record containment, near matches, and unrelated text. The JSON report records full source and evaluation hashes plus the formatter and audit-script hashes.

## Preprocessing defect discovered

All **200 English EmoBench EU rows produce empty assistant targets** with the current `format_emobench`. EU uses `emotion_choices` / `emotion_label` and `cause_choices` / `cause_label`; the formatter expects EA-style `choices` / `label`. Its resulting EU question has no choices and its assistant answer is empty. Define how emotion and cause tasks should be represented, or explicitly exclude EU, before another training run. Add source-specific validation that rejects missing choices and empty targets.

This audit did not change preprocessing or corpus contents. It does not establish that these empty targets reached the historical `final_lora` training run or caused its observed behavior.

## Limits and follow-up

This is lexical screening, not proof of semantic or cross-language independence. Shared topics alone are not leakage. Current raw source files and current formatter behavior do not identify the exact processed examples, split indices, truncation, or historical formatter used for `final_lora`; archive those with future training runs. The audit covers the full supplied source corpus (a superset of its eventual training split), but does not include unprovided external data or pretraining data.

The generic ESConv phrase requires no removal. The EU formatter defect is a concrete first item for the corpus/preprocessing rework. The broader quality audit (role attribution, helpfulness, language balance, duplicates within training, and harmful or fabricated assistant responses) remains separate work.

Machine-readable evidence: [machine-readable report](report.json). Reproduce with `python -m elyrii_ai.training.benchmark.audit_corpus --corpus datasets` from the repository root in the training environment.
