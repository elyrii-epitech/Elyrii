import { describe, expect, test } from 'bun:test';
import { createRemoteJWKSet, customFetch } from 'jose';
import { GoogleIdTokenVerifier } from './google-oauth.service';
import { clientId, googleFixture } from './google-oauth.test-fixture';
import AuthRoutes from './auth.routes';

const fixture = await googleFixture();
const env = { GOOGLE_CLIENT_ID: clientId };
const verifier = new GoogleIdTokenVerifier(env, fixture.keys);
describe('Google ID token verification', () => {
    test('verifies a real RSA signature and uses only signed identity claims', async () => {
        expect(await verifier.verify(await fixture.sign({ email: 'Fixture@Gmail.com' }))).toEqual({
            provider: 'google', providerUserId: 'google-fixture-subject', email: 'fixture@gmail.com',
            emailVerified: true, firstName: 'Google', lastName: 'Fixture',
        });
        expect((await verifier.verify(await fixture.sign({ iss: 'accounts.google.com' }))).emailVerified).toBe(true);
    });
    test('only Gmail and hosted Google domains establish current mailbox ownership', async () => {
        const email = 'owner@example.test';
        expect((await verifier.verify(await fixture.sign({ email }))).emailVerified).toBe(false);
        expect((await verifier.verify(await fixture.sign({ email: 'owner@notgmail.com' }))).emailVerified).toBe(false);
        expect((await verifier.verify(await fixture.sign({ email, hd: 'example.test' }))).emailVerified).toBe(true);
        for (const hd of ['', ' ', true]) {
            await expect(verifier.verify(await fixture.sign({ email, hd }))).rejects.toMatchObject({ status: 401 });
        }
    });
    test('rejects forged signatures and unsigned tokens', async () => {
        const other = await googleFixture();
        await expect(verifier.verify(await other.sign())).rejects.toMatchObject({ status: 401 });
        const token = await fixture.sign();
        const [header, payload] = token.split('.');
        await expect(verifier.verify(`${header}.${payload}.`)).rejects.toMatchObject({ status: 401 });
        const none = Buffer.from(JSON.stringify({ alg: 'none' })).toString('base64url');
        await expect(verifier.verify(`${none}.${payload}.`)).rejects.toMatchObject({ status: 401 });
    });
    test('requires the exact issuer, Elyrii audience, valid lifetime, subject and verified email', async () => {
        const now = Math.floor(Date.now() / 1000);
        for (const claims of [
            { iss: 'http://accounts.google.com' }, { iss: 'https://accounts.google.com/evil' },
            { iss: 'https://accounts.google.com.evil.test' }, { aud: 'another-app.apps.googleusercontent.com' },
            { aud: undefined }, { exp: now - 1 }, { exp: undefined }, { iat: undefined }, { iat: now + 3600 },
            { sub: '' }, { email: 'bad email' }, { email: undefined }, { email_verified: false }, { email_verified: 'true' },
            { azp: 'untrusted-app' }, { aud: [clientId, 'another-client'] },
        ]) {
            await expect(verifier.verify(await fixture.sign(claims))).rejects.toMatchObject({ status: 401 });
        }
    });
    test('supports configured client IDs and checks the authorized party', async () => {
        const nativeId = 'native-test.apps.googleusercontent.com';
        const multiple = new GoogleIdTokenVerifier({ GOOGLE_CLIENT_IDS: ` ${clientId}, ${nativeId} ` }, fixture.keys);
        expect((await multiple.verify(await fixture.sign({ aud: [nativeId, clientId], azp: nativeId }))).provider).toBe('google');
        expect(new GoogleIdTokenVerifier({ GOOGLE_CLIENT_IDS: ' , ' }, fixture.keys).available()).toBe(false);
        await expect(new GoogleIdTokenVerifier({}, fixture.keys).verify(await fixture.sign())).rejects.toMatchObject({ status: 503, code: 'GOOGLE_NOT_CONFIGURED' });
    });
    test('caches signing keys and refreshes when Google rotates its signing key', async () => {
        const rotated = await googleFixture('rotated-google-key');
        let current = fixture.jwk;
        let requests = 0;
        const keys = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'), {
            cooldownDuration: 0,
            [customFetch]: async () => { requests++; return Response.json({ keys: [current] }); },
        });
        const remote = new GoogleIdTokenVerifier(env, keys);
        await remote.verify(await fixture.sign());
        await remote.verify(await fixture.sign());
        expect(requests).toBe(1);
        current = rotated.jwk;
        await remote.verify(await rotated.sign());
        expect(requests).toBe(2);
    });
    test('provider key outages produce a generic service error', async () => {
        const unavailable = new GoogleIdTokenVerifier(env, async () => { throw new Error('fixture upstream unavailable'); });
        await expect(unavailable.verify(await fixture.sign())).rejects.toMatchObject({ status: 503, code: 'GOOGLE_UNAVAILABLE' });
        for (const response of [new Response(null, { status: 503 }), Response.json({ keys: 'invalid' })]) {
            const keys = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'), {
                [customFetch]: async () => response,
            });
            await expect(new GoogleIdTokenVerifier(env, keys).verify(await fixture.sign())).rejects.toMatchObject({ status: 503, code: 'GOOGLE_UNAVAILABLE' });
        }
    });
    test('public Google endpoints bound request bodies before token processing', async () => {
        const router = new AuthRoutes().Router;
        for (const path of ['/oauth/google', '/oauth/google/link']) {
            const response = await router.request(path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ idToken: 'x'.repeat(22000) }) });
            expect(response.status).toBe(413);
        }
    });
});
