import {Kafka} from "kafkajs";
import {proposalTopic} from "../modules/quest/quest.contracts";

const broker = Bun.env.KAFKA_BROKER;
if (Bun.env.QUEST_INTEGRATION !== "1" || Bun.env.NODE_ENV !== "test" || !broker?.startsWith("127.0.0.1:")) {
    throw new Error("Local fixture only");
}
const admin = new Kafka({brokers: [broker]}).admin();
await admin.connect();
await admin.createTopics({waitForLeaders: true, topics: [
    "elyrii.ai.quest-requests.v1", proposalTopic, "elyrii.quest.events", "elyrii.ai.responses",
    "elyrii.context.extraction.jobs.v1", "elyrii.context.extraction.results.v1",
].map(topic => ({topic, numPartitions: 1, replicationFactor: 1}))});
await admin.disconnect();

// Only inference is simulated. The Python worker validates and publishes the result.
Bun.serve({
    hostname: "127.0.0.1",
    port: Number(new URL(Bun.env.AI_BASE_URL!).port),
    async fetch(request) {
        const path = new URL(request.url).pathname;
        if (path === "/health") return new Response("ready");
        if (path !== "/api/generate") return new Response(null, {status: 404});
        const body = await request.json() as {prompt: string};
        const {goal} = JSON.parse(body.prompt.split("\n").at(-1)!);
        if (goal === "Unavailable fixture") return new Response(null, {status: 503});
        const type = goal.includes("journal") ? "journal_count" : "mood_count";
        return Response.json({done: true, response: JSON.stringify({type})});
    },
});
