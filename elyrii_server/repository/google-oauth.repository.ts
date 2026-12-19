import { and, eq, sql } from 'drizzle-orm';
import { db } from '../config/db.config';
import { emailVerificationTokensTable, oauthAccountsTable, userTable } from '../config/db/schema';
import type { User } from '../config/db/user.table';
import type { OAuthProfile } from '../utils/oauth.utils';
import { GoogleOAuthError } from '../modules/auth/google-oauth.service';

function requireVerifiedEmail(user: User) {
    if (!user.emailVerified) {
        throw new GoogleOAuthError(403, 'GOOGLE_EMAIL_VERIFICATION_REQUIRED', 'Verify your Elyrii email before continuing with Google');
    }
}

export class GoogleOAuthRepository {
    /** A provider subject is authoritative; matching an email alone never links accounts. */
    async authenticate(profile: OAuthProfile, linkUserId?: string): Promise<User> {
        return db.transaction(async tx => {
            // Serialize Google requests for the same identity, including first-sign-in races.
            await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${'google:' + profile.providerUserId}, 0))`);
            const [linked] = await tx.select({ user: userTable }).from(oauthAccountsTable)
                .innerJoin(userTable, eq(userTable.id, oauthAccountsTable.userId))
                .where(and(eq(oauthAccountsTable.provider, 'google'), eq(oauthAccountsTable.providerUserId, profile.providerUserId))).limit(1);
            if (linked) {
                if (linkUserId && linked.user.id !== linkUserId) throw new GoogleOAuthError(409, 'GOOGLE_ALREADY_LINKED', 'Google account is already linked');
                if (!profile.emailVerified) requireVerifiedEmail(linked.user);
                return linked.user;
            }
            const email = profile.email.toLowerCase();
            await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${'google-email:' + email}, 0))`);
            let user;
            if (linkUserId) {
                [user] = await tx.select().from(userTable).where(eq(userTable.id, linkUserId)).limit(1);
                if (!user || user.email.toLowerCase() !== email) throw new GoogleOAuthError(409, 'GOOGLE_EMAIL_MISMATCH', 'Google email must match the signed-in account');
                if (!profile.emailVerified) requireVerifiedEmail(user);
            } else {
                const existing = await tx.select({ id: userTable.id }).from(userTable).where(sql`lower(${userTable.email}) = ${email}`).limit(1);
                if (existing.length) throw new GoogleOAuthError(409, 'GOOGLE_ACCOUNT_LINK_REQUIRED', 'Sign in to your existing Elyrii account before linking Google');
                if (!profile.emailVerified) {
                    // Never reserve a mailbox or attach a subject before the owner proves control.
                    throw new GoogleOAuthError(403, 'GOOGLE_EMAIL_SIGNUP_REQUIRED', 'Register and verify your email with Elyrii before linking Google');
                }
                [user] = await tx.insert(userTable).values({
                    email, password: await Bun.password.hash(crypto.randomUUID(), { algorithm: 'argon2id' }),
                    firstName: profile.firstName ?? 'Google', lastName: profile.lastName ?? 'User',
                    age: 18, emailVerified: true,
                }).onConflictDoNothing().returning();
                if (!user) throw new GoogleOAuthError(409, 'GOOGLE_ACCOUNT_LINK_REQUIRED', 'Sign in to your existing Elyrii account before linking Google');
            }
            await tx.insert(oauthAccountsTable).values({ userId: user.id, provider: 'google', providerUserId: profile.providerUserId, email });
            if (!user.emailVerified) {
                await tx.update(userTable).set({ emailVerified: true }).where(eq(userTable.id, user.id));
                await tx.delete(emailVerificationTokensTable).where(eq(emailVerificationTokensTable.userId, user.id));
            }
            return { ...user, emailVerified: true };
        });
    }
}
