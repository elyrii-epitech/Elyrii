import { sValidator } from '@hono/standard-validator';
import { zValidator } from '@hono/zod-validator';
import { describeRoute } from 'hono-openapi';
import { createFactory } from 'hono/factory';
import { loginValidation, registerValidation } from '../../utils/zod.valid';
import AuthRepository from '../../repository/auth.repository';
import { JwtUtils, type TokenPayload } from '../../utils/jwt.utils';
import TokenRepository from '../../repository/token.repository';
import { deleteCookie, getCookie, setCookie } from 'hono/cookie';
import { z } from 'zod';
import { verifyAppleOAuth } from '../../utils/oauth.utils';
import { GoogleIdTokenVerifier, GoogleOAuthError, type GoogleTokenVerifier } from './google-oauth.service';
import { GoogleOAuthRepository } from '../../repository/google-oauth.repository';
import { WebhookVerificationMailer, type VerificationMailer } from './email-verification.service';

class AuthController {
    private readonly factory = createFactory<{Variables: {user: TokenPayload}}>();
    private readonly authRepository = new AuthRepository();
    private readonly tokenRepository = new TokenRepository();
    
    constructor(
        private readonly verificationMailer: VerificationMailer = new WebhookVerificationMailer(),
        private readonly googleVerifier: GoogleTokenVerifier = new GoogleIdTokenVerifier(),
    ) { }

    private readonly googleRepository = new GoogleOAuthRepository();

    private get requireEmailVerification() {
        return Bun.env.REQUIRE_EMAIL_VERIFICATION === "true" || Bun.env.NODE_ENV === "production";
    }

    private async sendVerification(user: {id: string; email: string}) {
        await this.authRepository.clearEmailVerificationTokens(user.id);
        const token = await this.authRepository.createEmailVerificationToken(user.id);
        try { await this.verificationMailer.send(user.email, token); }
        catch {
            // A failed delivery must not invalidate a newer concurrent resend.
            await this.authRepository.discardEmailVerificationToken(user.id, token);
            throw new Error("Verification delivery unavailable");
        }
    }

    private async issueSession(ctx: any, payload: TokenPayload) {
        ctx.header("Cache-Control", "no-store");
        const [token, refreshToken] = await Promise.all([
            JwtUtils.generateAccessToken(payload),
            JwtUtils.generateRefreshToken(payload),
        ]);

        await this.tokenRepository.createToken(
            refreshToken,
            payload.userId,
            ctx.req.header("User-Agent") || "Unknown",
        );

        setCookie(ctx, "refresh_token", refreshToken, {
            httpOnly: true,
            secure: process.env.NODE_ENV === "production",
            sameSite: "lax",
            maxAge: JwtUtils.REFRESH_TOKEN_EXP,
            path: "/auth",
        });

        return { token, refreshToken };
    }
    
    public readonly register = this.factory.createHandlers(
        describeRoute({
            summary: "User Registration",
            description: "Register a new user and automatically log them in.",
            tags: ["Auth"],
            responses: {
                200: { description: "User registered successfully" },
                400: { description: "User already exists" },
                500: { description: "Registration failed" },
            }
        }),
        zValidator("json", registerValidation),
        async (ctx) => {
            try {
                const { email, password, lastName, firstName, age } = ctx.req.valid("json");
                if (this.requireEmailVerification && !this.verificationMailer.available()) {
                    return ctx.json({message: "L’activation par email est temporairement indisponible. Réessaie plus tard."}, 503);
                }
                const { exists, user: existUser } = await this.authRepository.findLoginAccount(email);
                if (exists) {
                    // A delivery failure must not strand an unverified signup.
                    if (existUser && this.requireEmailVerification && !existUser.emailVerified && await Bun.password.verify(password, existUser.password)) {
                        await this.sendVerification(existUser);
                        return ctx.json({message: "Email verification required. Check your email to activate your account.", emailVerificationRequired: true}, 201);
                    }
                    return ctx.json({ message: 'user already exists' }, 400);
                }

                const newUser = await this.authRepository.createUser({
                    email,
                    password,
                    lastName: lastName ?? "",
                    firstName,
                    age: age ?? 18
                });
                
                if (!newUser) {
                    return ctx.json({ message: 'registration failed' }, 500);
                }

                if (this.requireEmailVerification) {
                    await this.sendVerification(newUser);
                    return ctx.json({
                        message: "Email verification required. Check your email to activate your account.",
                        emailVerificationRequired: true,
                    }, 201);
                }

                const tokenPayload: TokenPayload = {
                    userId: newUser.id,
                    email: newUser.email
                };
                const { token, refreshToken } = await this.issueSession(ctx, tokenPayload);
                return ctx.json({ message: 'User registered successfully', token, refreshToken }, 201);
            } catch (error) {
                console.error("[auth] Registration or verification delivery unavailable");
                return ctx.json({ message: 'Inscription indisponible. Réessaie avec les mêmes identifiants.' }, 503);
            }
    })
    
    public readonly login = this.factory.createHandlers(describeRoute({
        summary: "User Login",
        description: "Log in a user and receive an access token and refresh token.",
        tags: ["Auth"],
        responses: {
            200: { description: "Login successful" },
            400: { description: "Invalid credentials" },
            401: { description: "Invalid credentials" },
            403: { description: "Email verification required" },
            500: { description: "Login failed" },
        }
        }), sValidator("json", loginValidation), async (ctx) => {
        const { email, password } = ctx.req.valid("json");
        if (!email || !password) {
            return ctx.json({ message: 'invalid credentials' }, 400);
        }
        
        try {
            const { user: isUser } = await this.authRepository.findLoginAccount(email);
            if (!isUser) {
                return ctx.json({ message: 'invalid credentials' }, 401);
            }
            if (!await Bun.password.verify(password, isUser.password)) {
                return ctx.json({ message: 'invalid credentials' }, 401);
            }

            if (this.requireEmailVerification && !isUser.emailVerified) {
                return ctx.json({ message: 'email verification required' }, 403);
            }

            const tokenPayload: TokenPayload = {
                userId: isUser.id,
                email: isUser.email
            }
            const { token, refreshToken } = await this.issueSession(ctx, tokenPayload);
            return ctx.json({ message: 'Login successful', token, refreshToken });
        } catch (error) {
            console.error("Login error:", error);
            return ctx.json({ message: 'login failed' }, 500);
        }
    })

    private readonly googlePayload = z.object({ idToken: z.string().min(1).max(16384) });

    private async handleGoogle(ctx: any, linkUserId?: string) {
        ctx.header("Cache-Control", "no-store");
        if (!this.googleVerifier.available()) return ctx.json({ error: "Google sign-in is unavailable", code: "GOOGLE_NOT_CONFIGURED" }, 503);
        try {
            const profile = await this.googleVerifier.verify(ctx.req.valid("json").idToken);
            const user = await this.googleRepository.authenticate(profile, linkUserId);
            const { token, refreshToken } = await this.issueSession(ctx, { userId: user.id, email: user.email });
            return ctx.json({ message: linkUserId ? "Google account linked" : "OAuth login successful", token, refreshToken }, 200);
        } catch (error) {
            if (error instanceof GoogleOAuthError) return ctx.json({ error: error.message, code: error.code }, error.status);
            // Never log upstream errors, credential payloads or Google tokens.
            console.error("[auth] Google sign-in storage or session unavailable");
            return ctx.json({ error: "Google sign-in is temporarily unavailable" }, 503);
        }
    }

    public readonly googleOAuth = this.factory.createHandlers(
        describeRoute({
            summary: "Google OAuth Login",
            description: "Verify a Google ID token, sign in a linked account or create a new account. Existing email accounts require authenticated linking.",
            tags: ["Auth"],
            responses: {
                200: { description: "OAuth login successful" }, 400: { description: "Invalid OAuth payload" },
                401: { description: "Invalid Google identity token" }, 403: { description: "Elyrii email verification required" },
                409: { description: "Account linking required" },
                503: { description: "Google sign-in unavailable" },
            },
        }),
        zValidator("json", this.googlePayload),
        ctx => this.handleGoogle(ctx),
    );

    // Mounted behind authMiddleware: the account owner must prove both identities.
    public readonly linkGoogleOAuth = this.factory.createHandlers(
        describeRoute({ summary: "Link Google account", tags: ["Auth"],
            responses: { 200: { description: "Account linked" }, 401: { description: "Authentication required" },
                403: { description: "Elyrii email verification required" }, 409: { description: "Identity conflict" },
                503: { description: "Google sign-in unavailable" } } }),
        zValidator("json", this.googlePayload),
        ctx => this.handleGoogle(ctx, ctx.get('user').userId),
    );

    public readonly appleOAuth = this.factory.createHandlers(
        describeRoute({
            summary: "Apple OAuth Login",
            description: "Authenticate with Apple OAuth and create/link user account.",
            tags: ["Auth"],
            responses: {
                200: { description: "OAuth login successful" },
                400: { description: "Invalid OAuth payload" },
                500: { description: "OAuth login failed" },
            }
        }),
        zValidator("json", z.object({
            idToken: z.string().optional(),
            email: z.string().email().optional(),
            providerUserId: z.string().optional(),
            firstName: z.string().optional(),
            lastName: z.string().optional(),
        })),
        async (ctx) => {
            try {
                const body = ctx.req.valid("json");
                const profile = await verifyAppleOAuth(body);

                const linked = await this.authRepository.findOAuthAccount("apple", profile.providerUserId);
                let user = linked ? await this.authRepository.getUserById(linked.userId) : undefined;

                if (!user && profile.email) {
                    user = await this.authRepository.findUserByEmail(profile.email);
                }

                if (!user) {
                    user = await this.authRepository.createUser({
                        email: profile.email,
                        password: crypto.randomUUID(),
                        firstName: profile.firstName ?? "Apple",
                        lastName: profile.lastName ?? "User",
                        age: 18,
                        emailVerified: profile.emailVerified,
                    });
                }

                if (!user) {
                    return ctx.json({ error: "Unable to create OAuth user" }, 500);
                }

                await this.authRepository.linkOAuthAccount(
                    user.id,
                    "apple",
                    profile.providerUserId,
                    profile.email,
                );
                if (!user.emailVerified && profile.emailVerified) {
                    await this.authRepository.updateEmailVerified(user.id, true);
                }

                const tokenPayload: TokenPayload = { userId: user.id, email: user.email };
                const { token, refreshToken } = await this.issueSession(ctx, tokenPayload);
                return ctx.json({ message: "OAuth login successful", token, refreshToken }, 200);
            } catch (error) {
                console.error("Apple OAuth error:", error);
                return ctx.json({ error: "Apple OAuth failed" }, 500);
            }
        }
    );
    
    public readonly logout = this.factory.createHandlers(describeRoute({
        summary: "User Logout",
        description: "Log out the user (invalidate session).",
        tags: ["Auth"],
        responses: {
            200: { description: "Logout successful" },
        }
    }), async (ctx) => {
        const body = await ctx.req.json().catch(() => ({}));
        const refreshToken = typeof body?.refreshToken === "string" ? body.refreshToken : getCookie(ctx, "refresh_token");
        if (refreshToken) {
            try {
                const refreshPayload = await JwtUtils.verifyRefreshToken(refreshToken);
                await this.tokenRepository.deleteToken(refreshToken, refreshPayload?.userId);
            } catch (error) {
                console.error("Logout session invalidation error:", error);
            }
        }

        const authHeader = ctx.req.header("Authorization");
        if (authHeader?.startsWith("Bearer ")) {
            const accessToken = authHeader.slice("Bearer ".length).trim();
            const payload = await JwtUtils.verifyAccessToken(accessToken);
            if (payload?.jti && payload.exp && payload.userId) {
                try {
                    await this.tokenRepository.revokeAccessToken(
                        payload.userId,
                        payload.jti,
                        new Date(payload.exp * 1000),
                    );
                } catch (error) {
                    console.error("Failed to revoke access token:", error);
                }
            }
        }

        deleteCookie(ctx, "refresh_token", { path: "/auth" });
        deleteCookie(ctx, "refresh_token", { path: "/auth/refresh" });
        return ctx.json({ message: 'logout success' });
    })
    
    private readonly refreshHandler = async (ctx: any) => {
        ctx.header("Cache-Control", "no-store");
        const body = ctx.req.method === "POST" ? await ctx.req.json().catch(() => ({})) : {};
        const oldRefreshToken = typeof body?.refreshToken === "string" ? body.refreshToken : getCookie(ctx, "refresh_token");
        if (!oldRefreshToken) {
            return ctx.json({ error: "Refresh token not found" }, 401);
        }

        const payload = await JwtUtils.verifyRefreshToken(oldRefreshToken);
        if (!payload?.userId || !payload.email) {
            return ctx.json({ error: "Invalid refresh token" }, 401);
        }

        const session = await this.tokenRepository.getValidSessionForUser(payload.userId, oldRefreshToken);
        if (!session) {
            return ctx.json({ error: "Invalid refresh token" }, 401);
        }

        const refreshToken = await JwtUtils.generateRefreshToken(payload);
        const newSessionId = await this.tokenRepository.updateToken(
            refreshToken,
            payload.userId,
            ctx.req.header("User-Agent") || "Unknown",
            session.id,
            session.hash_token,
        );
        
        if (!newSessionId) {
            return ctx.json({ error: "Invalid refresh token" }, 401);
        }

        setCookie(ctx, "refresh_token", refreshToken, {
            httpOnly: true,
            secure: process.env.NODE_ENV === "production",
            sameSite: "lax",
            path: "/auth",
            maxAge: JwtUtils.REFRESH_TOKEN_EXP
        });

        const tokenPayload = {
            userId: payload.userId,
            email: payload.email
        };

        const token = await JwtUtils.generateAccessToken(tokenPayload);
        return ctx.json({ message: "Refresh token successful", token, refreshToken });
    };

    public readonly refreshToken = this.factory.createHandlers(describeRoute({
        summary: "Refresh Access Token",
        description: "Issue a new access token using a valid refresh token cookie.",
        tags: ["Auth"],
        responses: {
            200: { description: "Token refreshed successfully" },
            401: { description: "Invalid or missing refresh token" },
        }
    }), this.refreshHandler);

    public readonly refreshTokenPost = this.factory.createHandlers(
        describeRoute({
            summary: "Refresh Access Token (POST)",
            description: "Issue a new access token using a valid refresh token in JSON or a cookie.",
            tags: ["Auth"],
            responses: {
                200: { description: "Token refreshed successfully" },
                401: { description: "Invalid or missing refresh token" },
            }
        }),
        this.refreshHandler
    );

    public readonly verifyEmail = this.factory.createHandlers(
        describeRoute({
            summary: "Verify Email",
            description: "Verify a user email with a one-time verification token.",
            tags: ["Auth"],
            responses: {
                200: { description: "Email verified successfully" },
                400: { description: "Invalid verification token" },
            }
        }),
        zValidator("json", z.object({ token: z.string().min(10) })),
        async (ctx) => {
            const { token } = ctx.req.valid("json");
            const user = await this.authRepository.consumeEmailVerificationToken(token);
            if (!user) {
                return ctx.json({ error: "Invalid or expired verification token" }, 400);
            }

            const tokenPayload: TokenPayload = { userId: user.id, email: user.email };
            const { token: accessToken, refreshToken } = await this.issueSession(ctx, tokenPayload);
            return ctx.json({
                message: "Email verified successfully",
                token: accessToken,
                refreshToken,
            }, 200);
        }
    );

    public readonly resendVerification = this.factory.createHandlers(
        describeRoute({
            summary: "Resend Verification Email",
            description: "Regenerate a verification token for users who are not yet verified.",
            tags: ["Auth"],
            responses: {
                200: { description: "Verification token regenerated" },
            }
        }),
        zValidator("json", z.object({ email: z.string().email() })),
        async (ctx) => {
            const { email } = ctx.req.valid("json");
            if (!this.verificationMailer.available()) return ctx.json({message: "L’activation par email est temporairement indisponible."}, 503);
            const { user } = await this.authRepository.findLoginAccount(email);
            if (!user || user.emailVerified) {
                return ctx.json({ message: "If the account exists, a verification email has been sent." }, 200);
            }

            try { await this.sendVerification(user); }
            catch { return ctx.json({message: "La livraison est temporairement indisponible."}, 503); }
            return ctx.json({message: "If the account exists, a verification email has been sent."}, 200);
        }
    );
    
}

export default AuthController;
