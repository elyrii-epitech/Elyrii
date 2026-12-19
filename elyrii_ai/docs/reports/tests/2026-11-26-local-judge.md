# Local judge tests — 26 November 2026

**70 CPU tests passed.** The suite covers local judging, behavioral checks, durable
recovery, paired generation, benchmark validation and hardware selection. Local-judge
tests use mocked inference; the isolated-generation test uses a real child process
with a CPU backend fixture. No model downloads are required in CPU CI.

```bash
TMPDIR=/mnt/workspace/tmp python -m unittest \
  elyrii_ai.test.test_local_judge \
  elyrii_ai.test.test_behavior \
  elyrii_ai.test.test_run_recovery \
  elyrii_ai.test.test_paired_generation \
  elyrii_ai.test.test_evaluation_suite \
  elyrii_ai.test.test_hardware -v
```

Coverage includes malformed/refused/truncated outputs, exact evidence verification,
applicability, anonymous ordering, reversed-order disagreement, injected candidate
instructions, disabled mode, timeouts, cached pair recovery after interruption,
explicit retries, worker failure propagation and rejection of held-out calibration.
The CPU CI job includes the new tests.

The strict assembled MkDocs build passed with generated API placeholders matching
the documentation CI layout. Raw logs are in
`elyrii_ai/artifacts/tests/2026-11-26/local-judge.log` and `local-judge-docs.log`.

See the [GPU/calibration report](../evaluation/2026-11-26/local-judge.md) for actual
inference results and limitations. The judge did not qualify for acceptance gating.
