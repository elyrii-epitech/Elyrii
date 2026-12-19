import {KafkaJSError, type KafkaMessage} from "kafkajs";
import {DrizzleQueryError} from "drizzle-orm";
import {DatabaseError} from "pg";
import {questConsumer as consumer} from "../../config/kafka.config";
import QuestRepository from "../../repository/quest.repository";
import {generationRequestSchema, generationResultSchema, proposalTopic, QuestRequestError} from "./quest.contracts";

const questRepository = new QuestRepository();

// 08 connection, 53 insufficient resources, 57P admin shutdown/unavailable,
// 40001 serialization failure, 40P01 deadlock.
function isTransientDatabaseError(code: string | undefined) {
    return !code || /^(08|53|57P)/.test(code) || code === "40001" || code === "40P01";
}

export async function handleProposalMessage(message: Pick<KafkaMessage, "value" | "key">) {
    let body;
    try {
        body = JSON.parse(message.value?.toString() ?? "");
    } catch {
        // Invalid JSON and tombstones have no result envelope.
    }
    const result = generationResultSchema.safeParse(body);
    if (!result.success) {
        const id = generationRequestSchema.shape.requestId.safeParse(body?.requestId ?? message.key?.toString());
        console.warn(`[Kafka] Quest proposal requestId=${id.success ? id.data : "unknown"} outcome=invalid`);
        return "invalid";
    }

    const {userId, requestId, proposal} = result.data;
    try {
        const created = await questRepository.createProposal(userId, proposal, requestId);
        const outcome = created ? "created" : "duplicate";
        console.info(`[Kafka] Quest proposal requestId=${requestId} outcome=${outcome}`);
        return outcome;
    } catch (error) {
        // PostgreSQL can reject otherwise valid JSON/text, e.g. a NUL in a title.
        const cause = error instanceof DrizzleQueryError ? error.cause : error;
        if (error instanceof QuestRequestError || (cause instanceof DatabaseError && cause.code?.startsWith("22"))) {
            console.warn(`[Kafka] Quest proposal requestId=${requestId} outcome=invalid`);
            return "invalid";
        }
        // Retrying a deterministic SQL error would block the partition forever.
        // Only connection, resource and concurrency failures can succeed later.
        if (cause instanceof DatabaseError && !isTransientDatabaseError(cause.code)) {
            console.error(`[Kafka] Quest proposal requestId=${requestId} outcome=failed code=${cause.code}`);
            return "failed";
        }
        // KafkaJS logs thrown errors, and a database error can contain the
        // generated text in its query parameters. Throw only a safe retry signal.
        console.error(`[Kafka] Quest proposal requestId=${requestId} outcome=retry`);
        throw new KafkaJSError(`Quest proposal persistence failed for request ${requestId}`);
    }
}

export async function initQuestConsumers() {
    await consumer.subscribe({topic: proposalTopic, fromBeginning: true});
    await consumer.run({
        eachMessage: async ({message}) => { await handleProposalMessage(message); },
    });
}
