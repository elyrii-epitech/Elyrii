import { afterAll, beforeAll, beforeEach, describe, expect, spyOn, test } from 'bun:test';
import { and, eq, inArray, sql } from 'drizzle-orm';
import { db } from '../../config/db.config';
import { oauthAccountsTable, userTable } from '../../config/db/schema';
import { JwtUtils } from '../../utils/jwt.utils';
import { appleFixture, clientId } from './apple-oauth.test-fixture';
import AuthRoutes from './auth.routes';

const connected = Bun.env.AUTH_BACKEND_INTEGRATION === '1' ? describe : describe.skip;
connected('Apple signup, login and linking against PostgreSQL', () => {
    const fixturePromise = appleFixture();
    const prefix = crypto.randomUUID();
    const newEmail = `New-${prefix}@example.test`;
    const localEmail = `Local-${prefix}@example.test`;
    const localPassword = 'LocalSecret123';
    const created = new Set<string>();
    const previousClientId = Bun.env.APPLE_CLIENT_ID;
    let app: AuthRoutes['Router'];
    let localUserId: string;
    let appleUserId: string;
    const send = (path: string, body: unknown, token?: string) => app.request(path, {
        method: 'POST', headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) }, body: JSON.stringify(body),
    });
    /** What a caller gets: a refusal code, or the account its session opens. */
    const outcome = async (response: Response) => {
        const { code, token } = await response.json() as { code?: string; token?: string };
        const userId = token && (await JwtUtils.verifyAccessToken(token))?.userId;
        expect(response.headers.has('set-cookie')).toBe(!!token);
        return userId ? { status: response.status, userId } : { status: response.status, code };
    };
    const usersWith = (email: string) => db.select().from(userTable).where(sql`lower(${userTable.email}) = ${email.toLowerCase()}`);
    const identities = (sub: string) => db.select().from(oauthAccountsTable)
        .where(and(eq(oauthAccountsTable.provider, 'apple'), eq(oauthAccountsTable.providerUserId, sub)));
    const addUser = async (email: string, emailVerified = false) => {
        const [user] = await db.insert(userTable).values({
            email, password: await Bun.password.hash(localPassword), firstName: 'Existing', lastName: 'User', age: 18, emailVerified,
        }).returning();
        created.add(user!.id);
        return user!.id;
    };
    const passwordSession = async (email: string) =>
        (await (await send('/login', { email, password: localPassword })).json() as { token: string }).token;
    beforeAll(async () => {
        if (Bun.env.DB_HOST !== '127.0.0.1' || Bun.env.DB_NAME !== 'elyrii_auth_test' || Bun.env.NODE_ENV !== 'test') throw new Error('Disposable database required');
        const { jwk } = await fixturePromise;
        // Only Apple's key delivery is faked: the routes and their default configuration are the real ones.
        spyOn(globalThis, 'fetch').mockImplementation((async (input: string | URL | Request) => {
            if (String(input) !== 'https://appleid.apple.com/auth/keys') throw new Error('Unexpected outbound request');
            return Response.json({ keys: [jwk] });
        }) as typeof fetch);
        localUserId = await addUser(localEmail);
    });
    beforeEach(() => {
        Bun.env.APPLE_CLIENT_ID = clientId;
        app = new AuthRoutes().Router;
    });
    afterAll(async () => {
        spyOn(globalThis, 'fetch').mockRestore();
        if (previousClientId === undefined) delete Bun.env.APPLE_CLIENT_ID;
        else Bun.env.APPLE_CLIENT_ID = previousClientId;
        if (created.size) await db.delete(userTable).where(inArray(userTable.id, [...created]));
    });
    test('an address in the request body never opens or links an existing account', async () => {
        const fixture = await fixturePromise;
        const cases = [
            { configured: false, claims: { aud: 'another.app', email: undefined, email_verified: undefined }, expected: { status: 503, code: 'APPLE_NOT_CONFIGURED' } },
            { configured: true, claims: { aud: 'another.app', email: undefined, email_verified: undefined }, expected: { status: 401, code: 'APPLE_INVALID_TOKEN' } },
            { configured: true, claims: { email: undefined, email_verified: undefined }, expected: { status: 403, code: 'APPLE_EMAIL_SIGNUP_REQUIRED' } },
        ];
        const outcomes = [];
        for (const [index, { configured, claims }] of cases.entries()) {
            if (configured) Bun.env.APPLE_CLIENT_ID = clientId;
            else delete Bun.env.APPLE_CLIENT_ID;
            const sub = `${prefix}-body-${index}`;
            outcomes.push(await outcome(await send('/oauth/apple', { idToken: await fixture.sign({ sub, ...claims }), email: localEmail, providerUserId: sub })));
        }
        const linked = await db.select().from(oauthAccountsTable).where(eq(oauthAccountsTable.userId, localUserId));
        expect({ outcomes, linked }).toEqual({ outcomes: cases.map(({ expected }) => expected), linked: [] });
    });
    test('new signup is race-safe, trusts only the signed address and issues rotating sessions', async () => {
        const fixture = await fixturePromise;
        const sub = `${prefix}-new`;
        const body = { idToken: await fixture.sign({ sub, email: newEmail }), firstName: ' Camille ', lastName: 'Martin' };
        const responses = await Promise.all([
            send('/oauth/apple', { ...body, email: localEmail, providerUserId: 'forged', provider: 'google' }),
            send('/oauth/apple', body),
        ]);
        expect(responses.map(r => r.status)).toEqual([200, 200]);
        expect(responses.every(r => r.headers.get('Cache-Control') === 'no-store')).toBe(true);
        const sessions = await Promise.all(responses.map(r => r.json())) as { token: string; refreshToken: string }[];
        const payloads = await Promise.all(sessions.map(s => JwtUtils.verifyAccessToken(s.token)));
        appleUserId = payloads[0]!.userId; created.add(appleUserId);
        expect(payloads[1]!.userId).toBe(appleUserId);
        expect(appleUserId).not.toBe(localUserId);
        const users = await usersWith(newEmail);
        expect(users).toHaveLength(1);
        expect(users[0]).toMatchObject({ id: appleUserId, email: newEmail.toLowerCase(), firstName: 'Camille', lastName: 'Martin', emailVerified: true });
        expect(users[0]!.password).toStartWith('$argon2id$');
        expect(await identities(sub)).toMatchObject([{ userId: appleUserId, email: newEmail.toLowerCase() }]);
        expect(await identities('forged')).toHaveLength(0);
        const refreshed = await send('/refresh', { refreshToken: sessions[0]!.refreshToken });
        expect(refreshed.status).toBe(200);
        expect((await send('/refresh', { refreshToken: sessions[0]!.refreshToken })).status).toBe(401);
    });
    test('a linked identity signs in by subject, whatever the address in its token', async () => {
        const fixture = await fixturePromise;
        for (const claims of [
            { email: undefined, email_verified: undefined }, { email: '' }, { email: 'changed@example.test' },
            { email: localEmail }, { email: localEmail, email_verified: false },
        ]) {
            const response = await send('/oauth/apple', { idToken: await fixture.sign({ sub: `${prefix}-new`, ...claims }), firstName: 'Renamed' });
            expect(await outcome(response)).toEqual({ status: 200, userId: appleUserId });
        }
        expect(await usersWith(newEmail)).toMatchObject([{ id: appleUserId, firstName: 'Camille' }]);
        // The subject is enough even while the Elyrii address still waits for its confirmation.
        const waiting = await addUser(`waiting-${prefix}@example.test`);
        await db.insert(oauthAccountsTable).values({ userId: waiting, provider: 'apple', providerUserId: `${prefix}-waiting` });
        const idToken = await fixture.sign({ sub: `${prefix}-waiting`, email: undefined, email_verified: undefined });
        expect(await outcome(await send('/oauth/apple', { idToken }))).toEqual({ status: 200, userId: waiting });
    });
    test('a first sign-in without a verified address creates nothing', async () => {
        const fixture = await fixturePromise;
        const sub = `${prefix}-unverified`;
        const email = `unverified-${prefix}@example.test`;
        // The same subject at another provider is another identity.
        await db.insert(oauthAccountsTable).values({ userId: localUserId, provider: 'google', providerUserId: sub });
        for (const claims of [
            { email: undefined }, { email: '' }, { email: 'bad email' },
            { email, email_verified: undefined }, { email, email_verified: false }, { email, email_verified: 'false' },
        ]) {
            const response = await send('/oauth/apple', { idToken: await fixture.sign({ sub, ...claims }), email });
            expect(await outcome(response)).toEqual({ status: 403, code: 'APPLE_EMAIL_SIGNUP_REQUIRED' });
        }
        expect(await usersWith(email)).toHaveLength(0);
        expect(await identities(sub)).toHaveLength(0);
        await db.delete(oauthAccountsTable).where(eq(oauthAccountsTable.providerUserId, sub));
    });
    test('an existing account needs its own session before Apple is linked', async () => {
        const fixture = await fixturePromise;
        const sub = `${prefix}-local`;
        const idToken = await fixture.sign({ sub, email: localEmail.toLowerCase() });
        expect(await outcome(await send('/oauth/apple', { idToken }))).toEqual({ status: 409, code: 'APPLE_ACCOUNT_LINK_REQUIRED' });
        expect((await send('/oauth/apple/link', { idToken })).status).toBe(401);
        const token = await passwordSession(localEmail);
        for (const claims of [{ email: 'other@example.test' }, { email: undefined }]) {
            const mismatch = await send('/oauth/apple/link', { idToken: await fixture.sign({ sub, ...claims }), email: localEmail }, token);
            expect(await outcome(mismatch)).toEqual({ status: 409, code: 'APPLE_EMAIL_MISMATCH' });
        }
        expect(await identities(sub)).toHaveLength(0);
        for (const path of ['/oauth/apple/link', '/oauth/apple/link', '/oauth/apple']) {
            expect(await outcome(await send(path, { idToken }, token))).toEqual({ status: 200, userId: localUserId });
        }
        expect(await identities(sub)).toMatchObject([{ userId: localUserId }]);
        const [user] = await usersWith(localEmail);
        expect(user).toMatchObject({ email: localEmail, firstName: 'Existing', emailVerified: true });
        expect(await Bun.password.verify(localPassword, user!.password)).toBe(true);
    });
    test('an Apple identity already owned by another user cannot be relinked', async () => {
        const fixture = await fixturePromise;
        const idToken = await fixture.sign({ sub: `${prefix}-new`, email: localEmail });
        const conflict = await send('/oauth/apple/link', { idToken }, await passwordSession(localEmail));
        expect(await outcome(conflict)).toEqual({ status: 409, code: 'APPLE_ALREADY_LINKED' });
        expect(await identities(`${prefix}-new`)).toMatchObject([{ userId: appleUserId }]);
    });
    test('an address Apple does not vouch for must be confirmed with Elyrii before linking', async () => {
        const fixture = await fixturePromise;
        const sub = `${prefix}-managed`;
        const email = `managed-${prefix}@example.test`;
        const userId = await addUser(email);
        const idToken = await fixture.sign({ sub, email, email_verified: 'false' });
        expect(await outcome(await send('/oauth/apple', { idToken }))).toEqual({ status: 409, code: 'APPLE_ACCOUNT_LINK_REQUIRED' });
        const token = await passwordSession(email);
        expect(await outcome(await send('/oauth/apple/link', { idToken }, token))).toEqual({ status: 403, code: 'APPLE_EMAIL_VERIFICATION_REQUIRED' });
        expect(await identities(sub)).toHaveLength(0);
        await db.update(userTable).set({ emailVerified: true }).where(eq(userTable.id, userId));
        expect(await outcome(await send('/oauth/apple/link', { idToken }, token))).toEqual({ status: 200, userId });
        expect(await outcome(await send('/oauth/apple', { idToken }))).toEqual({ status: 200, userId });
    });
});
