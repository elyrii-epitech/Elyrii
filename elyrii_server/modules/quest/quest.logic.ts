import { db } from "../../config/db.config";
import { moodLogsTable } from "../../config/db/user.table";
import { journalEntriesTable } from "../../config/db/journal.table";
import {
    challengesTable,
    userChallengesTable,
} from "../../config/db/quest.table";
import { eq, and, isNull, desc, gte, sql } from "drizzle-orm";
import type {
    ChallengeCondition,
    ChallengeProgress,
    ConditionProgress,
    TriggerEvent,
} from "./quest.types";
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
            const conditions = parsed.data;
            const currentProgress =
                (userChallenge.progress as ChallengeProgress) ?? {};
            const newProgress: ChallengeProgress = { ...currentProgress };
            let changed = false;

            for (let i = 0; i < conditions.length; i++) {
                const condition = conditions[i];
                if (!condition || (event && !this.isRelevantToEvent(condition, event)))
                    continue;

                const key = `condition_${i}`;
                const prev = newProgress[key];
                const startedAt = this.resolveStartedAt(userChallenge, prev);
                const { current, completed } = this.settle(
                    prev,
                    await this.evaluateCondition(userId, condition, startedAt),
                    condition.target,
                );

                if (
                    !prev ||
                    prev.current !== current ||
                    prev.completed !== completed
                ) {
                    newProgress[key] = {
                        current,
                        target: condition.target,
                        completed,
                        updatedAt: new Date().toISOString(),
                        startedAt: prev?.startedAt ?? startedAt?.toISOString(),
                    };
                    changed = true;
                }
            }

            if (!changed) continue;

            await this.questRepository.saveProgress(userChallenge, newProgress);
        }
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

        const currentProgress = (joined.progress as ChallengeProgress) ?? {};
        const newProgress: ChallengeProgress = {};
        let changed = false;

        for (let i = 0; i < parsed.data.length; i++) {
            const condition = parsed.data[i]!;
            const key = `condition_${i}`;
            const prev = currentProgress[key];
            const startedAt = this.resolveStartedAt(joined, prev);
            const { current, completed } = this.settle(
                prev,
                await this.evaluateCondition(userId, condition, startedAt),
                condition.target,
            );
            const conditionChanged =
                !prev ||
                prev.current !== current ||
                prev.target !== condition.target ||
                prev.completed !== completed;

            if (conditionChanged) changed = true;

            newProgress[key] = {
                current,
                target: condition.target,
                completed,
                updatedAt: conditionChanged
                    ? new Date().toISOString()
                    : (prev.updatedAt ?? new Date().toISOString()),
                startedAt: prev?.startedAt ?? startedAt?.toISOString(),
            };
        }

        if (
            !conditionsMet(
                newProgress,
                parsed.data.length,
                joined.challenge.aggregator,
            )
        ) {
            if (changed) {
                await this.questRepository.saveProgress(joined, newProgress);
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
                newProgress,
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
        startedAt?: Date,
    ): Promise<number> {
        switch (condition.type) {
            case "mood_count":
                return this.countMoods(userId, condition, startedAt);
            case "mood_streak":
                return this.calcMoodStreak(userId, startedAt);
            case "mood_variety":
                return this.countMoodVariety(userId, condition, startedAt);
            case "journal_count":
                return this.countJournalEntries(userId, condition, startedAt);
            case "journal_streak":
                return this.calcJournalStreak(userId, startedAt);
            case "journal_min_words":
                return this.getLatestEntryWordCount(userId, startedAt);
            case "mood_and_journal_same_day":
                return this.countMoodAndJournalSameDay(
                    userId,
                    condition,
                    startedAt,
                );
            default:
                return 0;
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

    // ─── Évaluateurs de conditions ───────────────────────────────────────────

    private async countMoods(
        userId: string,
        condition: ChallengeCondition,
        startedAt?: Date,
    ): Promise<number> {
        const since = this.effectiveStart(condition.period, startedAt);
        const filters = [eq(moodLogsTable.userId, userId)];
        if (since) filters.push(gte(moodLogsTable.createdAt, since));

        if (condition.filter?.moodTypes?.length) {
            const logs = await db
                .select({ moodType: moodLogsTable.moodType })
                .from(moodLogsTable)
                .where(and(...filters));
            return logs.filter((l) =>
                condition.filter!.moodTypes!.includes(l.moodType),
            ).length;
        }

        const [result] = await db
            .select({ count: sql<number>`count(*)` })
            .from(moodLogsTable)
            .where(and(...filters));
        return Number(result?.count ?? 0);
    }

    private async calcMoodStreak(
        userId: string,
        startedAt?: Date,
    ): Promise<number> {
        const filters = [eq(moodLogsTable.userId, userId)];
        if (startedAt) filters.push(gte(moodLogsTable.createdAt, startedAt));

        const logs = await db
            .select({ createdAt: moodLogsTable.createdAt })
            .from(moodLogsTable)
            .where(and(...filters))
            .orderBy(desc(moodLogsTable.createdAt));

        return this.consecutiveDayStreak(logs.map((l) => l.createdAt));
    }

    private async countMoodVariety(
        userId: string,
        condition: ChallengeCondition,
        startedAt?: Date,
    ): Promise<number> {
        const since = this.effectiveStart(condition.period, startedAt);
        const filters = [eq(moodLogsTable.userId, userId)];
        if (since) filters.push(gte(moodLogsTable.createdAt, since));

        const logs = await db
            .select({ moodType: moodLogsTable.moodType })
            .from(moodLogsTable)
            .where(and(...filters));

        return new Set(logs.map((l) => l.moodType)).size;
    }

    private async countJournalEntries(
        userId: string,
        condition: ChallengeCondition,
        startedAt?: Date,
    ): Promise<number> {
        const since = this.effectiveStart(condition.period, startedAt);
        const filters = [
            eq(journalEntriesTable.userId, userId),
            isNull(journalEntriesTable.deletedAt),
        ];
        if (since) filters.push(gte(journalEntriesTable.createdAt, since));

        const [result] = await db
            .select({ count: sql<number>`count(*)` })
            .from(journalEntriesTable)
            .where(and(...filters));
        return Number(result?.count ?? 0);
    }

    private async calcJournalStreak(
        userId: string,
        startedAt?: Date,
    ): Promise<number> {
        const filters = [
            eq(journalEntriesTable.userId, userId),
            isNull(journalEntriesTable.deletedAt),
        ];
        if (startedAt)
            filters.push(gte(journalEntriesTable.createdAt, startedAt));

        const entries = await db
            .select({ createdAt: journalEntriesTable.createdAt })
            .from(journalEntriesTable)
            .where(and(...filters))
            .orderBy(desc(journalEntriesTable.createdAt));

        return this.consecutiveDayStreak(entries.map((e) => e.createdAt));
    }

    private async getLatestEntryWordCount(
        userId: string,
        startedAt?: Date,
    ): Promise<number> {
        const filters = [
            eq(journalEntriesTable.userId, userId),
            isNull(journalEntriesTable.deletedAt),
        ];
        if (startedAt)
            filters.push(gte(journalEntriesTable.createdAt, startedAt));

        const [latest] = await db
            .select({ content: journalEntriesTable.content })
            .from(journalEntriesTable)
            .where(and(...filters))
            .orderBy(desc(journalEntriesTable.createdAt))
            .limit(1);

        if (!latest?.content) return 0;
        return latest.content.trim().split(/\s+/).filter(Boolean).length;
    }

    private async countMoodAndJournalSameDay(
        userId: string,
        condition: ChallengeCondition,
        startedAt?: Date,
    ): Promise<number> {
        const since = this.effectiveStart(condition.period, startedAt);

        const moodFilters = [eq(moodLogsTable.userId, userId)];
        if (since) moodFilters.push(gte(moodLogsTable.createdAt, since));

        const journalFilters = [
            eq(journalEntriesTable.userId, userId),
            isNull(journalEntriesTable.deletedAt),
        ];
        if (since)
            journalFilters.push(gte(journalEntriesTable.createdAt, since));

        const [moods, journals] = await Promise.all([
            db
                .select({ createdAt: moodLogsTable.createdAt })
                .from(moodLogsTable)
                .where(and(...moodFilters)),
            db
                .select({ createdAt: journalEntriesTable.createdAt })
                .from(journalEntriesTable)
                .where(and(...journalFilters)),
        ]);

        const moodDays = new Set(
            moods.map((m) => new Date(m.createdAt!).toDateString()),
        );
        const journalDays = new Set(
            journals.map((j) => new Date(j.createdAt!).toDateString()),
        );

        let count = 0;
        for (const day of moodDays) {
            if (journalDays.has(day)) count++;
        }
        return count;
    }

    // ─── Streak helper ───────────────────────────────────────────────────────

    private consecutiveDayStreak(dates: (Date | string | null)[]): number {
        if (dates.length === 0) return 0;

        const today = new Date();
        today.setHours(0, 0, 0, 0);

        const firstDate = new Date(dates[0]!);
        firstDate.setHours(0, 0, 0, 0);

        const diffFromToday = Math.floor(
            (today.getTime() - firstDate.getTime()) / (1000 * 60 * 60 * 24),
        );
        if (diffFromToday > 1) return 0; // Streak cassé

        let streak = 1;
        let lastDate = firstDate;

        for (let i = 1; i < dates.length; i++) {
            const current = new Date(dates[i]!);
            current.setHours(0, 0, 0, 0);

            const dayDiff = Math.floor(
                (lastDate.getTime() - current.getTime()) /
                    (1000 * 60 * 60 * 24),
            );
            if (dayDiff === 1) {
                streak++;
                lastDate = current;
            } else if (dayDiff === 0) {
                continue; // Même jour, on ignore les doublons
            } else {
                break;
            }
        }

        return streak;
    }
}

export default QuestLogic;
