import { and, eq, gt, lt, sql } from 'drizzle-orm';
import { db } from '../config/db.config';
import { passwordResetTable, tokenTable, userTable } from '../config/db/schema';
import type { PasswordResetStore } from '../modules/auth/password-reset.service';
import AuthRepository from './auth.repository';

export class PasswordResetRepository implements PasswordResetStore {
  private readonly accounts = new AuthRepository();

  async issue(email: string, tokenHash: string, expiresAt: Date, now: Date) {
    const { user } = await this.accounts.findLoginAccount(email);
    if (!user) return null;
    const [issued] = await db.insert(passwordResetTable).values({userId: user.id, tokenHash, expiresAt, createdAt: now}).onConflictDoUpdate({target: passwordResetTable.userId, set: {tokenHash, expiresAt, createdAt: now}, setWhere: lt(passwordResetTable.createdAt, new Date(now.getTime() - 60000))}).returning({id: passwordResetTable.userId});
    return issued ? user.email : null;
  }
  async valid(tokenHash: string, now: Date) {
    const [token] = await db.select({userId: passwordResetTable.userId}).from(passwordResetTable).where(and(eq(passwordResetTable.tokenHash, tokenHash), gt(passwordResetTable.expiresAt, now))).limit(1);
    return !!token;
  }
  async consume(tokenHash: string, password: string, now: Date) {
    return db.transaction(async tx => {
      const [consumed] = await tx.delete(passwordResetTable).where(and(eq(passwordResetTable.tokenHash, tokenHash), gt(passwordResetTable.expiresAt, now))).returning({userId: passwordResetTable.userId});
      if (!consumed) return false;
      // This timestamp also versions sessions. Always advance it, even if a server clock repeats or moves back.
      await tx.update(userTable).set({
        password,
        passwordChangedAt: sql`greatest(${now.toISOString()}::timestamptz, ${userTable.passwordChangedAt} + interval '1 millisecond')`,
      }).where(eq(userTable.id, consumed.userId));
      await tx.delete(tokenTable).where(eq(tokenTable.userId, consumed.userId));
      return true;
    });
  }
  async discard(tokenHash: string) { await db.delete(passwordResetTable).where(eq(passwordResetTable.tokenHash, tokenHash)); }
}
