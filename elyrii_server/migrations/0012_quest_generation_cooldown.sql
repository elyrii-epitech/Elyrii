-- NULL identifies legacy and manually registered requests.
ALTER TABLE "quest_generation_requests" ADD COLUMN "requested_at" timestamptz;
