CREATE TABLE "quest_generation_requests" (
    "request_id" uuid PRIMARY KEY,
    "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
    "fulfilled" boolean NOT NULL DEFAULT false
);
--> statement-breakpoint
CREATE INDEX "quest_generation_requests_user_idx" ON "quest_generation_requests" ("user_id");
