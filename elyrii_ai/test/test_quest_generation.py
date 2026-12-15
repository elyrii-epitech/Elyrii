import json
import os
from pathlib import Path
import unittest
from unittest.mock import AsyncMock

import httpx

from elyrii_ai.quest_worker import MAX_JOB_AGE_MS, PUBLISH_RETRY_DELAY, QUEST_SYSTEM_PROMPT, job_expired, process_job, retry_publish


CASES = json.loads((Path(__file__).parent / "fixtures/quest_generation_v1.json").read_text())
REQUEST = {
    "version": 1,
    "requestId": "22222222-2222-4222-8222-222222222222",
    "userId": "33333333-3333-4333-8333-333333333333",
}


def job(context):
    return json.dumps({**REQUEST, "context": context}).encode()


class QuestGenerationTests(unittest.IsolatedAsyncioTestCase):
    async def test_goals_and_activity_only_reach_model(self):
        for case in CASES:
            def handler(request):
                body = json.loads(request.content)
                self.assertEqual(request.url.path, "/api/generate")
                self.assertEqual(body["model"], "test-model")
                self.assertEqual(body["system"], QUEST_SYSTEM_PROMPT)
                self.assertNotIn(REQUEST["requestId"], body["prompt"])
                self.assertNotIn(REQUEST["userId"], body["prompt"])
                self.assertEqual(json.loads(body["prompt"].split("\n")[-1]), {
                    "goal": case["context"]["wellnessGoal"], "available": case["context"]["week"],
                })
                return httpx.Response(200, json={"done": True, "response": json.dumps(case["action"])})

            publish = AsyncMock()
            async with httpx.AsyncClient(base_url="http://fixture", transport=httpx.MockTransport(handler)) as client:
                await process_job(job(case["context"]), client, "test-model", publish)
            publish.assert_awaited_once_with(REQUEST["requestId"], {**REQUEST, "proposal": case["proposal"]})

    async def test_missing_goal_unavailable_counts_and_unexpected_data_skip_inference(self):
        context = CASES[0]["context"]
        client = AsyncMock()
        publish = AsyncMock()
        for changes in [
            {"wellnessGoal": "  "}, {"week": {"journal_count": None, "mood_count": None}},
            {"week": {"journal_count": -1, "mood_count": 0}}, {"history": ["private"]},
            {"journal": "private"}, {"userId": REQUEST["userId"]},
        ]:
            await process_job(job({**context, **changes}), client, "test-model", publish)
        client.stream.assert_not_called()
        publish.assert_not_awaited()

    async def test_invalid_or_unavailable_action_and_provider_failure_publish_nothing(self):
        context = {**CASES[1]["context"], "week": {"journal_count": None, "mood_count": 3}}
        publish = AsyncMock()
        replies = [
            "invalid", '{"type":"skip"}', '{"type":"journal_count"}', '{"type":"steps"}',
            '{"type":"mood_count","target":3}', '{"type":"mood_count","userId":"other"}',
            '{"type":"skip","type":"mood_count"}',
            None,
        ]

        def handler(request):
            if raw is None:
                raise httpx.ReadTimeout("provider timed out")
            return httpx.Response(200, json={"done": True, "response": raw})

        async with httpx.AsyncClient(base_url="http://fixture", transport=httpx.MockTransport(handler)) as client:
            for raw in replies:
                with self.subTest(reply=raw):
                    await process_job(job(context), client, "test-model", publish)
                    publish.assert_not_awaited()

    async def test_publish_failure_reaches_consumer_before_offset_commit(self):
        def handler(request):
            return httpx.Response(200, json={"done": True, "response": '{"type":"journal_count"}'})

        async with httpx.AsyncClient(base_url="http://fixture", transport=httpx.MockTransport(handler)) as client:
            with self.assertRaises(ConnectionError):
                await process_job(job(CASES[0]["context"]), client, "test-model", AsyncMock(side_effect=ConnectionError))

    def test_jobs_too_old_to_finish_before_expiry_are_skipped(self):
        now = lambda: 10_000.0
        self.assertFalse(job_expired(10_000_000 - MAX_JOB_AGE_MS, now))
        self.assertTrue(job_expired(10_000_000 - MAX_JOB_AGE_MS - 1, now))

    async def test_publish_retries_only_the_send_until_the_deadline(self):
        clock = [0.0]
        sleeps = []

        async def sleep(seconds):
            sleeps.append(seconds)
            clock[0] += seconds

        send = AsyncMock(side_effect=[ConnectionError, ConnectionError, "sent"])
        self.assertEqual(await retry_publish(send, 60, ConnectionError, lambda: clock[0], sleep), "sent")
        self.assertEqual(send.await_count, 3)
        self.assertEqual(sleeps, [PUBLISH_RETRY_DELAY, PUBLISH_RETRY_DELAY])

        clock[0] = 0.0
        send = AsyncMock(side_effect=ConnectionError)
        with self.assertRaises(ConnectionError):
            await retry_publish(send, 12, ConnectionError, lambda: clock[0], sleep)
        self.assertEqual(clock[0], 2 * PUBLISH_RETRY_DELAY)

    @unittest.skipUnless(os.getenv("QUEST_LIVE_EVAL") == "1", "opt-in Ollama evaluation")
    async def test_configured_model(self):
        async with httpx.AsyncClient(base_url=os.environ["AI_BASE_URL"], timeout=30) as client:
            for case in CASES:
                with self.subTest(goal=case["context"]["wellnessGoal"]):
                    publish = AsyncMock()
                    await process_job(job(case["context"]), client, os.environ["AI_MODEL"], publish)
                    publish.assert_awaited_once()
                    print(json.dumps(publish.await_args.args[1]["proposal"], ensure_ascii=False))
                    self.assertEqual(publish.await_args.args[1]["proposal"], case["proposal"])
