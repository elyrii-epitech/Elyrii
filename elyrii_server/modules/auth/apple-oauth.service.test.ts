import { describe, expect, spyOn, test } from 'bun:test';
import { Hono } from 'hono';
import { createRemoteJWKSet, customFetch } from 'jose';
import { AppleIdTokenVerifier } from './apple-oauth.service';
import { appleFixture, clientId } from './apple-oauth.test-fixture';
import AuthController from './auth.controller';
import AuthRoutes from './auth.routes';

const fixture = await appleFixture();
const env = { APPLE_CLIENT_ID: clientId };
const verifier = new AppleIdTokenVerifier(env, fixture.keys);
const post = (body: unknown) => ({ method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
describe('Apple ID token verification', () => {
    test('verifies a real RSA signature and uses only signed identity claims', async () => {
        for (const email_verified of [true, 'true']) {
            expect(await verifier.verify(await fixture.sign({ email: 'Fixture@Example.test', email_verified }))).toEqual({
                provider: 'apple', providerUserId: 'apple-fixture-subject', email: 'fixture@example.test', emailVerified: true,
            });
        }
    });
    test('a missing or unusable address keeps the subject but is never verified', async () => {
        for (const email of [undefined, '', ' ', 'bad email', 42, `${'a'.repeat(250)}@example.test`]) {
            const profile = await verifier.verify(await fixture.sign({ email }));
            expect(profile.providerUserId).toBe('apple-fixture-subject');
            expect(profile.email).toBeUndefined();
            expect(profile.emailVerified).toBe(false);
        }
        for (const email_verified of [undefined, false, 'false', 'TRUE', 1]) {
            expect(await verifier.verify(await fixture.sign({ email_verified }))).toMatchObject({ email: 'fixture@example.test', emailVerified: false });
        }
    });
    test('rejects forged signatures and unsigned tokens', async () => {
        const other = await appleFixture();
        await expect(verifier.verify(await other.sign())).rejects.toMatchObject({ status: 401 });
        const token = await fixture.sign();
        const [header, payload] = token.split('.');
        await expect(verifier.verify(`${header}.${payload}.`)).rejects.toMatchObject({ status: 401 });
        const none = Buffer.from(JSON.stringify({ alg: 'none' })).toString('base64url');
        await expect(verifier.verify(`${none}.${payload}.`)).rejects.toMatchObject({ status: 401 });
        await expect(verifier.verify('not-a-token')).rejects.toMatchObject({ status: 401 });
    });
    test('requires the exact issuer, the Elyrii audience, a valid lifetime and a subject', async () => {
        const now = Math.floor(Date.now() / 1000);
        for (const claims of [
            { iss: undefined }, { iss: 'appleid.apple.com' }, { iss: 'http://appleid.apple.com' }, { iss: 'https://appleid.apple.com.evil.test' },
            { aud: undefined }, { aud: '' }, { aud: 'another.app' }, { aud: `${clientId}.other` }, { aud: [clientId, 'another.app'] },
            { exp: now - 1 }, { exp: undefined }, { iat: undefined }, { iat: now + 3600 }, { iat: now - 3 * 3600 },
            { sub: '' }, { sub: undefined },
        ]) {
            await expect(verifier.verify(await fixture.sign(claims))).rejects.toMatchObject({ status: 401, code: 'APPLE_INVALID_TOKEN' });
        }
    });
    test('stays unavailable until its client ID is configured', async () => {
        for (const APPLE_CLIENT_ID of [undefined, '', '  ']) {
            const closed = new AppleIdTokenVerifier({ APPLE_CLIENT_ID }, fixture.keys);
            expect(closed.available()).toBe(false);
            await expect(closed.verify(await fixture.sign())).rejects.toMatchObject({ status: 503, code: 'APPLE_NOT_CONFIGURED' });
        }
        const padded = new AppleIdTokenVerifier({ APPLE_CLIENT_ID: ` ${clientId} ` }, fixture.keys);
        expect(padded.available()).toBe(true);
        expect((await padded.verify(await fixture.sign())).provider).toBe('apple');
    });
    test('caches signing keys, follows their rotation and reports outages without details', async () => {
        const rotated = await appleFixture('rotated-apple-key');
        let respond = () => Response.json({ keys: [fixture.jwk] });
        let requests = 0;
        const remoteKeys = () => createRemoteJWKSet(new URL('https://appleid.apple.com/auth/keys'), {
            cooldownDuration: 0, [customFetch]: async () => { requests++; return respond(); },
        });
        const remote = new AppleIdTokenVerifier(env, remoteKeys());
        await remote.verify(await fixture.sign());
        await remote.verify(await fixture.sign());
        expect(requests).toBe(1);
        respond = () => Response.json({ keys: [rotated.jwk] });
        await remote.verify(await rotated.sign());
        expect(requests).toBe(2);
        for (const failure of [() => new Response(null, { status: 503 }), () => Response.json({ keys: 'invalid' }), () => { throw new Error('fixture upstream unavailable'); }]) {
            respond = failure;
            await expect(new AppleIdTokenVerifier(env, remoteKeys()).verify(await fixture.sign())).rejects.toMatchObject({
                status: 503, code: 'APPLE_UNAVAILABLE', message: 'Apple sign-in is temporarily unavailable',
            });
        }
    });
});

describe('Apple endpoints', () => {
    test('request bodies are bounded before token processing', async () => {
        const router = new AuthRoutes().Router;
        for (const path of ['/oauth/apple', '/oauth/apple/link']) {
            expect((await router.request(path, post({ idToken: 'x'.repeat(22000) }))).status).toBe(413);
        }
        expect((await router.request('/oauth/apple', post({ email: 'fixture@example.test', providerUserId: 'apple-fixture-subject' }))).status).toBe(400);
        expect((await router.request('/oauth/apple', post({ idToken: 'x', firstName: 'x'.repeat(201) }))).status).toBe(400);
    });
    test('an unconfigured server refuses valid tokens, and attempts are limited', async () => {
        const configured = Bun.env.APPLE_CLIENT_ID;
        delete Bun.env.APPLE_CLIENT_ID;
        try {
            const router = new AuthRoutes().Router;
            const idToken = await fixture.sign();
            for (const [path, status, body] of [
                ['/oauth/apple', 503, { error: 'Apple sign-in is unavailable', code: 'APPLE_NOT_CONFIGURED' }],
                ['/oauth/apple/link', 401, { error: 'No token provided' }],
            ] as const) {
                for (let attempt = 0; attempt < 30; attempt++) {
                    const response = await router.request(path, post({ idToken }));
                    expect(response.status).toBe(status);
                    expect(await response.json()).toEqual(body);
                }
                const limited = await router.request(path, post({ idToken }));
                expect(limited.status).toBe(429);
                expect(limited.headers.get('Cache-Control')).toBe('no-store');
            }
        } finally { if (configured !== undefined) Bun.env.APPLE_CLIENT_ID = configured; }
    });
    test('errors are not cached, and neither the token nor the upstream error is returned or logged', async () => {
        const idToken = await fixture.sign();
        const answers = [
            { verifier: new AppleIdTokenVerifier({}, fixture.keys), status: 503 },
            { verifier: new AppleIdTokenVerifier({ APPLE_CLIENT_ID: 'another.app' }, fixture.keys), status: 401 },
            { verifier: { available: () => true, verify: async (token: string) => { throw new Error(`upstream refused ${token}`); } }, status: 503 },
        ];
        const log = spyOn(console, 'error').mockImplementation(() => {});
        try {
            const written = [];
            for (const { verifier, status } of answers) {
                const app = new Hono();
                app.post('/', ...new AuthController(undefined, undefined, verifier).appleOAuth);
                const response = await app.request('/', post({ idToken }));
                expect(response.status).toBe(status);
                expect(response.headers.get('Cache-Control')).toBe('no-store');
                expect(response.headers.get('set-cookie')).toBeNull();
                written.push(await response.text());
            }
            expect(log).toHaveBeenCalledTimes(1);
            const output = JSON.stringify([written, log.mock.calls.flat().map(String)]);
            expect(output).not.toContain(idToken);
            expect(output).not.toContain('upstream refused');
        } finally { log.mockRestore(); }
    });
});
