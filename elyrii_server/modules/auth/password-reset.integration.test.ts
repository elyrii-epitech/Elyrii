import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { Hono } from 'hono';
import { eq } from 'drizzle-orm';
import { db } from '../../config/db.config';
import { passwordResetTable, userTable } from '../../config/db/schema';
import PasswordResetController from './password-reset.controller';
import AuthController from './auth.controller';
import { resetHash } from './password-reset.service';

const connected = Bun.env.AUTH_BACKEND_INTEGRATION === '1' ? describe : describe.skip;
connected('password reset request, delivery and confirmation with PostgreSQL', () => {
    const email = `reset-${crypto.randomUUID()}@example.test`;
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

    test('unconfigured delivery returns 503; configured requests never reveal account existence', async () => {
        const unavailable = new Hono();
        unavailable.post('/', ...new PasswordResetController({ available: () => false, async send() { throw new Error('must not send'); } }).request);
        const response = await unavailable.request('/', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email }) });
        expect(response.status).toBe(503);
        expect(response.headers.get('Cache-Control')).toBe('no-store');
        const known = await send('/request', { email });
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
});
