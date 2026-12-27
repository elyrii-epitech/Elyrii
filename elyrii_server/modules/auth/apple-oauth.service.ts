import { createRemoteJWKSet, errors, jwtVerify, type JWTVerifyGetKey } from 'jose';
import { z } from 'zod';
import { OAuthError, type OAuthProfile, type OAuthTokenVerifier } from '../../utils/oauth.utils';

const appleKeys = createRemoteJWKSet(new URL('https://appleid.apple.com/auth/keys'), {
    timeoutDuration: 5000, cooldownDuration: 30000, cacheMaxAge: 600000,
});
// Apple issues each token for a single app, so a list of audiences is refused.
const identitySchema = z.object({ sub: z.string().min(1).max(255), aud: z.string() });
const emailSchema = z.email().max(254);

/** Verifies signatures locally; Apple public keys are cached and refreshed on rotation. */
export class AppleIdTokenVerifier implements OAuthTokenVerifier {
    constructor(
        private readonly env: Record<string, string | undefined> = Bun.env,
        private readonly keys: JWTVerifyGetKey = appleKeys,
    ) {}

    private audience(): string { return this.env.APPLE_CLIENT_ID?.trim() ?? ''; }
    available(): boolean { return this.audience() !== ''; }

    async verify(idToken: string): Promise<OAuthProfile> {
        const audience = this.audience();
        // The audience check is never optional.
        if (!audience) throw new OAuthError(503, 'APPLE_NOT_CONFIGURED', 'Apple sign-in is unavailable');
        try {
            const { payload } = await jwtVerify(idToken, this.keys, {
                algorithms: ['RS256'], issuer: 'https://appleid.apple.com', audience,
                requiredClaims: ['iss', 'aud', 'sub', 'exp', 'iat'], maxTokenAge: '2h', clockTolerance: 60,
            });
            const identity = identitySchema.safeParse(payload);
            // Expired credentials must never get the clock tolerance used for iat/nbf.
            if (!identity.success || !payload.exp || payload.exp <= Date.now() / 1000) {
                throw new OAuthError(401, 'APPLE_INVALID_TOKEN', 'Invalid Apple identity token');
            }
            // Managed Apple accounts can have an empty or unverified address.
            const email = emailSchema.safeParse(payload.email).data?.toLowerCase();
            return {
                provider: 'apple', providerUserId: identity.data.sub, email,
                // Apple sends this flag as a boolean or as a string.
                emailVerified: email !== undefined && (payload.email_verified === true || payload.email_verified === 'true'),
            };
        } catch (error) {
            if (error instanceof OAuthError) throw error;
            if (error instanceof errors.JOSEError && !['ERR_JWKS_TIMEOUT', 'ERR_JWKS_INVALID', 'ERR_JOSE_GENERIC'].includes(error.code)) {
                throw new OAuthError(401, 'APPLE_INVALID_TOKEN', 'Invalid Apple identity token');
            }
            throw new OAuthError(503, 'APPLE_UNAVAILABLE', 'Apple sign-in is temporarily unavailable');
        }
    }
}
