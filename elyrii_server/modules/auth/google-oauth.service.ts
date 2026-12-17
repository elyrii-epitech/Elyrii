import { createRemoteJWKSet, errors, jwtVerify, type JWTVerifyGetKey } from 'jose';
import { z } from 'zod';
import type { OAuthProfile } from '../../utils/oauth.utils';

export class GoogleOAuthError extends Error {
    constructor(public readonly status: 401 | 403 | 409 | 503, public readonly code: string, message: string) { super(message); }
}
export interface GoogleTokenVerifier {
    available(): boolean;
    verify(idToken: string): Promise<OAuthProfile>;
}
const googleKeys = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'), {
    timeoutDuration: 5000, cooldownDuration: 30000, cacheMaxAge: 600000,
});
const profileSchema = z.object({
    sub: z.string().min(1).max(255), email: z.email().max(254), email_verified: z.literal(true),
    hd: z.hostname().optional(),
    given_name: z.string().max(200).optional(), family_name: z.string().max(200).optional(),
});

/** Verifies signatures locally; Google public keys are cached and refreshed on rotation. */
export class GoogleIdTokenVerifier implements GoogleTokenVerifier {
    constructor(
        private readonly env: Record<string, string | undefined> = Bun.env,
        private readonly keys: JWTVerifyGetKey = googleKeys,
    ) {}

    private audiences(): string[] {
        return [...new Set([this.env.GOOGLE_CLIENT_ID, ...(this.env.GOOGLE_CLIENT_IDS ?? '').split(',')]
            .map(value => value?.trim()).filter((value): value is string => !!value))];
    }
    available(): boolean { return this.audiences().length > 0; }

    async verify(idToken: string): Promise<OAuthProfile> {
        const audience = this.audiences();
        if (!audience.length) throw new GoogleOAuthError(503, 'GOOGLE_NOT_CONFIGURED', 'Google sign-in is unavailable');
        try {
            const { payload } = await jwtVerify(idToken, this.keys, {
                algorithms: ['RS256'], issuer: ['accounts.google.com', 'https://accounts.google.com'],
                audience, requiredClaims: ['iss', 'aud', 'sub', 'exp', 'iat', 'email', 'email_verified'],
                maxTokenAge: '2h', clockTolerance: 60,
            });
            // Expired credentials must never get the clock tolerance used for iat/nbf.
            if (!payload.exp || payload.exp <= Date.now() / 1000 ||
                (payload.azp !== undefined && (typeof payload.azp !== 'string' || !audience.includes(payload.azp))) ||
                (Array.isArray(payload.aud) && payload.aud.length > 1 && !payload.azp)) {
                throw new GoogleOAuthError(401, 'GOOGLE_INVALID_TOKEN', 'Invalid Google identity token');
            }
            const parsed = profileSchema.safeParse(payload);
            if (!parsed.success) throw new GoogleOAuthError(401, 'GOOGLE_INVALID_TOKEN', 'A verified Google email is required');
            const email = parsed.data.email.toLowerCase();
            // Third-party mailboxes may have changed hands since Google verified them.
            return {
                provider: 'google', providerUserId: parsed.data.sub, email,
                emailVerified: email.endsWith('@gmail.com') || parsed.data.hd !== undefined,
                firstName: parsed.data.given_name, lastName: parsed.data.family_name,
            };
        } catch (error) {
            if (error instanceof GoogleOAuthError) throw error;
            if (error instanceof errors.JOSEError && !['ERR_JWKS_TIMEOUT', 'ERR_JWKS_INVALID', 'ERR_JOSE_GENERIC'].includes(error.code)) {
                throw new GoogleOAuthError(401, 'GOOGLE_INVALID_TOKEN', 'Invalid Google identity token');
            }
            throw new GoogleOAuthError(503, 'GOOGLE_UNAVAILABLE', 'Google sign-in is temporarily unavailable');
        }
    }
}
