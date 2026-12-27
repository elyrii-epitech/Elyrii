import { and, eq, sql } from 'drizzle-orm';
import { db } from '../config/db.config';
import { emailVerificationTokensTable, oauthAccountsTable, userTable } from '../config/db/schema';
import type { User } from '../config/db/user.table';
import { OAuthError, oauthLabels, type OAuthProfile } from '../utils/oauth.utils';

/** The same account rules for every provider. */
export class OAuthRepository {
    /** A provider subject is authoritative; matching an email alone never links accounts. */
    async authenticate(profile: OAuthProfile, linkUserId?: string): Promise<User> {
        const { provider, providerUserId } = profile;
        const label = oauthLabels[provider];
        const prefix = provider.toUpperCase();
        const requireVerifiedEmail = (user: User) => {
            if (!user.emailVerified) {
                throw new OAuthError(403, `${prefix}_EMAIL_VERIFICATION_REQUIRED`, `Verify your Elyrii email before continuing with ${label}`);
            }
        };
        const linkRequired = () => new OAuthError(409, `${prefix}_ACCOUNT_LINK_REQUIRED`, `Sign in to your existing Elyrii account before linking ${label}`);
        return db.transaction(async tx => {
            // Serialize requests for the same identity, including first-sign-in races.
            await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${`${provider}:${providerUserId}`}, 0))`);
            const [linked] = await tx.select({ user: userTable }).from(oauthAccountsTable)
                .innerJoin(userTable, eq(userTable.id, oauthAccountsTable.userId))
                .where(and(eq(oauthAccountsTable.provider, provider), eq(oauthAccountsTable.providerUserId, providerUserId))).limit(1);
            if (linked) {
                if (linkUserId && linked.user.id !== linkUserId) throw new OAuthError(409, `${prefix}_ALREADY_LINKED`, `${label} account is already linked`);
                // Without an address there is nothing to verify: the subject alone identifies a linked user.
                if (profile.email && !profile.emailVerified) requireVerifiedEmail(linked.user);
                return linked.user;
            }
            const email = profile.email?.toLowerCase();
            if (email) await tx.execute(sql`select pg_advisory_xact_lock(hashtextextended(${`${provider}-email:${email}`}, 0))`);
            let user;
            if (linkUserId) {
                [user] = await tx.select().from(userTable).where(eq(userTable.id, linkUserId)).limit(1);
                if (!user || user.email.toLowerCase() !== email) throw new OAuthError(409, `${prefix}_EMAIL_MISMATCH`, `${label} email must match the signed-in account`);
                if (!profile.emailVerified) requireVerifiedEmail(user);
            } else {
                if (email) {
                    const existing = await tx.select({ id: userTable.id }).from(userTable).where(sql`lower(${userTable.email}) = ${email}`).limit(1);
                    if (existing.length) throw linkRequired();
                }
                if (!email || !profile.emailVerified) {
                    // Never reserve a mailbox or attach a subject before the owner proves control.
                    throw new OAuthError(403, `${prefix}_EMAIL_SIGNUP_REQUIRED`, `Register and verify your email with Elyrii before linking ${label}`);
                }
                [user] = await tx.insert(userTable).values({
                    email, password: await Bun.password.hash(crypto.randomUUID(), { algorithm: 'argon2id' }),
                    firstName: profile.firstName || label, lastName: profile.lastName || 'User',
                    age: 18, emailVerified: true,
                }).onConflictDoNothing().returning();
                if (!user) throw linkRequired();
            }
            await tx.insert(oauthAccountsTable).values({ userId: user.id, provider, providerUserId, email });
            if (!user.emailVerified) {
                await tx.update(userTable).set({ emailVerified: true }).where(eq(userTable.id, user.id));
                await tx.delete(emailVerificationTokensTable).where(eq(emailVerificationTokensTable.userId, user.id));
            }
            return { ...user, emailVerified: true };
        });
    }
}
