import { db } from "../../config/db.config";
import { moodLogsTable } from "../../config/db/user.table";
import { journalEntriesTable } from "../../config/db/journal.table";
import {
    challengesTable,
    userChallengesTable,
    type UserChallenge,
} from "../../config/db/quest.table";
import { eq, and, isNull, desc, gte, inArray, sql } from "drizzle-orm";
import type {
    ChallengeCondition,
    ChallengeProgress,
    ConditionProgress,
    TriggerEvent,
} from "./quest.types";
import { consecutiveDayStreak } from "../../utils/activity-days";
import QuestRepository from "../../repository/quest.repository";
import UserRepository from "../../repository/user.repository";
import { sendQuestEvent } from "./producer.service";
import { challengeWeekStart, conditionsMet, conditionsSchema, QuestRequestError } from "./quest.contracts";

class QuestLogic {
    private readonly questRepository = new QuestRepository();
    private readonly userRepository = new UserRepository();

    /**
     * Point d'entrée principal : appelé après chaque action utilisateur.
     * Évalue et sauvegarde la progression de tous les défis ACTIVE.
     */
    async checkAndUpdateProgress(
        userId: string,
        event?: TriggerEvent,
    ): Promise<void> {
        const activeChallenges = await db
            .select({
                userChallenge: userChallengesTable,
                challenge: challengesTable,
            })
            .from(userChallengesTable)
            .innerJoin(
                challengesTable,
                eq(userChallengesTable.challengeId, challengesTable.id),
            )
            .where(
                and(
                    eq(userChallengesTable.userId, userId),
                    eq(userChallengesTable.status, "ACTIVE"),
                ),
            );

        for (const { userChallenge, challenge } of activeChallenges) {
            const parsed = conditionsSchema.safeParse(challenge.conditions);
            if (!parsed.success) {
                console.warn("[Quest] Skipping an invalid challenge definition");
                continue;
            }
            const { progress, changed } = await this.evaluateProgress(userChallenge, parsed.data, event);
            if (changed) await this.questRepository.saveProgress(userChallenge, progress);
        }
    }

    /** Activity updates and manual claims must apply exactly the same rules. */
    private async evaluateProgress(
        assignment: UserChallenge,
        conditions: ChallengeCondition[],
        event?: TriggerEvent,
    ) {
        const progress: ChallengeProgress = { ...(assignment.progress as ChallengeProgress) };
        let changed = false;
        for (const [index, condition] of conditions.entries()) {
            if (event && !this.isRelevantToEvent(condition, event)) continue;
            const key = `condition_${index}`;
            const prev = progress[key];
            const startedAt = this.resolveStartedAt(assignment, prev);
            const since = this.effectiveStart(condition.period, startedAt);
            const { current, completed } = this.settle(
                prev,
                await this.evaluateCondition(assignment.userId, condition, since),
                condition.target,
            );
            if (prev?.current === current && prev.target === condition.target && prev.completed === completed) {
                continue;
            }
            progress[key] = {
                current,
                target: condition.target,
                completed,
                updatedAt: new Date().toISOString(),
                startedAt: startedAt?.toISOString(),
            };
            changed = true;
        }
        return { progress, changed };
    }

    async completeChallenge(userId: string, userChallengeId: string) {
        const joined = await this.questRepository.getJoinedAssignment(
            userId,
            userChallengeId,
        );
        if (joined.status === "COMPLETED") return joined;
        if (joined.status !== "ACTIVE") {
            throw new QuestRequestError("Challenge is not active", 409);
        }

        const parsed = conditionsSchema.safeParse(joined.challenge.conditions);
        if (!parsed.success) {
            throw new QuestRequestError("Invalid challenge conditions", 422);
        }

        const { progress, changed } = await this.evaluateProgress(joined, parsed.data);
        if (
            !conditionsMet(
                progress,
                parsed.data.length,
                joined.challenge.aggregator,
            )
        ) {
            if (changed) {
                await this.questRepository.saveProgress(joined, progress);
            }
            throw new QuestRequestError(
                "Challenge conditions are not met yet",
                409,
            );
        }

        const { challenge, granted } =
            await this.questRepository.completeAssignment(
                userId,
                userChallengeId,
                progress,
            );
        if (granted) {
            this.userRepository
                .updateUserStreak(userId)
                .catch(() => console.warn("[Quest] Streak refresh deferred"));
            sendQuestEvent("challenge_completed", {
                userId,
                challengeId: challenge.id,
                userChallengeId,
                rewardPoints: challenge.rewardPoints,
            }).catch(() => {});
        }

        return await this.questRepository.getJoinedAssignment(
            userId,
            userChallengeId,
        );
    }

    // ─── Routing ─────────────────────────────────────────────────────────────

    private isRelevantToEvent(
        condition: ChallengeCondition,
        event: TriggerEvent,
    ): boolean {
        const moodTypes = ["mood_count", "mood_streak", "mood_variety"];
        const journalTypes = [
            "journal_count",
            "journal_streak",
            "journal_min_words",
        ];
        const bothTypes = ["mood_and_journal_same_day"];

        if (event === "mood_logged")
            return (
                moodTypes.includes(condition.type) ||
                bothTypes.includes(condition.type)
            );
        if (event === "journal_created")
            return (
                journalTypes.includes(condition.type) ||
                bothTypes.includes(condition.type)
            );
        return false;
    }

    private async evaluateCondition(
        userId: string,
        condition: ChallengeCondition,
        since?: Date,
    ): Promise<number> {
        const moods = and(
            eq(moodLogsTable.userId, userId),
            since && gte(moodLogsTable.createdAt, since),
            condition.filter?.moodTypes?.length
                ? inArray(moodLogsTable.moodType, condition.filter.moodTypes)
                : undefined,
        );
        const journals = and(
            eq(journalEntriesTable.userId, userId),
            isNull(journalEntriesTable.deletedAt),
            since && gte(journalEntriesTable.createdAt, since),
        );
        switch (condition.type) {
            case "mood_count":
                return db.$count(moodLogsTable, moods);
            case "journal_count":
                return db.$count(journalEntriesTable, journals);
            case "mood_variety": {
                const [row] = await db.select({
                    count: sql<number>`count(distinct ${moodLogsTable.moodType})`.mapWith(Number),
                }).from(moodLogsTable).where(moods);
                return row?.count ?? 0;
            }
            case "mood_streak":
            case "journal_streak": {
                const isMood = condition.type === "mood_streak";
                const table = isMood ? moodLogsTable : journalEntriesTable;
                const rows = await db.select({ createdAt: table.createdAt })
                    .from(table)
                    .where(isMood ? moods : journals)
                    .orderBy(desc(table.createdAt));
                return consecutiveDayStreak(rows.map(row => row.createdAt));
            }
            case "journal_min_words": {
                // A later short entry must not hide an earlier qualifying entry.
                const [row] = await db.select({
                    words: sql<number | null>`max(regexp_count(${journalEntriesTable.content}, '[^[:space:]]+'))`,
                }).from(journalEntriesTable).where(journals);
                return row?.words ?? 0;
            }
            case "mood_and_journal_same_day": {
                const moodDays = db.select({ day: sql`${moodLogsTable.createdAt}::date` })
                    .from(moodLogsTable).where(moods);
                const journalDays = db.select({ day: sql`${journalEntriesTable.createdAt}::date` })
                    .from(journalEntriesTable).where(journals);
                // INTERSECT counts a shared day once, regardless of activity volume.
                return db.$count(moodDays.intersect(journalDays).as("shared_days"));
            }
        }
    }

    // ─── Helpers de période ──────────────────────────────────────────────────

    /** A met condition stays met until the user claims the challenge. */
    private settle(
        prev: ConditionProgress | undefined,
        measured: number,
        target: number,
    ): { current: number; completed: boolean } {
        if (prev?.completed && prev.target === target) {
            return { current: Math.max(measured, target), completed: true };
        }
        return { current: measured, completed: measured >= target };
    }

    private resolveStartedAt(
        userChallenge: { createdAt: Date | null },
        prev?: ConditionProgress,
    ): Date | undefined {
        if (prev?.startedAt) {
            const parsed = new Date(prev.startedAt);
            if (!Number.isNaN(parsed.getTime())) return parsed;
        }
        // No start date: legacy progress keeps its all-time count, and accepted
        // proposals count over their rolling period (see initialProgress).
        if (prev && !prev.startedAt) return undefined;
        return userChallenge.createdAt ?? undefined;
    }

    private effectiveStart(
        period?: string,
        startedAt?: Date,
    ): Date | undefined {
        const periodStart = this.getPeriodStart(period);
        if (periodStart && startedAt) {
            return periodStart > startedAt ? periodStart : startedAt;
        }
        return periodStart ?? startedAt;
    }

    private getPeriodStart(period?: string): Date | undefined {
        if (!period || period === "all_time") return undefined;
        const now = new Date();
        if (period === "day") {
            const d = new Date(now);
            d.setHours(0, 0, 0, 0);
            return d;
        }
        if (period === "week") return challengeWeekStart();
        if (period === "month") {
            const d = new Date(now);
            d.setDate(d.getDate() - 30);
            return d;
        }
        return undefined;
    }
}

export default QuestLogic;
