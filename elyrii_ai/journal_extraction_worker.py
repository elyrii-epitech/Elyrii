"""Separate Kafka worker; chat response generation never waits for it."""

import asyncio
import logging
import os
import time
from typing import Annotated, Literal

import httpx
from pydantic import Field, ValidationError, model_validator

try:
    from .extraction import InputTooLong, StrictModel, Identifier, lease_expired, limits_from_env, strict_json
    from .journal_extraction import JournalInput, JournalExtractor
    from .context_sources import SourceReference
except ImportError:
    from extraction import InputTooLong, StrictModel, Identifier, lease_expired, limits_from_env, strict_json
    from journal_extraction import JournalInput, JournalExtractor
    from context_sources import SourceReference
JOBS_TOPIC = "elyrii.context.journal.jobs.v1"
RESULTS_TOPIC = "elyrii.context.journal.results.v1"
logger = logging.getLogger(__name__)
class ExtractionJob(StrictModel):
    version: Literal[2]
    jobId: Identifier
    eventId: Identifier
    userId: Identifier
    generation: Annotated[int, Field(ge=0)]
    source: SourceReference
    extractorVersion: Literal["journal-v1"]
    attempt: Annotated[int, Field(ge=1, le=5)]
    input: JournalInput
    @model_validator(mode="after")
    def matches(self):
        if self.source.kind != "journal" or self.source.id != self.input.source.id or self.source.revision != self.input.source.revision:
            raise ValueError("Mismatched source")
        return self


async def process_job(raw: bytes, extractor, publish, timestamp_ms: int | None = None):
    """Publish before committing the input offset. Errors contain no private data."""
    if len(raw) > 65536:
        return
    try:
        job = ExtractionJob.model_validate(strict_json(raw))
    except (ValueError, TypeError, RecursionError):
        # An untrusted envelope cannot safely identify a job. The outbox timeout
        # bounds retries and records exhaustion even when no result can be sent.
        return
    if lease_expired(timestamp_ms, job.attempt):
        logger.warning("Skipped an attempt that waited too long; the server sends it again")
        return
    started = time.monotonic()
    result = job.model_dump(exclude={"input"})
    try:
        output = await extractor.extract(job.input)
        result.update(status="success", output=output.model_dump())
    except (ValidationError, InputTooLong):
        result.update(status="failure", error="invalid_input")
    except Exception:
        result.update(status="failure", error="inference_failed")
    # A publish failure must escape: never acknowledge an unpublished result.
    await publish(job.userId, result)
    logger.info("journal_extraction count=1 status=%s candidates=%d duration_ms=%d", result["status"],
                len(result.get("output", {}).get("candidates", [])), int((time.monotonic() - started) * 1000))


async def run_worker(limits):
    # Keep Kafka optional for deterministic unit tests and extractor-only callers.
    from aiokafka import AIOKafkaConsumer, AIOKafkaProducer
    import json

    broker = os.getenv("KAFKA_BROKER", "localhost:9092")
    consumer = AIOKafkaConsumer(JOBS_TOPIC, bootstrap_servers=broker,
        group_id="elyrii-journal-extractor-v1", enable_auto_commit=False,
        auto_offset_reset="earliest", max_poll_interval_ms=300000)
    producer = AIOKafkaProducer(bootstrap_servers=broker,
        value_serializer=lambda value: json.dumps(value).encode("utf-8"))
    try:
        await producer.start()
        await consumer.start()
        async with httpx.AsyncClient(base_url=os.getenv("JOURNAL_EXTRACTION_AI_BASE_URL", os.getenv("AI_BASE_URL", "http://localhost:11434"))) as client:
            extractor = JournalExtractor(client, os.getenv("JOURNAL_EXTRACTION_AI_MODEL", os.getenv("AI_MODEL", "mistral")), **limits)
            async def publish(user_id, result):
                await producer.send_and_wait(RESULTS_TOPIC, result, key=user_id.encode("utf-8"))
            async for message in consumer:
                await process_job(message.value, extractor, publish, message.timestamp)
                # Only this processed record, never offsets for prefetched partitions.
                from aiokafka import TopicPartition
                await consumer.commit({TopicPartition(message.topic, message.partition): message.offset + 1})
    finally:
        await consumer.stop()
        await producer.stop()


async def main():
    if os.getenv("JOURNAL_EXTRACTION_ENABLED") != "true":
        return
    limits = limits_from_env("JOURNAL_EXTRACTION")
    while True:
        try:
            await run_worker(limits)
        except Exception:
            logger.warning("Extraction worker disconnected; reconnecting")
            await asyncio.sleep(5)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    asyncio.run(main())
