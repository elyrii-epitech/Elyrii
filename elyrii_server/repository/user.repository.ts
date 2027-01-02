import { desc, eq, and, inArray, isNull, sql } from "drizzle-orm";
import { db } from "../config/db.config";
import { moodLogsTable, userTable } from "../config/db/user.table";
import { journalEntriesTable, journalTagsTable, journalEntryTagsTable, journalMediaTable } from "../config/db/journal.table";
import { challengesTable, userChallengesTable } from "../config/db/quest.table";
import type { UpdateProfileType } from "../utils/zod.valid";
import {
    userSettingsTable,
    type UserSettings,
} from "../config/db/settings.table";
import { pointsLedgerTable } from "../config/db/reward.table";
import { meditationSessionsTable } from "../config/db/meditation.table";
import { coachSessionsTable } from "../config/db/coach.table";

class UserRepository {
    async getUserById(userId: string) {
        const user = (
            await db
                .select({
                    id: userTable.id,
                    firstName: userTable.firstName,
                    lastName: userTable.lastName,
                    email: userTable.email,
                    emailVerified: userTable.emailVerified,
                    age: userTable.age,
                    pfp: userTable.pfp,
                    bio: userTable.bio,
                    gender: userTable.gender,
                    pronouns: userTable.pronouns,
                    wellnessGoal: userTable.wellnessGoal,
                    timezone: userTable.timezone,
                    createdAt: userTable.createdAt,
                    updatedAt: userTable.updatedAt,
                })
                .from(userTable)
                .where(eq(userTable.id, userId))
        )[0];

        if (!user) {
            return null;
        }

        const settings = await this.getOrCreateUserSettings(userId);
        return {
            ...user,
            settings,
        };
    }

    /**
     * Saves what `change` returns for the current picture. The row stays locked meanwhile, so
     * `previousPfp` is the picture this update replaced, even when two updates run together.
     */
    async updateUser(userId: string, change: (currentPfp: string | null) => UpdateProfileType) {
        return db.transaction(async tx => {
            const [previous] = await tx.select({pfp: userTable.pfp}).from(userTable).where(eq(userTable.id, userId)).for("update");
            if (!previous) return null;
            const [user] = await tx
                .update(userTable)
                .set(change(previous.pfp))
                .where(eq(userTable.id, userId))
                .returning({
                    id: userTable.id,
                    firstName: userTable.firstName,
                    lastName: userTable.lastName,
                    email: userTable.email,
                    emailVerified: userTable.emailVerified,
                    age: userTable.age,
                    pfp: userTable.pfp,
                    bio: userTable.bio,
                    gender: userTable.gender,
                    pronouns: userTable.pronouns,
                    wellnessGoal: userTable.wellnessGoal,
                    timezone: userTable.timezone,
                    createdAt: userTable.createdAt,
                    updatedAt: userTable.updatedAt,
                });
            return {user: user!, previousPfp: previous.pfp};
        });
    }

    async updateUserStreak(userId: string) {
        // A single conditional update keeps concurrent actions on the same day
        // from advancing the streak twice. Compare dates, not elapsed hours.
        const last = userTable.lastActivityDate;
        const next = sql`CASE WHEN ${last}::date = current_date - 1
            THEN ${userTable.currentStreak} + 1 ELSE 1 END`;
        await db.update(userTable)
            .set({
                currentStreak: next,
                highestStreak: sql`greatest(${userTable.highestStreak}, ${next})`,
                lastActivityDate: sql`now()`,
            })
            .where(and(eq(userTable.id, userId), sql`(${last} IS NULL OR ${last} < current_date)`));
    }

    async logMood(userId: string, moodType: string) {
        const [log] = await db
            .insert(moodLogsTable)
            .values({ userId, moodType })
            .returning();

        await this.updateUserStreak(userId);
        return log;
    }

    async touchActivity(userId: string) {
        await this.updateUserStreak(userId);
    }

    async getLatestMood(userId: string) {
        return (
            await db
                .select()
                .from(moodLogsTable)
                .where(eq(moodLogsTable.userId, userId))
                .orderBy(desc(moodLogsTable.createdAt))
                .limit(1)
        )[0];
    }

    async getStats(userId: string, days = 7) {
        const safeDays = Number.isInteger(days) && days > 0 ? Math.min(days, 365) : 7;
        // The mobile calendar includes today. A rolling 24-hour offset would
        // include an extra partial day at the beginning of each range.
        const start = sql`current_date - ${safeDays - 1}::int`;
        const moods = eq(moodLogsTable.userId, userId);
        const journals = and(eq(journalEntriesTable.userId, userId), isNull(journalEntriesTable.deletedAt));
        const recentMoods = and(moods, sql`${moodLogsTable.createdAt} BETWEEN ${start} AND now()`);
        const recentJournals = and(journals, sql`${journalEntriesTable.createdAt} BETWEEN ${start} AND now()`);
        const countChallenges = (status: "ACTIVE" | "COMPLETED") => db.$count(userChallengesTable,
            and(eq(userChallengesTable.userId, userId), eq(userChallengesTable.status, status)));
        const moodDay = sql`date_trunc('day', ${moodLogsTable.createdAt})`;
        const journalDay = sql`date_trunc('day', ${journalEntriesTable.createdAt})`;

        const [[totals], moodTrend, moodDistribution, journalTrend, settings] = await Promise.all([
            db.select({
                streak: sql<number>`CASE WHEN ${userTable.lastActivityDate} >= current_date - 1
                    THEN ${userTable.currentStreak} ELSE 0 END`,
                moodLogsCount: db.$count(moodLogsTable, moods),
                journalEntriesCount: db.$count(journalEntriesTable, journals),
                activeChallengesCount: countChallenges("ACTIVE"),
                completedChallengesCount: countChallenges("COMPLETED"),
                meditationSessionsCount: db.$count(meditationSessionsTable,
                    and(eq(meditationSessionsTable.userId, userId), eq(meditationSessionsTable.status, "COMPLETED"))),
                coachSessionsCount: db.$count(coachSessionsTable, eq(coachSessionsTable.userId, userId)),
                totalPoints: sql<number>`(SELECT coalesce(sum(${pointsLedgerTable.points}), 0)
                    FROM ${pointsLedgerTable} WHERE ${pointsLedgerTable.userId} = ${userId})`.mapWith(Number),
                latestMood: sql<string | null>`(SELECT ${moodLogsTable.moodType} FROM ${moodLogsTable}
                    WHERE ${moods} ORDER BY ${moodLogsTable.createdAt} DESC LIMIT 1)`,
            }).from(userTable).where(eq(userTable.id, userId)),
            db.select({
                day: sql<string>`to_char(${moodDay}, 'YYYY-MM-DD')`,
                count: sql<number>`count(*)`.mapWith(Number),
            }).from(moodLogsTable).where(recentMoods).groupBy(moodDay).orderBy(moodDay),
            db.select({
                moodType: moodLogsTable.moodType,
                count: sql<number>`count(*)`.mapWith(Number),
            }).from(moodLogsTable).where(recentMoods)
                .groupBy(moodLogsTable.moodType).orderBy(sql`count(*) desc`, moodLogsTable.moodType),
            db.select({
                day: sql<string>`to_char(${journalDay}, 'YYYY-MM-DD')`,
                count: sql<number>`count(*)`.mapWith(Number),
            }).from(journalEntriesTable).where(recentJournals).groupBy(journalDay).orderBy(journalDay),
            this.getOrCreateUserSettings(userId),
        ]);
        if (!totals) throw new Error("Account missing while loading statistics");

        const timelineMap = new Map<
            string,
            { moodLogs: number; journalEntries: number }
        >();
        for (const row of moodTrend) {
            timelineMap.set(row.day, {
                moodLogs: row.count,
                journalEntries: 0,
            });
        }
        for (const row of journalTrend) {
            const existing = timelineMap.get(row.day);
            timelineMap.set(row.day, {
                moodLogs: existing?.moodLogs ?? 0,
                journalEntries: row.count,
            });
        }

        const activityTimeline = Array.from(timelineMap.entries())
            .sort((a, b) => a[0].localeCompare(b[0]))
            .map(([day, counts]) => ({
                day,
                moodLogs: counts.moodLogs,
                journalEntries: counts.journalEntries,
            }));

        return {
            rangeDays: safeDays,
            ...totals,
            moodTrend7Days: moodTrend,
            moodDistribution,
            activityTimeline,
            settings,
        };
    }

    async getOrCreateUserSettings(userId: string): Promise<UserSettings> {
        const [existing] = await db
            .select()
            .from(userSettingsTable)
            .where(eq(userSettingsTable.userId, userId))
            .limit(1);
        if (existing) {
            return existing;
        }

        const [created] = await db
            .insert(userSettingsTable)
            .values({ userId })
            .onConflictDoNothing({ target: userSettingsTable.userId })
            .returning();
        if (created) return created;
        // Profile, settings and dashboard can all hydrate during first launch.
        const [concurrent] = await db.select().from(userSettingsTable)
            .where(eq(userSettingsTable.userId, userId)).limit(1);
        if (!concurrent) throw new Error("Failed to create user settings");
        return concurrent;
    }

    async updateUserSettings(
        userId: string,
        data: Partial<UserSettings>,
    ): Promise<UserSettings> {
        await this.getOrCreateUserSettings(userId);

        const [updated] = await db
            .update(userSettingsTable)
            .set(data)
            .where(eq(userSettingsTable.userId, userId))
            .returning();

        if (!updated) {
            throw new Error("Failed to update user settings");
        }
        return updated;
    }

    async deleteUserAccount(userId: string): Promise<boolean> {
        return db.transaction(async tx => {
            const [owner] = await tx.select({id: userTable.id}).from(userTable).where(eq(userTable.id, userId)).for("update");
            if (!owner) return false;
            const privateTemplates = await tx.select({id: challengesTable.id}).from(challengesTable)
                .innerJoin(userChallengesTable, eq(userChallengesTable.challengeId, challengesTable.id))
                .where(and(eq(userChallengesTable.userId, userId), eq(challengesTable.source, "AI")));
            const entries = tx.select({id: journalEntriesTable.id}).from(journalEntriesTable)
                .where(eq(journalEntriesTable.userId, userId));
            await tx.delete(journalMediaTable).where(inArray(journalMediaTable.entryId, entries));
            await tx.delete(journalEntryTagsTable).where(inArray(journalEntryTagsTable.entryId, entries));
            const tags = tx.select({id: journalTagsTable.id}).from(journalTagsTable)
                .where(eq(journalTagsTable.userId, userId));
            await tx.delete(journalEntryTagsTable).where(inArray(journalEntryTagsTable.tagId, tags));
            await tx.delete(journalEntriesTable).where(eq(journalEntriesTable.userId, userId));
            await tx.delete(journalTagsTable).where(eq(journalTagsTable.userId, userId));
            await tx.delete(userChallengesTable).where(eq(userChallengesTable.userId, userId));
            if (privateTemplates.length) await tx.delete(challengesTable).where(and(
                eq(challengesTable.source, "AI"), inArray(challengesTable.id, privateTemplates.map(row => row.id)),
                sql`NOT EXISTS (SELECT 1 FROM user_challenges remaining WHERE remaining.challenge_id = "challenges"."id")`));
            const [deleted] = await tx.delete(userTable).where(eq(userTable.id, userId)).returning({id: userTable.id});
            return Boolean(deleted);
        });
    }
}

export default UserRepository;
