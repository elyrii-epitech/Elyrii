import {expect, test} from "bun:test";
import type {WSContext} from "hono/ws";
import {chatDelivery} from "./chat-delivery";
import {deliverAiResponse} from "./consumer.service";

test("an error outcome reaches the originating socket without being saved as the reply", async () => {
    const frames: any[] = [];
    const socket = {readyState: WebSocket.OPEN, send: (frame: string) => frames.push(JSON.parse(frame))} as unknown as WSContext;
    const userId = crypto.randomUUID(), requestId = crypto.randomUUID(), sourceMessageId = crypto.randomUUID();
    chatDelivery.register(requestId, {userId, conversationId: "c", sourceMessageId, requestId: "client", socket});
    // No database is configured here: saving the reply would reject instead of resolving.
    await deliverAiResponse({userId, conversationId: "c", requestId, response: "Une erreur temporaire empêche la réponse.",
        sourceMessageId, sourceHash: "a".repeat(64), outcome: "error"});
    expect(frames).toEqual([{type: "error", requestId: "client", conversationId: "c",
        message: "Une erreur temporaire empêche la réponse."}]);
});
