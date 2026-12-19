import { afterAll, beforeAll, describe, expect, setSystemTime, test } from 'bun:test';
import { randomBytes } from 'node:crypto';
import { Hono } from 'hono';
import { eq, inArray } from 'drizzle-orm';
import { db } from '../../config/db.config';
import { passwordResetTable, userTable } from '../../config/db/schema';
import { authMiddleware } from '../../middleware/auth.middleware';
import { PasswordResetRepository } from '../../repository/password-reset.repository';
import TokenRepository from '../../repository/token.repository';
import { resolveWsIdentity } from '../../utils/ws-auth.utils';
import PasswordResetController from './password-reset.controller';
import AuthController from './auth.controller';
import { resetHash } from './password-reset.service';

const connected = Bun.env.AUTH_BACKEND_INTEGRATION === '1' ? describe : describe.skip;
connected('password reset request, delivery and confirmation with PostgreSQL', () => {
    const email = `Reset-${crypto.randomUUID()}@example.test`;
    const oldPassword = 'OriginalSecret123';
    let userId: string;
    let code = '';
    let deliveries = 0;
    let failDelivery = false;
    const controller = new PasswordResetController({ available: () => true, async send(_email, token) {
        expect(_email).toBe(email); deliveries++; code = token;
        if (failDelivery) throw new Error('fixture delivery failure');
    } });
    const auth = new AuthController();
    const app = new Hono();
    app.post('/request', ...controller.request);
    app.post('/confirm', ...controller.confirm);
    app.post('/login', ...auth.login);
    app.post('/refresh', ...auth.refreshTokenPost);
    app.get('/me', authMiddleware, c => c.text('ok'));
    const checkAccess = async (token: string, expectedOwner: string | null) => {
        const authorization = `Bearer ${token}`;
        const response = await app.request('/me', { headers: { authorization } });
        expect(response.status).toBe(expectedOwner ? 200 : 401);
        const identity = await resolveWsIdentity('/chat/ws', authorization, false);
        expect(identity?.userId ?? null).toBe(expectedOwner);
    };
    const send = (path: string, body: unknown) => app.request(path, {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body),
    });
    const waitFor = async (predicate: () => Promise<boolean>) => {
        for (let attempt = 0; attempt < 200; attempt++) {
            if (await predicate()) return;
            await Bun.sleep(10);
        }
        throw new Error('Background delivery did not finish');
    };
    const row = async () => (await db.select().from(passwordResetTable).where(eq(passwordResetTable.userId, userId)))[0];
    beforeAll(async () => {
        if (Bun.env.DB_HOST !== '127.0.0.1' || Bun.env.DB_NAME !== 'elyrii_auth_test' || Bun.env.NODE_ENV !== 'test') throw new Error('Disposable database required');
        const [user] = await db.insert(userTable).values({ email, password: await Bun.password.hash(oldPassword), firstName: 'Reset', lastName: 'Fixture', age: 18, emailVerified: true }).returning();
        userId = user!.id;
    });
    afterAll(async () => { if (userId) await db.delete(userTable).where(eq(userTable.id, userId)); });

    test('recovery sends to the stored address for a unique case-insensitive match without revealing account existence', async () => {
        const unavailable = new Hono();
        unavailable.post('/', ...new PasswordResetController({ available: () => false, async send() { throw new Error('must not send'); } }).request);
        const response = await unavailable.request('/', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email }) });
        expect(response.status).toBe(503);
        expect(response.headers.get('Cache-Control')).toBe('no-store');
        const known = await send('/request', { email: email.toLowerCase() });
        const unknown = await send('/request', { email: 'unknown@example.test' });
        expect(known.status).toBe(202); expect(unknown.status).toBe(202);
        expect(await known.text()).toBe(await unknown.text());
        await waitFor(async () => deliveries === 1);
        expect(code).toMatch(/^[A-Za-z0-9_-]{43}$/);
        expect((await row())?.tokenHash).toBe(resetHash(code));
        await send('/request', { email });
        await Bun.sleep(50);
        expect(deliveries).toBe(1);
    });
    test('recovery requires an exact address when legacy accounts differ only by case', async () => {
        const address = `Owner-${crypto.randomUUID()}@example.test`;
        const users = await db.insert(userTable).values([address, address.toLowerCase()].map(email => ({
            email, firstName: 'Legacy', lastName: 'Fixture', age: 18, password: 'unused',
        }))).returning({ id: userTable.id, email: userTable.email });
        const ids = users.map(user => user.id);
        const repository = new PasswordResetRepository();
        const now = new Date();
        const expires = new Date(now.getTime() + 60000);
        try {
            expect(await repository.issue(address.toUpperCase(), resetHash('ambiguous'), expires, now)).toBeNull();
            expect(await db.select().from(passwordResetTable).where(inArray(passwordResetTable.userId, ids))).toBeEmpty();
            for (const user of users) {
                const hash = resetHash(crypto.randomUUID());
                expect(await repository.issue(user.email, hash, expires, now)).toBe(user.email);
                const [row] = await db.select().from(passwordResetTable).where(eq(passwordResetTable.tokenHash, hash));
                expect(row?.userId).toBe(user.id);
            }
        } finally {
            await db.delete(userTable).where(inArray(userTable.id, ids));
        }
    });
    test('invalid and expired codes fail; replacement code is atomic and revokes refresh sessions', async () => {
        expect((await send('/confirm', { code, password: 'short' })).status).toBe(400);
        await db.update(passwordResetTable).set({ expiresAt: new Date(Date.now() - 1), createdAt: new Date(Date.now() - 61000) }).where(eq(passwordResetTable.userId, userId));
        expect((await send('/confirm', { code, password: 'RecoveredSecret123' })).status).toBe(400);
        const expired = code;
        await send('/request', { email });
        await waitFor(async () => deliveries === 2);
        expect(code).not.toBe(expired);
        expect((await send('/confirm', { code: expired, password: 'RecoveredSecret123' })).status).toBe(400);
        const session = await (await send('/login', { email, password: oldPassword })).json() as { refreshToken: string };
        const responses = await Promise.all([send('/confirm', { code, password: 'RecoveredSecret123' }), send('/confirm', { code, password: 'RecoveredSecret123' })]);
        expect(responses.map(r => r.status).sort()).toEqual([200, 400]);
        expect(responses.every(r => r.headers.get('Cache-Control') === 'no-store')).toBe(true);
        expect(await row()).toBeUndefined();
        expect((await send('/refresh', { refreshToken: session.refreshToken })).status).toBe(401);
        expect((await send('/login', { email, password: oldPassword })).status).toBe(401);
        expect((await send('/login', { email, password: 'RecoveredSecret123' })).status).toBe(200);
    });
    test('failed mail delivery removes the issued recovery credential', async () => {
        failDelivery = true;
        expect((await send('/request', { email })).status).toBe(202);
        await waitFor(async () => deliveries === 3 && !await row());
        expect((await send('/confirm', { code, password: 'AnotherSecret123' })).status).toBe(400);
    });
    test('a reset invalidates HTTP, WebSocket and refresh sessions within the same second', async () => {
        type Session = { token: string; refreshToken: string };
        const second = Math.floor(Date.now() / 1000) * 1000;
        const account = `same-second-${crypto.randomUUID()}@example.test`;
        const [owner] = await db.insert(userTable).values({
            email: account, password: await Bun.password.hash(oldPassword),
            firstName: 'Session', lastName: 'Fixture', age: 18, emailVerified: true,
        }).returning({ id: userTable.id });
        const ownerId = owner!.id;
        const reset = async (password: string) => {
            const recoveryCode = randomBytes(32).toString('base64url');
            await db.insert(passwordResetTable).values({
                userId: ownerId, tokenHash: resetHash(recoveryCode), expiresAt: new Date(second + 60000),
            });
            expect((await send('/confirm', { code: recoveryCode, password })).status).toBe(200);
        };
        try {
            setSystemTime(second + 100);
            const before = await (await send('/login', { email: account, password: oldPassword })).json() as Session;
            await checkAccess(before.token, ownerId);
            setSystemTime(second + 900);
            const password = 'SameSecondSecret123';
            await reset(password);
            await checkAccess(before.token, null);
            // An in-flight login could finish storing its refresh token after the reset committed.
            await new TokenRepository().createToken(before.refreshToken, ownerId, 'late login');
            expect((await send('/refresh', { refreshToken: before.refreshToken })).status).toBe(401);
            const after = await (await send('/login', { email: account, password })).json() as Session;
            await checkAccess(after.token, ownerId);
            const rotated = await (await send('/refresh', { refreshToken: after.refreshToken })).json() as Session;
            await checkAccess(rotated.token, ownerId);
            expect((await send('/refresh', { refreshToken: rotated.refreshToken })).status).toBe(200);
            // A second reset with the same clock reading must still invalidate the rotated token.
            await reset('AnotherSecret123');
            await checkAccess(rotated.token, null);
        } finally {
            setSystemTime();
            await db.delete(userTable).where(eq(userTable.id, ownerId));
        }
    });
});
