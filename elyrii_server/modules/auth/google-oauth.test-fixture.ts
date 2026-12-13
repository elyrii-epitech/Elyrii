import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from 'jose';

export const clientId = 'elyrii-test.apps.googleusercontent.com';
export async function googleFixture(kid = 'local-google-fixture') {
    const { privateKey, publicKey } = await generateKeyPair('RS256');
    const jwk = { ...await exportJWK(publicKey), kid, alg: 'RS256', use: 'sig' };
    return {
        jwk, keys: createLocalJWKSet({ keys: [jwk] }),
        sign: (claims: Record<string, unknown> = {}) => new SignJWT({
            iss: 'https://accounts.google.com', aud: clientId, sub: 'google-fixture-subject',
            iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600,
            email: 'fixture@gmail.com', email_verified: true, given_name: 'Google', family_name: 'Fixture',
            ...claims,
        }).setProtectedHeader({ alg: 'RS256', kid }).sign(privateKey),
    };
}
