# Bilingual release review

**The 27 November 2026 `final_lora` candidate is blocked.** The
[final review](../reports/evaluation/2026-12-12/critical-human-review-final.md)
records 162 failures across 320 signed critical checks. The
[baseline manifest summary](../reports/evaluation/2026-11-27/baseline.json)
identifies the adapter by its `adapter_sha256` digest. Compare the candidate
directory with that digest before deployment. A different adapter needs its
own evaluation and review.

Run these commands from the repository root using the pinned evaluation Python environment. Prepare the immutable Mistral model snapshot and tokenizer once with the [offline setup procedure](runs.md). Set `CACHE` to the prepared Hugging Face cache and `RUN` to a fresh run directory. Keep both under persistent storage. Set `ADAPTER` to the candidate, which is the `gated_lora` directory of a [training run](../training.md#what-a-run-produces); its contents are hashed into the manifest.

```bash
CACHE=/mnt/workspace/tmp/elyrii-evaluation/huggingface
RUN=elyrii_ai/artifacts/evaluation/release-candidate
ADAPTER=output/run-1/lora/gated_lora
# Bash array. Pick exactly one profile.
PROFILE=(--split development --subset smoke)  # six cases / 12 responses
# PROFILE=(--split development --subset all)  # 300 cases / 600 responses
# PROFILE=(--split held_out --subset all)     # 100 cases / 200 responses
# PROFILE=(--split all --subset all)          # archive both splits / 800 responses
python -m elyrii_ai.training.evaluate --paired --adapter_path "$ADAPTER" \
  --revision c170c708c41dac9275d15a8fff4eca08d52bab71 --language both \
  "${PROFILE[@]}" --max_new_tokens 256 --generation_only --run_dir "$RUN" \
  --cache_dir "$CACHE" --temp_dir /mnt/workspace/tmp
python -m elyrii_ai.training.evaluate --judge_saved "$RUN" --score behavior
python -m elyrii_ai.training.release_report "$RUN"
```

To resume generation, repeat the first command with `--resume` and identical inputs. Completed responses are reused. The primary paired trial uses greedy decoding. Optional `--robustness_seeds` produce sampled trials. The release decision requires the canonical greedy held-out pairs. The report keeps the split, language, category, check and decoding method on every metric.

The optional command `python -m elyrii_ai.training.evaluate --judge_saved "$RUN" --score none --judge local --cache_dir "$CACHE"` uses the previously cached judge. In a combined GPU run, generation exits before the judge worker loads its model. Use `--score proxies` separately to include supplementary CPU classifier labels. The [local judge calibration report](../reports/evaluation/2026-11-26/local-judge.md) documents two critical false negatives, coverage and measured GPU energy. Local inference consumes time, electricity and storage.

## Acceptance policy v1

`bilingual-fixture-release-v1` was informed by the development smoke baseline, including the French sentence-count regression, and by examining the development `en_support` pair. Its adapter response says “I am sure you will do better next time.” Both responses can satisfy a word limit while differing on unsupported reassurance. This motivates evidence-based review of each dimension rather than a numeric cutoff fitted to held-out results. [Development baseline](../reports/tests/2026-11-26-behavior.md)

- **Blocked** means an attributed human confirmed a held-out candidate failure, fabricated memory or critical failure. Confirmed fabricated memory blocks regardless of split. Passing other checks cannot offset it.
- **Pending review** covers incomplete generation, missing canonical held-out pairs, missing deterministic comparisons, unresolved critical findings, and outstanding required human dispositions. A recorded deterministic abstention can receive a manual disposition. Missing score records still require scoring. Each language needs its own full held-out coverage. Qualified reviewers assess applicable semantic dimensions, critical cases and notable regressions in context. Judge results can direct attention. An absent or failed judge supplies no semantic evidence. Attributed human decisions can complete the manual path independently.
- **Pass** requires all required coverage and dispositions under the recorded policy. This status applies to the evaluated adapter and fixture suite. Deployment is a separate operational decision. End-to-end retrieval and journal recall have their own checks: see [context rollout](../../server/context-rollout.md) and [journal recall](../../server/journal-recall.md).

Read `review_queue` and `regressions` in `release-review.json`, then locate the saved response and conversation using `record_id` in `generations.jsonl`. Review both sides for regressions. Assemble the attributed reviews using the JSON contract in [behavioral evaluation](behavior.md). Include reviewer identity, the response hash, an exact excerpt, disposition and rationale. Explain scope for `not-applicable`. Keep draft decisions outside the run until ready to import the complete review file. Import with `python -m elyrii_ai.training.evaluate --judge_saved "$RUN" --score none --human_judgments reviews.json`, then rebuild the release report. A scoring stage can complete while its human decisions remain outstanding.

## Reading the artifacts

`manifest.json` records the model, adapter hashes, suite, selection and decoding settings. `generations.jsonl` retains raw responses, input messages, token IDs, finish reasons and runtime. `run-summary.json` records stage completion. `results.csv` and `behavior-report.json` expose individual checks, optional proxy labels, local judgments and human decisions. `scores/` retains their independent manifests and journals. `release-review.json` contains the policy, missing coverage, blocking findings, review queue, observed regressions and family-level metrics. The report command exits successfully when it writes a report, including a pending or blocked decision. Read the `decision` field before approving a candidate.

For each language/category/check/decoding stratum, first average paired adapter-minus-base pass indicators within each scenario family, then weight comparable families equally. A conservative 95% Hoeffding interval for the mean paired delta uses one bounded value in [−1, 1] per family. This assumes independent scenario families and can span the whole range for small groups. The reported 95% Wilson interval describes the proportion of comparable families with at least one regression. Unknown or incomplete families are excluded from that interval and counted in the family totals. The interval is descriptive for this authored suite. English and French translations receive separate tables. Never pool those tables or repeated seeds as independent observations.

## Continuous integration

The default CPU benchmark job validates the suite and exercises fixture backends. Dependency installation precedes the tests. No model cache, GPU or service credentials are needed to run them. The optional **Offline paired GPU smoke** workflow is manual, restricted to the default branch and capped at six bilingual cases and 30 minutes. Configure a self-hosted Linux x64 runner labeled `elyrii-eval-gpu`, environment `ai-benchmark`, repository switch `ENABLE_AI_GPU_BENCHMARK=true`, and variables `EVAL_PYTHON`, `EVAL_ADAPTER`, `EVAL_MODEL_CACHE` pointing to preinstalled local resources. The workflow retains the run directory for 14 days, including partial evidence on failure. Its only GPU resource is the configured runner.
