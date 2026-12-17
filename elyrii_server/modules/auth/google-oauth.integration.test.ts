import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { Hono } from 'hono';
import { and, eq, inArray } from 'drizzle-orm';
import { db } from '../../config/db.config';
import { oauthAccountsTable, userTable } from '../../config/db/schema';
import { authMiddleware } from '../../middleware/auth.middleware';
import { JwtUtils, type TokenPayload } from '../../utils/jwt.utils';
import AuthController from './auth.controller';
import { GoogleIdTokenVerifier } from './google-oauth.service';
import { clientId, googleFixture } from './google-oauth.test-fixture';

const connected = Bun.env.AUTH_BACKEND_INTEGRATION === '1' ? describe : describe.skip;
connected('Google signup, login and linking against PostgreSQL', () => {
    const fixturePromise = googleFixture();
    const prefix = crypto.randomUUID();
    const newEmail = `${prefix}@gmail.com`;
    const localEmail = `Local-${prefix}@example.test`;
    const localPassword = 'LocalSecret123';
    const created = new Set<string>();
    const verificationMail = new Map<string, string>();
    let app: Hono<{Variables: {user: TokenPayload}}>;
    let localUserId: string;
    let googleUserId: string;
    let localToken: string;
    const send = (path: string, body: unknown, token?: string) => app.request(path, {
        method: 'POST', headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) }, body: JSON.stringify(body),
    });
    beforeAll(async () => {
        if (Bun.env.DB_HOST !== '127.0.0.1' || Bun.env.DB_NAME !== 'elyrii_auth_test' || Bun.env.NODE_ENV !== 'test') throw new Error('Disposable database required');
        const fixture = await fixturePromise;
        const controller = new AuthController({
            available: () => true,
            async send(email, token) { verificationMail.set(email, token); },
        }, new GoogleIdTokenVerifier({ GOOGLE_CLIENT_ID: clientId }, fixture.keys));
        app = new Hono<{Variables: {user: TokenPayload}}>();
        app.post('/google', ...controller.googleOAuth);
        app.post('/link', authMiddleware, ...controller.linkGoogleOAuth);
        app.post('/login', ...controller.login);
        app.post('/register', ...controller.register);
        app.post('/logout', ...controller.logout);
        app.post('/resend', ...controller.resendVerification);
        app.post('/verify', ...controller.verifyEmail);
        app.post('/refresh', ...controller.refreshTokenPost);
        app.get('/me', authMiddleware, c => c.json(c.get('user')));
        const [local] = await db.insert(userTable).values({
            email: localEmail, password: await Bun.password.hash(localPassword), firstName: 'Existing', lastName: 'User', age: 18,
        }).returning();
        localUserId = local!.id; created.add(localUserId);
        const proof = await send('/login', { email: localEmail.toLowerCase(), password: localPassword });
        expect(proof.status).toBe(200);
        localToken = (await proof.json() as { token: string }).token;
        expect((await JwtUtils.verifyAccessToken(localToken))?.email).toBe(localEmail);
    });
    afterAll(async () => {
        if (created.size) await db.delete(userTable).where(inArray(userTable.id, [...created]));
    });
    test('new signup is race-safe, persists one identity and issues usable rotating sessions', async () => {
        const fixture = await fixturePromise;
        const idToken = await fixture.sign({ sub: `${prefix}-new`, email: newEmail });
        const responses = await Promise.all([send('/google', { idToken, email: 'forged@example.test', providerUserId: 'forged', firstName: 'Untrusted' }), send('/google', { idToken })]);
        expect(responses.map(r => r.status)).toEqual([200, 200]);
        expect(responses.every(r => r.headers.get('Cache-Control') === 'no-store')).toBe(true);
        const sessions = await Promise.all(responses.map(r => r.json())) as { token: string; refreshToken: string }[];
        const payloads = await Promise.all(sessions.map(s => JwtUtils.verifyAccessToken(s.token)));
        googleUserId = payloads[0]!.userId; created.add(googleUserId);
        expect(payloads[1]!.userId).toBe(googleUserId);
        expect(payloads[0]!.email).toBe(newEmail);
        const users = await db.select().from(userTable).where(eq(userTable.email, newEmail));
        const identities = await db.select().from(oauthAccountsTable).where(and(eq(oauthAccountsTable.provider, 'google'), eq(oauthAccountsTable.providerUserId, `${prefix}-new`)));
        expect(users).toHaveLength(1); expect(identities).toHaveLength(1);
        expect(users[0]!.firstName).toBe('Google');
        expect(users[0]!.emailVerified).toBe(true);
        expect(users[0]!.password).toStartWith('$argon2id$');
        expect(identities[0]!.userId).toBe(googleUserId);
        expect((await app.request('/me', { headers: { Authorization: `Bearer ${sessions[0]!.token}` } })).status).toBe(200);
        const refreshed = await send('/refresh', { refreshToken: sessions[0]!.refreshToken });
        expect(refreshed.status).toBe(200);
        expect((await refreshed.json() as any).refreshToken).not.toBe(sessions[0]!.refreshToken);
        expect((await send('/refresh', { refreshToken: sessions[0]!.refreshToken })).status).toBe(401);
    });
    test('returning users are identified by Google subject even when the provider email changes', async () => {
        const fixture = await fixturePromise;
        const response = await send('/google', { idToken: await fixture.sign({ sub: `${prefix}-new`, email: 'changed@example.test' }) });
        expect(response.status).toBe(200);
        expect((await JwtUtils.verifyAccessToken((await response.json() as any).token))!.userId).toBe(googleUserId);
    });
    test('third-party mailboxes require independent verification before signup or linking', async () => {
        const fixture = await fixturePromise;
        const email = `External-${prefix}@example.test`;
        const sub = `${prefix}-external`;
        const idToken = await fixture.sign({ sub, email: email.toLowerCase() });
        const signup = await send('/google', { idToken, hd: 'example.test' });
        expect(signup.status).toBe(403);
        expect(await signup.json()).toMatchObject({ code: 'GOOGLE_EMAIL_SIGNUP_REQUIRED' });
        expect(signup.headers.get('set-cookie')).toBeNull();
        expect(await db.select().from(userTable).where(eq(userTable.email, email.toLowerCase()))).toHaveLength(0);

        const [user] = await db.insert(userTable).values({
            email, password: await Bun.password.hash(localPassword), firstName: 'External', lastName: 'Owner', age: 18,
        }).returning();
        created.add(user!.id);
        const address = { email: email.toLowerCase() };
        expect((await send('/google', { idToken })).status).toBe(409);
        const proof = await send('/login', { ...address, password: localPassword });
        const { token } = await proof.json() as { token: string };
        expect((await send('/resend', address)).status).toBe(200);
        const blocked = await send('/link', { idToken }, token);
        expect(blocked.status).toBe(403);
        expect(await blocked.json()).toMatchObject({ code: 'GOOGLE_EMAIL_VERIFICATION_REQUIRED' });
        expect(await db.select().from(oauthAccountsTable).where(eq(oauthAccountsTable.providerUserId, sub))).toHaveLength(0);
        expect((await send('/verify', { token: verificationMail.get(email) })).status).toBe(200);
        expect((await send('/link', { idToken }, token)).status).toBe(200);
        expect((await send('/google', { idToken })).status).toBe(200);
    });
    test('legacy addresses differing only by case require an exact login', async () => {
        const email = `Duplicate-${prefix}@example.test`;
        const password = await Bun.password.hash(localPassword);
        const users = await db.insert(userTable).values([email, email.toLowerCase()].map(address => ({
            email: address, password, firstName: 'Duplicate', lastName: 'Owner', age: 18,
        }))).returning();
        for (const user of users) {
            created.add(user.id);
            const proof = await send('/login', { email: user.email, password: localPassword });
            const { token } = await proof.json() as { token: string };
            expect((await JwtUtils.verifyAccessToken(token))?.userId).toBe(user.id);
        }
        expect((await send('/login', { email: email.toUpperCase(), password: localPassword })).status).toBe(401);
        expect((await send('/register', { email: email.toUpperCase(), password: localPassword, firstName: 'Duplicate' })).status).toBe(400);
    });
    test('existing email accounts require their own session before linking Google', async () => {
        const fixture = await fixturePromise;
        const idToken = await fixture.sign({ sub: `${prefix}-local`, email: localEmail.toLowerCase(), hd: 'example.test' });
        const collision = await send('/google', { idToken });
        expect(collision.status).toBe(409);
        expect((await collision.json() as any).code).toBe('GOOGLE_ACCOUNT_LINK_REQUIRED');
        expect((await db.select().from(oauthAccountsTable).where(eq(oauthAccountsTable.userId, localUserId)))).toHaveLength(0);
        expect((await send('/link', { idToken })).status).toBe(401);
        expect((await send('/link', { idToken: await fixture.sign({ sub: `${prefix}-mismatch`, email: 'other@example.test' }) }, localToken)).status).toBe(409);
        const passwordSession = await (await send('/login', { email: localEmail.toLowerCase(), password: localPassword })).json() as { token: string; refreshToken: string };
        const linked = await send('/link', { idToken }, passwordSession.token);
        expect(linked.status).toBe(200);
        const linkedSession = await linked.json() as { token: string; refreshToken: string };
        const me = (token: string) => app.request('/me', { headers: { Authorization: `Bearer ${token}` } });
        expect((await send('/logout', { refreshToken: passwordSession.refreshToken }, passwordSession.token)).status).toBe(200);
        expect((await me(passwordSession.token)).status).toBe(401);
        expect((await send('/refresh', { refreshToken: passwordSession.refreshToken })).status).toBe(401);
        expect((await me(linkedSession.token)).status).toBe(200);
        expect((await send('/refresh', { refreshToken: linkedSession.refreshToken })).status).toBe(200);
        const login = await send('/google', { idToken });
        expect(login.status).toBe(200);
        expect((await JwtUtils.verifyAccessToken((await login.json() as any).token))!.userId).toBe(localUserId);
        const [user] = await db.select().from(userTable).where(eq(userTable.id, localUserId));
        expect(user!.emailVerified).toBe(true);
        expect(user!.firstName).toBe('Existing');
        expect(await Bun.password.verify(localPassword, user!.password)).toBe(true);
        expect((await send('/link', { idToken }, localToken)).status).toBe(200);
    });
    test('a Google identity already owned by another user cannot be relinked', async () => {
        const fixture = await fixturePromise;
        const idToken = await fixture.sign({ sub: `${prefix}-new`, email: localEmail.toLowerCase() });
        const conflict = await send('/link', { idToken }, localToken);
        expect(conflict.status).toBe(409);
        expect((await conflict.json() as any).code).toBe('GOOGLE_ALREADY_LINKED');
        const [identity] = await db.select().from(oauthAccountsTable).where(and(eq(oauthAccountsTable.provider, 'google'), eq(oauthAccountsTable.providerUserId, `${prefix}-new`)));
        expect(identity!.userId).toBe(googleUserId);
    });
    test('unverified or invalid identities and access-token-only payloads cannot create sessions', async () => {
        const fixture = await fixturePromise;
        for (const claims of [{ email_verified: false }, { aud: 'wrong-client' }, { exp: 1 }]) {
            const response = await send('/google', { idToken: await fixture.sign({ sub: `${prefix}-invalid`, email: 'bad@example.test', ...claims }) });
            expect(response.status).toBe(401);
            expect((await response.json() as any).token).toBeUndefined();
        }
        expect((await send('/google', { accessToken: 'untrusted', email: newEmail, providerUserId: `${prefix}-new` })).status).toBe(400);
        expect(await db.select().from(oauthAccountsTable).where(eq(oauthAccountsTable.providerUserId, `${prefix}-invalid`))).toHaveLength(0);
        const unavailable = new Hono();
        unavailable.post('/', ...new AuthController(undefined, new GoogleIdTokenVerifier({}, fixture.keys)).googleOAuth);
        const response = await unavailable.request('/', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ idToken: await fixture.sign() }) });
        expect(response.status).toBe(503);
    });
});
