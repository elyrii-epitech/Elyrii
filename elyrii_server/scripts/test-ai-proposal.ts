import {Kafka} from "kafkajs";
import QuestRepository from "../repository/quest.repository";
import {generationResultSchema, proposalTopic} from "../modules/quest/quest.contracts";

async function run() {
    const [userId, requestId] = process.argv.slice(2);
    if (!userId) throw new Error("Usage: bun scripts/test-ai-proposal.ts <fixture-user-uuid> [request-uuid]");

    const request = await new QuestRepository().registerGenerationRequest(userId, requestId);
    const result = generationResultSchema.parse({
        ...request,
        proposal: {
            title: "Mindful Moments",
            description: "Log your mood 3 times this week to build mindfulness.",
            conditions: [{type: "mood_count", target: 3, period: "week"}],
        },
    });
    const kafka = new Kafka({clientId: "test-ai-proposer", brokers: [process.env.KAFKA_BROKER || "localhost:9092"]});
    const producer = kafka.producer();
    await producer.connect();
    try {
        await producer.send({
            topic: proposalTopic,
            messages: [{key: request.requestId, value: JSON.stringify(result)}],
        });
        console.info(`Sent quest proposal requestId=${request.requestId}`);
    } finally {
        await producer.disconnect();
    }
}

await run();
