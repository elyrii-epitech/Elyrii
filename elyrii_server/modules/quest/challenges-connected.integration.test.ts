import {afterAll, beforeAll, describe, expect, test} from "bun:test";
import {and, eq, inArray, sql} from "drizzle-orm";
import {db} from "../../config/db.config";
import {challengesTable, generationRequestsTable, userChallengesTable} from "../../config/db/quest.table";
import {pointsLedgerTable} from "../../config/db/reward.table";
import {notificationsTable} from "../../config/db/notification.table";
import {moodLogsTable, userTable} from "../../config/db/user.table";
import {journalEntriesTable} from "../../config/db/journal.table";
import AuthRepository from "../../repository/auth.repository";
import UserRepository from "../../repository/user.repository";
import QuestRepository from "../../repository/quest.repository";
import {handleProposalMessage} from "./consumer.service";
const connected = Bun.env.CHALLENGES_INTEGRATION === "1" ? describe : describe.skip;
connected("new frontend challenges against disposable PostgreSQL and HTTP", () => {
    const base = Bun.env.MOBILE_TEST_API_URL!;
    const accounts: Array<{id: string; token: string}> = [], templates: string[] = [];
    let moodTemplate: string, moodAssignment: string;
    async function request(path: string, owner = 0, body?: unknown, method = body === undefined ? "GET" : "POST") {
        return fetch(base + path, {method, headers: {
            Authorization: `Bearer ${accounts[owner]!.token}`,
            ...(body !== undefined ? {"Content-Type": "application/json"} : {}),
        }, ...(body !== undefined ? {body: JSON.stringify(body)} : {})});
    }
    async function json(path: string, owner = 0, body?: unknown, method?: string): Promise<any> {
        const response = await request(path, owner, body, method), value = await response.json();
        expect(response.ok, `${path}: ${response.status} ${JSON.stringify(value)}`).toBe(true);
        return value;
    }
    async function template(type: string, target: number, points = 77) {
        const row = await new QuestRepository().createChallengeTemplate({title: "Fixture " + crypto.randomUUID(),
            source: "SYSTEM", conditions: [{type, target, period: "all_time"}], aggregator: "ALL", rewardPoints: points});
        templates.push(row.id); return row.id;
    }
    async function ledger(id: string) {
        return db.select().from(pointsLedgerTable).where(eq(pointsLedgerTable.userChallengeId, id));
    }
    beforeAll(async () => {
        if (new URL(base).hostname !== "127.0.0.1" || Bun.env.DB_NAME !== "elyrii_frontend_test" || Bun.env.NODE_ENV !== "test") throw new Error("Local disposable fixture required");
        const accountCount = Bun.env.QUEST_INTEGRATION === "1" ? 3 : 2;
        for (let i = 0; i < accountCount; i++) {
            const email = `challenge-${crypto.randomUUID()}@example.test`, password = "ChallengeSecret123";
            const user = await new AuthRepository().createUser({email, password, firstName: "Challenge", lastName: "Fixture", age: 25, emailVerified: true});
            const session = await fetch(base + "/auth/login", {method: "POST", headers: {"Content-Type": "application/json"},
                body: JSON.stringify({email, password})}).then(r => r.json()) as any;
            accounts.push({id: user!.id, token: session.token});
        }
    });
    afterAll(async () => {
        for (const account of accounts) await new UserRepository().deleteUserAccount(account.id);
        if (templates.length) await db.delete(challengesTable).where(inArray(challengesTable.id, templates));
    });
    test("catalogue and pages match the new frontend and require authentication", async () => {
        expect((await fetch(base + "/challenge/proposals/generate", {method: "POST"})).status).toBe(401);
        expect((await fetch(base + "/challenge/active")).status).toBe(401);
        const available = await json("/challenge/available?pageSize=100");
        expect(available.items.length).toBeGreaterThanOrEqual(12);
        expect(available.items.every((row: any) => row.source === "SYSTEM" && Array.isArray(row.conditions))).toBe(true);
        expect(Array.isArray(await json("/challenge/available"))).toBe(true);
        for (const query of ["pageSize=101", "pageSize=0", "pageSize=10&cursorId=" + crypto.randomUUID(), "pageSize=10&cursorId=invalid&cursorDate=invalid"]) {
            expect((await request("/challenge/completed?" + query)).status).toBe(400);
        }
    });
    test.if(Bun.env.QUEST_INTEGRATION === "1")("concurrent opens dispatch once, recover after an outage and respect rejection", async () => {
        const userId = accounts[2]!.id;
        const generate = () => json("/challenge/proposals/generate", 2, {userId: accounts[0]!.id});
        const requests = () => db.select().from(generationRequestsTable).where(eq(generationRequestsTable.userId, userId));
        expect(await generate()).toEqual({status: "skipped"});
        await json("/user/me", 2, {wellnessGoal: "Unavailable fixture"}, "PUT");
        expect(await json("/challenge/proposals", 2)).toBeEmpty();
        expect(await requests()).toBeEmpty();
        const attempts = await Promise.all(Array.from({length: 5}, generate));
        expect(attempts.filter(item => item.status === "queued")).toHaveLength(1);
        expect(await requests()).toHaveLength(1);
        expect(await generate()).toEqual({status: "skipped"});
        expect((await json("/challenge/available", 2)).length).toBeGreaterThan(0);
        expect(await json("/challenge/proposals", 2)).toBeEmpty();

        const [expired] = await requests();
        await db.update(generationRequestsTable).set({requestedAt: sql`now() - interval '16 minutes'`})
            .where(eq(generationRequestsTable.requestId, expired!.requestId));
        await json("/user/me", 2, {wellnessGoal: "Écrire dans mon journal"}, "PUT");
        const next = await generate();
        expect(next.status).toBe("queued");
        expect(next.requestId).not.toBe(expired!.requestId);
        const replay = (requestId: string) => handleProposalMessage({
            key: Buffer.from(requestId), value: Buffer.from(JSON.stringify({
                userId, version: 1, requestId,
                proposal: {title: "Replay", conditions: [{type: "journal_count", target: 1, period: "week"}]},
            })),
        });
        expect(await replay(expired!.requestId)).toBe("invalid");
        for (let i = 0; i < 100; i++) {
            if ((await json("/challenge/proposals", 2)).length) break;
            await Bun.sleep(100);
        }
        expect(await replay(next.requestId)).toBe("duplicate");
        const pending = await json("/challenge/proposals", 2);
        expect(pending).toHaveLength(1);
        expect(pending[0].challenge.conditions).toEqual([{type: "journal_count", target: 1, period: "week"}]);
        expect(await json("/challenge/proposals", 0)).toBeEmpty();
        await db.update(generationRequestsTable).set({requestedAt: sql`now() - interval '25 hours'`})
            .where(eq(generationRequestsTable.requestId, next.requestId));
        expect(await generate()).toEqual({status: "skipped"});
        await json("/challenge/proposals/" + pending[0].id + "/reject", 2, {});
        expect(await json("/challenge/proposals", 2)).toBeEmpty();
        expect(await generate()).toEqual({status: "skipped"});
        expect(await requests()).toHaveLength(2);
        await db.update(userChallengesTable).set({updatedAt: sql`now() - interval '25 hours'`})
            .where(eq(userChallengesTable.id, pending[0].id));
        const job = await new QuestRepository().reserveGenerationJob(userId);
        expect(job).not.toBeNull();
        await json("/journal", 2, {title: "Written while generating"});
        expect(await replay(job!.requestId)).toBe("invalid");
        expect(await json("/challenge/proposals", 2)).toBeEmpty();
    });

    test("concurrent starts and lost-ack retries create a single owned assignment", async () => {
        moodTemplate = await template("mood_count", 3);
        const attempts = await Promise.all(Array.from({length: 4}, () => request("/challenge/available/" + moodTemplate + "/start", 0, {})));
        expect(attempts.map(r => r.status).sort()).toEqual([200, 200, 200, 201]);
        const results = await Promise.all(attempts.map(r => r.json())) as any[];
        moodAssignment = results[0].userChallenge.id;
        expect(new Set(results.map(r => r.userChallenge.id)).size).toBe(1);
        expect(results[0].userChallenge.challenge.id).toBe(moodTemplate);
        expect(results[0].userChallenge.progress.condition_0.current).toBe(0);
        expect(await db.select().from(userChallengesTable).where(and(eq(userChallengesTable.userId, accounts[0]!.id), eq(userChallengesTable.challengeId, moodTemplate)))).toHaveLength(1);
    });
    test("real mood writes update progress, completion, one reward and one notification", async () => {
        await json("/user/mood", 0, {moodType: "happy"});
        await json("/user/mood", 0, {moodType: "neutral"});
        const active = (await json("/challenge/active")).find((row: any) => row.id === moodAssignment);
        expect(active.progress.condition_0).toMatchObject({current: 2, target: 3, completed: false});
        expect((await request("/challenge/active/" + moodAssignment + "/complete", 0, {})).status).toBe(409);
        await json("/user/mood", 0, {moodType: "sad"});
        const ready = (await json("/challenge/active")).find((row: any) => row.id === moodAssignment);
        expect(ready.progress.condition_0).toMatchObject({current: 3, target: 3, completed: true});
        expect((await json("/challenge/completed")).some((row: any) => row.id === moodAssignment)).toBe(false);
        expect(await ledger(moodAssignment)).toBeEmpty();
        const completions = await Promise.all(Array.from({length: 6}, () => request("/challenge/active/" + moodAssignment + "/complete", 0, {})));
        expect(completions.every(r => r.status === 200)).toBe(true);
        const completedPayloads = await Promise.all(completions.map(r => r.json())) as any[];
        expect(completedPayloads.every(row => row.status === "COMPLETED" && row.id === moodAssignment)).toBe(true);
        expect((await request("/challenge/active/" + moodAssignment + "/complete", 1, {})).status).toBe(404);
        const completed = (await json("/challenge/completed")).find((row: any) => row.id === moodAssignment);
        expect(completed).toMatchObject({status: "COMPLETED", challenge: {id: moodTemplate, rewardPoints: 77}});
        expect(completed.completedAt).toBeString();
        expect(await ledger(moodAssignment)).toHaveLength(1);
        expect((await ledger(moodAssignment))[0]!.points).toBe(77);
        const notifications = await db.select().from(notificationsTable).where(eq(notificationsTable.userId, accounts[0]!.id));
        expect(notifications.filter(row => JSON.parse(row.metadata ?? "{}").userChallengeId === moodAssignment)).toHaveLength(1);
        expect((await json("/challenge/available/" + moodTemplate + "/start", 0, {})).userChallenge.id).toBe(moodAssignment);
        expect(await ledger(moodAssignment)).toHaveLength(1);
        expect(await json("/challenge/completed", 1)).toBeEmpty();
    });
    test("journal saves count committed notes once and complete a journal challenge", async () => {
        const id = await template("journal_count", 2, 33);
        const started = await json("/challenge/available/" + id + "/start", 0, {});
        const clientRequestId = crypto.randomUUID();
        await Promise.all(Array.from({length: 3}, () => json("/journal", 0, {title: "Note fixture", content: "Une première note", clientRequestId})));
        const current = (await json("/challenge/active")).find((row: any) => row.challengeId === id);
        expect(current.progress.condition_0.current).toBe(1);
        await json("/journal", 0, {title: "Deuxième note", content: "Un autre moment"});
        const ready = (await json("/challenge/active")).find((row: any) => row.challengeId === id);
        expect(ready.progress.condition_0).toMatchObject({current: 2, target: 2, completed: true});
        expect((await json("/challenge/completed")).some((row: any) => row.challengeId === id)).toBe(false);
        expect(await ledger(started.userChallenge.id)).toBeEmpty();
        const completed = await json("/challenge/active/" + started.userChallenge.id + "/complete", 0, {});
        expect(completed.status).toBe("COMPLETED");
        expect((await json("/challenge/completed")).some((row: any) => row.id === started.userChallenge.id)).toBe(true);
        expect(await ledger(started.userChallenge.id)).toHaveLength(1);
    });
    test("starting a challenge after prior moods and journals starts at zero and counts only subsequent actions", async () => {
        const freshMoodId = await template("mood_count", 1, 21);
        const startedMood = await json("/challenge/available/" + freshMoodId + "/start", 0, {});
        expect(startedMood.userChallenge.progress.condition_0).toMatchObject({current: 0, target: 1, completed: false});
        expect((await request("/challenge/active/" + startedMood.userChallenge.id + "/complete", 0, {})).status).toBe(409);

        await json("/user/mood", 0, {moodType: "happy"});
        const readyMood = (await json("/challenge/active")).find((row: any) => row.id === startedMood.userChallenge.id);
        expect(readyMood.progress.condition_0).toMatchObject({current: 1, target: 1, completed: true});
        expect((await json("/challenge/active/" + startedMood.userChallenge.id + "/complete", 0, {})).status).toBe("COMPLETED");

        const freshJournalId = await template("journal_count", 1, 22);
        const startedJournal = await json("/challenge/available/" + freshJournalId + "/start", 0, {});
        expect(startedJournal.userChallenge.progress.condition_0).toMatchObject({current: 0, target: 1, completed: false});
        expect((await request("/challenge/active/" + startedJournal.userChallenge.id + "/complete", 0, {})).status).toBe(409);

        await json("/journal", 0, {title: "Note post-départ", content: "Action après le démarrage du défi"});
        const readyJournal = (await json("/challenge/active")).find((row: any) => row.id === startedJournal.userChallenge.id);
        expect(readyJournal.progress.condition_0).toMatchObject({current: 1, target: 1, completed: true});
        expect((await json("/challenge/active/" + startedJournal.userChallenge.id + "/complete", 0, {})).status).toBe("COMPLETED");
    });
    test("proposals retain template details, validate conditions and remain account scoped", async () => {
        const make = async () => {
            const result = await json("/challenge/proposals", 0, {title: "Une proposition privée", description: "Fixture uniquement",
                conditions: [{type: "mood_count", target: 20}], aggregator: "ALL"});
            templates.push(result.template.id); return result;
        };
        const first = await make(), second = await make();
        expect((await request("/challenge/available/" + first.template.id + "/start", 1, {})).status).toBe(404);
        for (const action of ["accept", "reject"]) {
            expect((await request("/challenge/proposals/" + first.userChallenge.id + "/" + action, 1, {})).status).toBe(404);
        }
        const accepted = await Promise.all(Array.from({length: 3}, () => json("/challenge/proposals/" + first.userChallenge.id + "/accept", 0, {})));
        expect(accepted.every(row => row.status === "ACTIVE" && row.challenge.title === "Une proposition privée")).toBe(true);
        expect(accepted[0].progress.condition_0).toMatchObject({current: 0, target: 20, completed: false});
        await json("/user/mood", 0, {moodType: "happy"});
        const afterMood = (await json("/challenge/active")).find((row: any) => row.id === first.userChallenge.id);
        expect(afterMood.progress.condition_0).toMatchObject({current: 1, target: 20, completed: false});
        for (let i = 0; i < 2; i++) expect((await json("/challenge/proposals/" + second.userChallenge.id + "/reject", 0, {})).status).toBe("REJECTED");
        expect((await request("/challenge/proposals/" + second.userChallenge.id + "/accept", 0, {})).status).toBe(409);
        expect((await json("/challenge/proposals")).some((row: any) => row.id === second.userChallenge.id)).toBe(false);
        for (const conditions of [[], [{type: "invented", target: 1}], [{type: "mood_count", target: 0}]]) {
            expect((await request("/challenge/proposals", 0, {title: "Invalid fixture", conditions})).status).toBe(400);
        }
    });
    async function generationFixture() {
        const request = await new QuestRepository().registerGenerationRequest(accounts[0]!.id);
        const proposal = {title: "Generated " + request.requestId, conditions: [{type: "journal_count", target: 3}]};
        const result = {...request, proposal};
        const deliver = (body: unknown = result) => handleProposalMessage({
            key: Buffer.from(request.requestId), value: Buffer.from(JSON.stringify(body)),
        });
        const findTemplates = () => db.select().from(challengesTable).where(eq(challengesTable.title, proposal.title));
        return {result, deliver, findTemplates};
    }

    test("concurrent generated results and later replays produce one private pending assignment", async () => {
        const {result, deliver, findTemplates} = await generationFixture();
        const outcomes = await Promise.all(Array.from({length: 6}, () => deliver()));
        expect(outcomes.filter(outcome => outcome === "created")).toHaveLength(1);
        expect(outcomes.filter(outcome => outcome === "duplicate")).toHaveLength(5);
        const rows = await findTemplates();
        expect(rows).toHaveLength(1);
        const id = rows[0]!.id;
        const [assignment] = (await json("/challenge/proposals")).filter((r: any) => r.challengeId === id);
        expect(assignment).toMatchObject({userId: result.userId, status: "PENDING", challenge: {
            ...result.proposal, source: "AI", aggregator: "ALL",
        }});
        expect((await json("/challenge/proposals", 1)).some((r: any) => r.challengeId === id)).toBe(false);
        expect((await json("/challenge/available", 1)).some((r: any) => r.id === id)).toBe(false);
        await json("/challenge/proposals/" + assignment.id + "/reject", 0, {});
        expect(await deliver()).toBe("duplicate");
        const assignments = await db.select().from(userChallengesTable).where(eq(userChallengesTable.challengeId, id));
        expect(assignments).toHaveLength(1);
        expect(assignments[0]!.status).toBe("REJECTED");
    });

    test("invalid results and account mismatches leave the registered request usable", async () => {
        const {result, deliver, findTemplates} = await generationFixture();
        const key = Buffer.from(result.requestId);
        expect(await handleProposalMessage({key, value: null})).toBe("invalid");
        expect(await handleProposalMessage({key, value: Buffer.from("{")})).toBe("invalid");
        const repository = new QuestRepository();
        await expect(repository.registerGenerationRequest(result.userId, result.requestId)).resolves.toMatchObject({requestId: result.requestId});
        await expect(repository.registerGenerationRequest(accounts[1]!.id, result.requestId)).rejects.toMatchObject({status: 409});
        for (const body of [
            {...result, version: 2},
            {...result, requestId: crypto.randomUUID()},
            {...result, userId: accounts[1]!.id},
            {...result, proposal: {...result.proposal, userId: accounts[1]!.id}},
            {...result, proposal: {...result.proposal, description: "invalid\u0000text"}},
            {...result, proposal: {...result.proposal, conditions: []}},
            {...result, proposal: {...result.proposal, conditions: [{type: "mood_count", target: 0}]}},
            {...result.proposal, userId: result.userId},
        ]) expect(await deliver(body)).toBe("invalid");
        expect(await findTemplates()).toBeEmpty();
        expect(await deliver()).toBe("created");
    });

    test("a permanent constraint violation rolls back both inserts without blocking Kafka", async () => {
        const {deliver, findTemplates} = await generationFixture();
        // Fail the second insert on the disposable database, after creating the template.
        await db.execute(sql`ALTER TABLE user_challenges ADD CONSTRAINT fixture_fail_pending
            CHECK (status <> 'PENDING') NOT VALID`);
        try {
            expect(await deliver()).toBe("failed");
            expect(await findTemplates()).toBeEmpty();
        } finally {
            await db.execute(sql`ALTER TABLE user_challenges DROP CONSTRAINT fixture_fail_pending`);
        }
        expect(await deliver()).toBe("created");
    });

    test("a serialization failure rolls back the template and request claim before Kafka retries", async () => {
        const {deliver, findTemplates} = await generationFixture();
        await db.execute(sql`CREATE FUNCTION fixture_retry_pending() RETURNS trigger LANGUAGE plpgsql AS $$
            BEGIN
                RAISE EXCEPTION 'fixture failure' USING ERRCODE = '40001';
            END;
        $$`);
        try {
            await db.execute(sql`CREATE TRIGGER fixture_retry BEFORE INSERT ON user_challenges
                FOR EACH ROW WHEN (NEW.status = 'PENDING') EXECUTE FUNCTION fixture_retry_pending()`);
            await expect(deliver()).rejects.toMatchObject({retriable: true});
            expect(await findTemplates()).toBeEmpty();
        } finally {
            await db.execute(sql`DROP TRIGGER IF EXISTS fixture_retry ON user_challenges`);
            await db.execute(sql`DROP FUNCTION fixture_retry_pending()`);
        }
        expect(await deliver()).toBe("created");
        expect(await deliver()).toBe("duplicate");
        const rows = await findTemplates();
        expect(rows).toHaveLength(1);
        expect(await db.select().from(userChallengesTable).where(eq(userChallengesTable.challengeId, rows[0]!.id))).toHaveLength(1);
    });

    test("all completed history is reachable across timestamp ties and milliseconds", async () => {
        const id = await template("mood_count", 1);
        await db.insert(userChallengesTable).values(Array.from({length: 125}, () => ({
            userId: accounts[0]!.id, challengeId: id, status: "COMPLETED", progress: {},
            createdAt: new Date("2026-01-10T12:00:00.123Z"), completedAt: new Date("2026-01-10T12:00:00.123Z"),
        })));
        await db.execute(sql`UPDATE user_challenges SET created_at = created_at + ((get_byte(decode(replace(id::text, '-', ''), 'hex'), 15) % 9) * interval '1 microsecond') WHERE challenge_id = ${id}`);
        const rows: any[] = [];
        let cursor: any;
        do {
            const query = new URLSearchParams({pageSize: "37"});
            if (cursor) {query.set("cursorDate", cursor.createdAt); query.set("cursorId", cursor.id);}
            const page = await json("/challenge/completed?" + query);
            expect(page.items.length).toBeLessThanOrEqual(37);
            rows.push(...page.items); cursor = page.nextCursor;
        } while (cursor);
        expect(rows.filter(row => row.challengeId === id)).toHaveLength(125);
        expect(new Set(rows.map(row => row.id)).size).toBe(rows.length);
        expect((await json("/challenge/completed?pageSize=100", 1)).items).toBeEmpty();
    });
    test("competing activity writes cannot regress completion or grant points twice", async () => {
        const id = await template("journal_count", 3);
        const started = await json("/challenge/available/" + id + "/start", 0, {});
        expect(started.userChallenge.progress.condition_0).toMatchObject({current: 0, target: 3, completed: false});
        await Promise.all(Array.from({length: 3}, (_, i) => json("/journal", 0, {title: "Concurrent " + i, content: "Fixture de concurrence"})));
        const ready = (await json("/challenge/active")).find((row: any) => row.challengeId === id);
        expect(ready.progress.condition_0).toMatchObject({current: 3, target: 3, completed: true});
        expect((await json("/challenge/completed")).some((row: any) => row.challengeId === id)).toBe(false);
        const completed = await json("/challenge/active/" + started.userChallenge.id + "/complete", 0, {});
        expect(completed.status).toBe("COMPLETED");
        await Promise.all(Array.from({length: 4}, () => json("/challenge/active")));
        expect((await json("/challenge/completed")).some((row: any) => row.id === completed.id)).toBe(true);
        expect(await ledger(started.userChallenge.id)).toHaveLength(1);
    });
    test("worker fixtures use owned weekly counts and still require one action on acceptance", async () => {
        const fixtures = await Bun.file(new URL("../../../elyrii_ai/test/fixtures/quest_generation_v1.json", import.meta.url)).json();
        const repository = new QuestRepository();
        const userId = accounts[1]!.id;
        const old = new Date(Date.now() - 8 * 86400000);
        await db.insert(journalEntriesTable).values([
            {userId, title: "Deleted", deletedAt: new Date()},
            {userId, title: "Old", createdAt: old},
        ]);
        await db.insert(moodLogsTable).values({userId, moodType: "happy", createdAt: old});
        for (const {context, proposal} of fixtures) {
            await db.update(userTable).set({wellnessGoal: context.wellnessGoal}).where(eq(userTable.id, userId));
            await new UserRepository().updateUserSettings(userId, {language: context.language});
            const request = await repository.registerGenerationRequest(userId);
            expect(await repository.getGenerationJob(accounts[0]!.id, request.requestId)).toBeNull();
            expect(await repository.getGenerationJob(userId, request.requestId)).toEqual({...request, context});
            expect(await handleProposalMessage({
                key: Buffer.from(request.requestId), value: Buffer.from(JSON.stringify({...request, proposal})),
            })).toBe("created");
            expect(await repository.getGenerationJob(userId, request.requestId)).toBeNull();
            const [pending] = await json("/challenge/proposals", 1);
            const active = await json("/challenge/proposals/" + pending.id + "/accept", 1, {});
            const condition = proposal.conditions[0];
            expect(active.status).toBe("ACTIVE");
            expect(active.progress.condition_0).toMatchObject({current: condition.target - 1, target: condition.target});
            if (condition.type === "journal_count") {
                await json("/journal", 1, {title: "Private title", content: "Private body"});
                for (let i = 0; i < 3; i++) await json("/user/mood", 1, {moodType: "neutral"});
            } else {
                await json("/user/mood", 1, {moodType: "happy"});
            }
            const ready = (await json("/challenge/active", 1)).find((row: any) => row.id === active.id);
            expect(ready.progress.condition_0).toMatchObject({current: condition.target, completed: true});
            expect(await ledger(active.id)).toBeEmpty();
            const claim = () => json("/challenge/active/" + active.id + "/complete", 1, {});
            const results = await Promise.all([claim(), claim()]);
            for (const result of results) expect(result).toMatchObject({id: active.id, status: "COMPLETED"});
            expect(await ledger(active.id)).toHaveLength(1);
            expect((await json("/challenge/completed", 1)).some((row: any) => row.id === active.id)).toBe(true);
        }
    });

    test("generation skips missing goals, strict privacy and suppressed activity sources", async () => {
        const repository = new QuestRepository();
        const userId = accounts[1]!.id;
        const {requestId} = await repository.registerGenerationRequest(userId);
        const job = () => repository.getGenerationJob(userId, requestId);
        await db.update(userTable).set({wellnessGoal: "   "}).where(eq(userTable.id, userId));
        expect(await job()).toBeNull();
        await db.update(userTable).set({wellnessGoal: "Prendre soin de moi"}).where(eq(userTable.id, userId));
        const settings = new UserRepository();
        await settings.updateUserSettings(userId, {privacyMode: "STRICT"});
        expect(await job()).toBeNull();
        await settings.updateUserSettings(userId, {privacyMode: "STANDARD"});
        await db.insert(moodLogsTable).values({userId, moodType: "sad", contextSuppressed: true});
        expect((await job())?.context.week.mood_count).toBeNull();
        await db.insert(journalEntriesTable).values({userId, title: "Excluded", contextSuppressed: true});
        expect(await job()).toBeNull();
    });

    test("journal word goals count the longest eligible entry, even after a shorter entry", async () => {
        const challengeId = await template("journal_min_words", 4);
        const {userChallenge} = await json("/challenge/available/" + challengeId + "/start", 1, {});
        const userId = accounts[1]!.id;
        await db.insert(journalEntriesTable).values([
            {userId, title: "Deleted", content: "a b c d e f", deletedAt: new Date()},
            {userId, title: "Older", content: "a b c d e", createdAt: new Date(Date.now() - 86400000)},
            {userId, title: "Blank", content: "   "},
        ]);
        const progress = async () => (await json("/challenge/active", 1))
            .find((row: any) => row.id === userChallenge.id).progress.condition_0;
        expect(await progress()).toMatchObject({current: 0, completed: false});
        // Simulate two committed writes before the next progress refresh.
        await db.insert(journalEntriesTable).values({userId, title: "Long", content: "  un\tdeux  trois\nquatre  "});
        await db.insert(journalEntriesTable).values({userId, title: "Short", content: "court"});
        expect(await progress()).toMatchObject({current: 4, completed: true});
    });

    test("rolling conditions share date bounds, filters and distinct calendar days", async () => {
        const userId = accounts[1]!.id;
        const yesterday = sql`current_date - 1`;
        for (const createdAt of [yesterday, sql`now()`, sql`now()`]) {
            await db.insert(moodLogsTable).values({userId, moodType: "verySad", createdAt});
            await db.insert(journalEntriesTable).values({userId, title: "Day", createdAt});
        }
        const filter = {moodTypes: ["verySad"]};
        const {userChallenge} = await json("/challenge/proposals", 1, {
            title: "Checking dates",
            conditions: [
                {type: "mood_count", target: 3, period: "day", filter},
                {type: "mood_variety", target: 2, period: "week", filter},
                {type: "journal_streak", target: 2, period: "day"},
                {type: "mood_streak", target: 2, period: "day", filter},
                {type: "mood_and_journal_same_day", target: 2, period: "week", filter},
            ],
        });
        const active = await json("/challenge/proposals/" + userChallenge.id + "/accept", 1, {});
        expect(active.progress).toMatchObject({
            condition_0: {current: 2, completed: false},
            condition_1: {current: 1, completed: false},
            condition_2: {current: 1, completed: false},
            condition_3: {current: 1, completed: false},
            condition_4: {current: 2, completed: true},
        });
    });

    test("account deletion removes private proposal templates and rewards while retaining shared and system challenges", async () => {
        const make = async () => {
            const result = await json("/challenge/proposals", 0, {title: "Private deletion fixture",
                conditions: [{type: "mood_count", target: 99}], aggregator: "ALL"});
            templates.push(result.template.id); return result.template.id as string;
        };
        const privateId = await make(), sharedId = await make();
        await new QuestRepository().assignChallengeToUser({userId: accounts[1]!.id, challengeId: sharedId, status: "PENDING"});
        await json("/user/account", 0, {password: "ChallengeSecret123"}, "DELETE");
        expect(await db.select().from(challengesTable).where(eq(challengesTable.id, privateId))).toBeEmpty();
        expect(await db.select().from(challengesTable).where(eq(challengesTable.id, sharedId))).toHaveLength(1);
        expect(await db.select().from(challengesTable).where(eq(challengesTable.id, moodTemplate))).toHaveLength(1);
        expect(await db.select().from(pointsLedgerTable).where(eq(pointsLedgerTable.userId, accounts[0]!.id))).toBeEmpty();
        expect(await db.select().from(notificationsTable).where(eq(notificationsTable.userId, accounts[0]!.id))).toBeEmpty();
    });
});
