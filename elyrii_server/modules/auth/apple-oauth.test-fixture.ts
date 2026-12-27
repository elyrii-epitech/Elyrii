import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from 'jose';

export const clientId = 'test.elyrii.app';
export async function appleFixture(kid = 'local-apple-fixture') {
    const { privateKey, publicKey } = await generateKeyPair('RS256');
    const jwk = { ...await exportJWK(publicKey), kid, alg: 'RS256', use: 'sig' };
    return {
        jwk, keys: createLocalJWKSet({ keys: [jwk] }),
        sign: (claims: Record<string, unknown> = {}) => new SignJWT({
            iss: 'https://appleid.apple.com', aud: clientId, sub: 'apple-fixture-subject',
            iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600,
            email: 'fixture@example.test', email_verified: true,
            ...claims,
        }).setProtectedHeader({ alg: 'RS256', kid }).sign(privateKey),
    };
}
