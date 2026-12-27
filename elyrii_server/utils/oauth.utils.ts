export type OAuthProvider = "google" | "apple";
export const oauthLabels: Record<OAuthProvider, string> = { google: "Google", apple: "Apple" };

/** An identity read from a token signed by the provider, never from the rest of the request. */
export type OAuthProfile = {
    provider: OAuthProvider;
    providerUserId: string;
    /** Apple can leave it out. */
    email?: string;
    emailVerified: boolean;
    firstName?: string;
    lastName?: string;
};

export interface OAuthTokenVerifier {
    available(): boolean;
    verify(idToken: string): Promise<OAuthProfile>;
}

export class OAuthError extends Error {
    constructor(public readonly status: 401 | 403 | 409 | 503, public readonly code: string, message: string) { super(message); }
}
