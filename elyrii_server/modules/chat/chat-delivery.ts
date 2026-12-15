import type { WSContext } from "hono/ws";

/**
 * Covers the AI worker's whole budget (5 s refresh + 2 × 5 s model checks + 300 s
 * generation in elyrii_ai/kafka_bridge.py) so a slow reply is still pushed live.
 */
export const REPLY_TIMEOUT_MS = 330000;

type Pending = { userId: string; conversationId: string; sourceMessageId: string; requestId: string; socket: WSContext; timer: ReturnType<typeof setTimeout> };
/** Hono's Bun adapter builds a new WSContext per event; the raw socket is the stable identity. */
const connection = (socket: WSContext): unknown => socket.raw ?? socket;
/** Only the originating socket can receive a terminal result. No user-wide broadcast. */
export class ChatDelivery {
    private pending = new Map<string, Pending>();
    constructor(private readonly timeout = REPLY_TIMEOUT_MS) {}
    register(key: string, input: Omit<Pending, "timer">) {
        if (this.pending.has(key)) throw new Error("Duplicate dispatch key");
        const owner = connection(input.socket);
        if ([...this.pending.values()].filter(p => connection(p.socket) === owner).length >= 8) throw new Error("Too many pending messages");
        const timer = setTimeout(() => this.finish(key, input.userId, input.conversationId, "error", "La réponse prend trop de temps. Réessaie."), this.timeout);
        this.pending.set(key, {...input, timer});
    }
    finish(key: string, userId: string, conversationId: string, type: "reply" | "error", message: string, messageId?: string, createdAt?: Date, sourceMessageId?: string) {
        const pending = this.pending.get(key);
        if (!pending || pending.userId !== userId || pending.conversationId !== conversationId ||
            (sourceMessageId && pending.sourceMessageId !== sourceMessageId)) return false;
        this.pending.delete(key);
        clearTimeout(pending.timer);
        // WSContext.readyState is a snapshot from when the message arrived; read the live socket.
        const live = connection(pending.socket) as { readyState?: number };
        if (live.readyState === WebSocket.OPEN) {
            try { pending.socket.send(JSON.stringify({type, requestId: pending.requestId, conversationId, message,
                messageId, createdAt: createdAt?.toISOString()})); } catch { /* Disconnected; history retains the reply. */ }
        }
        return true;
    }
    cancelSocket(socket: WSContext) {
        const owner = connection(socket);
        for (const [key, pending] of this.pending) if (connection(pending.socket) === owner) {
            clearTimeout(pending.timer);
            this.pending.delete(key);
        }
    }
}
export const chatDelivery = new ChatDelivery();
