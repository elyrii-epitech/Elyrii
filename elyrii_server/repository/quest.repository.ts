import { db } from "../config/db.config";
import { challengesTable, generationRequestsTable, userChallengesTable, type Challenge, type NewChallenge, type UserChallenge, type NewUserChallenge } from "../config/db/quest.table";
import { eq, and, notInArray, sql, lt, or, desc } from "drizzle-orm";
import {userTable} from "../config/db/user.table";
import {pointsLedgerTable} from "../config/db/reward.table";
import {notificationsTable} from "../config/db/notification.table";
import {challengeWeekStart, conditionsMet, conditionsSchema, generationJobSchema, generationRequestSchema, initialProgress, QuestRequestError, type proposalSchema} from "../modules/quest/quest.contracts";
import type {z} from "zod";
import type {ChallengeProgress} from "../modules/quest/quest.types";

type Proposal = z.infer<typeof proposalSchema>;
type CreatedProposal = {template: Challenge; userChallenge: UserChallenge};

function blockingProposals(userId: string) {
    return sql`SELECT 1 FROM user_challenges
        WHERE user_id = ${userId} AND (status = 'PENDING'
            OR (status = 'REJECTED' AND updated_at > (now() AT TIME ZONE 'UTC') - interval '24 hours'))`;
}

class QuestRepository {
    async getUserChallengePage(userId: string, status: string | undefined, limit: number, cursor?: {date: Date; id: string}) {
        const date = sql`coalesce(date_trunc('milliseconds', ${userChallengesTable.createdAt}), timestamp 'epoch')`;
        const rows = await db.select({userChallenge: userChallengesTable, challenge: challengesTable})
            .from(userChallengesTable).innerJoin(challengesTable, eq(challengesTable.id, userChallengesTable.challengeId))
            .where(and(eq(userChallengesTable.userId, userId), status ? eq(userChallengesTable.status, status) : undefined,
                cursor ? or(lt(date, sql`${cursor.date.toISOString()}::timestamp`),
                    and(eq(date, sql`${cursor.date.toISOString()}::timestamp`), lt(userChallengesTable.id, cursor.id))) : undefined))
            .orderBy(desc(date), desc(userChallengesTable.id)).limit(limit + 1);
        const items = rows.slice(0, limit).map(r => ({...r.userChallenge, challenge: r.challenge}));
        const last = items.at(-1);
        return {items, nextCursor: rows.length > limit && last ? {createdAt: (last.createdAt ?? new Date(0)).toISOString(), id: last.id} : null};
    }

    async getAvailablePage(userId: string, limit: number, cursor?: {date: Date; id: string}) {
        const date = sql`coalesce(date_trunc('milliseconds', ${challengesTable.createdAt}), timestamp 'epoch')`;
        const rows = await db.select().from(challengesTable).where(and(eq(challengesTable.source, "SYSTEM"),
            sql`NOT EXISTS (SELECT 1 FROM user_challenges assigned WHERE assigned.user_id = ${userId}
                AND assigned.challenge_id = "challenges"."id" AND assigned.status IN ('ACTIVE','COMPLETED'))`,
            cursor ? or(lt(date, sql`${cursor.date.toISOString()}::timestamp`),
                and(eq(date, sql`${cursor.date.toISOString()}::timestamp`), lt(challengesTable.id, cursor.id))) : undefined))
            .orderBy(desc(date), desc(challengesTable.id)).limit(limit + 1);
        const items = rows.slice(0, limit), last = items.at(-1);
        return {items, nextCursor: rows.length > limit && last ? {createdAt: (last.createdAt ?? new Date(0)).toISOString(), id: last.id} : null};
    }

    async startSystemChallenge(userId: string, challengeId: string) {
        return db.transaction(async tx => {
            const [owner] = await tx.select({id: userTable.id}).from(userTable).where(eq(userTable.id, userId)).for("update");
            if (!owner) throw new QuestRequestError("Account not found", 404);
            const [challenge] = await tx.select().from(challengesTable).where(and(
                eq(challengesTable.id, challengeId), eq(challengesTable.source, "SYSTEM")));
            if (!challenge) throw new QuestRequestError("Challenge not found", 404);
            const progress = initialProgress(challenge.conditions);
            const [existing] = await tx.select().from(userChallengesTable).where(and(
                eq(userChallengesTable.userId, userId), eq(userChallengesTable.challengeId, challengeId)))
                .orderBy(sql`CASE WHEN ${userChallengesTable.status} = 'COMPLETED' THEN 0 ELSE 1 END`).limit(1);
            if (existing && (existing.status === "ACTIVE" || existing.status === "COMPLETED")) return {assignment: existing, created: false};
            if (existing) return {assignment: (await tx.update(userChallengesTable).set({status: "ACTIVE", progress, completedAt: null, rewardGrantedAt: null})
                .where(eq(userChallengesTable.id, existing.id)).returning())[0]!, created: false};
            return {assignment: (await tx.insert(userChallengesTable).values({userId, challengeId, status: "ACTIVE", progress}).returning())[0]!, created: true};
        });
    }

    async transitionProposal(userId: string, id: string, status: "ACTIVE" | "REJECTED") {
        return db.transaction(async tx => {
            await tx.select({id: userTable.id}).from(userTable).where(eq(userTable.id, userId)).for("update");
            const [row] = await tx.select({assignment: userChallengesTable, challenge: challengesTable}).from(userChallengesTable)
                .innerJoin(challengesTable, eq(challengesTable.id, userChallengesTable.challengeId))
                .where(and(eq(userChallengesTable.id, id), eq(userChallengesTable.userId, userId)));
            if (!row) throw new QuestRequestError("Challenge not found", 404);
            if (row.assignment.status === status || (status === "ACTIVE" && row.assignment.status === "COMPLETED")) return row.assignment;
            if (row.assignment.status !== "PENDING") throw new QuestRequestError("Challenge is no longer pending", 409);
            return (await tx.update(userChallengesTable).set({status,
                // Proposals target rolling-window totals, so earlier activity in the window counts.
                ...(status === "ACTIVE" ? {progress: initialProgress(row.challenge.conditions, true), completedAt: null} : {})})
                .where(eq(userChallengesTable.id, id)).returning())[0]!;
        });
    }

    async getJoinedAssignment(userId: string, id: string) {
        const [row] = await db.select({assignment: userChallengesTable, challenge: challengesTable}).from(userChallengesTable)
            .innerJoin(challengesTable, eq(challengesTable.id, userChallengesTable.challengeId))
            .where(and(eq(userChallengesTable.userId, userId), eq(userChallengesTable.id, id)));
        if (!row) throw new QuestRequestError("Challenge not found", 404);
        return {...row.assignment, challenge: row.challenge};
    }

    async registerGenerationRequest(userId: string, requestId: string = crypto.randomUUID()) {
        const request = generationRequestSchema.parse({version: 1, requestId, userId});
        const inserted = await db.insert(generationRequestsTable).values({requestId, userId})
            .onConflictDoNothing().returning({id: generationRequestsTable.requestId});
        if (!inserted.length) {
            const [existing] = await db.select({id: generationRequestsTable.requestId}).from(generationRequestsTable)
                .where(and(eq(generationRequestsTable.requestId, requestId), eq(generationRequestsTable.userId, userId)));
            if (!existing) throw new QuestRequestError("Generation request belongs to another account", 409);
        }
        return request;
    }

    async reserveGenerationJob(userId: string) {
        return db.transaction(async tx => {
            // Use the same account lock as proposal creation and transitions.
            const [owner] = await tx.select({id: userTable.id}).from(userTable).where(eq(userTable.id, userId)).for("update");
            if (!owner) throw new QuestRequestError("Account not found", 404);
            const blocked = await tx.execute(sql`
                ${blockingProposals(userId)}
                UNION ALL
                SELECT 1 FROM quest_generation_requests
                WHERE user_id = ${userId} AND requested_at > now() -
                    CASE WHEN fulfilled THEN interval '24 hours' ELSE interval '15 minutes' END
                LIMIT 1`);
            if (blocked.rows.length) return null;

            const requestId = crypto.randomUUID();
            await tx.insert(generationRequestsTable).values({requestId, userId, requestedAt: sql`now()`});
            const job = await this.getGenerationJob(userId, requestId, tx);
            if (!job) {
                await tx.delete(generationRequestsTable).where(eq(generationRequestsTable.requestId, requestId));
            }
            return job;
        });
    }

    async getGenerationJob(userId: string, requestId: string, database: Pick<typeof db, "execute"> = db) {
        // Progress includes suppressed activity. Withhold that entire count so a
        // partial total cannot produce an already-completed challenge.
        const start = challengeWeekStart().toISOString();
        const result = await database.execute(sql`
            SELECT u.wellness_goal AS "wellnessGoal",
                CASE WHEN lower(s.language) LIKE 'en%' THEN 'en' ELSE 'fr' END AS language,
                (SELECT CASE WHEN NOT coalesce(bool_or(context_suppressed), false) THEN count(*)::int END
                 FROM journal_entries WHERE user_id = u.id AND deleted_at IS NULL
                    AND created_at >= ${start}::timestamp) AS journal_count,
                (SELECT CASE WHEN NOT coalesce(bool_or(context_suppressed), false) THEN count(*)::int END
                 FROM mood_logs WHERE user_id = u.id AND created_at >= ${start}::timestamp) AS mood_count
            FROM quest_generation_requests r
            JOIN users u ON u.id = r.user_id
            LEFT JOIN user_settings s ON s.user_id = u.id
            WHERE r.request_id = ${requestId} AND r.user_id = ${userId} AND NOT r.fulfilled
                AND (r.requested_at IS NULL OR (r.requested_at > now() - interval '15 minutes'
                    AND NOT EXISTS (${blockingProposals(userId)})))
                AND coalesce(s.privacy_mode, 'STANDARD') = 'STANDARD'`);
        const row = result.rows[0];
        if (!row) return null;
        const job = generationJobSchema.safeParse({
            version: 1, userId, requestId,
            context: {
                wellnessGoal: row.wellnessGoal, language: row.language,
                week: {journal_count: row.journal_count, mood_count: row.mood_count},
            },
        });
        return job.success ? job.data : null;
    }

    async createProposal(userId: string, input: Proposal): Promise<CreatedProposal>;
    async createProposal(userId: string, input: Proposal, requestId: string): Promise<CreatedProposal | null>;
    async createProposal(userId: string, input: Proposal, requestId?: string) {
        return db.transaction(async tx => {
            const [owner] = await tx.select({id: userTable.id}).from(userTable).where(eq(userTable.id, userId)).for("update");
            if (!owner) throw new QuestRequestError("Account not found", 404);
            if (requestId !== undefined) {
                const binding = and(eq(generationRequestsTable.requestId, requestId), eq(generationRequestsTable.userId, userId));
                const [request] = await tx.select().from(generationRequestsTable).where(binding);
                if (!request) throw new QuestRequestError("Unknown generation request for account", 404);
                if (request.fulfilled) return null;
                if (request.requestedAt) {
                    const job = await this.getGenerationJob(userId, requestId, tx);
                    // The owner may have changed privacy settings or logged the
                    // remaining activity while inference was running.
                    const [condition] = input.conditions;
                    if (!job || !condition || input.conditions.length !== 1 || condition.period !== "week"
                        || (condition.type !== "mood_count" && condition.type !== "journal_count")) {
                        throw new QuestRequestError("Generation request is no longer eligible", 409);
                    }
                    const count = job.context.week[condition.type];
                    if (count === null || condition.target !== count + 1) {
                        throw new QuestRequestError("Generation progress has changed", 409);
                    }
                }
                await tx.update(generationRequestsTable).set({fulfilled: true}).where(binding);
            }
            const [template] = await tx.insert(challengesTable).values({...input, source: "AI", constraints: input.constraints ?? null}).returning();
            const [assignment] = await tx.insert(userChallengesTable).values({userId, challengeId: template!.id, status: "PENDING", progress: {}}).returning();
            return {template: template!, userChallenge: assignment!};
        });
    }

    /** Persists updated progress on an active challenge without transitioning its status. */
    async saveProgress(assignment: UserChallenge, progress: ChallengeProgress): Promise<boolean> {
        return db.transaction(async tx => {
            const [owner] = await tx.select({id: userTable.id}).from(userTable).where(eq(userTable.id, assignment.userId)).for("update");
            if (!owner) return false;
            const [current] = await tx.select().from(userChallengesTable).where(and(
                eq(userChallengesTable.id, assignment.id), eq(userChallengesTable.userId, assignment.userId))).for("update");
            if (!current || current.status !== "ACTIVE" || JSON.stringify(current.progress ?? {}) !== JSON.stringify(assignment.progress ?? {})) return false;
            await tx.update(userChallengesTable).set({progress}).where(eq(userChallengesTable.id, assignment.id));
            return true;
        });
    }

    /** Terminal state, points and the completion notification commit together. */
    async completeAssignment(
        userId: string,
        id: string,
        progress: ChallengeProgress,
    ): Promise<{ assignment: UserChallenge; challenge: Challenge; granted: boolean }> {
        return db.transaction(async tx => {
            const [owner] = await tx.select({id: userTable.id}).from(userTable).where(eq(userTable.id, userId)).for("update");
            if (!owner) throw new QuestRequestError("Account not found", 404);
            const [current] = await tx.select().from(userChallengesTable).where(and(
                eq(userChallengesTable.id, id), eq(userChallengesTable.userId, userId))).for("update");
            if (!current) throw new QuestRequestError("Challenge not found", 404);
            const [challenge] = await tx.select().from(challengesTable).where(eq(challengesTable.id, current.challengeId));
            if (!challenge) throw new QuestRequestError("Challenge not found", 404);
            if (current.status === "COMPLETED") return {assignment: current, challenge, granted: false};
            if (current.status !== "ACTIVE") throw new QuestRequestError("Challenge is not active", 409);
            const parsed = conditionsSchema.safeParse(challenge.conditions);
            if (!parsed.success) throw new QuestRequestError("Invalid challenge conditions", 422);
            if (!conditionsMet(progress, parsed.data.length, challenge.aggregator)) {
                throw new QuestRequestError("Challenge conditions are not met yet", 409);
            }
            const now = new Date();
            const [updated] = await tx.update(userChallengesTable)
                .set({progress, status: "COMPLETED", completedAt: now, rewardGrantedAt: now})
                .where(eq(userChallengesTable.id, id))
                .returning();
            const inserted = await tx.insert(pointsLedgerTable).values({
                userId,
                userChallengeId: id,
                points: challenge.rewardPoints,
                reason: "challenge_completion",
                metadata: {challengeId: challenge.id, challengeTitle: challenge.title},
            }).onConflictDoNothing().returning({id: pointsLedgerTable.id});
            if (inserted.length > 0) {
                await tx.insert(notificationsTable).values({
                    userId,
                    type: "challenge_completed",
                    title: "Défi complété",
                    body: `Bravo ! Tu as complété "${challenge.title}" et gagné ${challenge.rewardPoints} points.`,
                    metadata: JSON.stringify({challengeId: challenge.id, userChallengeId: id, rewardPoints: challenge.rewardPoints}),
                });
            }
            return {assignment: updated!, challenge, granted: inserted.length > 0};
        });
    }
    
    // Challenge Templates
    async createChallengeTemplate(data: NewChallenge): Promise<Challenge> {
        const [challenge] = await db.insert(challengesTable).values(data).returning();
        if (!challenge) throw new Error("Failed to create challenge template");
        return challenge;
    }

    async getChallengeTemplateById(id: string): Promise<Challenge | null> {
        const [challenge] = await db.select().from(challengesTable).where(eq(challengesTable.id, id));
        return challenge || null;
    }

    // User Challenges
    async assignChallengeToUser(data: NewUserChallenge): Promise<UserChallenge> {
        const [userChallenge] = await db.insert(userChallengesTable).values(data).returning();
        if (!userChallenge) throw new Error("Failed to assign challenge to user");
        return userChallenge;
    }

    async getUserChallengeByIdForUser(id: string, userId: string): Promise<UserChallenge | null> {
        const [userChallenge] = await db
            .select()
            .from(userChallengesTable)
            .where(and(
                eq(userChallengesTable.id, id),
                eq(userChallengesTable.userId, userId),
            ))
            .limit(1);
        return userChallenge || null;
    }

    async getUserChallengeAssignment(userId: string, challengeId: string): Promise<UserChallenge | null> {
        const [assignment] = await db
            .select()
            .from(userChallengesTable)
            .where(and(
                eq(userChallengesTable.userId, userId),
                eq(userChallengesTable.challengeId, challengeId),
            ))
            .limit(1);
        return assignment || null;
    }

    async getUserChallenges(userId: string, status?: string): Promise<(UserChallenge & { challenge: Challenge })[]> {
        // Simple join to get challenge details
        const query = db.select({
            userChallenge: userChallengesTable,
            challenge: challengesTable
        })
        .from(userChallengesTable)
        .innerJoin(challengesTable, eq(userChallengesTable.challengeId, challengesTable.id))
        .where(
            and(
                eq(userChallengesTable.userId, userId),
                status ? eq(userChallengesTable.status, status) : undefined
            )
        );

        const results = await query;
        return results.map(r => ({ ...r.userChallenge, challenge: r.challenge }));
    }

    async updateUserChallengeStatus(id: string, status: string, progress?: any): Promise<UserChallenge> {
        const updateData: Partial<UserChallenge> = { status };
        if (progress) updateData.progress = progress;
        if (status === 'COMPLETED') updateData.completedAt = new Date();
        if (status === 'ACTIVE') {
            updateData.completedAt = null;
            updateData.rewardGrantedAt = null;
        }

        const [updated] = await db.update(userChallengesTable)
            .set(updateData)
            .where(eq(userChallengesTable.id, id))
            .returning();

        if (!updated) throw new Error("Failed to update user challenge");
        return updated;
    }

    async updateUserChallengeStatusForUser(id: string, userId: string, status: string, progress?: any): Promise<UserChallenge> {
        const updateData: Partial<UserChallenge> = { status };
        if (progress) updateData.progress = progress;
        if (status === 'COMPLETED') updateData.completedAt = new Date();
        if (status === 'ACTIVE') {
            updateData.completedAt = null;
            updateData.rewardGrantedAt = null;
        }

        const [updated] = await db
            .update(userChallengesTable)
            .set(updateData)
            .where(and(
                eq(userChallengesTable.id, id),
                eq(userChallengesTable.userId, userId),
            ))
            .returning();

        if (!updated) throw new Error("Failed to update user challenge");
        return updated;
    }

    async markRewardGranted(userChallengeId: string): Promise<void> {
        await db
            .update(userChallengesTable)
            .set({ rewardGrantedAt: new Date() })
            .where(eq(userChallengesTable.id, userChallengeId));
    }

    /**
     * Retourne les défis SYSTEM que l'utilisateur n'a pas encore commencé ou rejeté.
     * Exclut les défis déjà en ACTIVE, COMPLETED, ou REJECTED pour cet utilisateur.
     */
    async getAvailableChallenges(userId: string): Promise<Challenge[]> {
        // Récupérer les challenge_id déjà assignés à l'utilisateur (hors PENDING — les PENDING sont des propositions IA)
        const existing = await db
            .select({ challengeId: userChallengesTable.challengeId })
            .from(userChallengesTable)
            .where(and(
                eq(userChallengesTable.userId, userId),
                // Exclure seulement ACTIVE et COMPLETED (l'utilisateur peut réessayer les REJECTED)
                sql`${userChallengesTable.status} IN ('ACTIVE', 'COMPLETED')`,
            ));

        const excludedIds = existing.map(e => e.challengeId);

        const query = db
            .select()
            .from(challengesTable)
            .where(
                excludedIds.length > 0
                    ? and(
                        eq(challengesTable.source, 'SYSTEM'),
                        notInArray(challengesTable.id, excludedIds),
                    )
                    : eq(challengesTable.source, 'SYSTEM'),
            );

        return query;
    }

    async getSystemChallengeCount(): Promise<number> {
        const [result] = await db
            .select({ count: sql<number>`count(*)` })
            .from(challengesTable)
            .where(eq(challengesTable.source, 'SYSTEM'));
        return Number(result?.count ?? 0);
    }
}

export default QuestRepository;
