import { producer } from "../../config/kafka.config";
import { CompressionTypes } from "kafkajs";
import type {z} from "zod";
import type {generationJobSchema} from "./quest.contracts";

export async function sendGenerationJob(job: z.infer<typeof generationJobSchema>) {
    await producer.send({
        topic: "elyrii.ai.quest-requests.v1",
        messages: [{key: job.requestId, value: JSON.stringify(job)}],
    });
}

export async function sendQuestEvent(eventType: string, payload: any) {
    const shouldUseKafka =
        Bun.env.ENABLE_KAFKA_CONSUMERS === "true" ||
        Bun.env.NODE_ENV === "production";
    if (!shouldUseKafka) {
        return;
    }

    try {
        await producer.send({
            compression: CompressionTypes.GZIP,
            topic: "elyrii.quest.events",
            messages: [{
                key: eventType,
                value: JSON.stringify({
                    eventType,
                    timestamp: new Date().toISOString(),
                    ...payload
                }),
            }],
        });
        console.log(`[Kafka] Sent event: ${eventType}`);
    } catch (error) {
        console.error(`[Kafka] Failed to send event ${eventType}:`, error);
    }
}
