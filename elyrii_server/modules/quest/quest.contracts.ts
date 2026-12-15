import {z} from "zod";
import type {ChallengeProgress} from "./quest.types";

export const conditionSchema = z.object({
    type: z.enum(["mood_count", "mood_streak", "mood_variety", "journal_count", "journal_streak", "journal_min_words", "mood_and_journal_same_day"]),
    target: z.number().int().min(1).max(1000000),
    period: z.enum(["day", "week", "month", "all_time"]).optional(),
    filter: z.object({moodTypes: z.array(z.enum(["verySad", "sad", "neutral", "happy", "veryHappy"])).min(1).max(5).optional()}).optional(),
});
export const conditionsSchema = z.array(conditionSchema).min(1).max(20);
export const proposalSchema = z.object({
    title: z.string().trim().min(1).max(200),
    description: z.string().max(4000).optional(),
    conditions: conditionsSchema, aggregator: z.enum(["ALL", "ANY"]).default("ALL"),
    constraints: z.unknown().optional(),
});
// The server registers this envelope before dispatch. The worker copies it
// onto the result and places only the model's challenge definition in proposal.
export const proposalTopic = "elyrii.ai.quest-proposals";
export const generationRequestSchema = z.strictObject({
    version: z.literal(1),
    requestId: z.uuid(),
    userId: z.uuid(),
});
const weeklyCount = z.number().int().min(0).lt(1000000).nullable();
export const generationJobSchema = generationRequestSchema.extend({
    context: z.strictObject({
        wellnessGoal: z.string().trim().min(1).max(120),
        language: z.enum(["fr", "en"]),
        week: z.strictObject({journal_count: weeklyCount, mood_count: weeklyCount})
            .refine(counts => counts.journal_count !== null || counts.mood_count !== null),
    }),
});

export function challengeWeekStart() {
    const start = new Date();
    start.setDate(start.getDate() - 7);
    return start;
}

export const generationResultSchema = generationRequestSchema.extend({
    proposal: proposalSchema.strict(),
});
export const challengePageSchema = z.object({
    pageSize: z.coerce.number().int().min(1).max(100),
    cursorDate: z.iso.datetime().optional(), cursorId: z.uuid().optional(),
}).refine(p => Boolean(p.cursorDate) === Boolean(p.cursorId));
export class QuestRequestError extends Error {
    constructor(message: string, readonly status: 404 | 409 | 422) { super(message); }
}
/**
 * With `rollingWindows`, conditions that have a day/week/month period get no start
 * date: they count over that rolling window, as a generated proposal's target
 * ("this week's count + 1") assumes. Every other condition counts from now.
 */
export function initialProgress(raw: unknown, rollingWindows = false): ChallengeProgress {
    const parsed = conditionsSchema.safeParse(raw);
    if (!parsed.success) throw new QuestRequestError("Invalid challenge conditions", 422);
    const now = new Date().toISOString();
    return Object.fromEntries(parsed.data.map((condition, i) => {
        const rolling = rollingWindows && condition.period != null && condition.period !== "all_time";
        return [`condition_${i}`, {current: 0, target: condition.target, completed: false, updatedAt: now,
            ...(rolling ? {} : {startedAt: now})}];
    }));
}
export function conditionsMet(
    progress: ChallengeProgress,
    conditionCount: number,
    aggregator: string,
): boolean {
    if (conditionCount <= 0) return false;
    const results = Array.from(
        { length: conditionCount },
        (_, i) => progress[`condition_${i}`]?.completed ?? false,
    );
    return aggregator === "ANY" ? results.some(Boolean) : results.every(Boolean);
}
