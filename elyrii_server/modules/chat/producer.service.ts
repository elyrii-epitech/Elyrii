import type { ChatContextEnvelope } from "./context-dispatch";
import { kafkaService } from "./chat.service";
import { CompressionTypes } from "kafkajs";
import { randomUUIDv7 } from "bun";

/**
 * Sends a chat message to the Kafka topic.
 * 
 * @remarks
 * Produces a message to the `elyrii.chat.messages` topic.
 * The message is compressed using GZIP.
 * 
 * @param userId - The ID of the user sending the message
 * @param message - The content of the message
 */
export async function sendMessageToTopic(
  userId: string,
  message: string,
  options?: {
    context?: ChatContextEnvelope;
    conversationId?: string;
    requestId?: string;
    sourceMessageId?: string;
    history?: Array<{ role: string; message: string }>;
    // The user's app language ("fr" | "en"); the AI bridge falls back to it
    // when the message's own language is unclear.
    language?: "fr" | "en" | null;
  }
): Promise<string> {
  const requestId = options?.requestId ?? randomUUIDv7();

  await kafkaService.producer.send({
    compression: CompressionTypes.GZIP,
    topic: "elyrii.chat.messages",
    messages: [{
      key: requestId,
      value: JSON.stringify({
        userId,
        context: options?.context,
        sourceMessageId: options?.sourceMessageId,
        message,
        conversationId: options?.conversationId ?? "default",
        history: options?.history ?? [],
        language: options?.language ?? undefined,
      }),
      timestamp: Date.now().toString()
    }],
  });

  return requestId;
}
