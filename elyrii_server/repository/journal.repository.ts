import { db } from "../config/db.config";
import {
    journalEntriesTable,
    journalEntryTagsTable,
    journalMediaTable,
    journalTagsTable,
    type JournalEntry,
    type JournalMedia,
    type JournalTag,
    type NewJournalEntry,
} from "../config/db/journal.table";
import { userTable } from "../config/db/user.table";
import { eq, and, gte, lte, isNull, lt, gt, or, asc, desc, sql } from "drizzle-orm";

export class DeletedJournalRequestError extends Error {}

class JournalRepository {
    constructor(private readonly database: typeof db = db) {}
    private normalizeTagName(name: string): string {
        return name.trim().toLowerCase();
    }

    async getEntries(
        userId?: string,
        startDate?: Date,
        endDate?: Date
    ): Promise<JournalEntry[]> {
        const conditions = [isNull(journalEntriesTable.deletedAt)];

        if (userId) {
            conditions.push(eq(journalEntriesTable.userId, userId));
        }
        if (startDate) {
            conditions.push(gte(journalEntriesTable.createdAt, startDate));
        }
        if (endDate) {
            conditions.push(lte(journalEntriesTable.createdAt, endDate));
        }

        const entries = await this.database.select().from(journalEntriesTable).where(and(...conditions));
        return entries || [];
    }

    async getPage(userId: string, limit: number, order: 'asc' | 'desc', cursor?: {createdAt: Date, id: string}, startDate?: Date, endDate?: Date) {
        const base = [eq(journalEntriesTable.userId, userId), isNull(journalEntriesTable.deletedAt)];
        if (startDate) base.push(gte(journalEntriesTable.createdAt, startDate));
        if (endDate) base.push(lte(journalEntriesTable.createdAt, endDate));
        const conditions = [...base];
        const createdMilliseconds = sql<Date>`date_trunc('milliseconds', ${journalEntriesTable.createdAt})`;
        const compare = order === 'asc' ? gt : lt;
        const sort = order === 'asc' ? asc : desc;
        if (cursor) {
            // SQL expressions lack the timestamp column's Date encoder. Bind
            // UTC text explicitly so node-postgres cannot serialize local time
            // into this timestamp-without-time-zone comparison.
            const cursorDate = sql`${cursor.createdAt.toISOString()}::timestamp`;
            conditions.push(or(compare(createdMilliseconds, cursorDate), and(eq(createdMilliseconds, cursorDate), compare(journalEntriesTable.id, cursor.id)))!);
        }
        return this.database.transaction(async tx => {
            const rows = await tx.select().from(journalEntriesTable).where(and(...conditions)).orderBy(sort(createdMilliseconds), sort(journalEntriesTable.id)).limit(limit + 1);
            const [{count} = {count: 0}] = await tx.select({count: sql<number>`count(*)::int`}).from(journalEntriesTable).where(and(...base));
            const entries = rows.slice(0, limit);
            const last = entries.at(-1);
            return {entries, totalCount: count, nextCursor: rows.length > limit && last?.createdAt ? {createdAt: last.createdAt.toISOString(), id: last.id} : null};
        }, {isolationLevel: 'repeatable read', accessMode: 'read only'});
    }

    public async getEntryById(_id: string): Promise<JournalEntry | null> {
        const [entry] = await this.database.select().from(journalEntriesTable).where(eq(journalEntriesTable.id, _id)).limit(1);
        return entry || null;
    }

    public async getEntryByIdForUser(_id: string, userId: string): Promise<JournalEntry | null> {
        const [entry] = await this.database
            .select()
            .from(journalEntriesTable)
            .where(and(
                eq(journalEntriesTable.id, _id),
                eq(journalEntriesTable.userId, userId),
                isNull(journalEntriesTable.deletedAt),
            ))
            .limit(1);
        return entry || null;
    }

    public async createEntry(data: NewJournalEntry): Promise<JournalEntry> {
        if (!data.userId || !data.title) {
            throw new Error('User ID and title are required');
        }

        const entry = await this.database.transaction(async (tx) => {
            await tx.select({ id: userTable.id }).from(userTable).where(eq(userTable.id, data.userId)).for("update");
            const result = await tx.insert(journalEntriesTable).values(data).returning();
            if (!result || result.length === 0) {
                tx.rollback();
                throw new Error('Failed to create journal entry');
            }
            const created = result[0];
            if (!created) {
                tx.rollback();
                throw new Error('Failed to create journal entry');
            }
            return created;
        });

        if (!entry) {
            throw new Error('Failed to create journal entry');
        }
        return { ...entry, id: entry.id, createdAt: entry.createdAt ?? new Date() } as JournalEntry;
    }

    public async createEntryWithRelations(data: NewJournalEntry & { tags?: string[] | null }): Promise<JournalEntry & {wasCreated: boolean}> {
        if (!data.userId || !data.title) {
            throw new Error('User ID and title are required');
        }

        const entry = await this.database.transaction(async (tx) => {
            await tx.select({ id: userTable.id }).from(userTable).where(eq(userTable.id, data.userId)).for("update");
            const result = await tx.insert(journalEntriesTable).values({
                userId: data.userId,
                title: data.title,
                content: data.content,
                mood: data.mood,
                clientRequestId: data.clientRequestId,
            }).onConflictDoNothing({ target: [journalEntriesTable.userId, journalEntriesTable.clientRequestId] }).returning();
            if (!result || result.length === 0) {
                if (data.clientRequestId) {
                    const [existing] = await tx.select().from(journalEntriesTable).where(and(
                        eq(journalEntriesTable.userId, data.userId),
                        eq(journalEntriesTable.clientRequestId, data.clientRequestId),
                    )).limit(1);
                    if (existing && !existing.deletedAt) return {entry: existing, wasCreated: false};
                    if (existing?.deletedAt) throw new DeletedJournalRequestError('The original note was deleted');
                }
                tx.rollback();
                throw new Error('Failed to create journal entry');
            }

            const createdEntry = result[0];
            if (!createdEntry) {
                tx.rollback();
                throw new Error('Failed to create journal entry');
            }
            if (data.tags && data.tags.length > 0) {
                await this.setEntryTagsForUser(createdEntry.id, data.userId, data.tags, tx);
            }

            return {entry: createdEntry, wasCreated: true};
        });

        return { ...entry.entry, createdAt: entry.entry.createdAt ?? new Date(), wasCreated: entry.wasCreated };
    }

    async updateEntry(_id: string, data: Partial<JournalEntry>): Promise<JournalEntry> {
        return await this.database.transaction(async (tx) => {
            const [existing] = await tx.select().from(journalEntriesTable)
                .where(eq(journalEntriesTable.id, _id))
                .limit(1).for("update");

            if (!existing) {
                throw new Error('Journal entry not found');
            }

            const updatePayload: Partial<JournalEntry> = {};
            if (data.title !== undefined && data.title !== existing.title) 
                updatePayload.title = data.title;
            if (data.content !== undefined && data.content !== existing.content) 
                updatePayload.content = data.content;
            if (data.mood !== undefined && data.mood !== existing.mood) 
                updatePayload.mood = data.mood;
            if (data.deletedAt !== undefined && data.deletedAt !== existing.deletedAt)
                updatePayload.deletedAt = data.deletedAt;

            if (Object.keys(updatePayload).length === 0 && data.deletedAt === undefined) {
                return existing as JournalEntry;
            }

            const [updated] = await tx.update(journalEntriesTable)
                .set(updatePayload)
                .where(eq(journalEntriesTable.id, _id))
                .returning();

            if (!updated) {
                tx.rollback();
                throw new Error('Failed to update journal entry');
            }

            return updated as JournalEntry;
        });
    }

    async updateEntryForUser(_id: string, userId: string, data: Partial<JournalEntry>): Promise<JournalEntry> {
        return await this.database.transaction(async (tx) => {
            await tx.select({ id: userTable.id }).from(userTable).where(eq(userTable.id, userId)).for("update");
            const [existing] = await tx
                .select()
                .from(journalEntriesTable)
                .where(and(
                    eq(journalEntriesTable.id, _id),
                    eq(journalEntriesTable.userId, userId),
                    isNull(journalEntriesTable.deletedAt),
                ))
                .limit(1).for("update");

            if (!existing) {
                throw new Error('Journal entry not found');
            }

            const updatePayload: Partial<JournalEntry> = {};
            if (data.title !== undefined && data.title !== existing.title)
                updatePayload.title = data.title;
            if (data.content !== undefined && data.content !== existing.content)
                updatePayload.content = data.content;
            if (data.mood !== undefined && data.mood !== existing.mood)
                updatePayload.mood = data.mood;
            if (data.deletedAt !== undefined && data.deletedAt !== existing.deletedAt)
                updatePayload.deletedAt = data.deletedAt;

            if (Object.keys(updatePayload).length === 0) {
                return existing as JournalEntry;
            }

            const [updated] = await tx
                .update(journalEntriesTable)
                .set(updatePayload)
                .where(and(
                    eq(journalEntriesTable.id, _id),
                    eq(journalEntriesTable.userId, userId),
                ))
                .returning();

            if (!updated) {
                tx.rollback();
                throw new Error('Failed to update journal entry');
            }

            return updated as JournalEntry;
        });
    }

    async updateEntryWithRelationsForUser(
        _id: string,
        userId: string,
        data: Partial<JournalEntry>,
        tags?: string[] | null,
    ): Promise<JournalEntry> {
        return await this.database.transaction(async (tx) => {
            await tx.select({ id: userTable.id }).from(userTable).where(eq(userTable.id, userId)).for("update");
            const [existing] = await tx
                .select()
                .from(journalEntriesTable)
                .where(and(
                    eq(journalEntriesTable.id, _id),
                    eq(journalEntriesTable.userId, userId),
                    isNull(journalEntriesTable.deletedAt),
                ))
                .limit(1).for("update");

            if (!existing) {
                throw new Error('Journal entry not found');
            }

            const updatePayload: Partial<JournalEntry> = {};
            if (data.title !== undefined && data.title !== existing.title)
                updatePayload.title = data.title;
            if (data.content !== undefined && data.content !== existing.content)
                updatePayload.content = data.content;
            if (data.mood !== undefined && data.mood !== existing.mood)
                updatePayload.mood = data.mood;
            if (data.deletedAt !== undefined && data.deletedAt !== existing.deletedAt)
                updatePayload.deletedAt = data.deletedAt;

            if (tags !== undefined) {
                await this.setEntryTagsForUser(_id, userId, tags, tx);
            }

            if (Object.keys(updatePayload).length === 0) {
                return existing as JournalEntry;
            }

            const [updated] = await tx
                .update(journalEntriesTable)
                .set(updatePayload)
                .where(and(
                    eq(journalEntriesTable.id, _id),
                    eq(journalEntriesTable.userId, userId),
                ))
                .returning();

            if (!updated) {
                tx.rollback();
                throw new Error('Failed to update journal entry');
            }

            return updated as JournalEntry;
        });
    }

    async setEntryTagsForUser(
        entryId: string,
        userId: string,
        tags: string[] | null,
        tx: any = this.database,
    ): Promise<void> {
        const [entry] = await tx
            .select({ id: journalEntriesTable.id })
            .from(journalEntriesTable)
            .where(and(
                eq(journalEntriesTable.id, entryId),
                eq(journalEntriesTable.userId, userId),
                isNull(journalEntriesTable.deletedAt),
            ))
            .limit(1);

        if (!entry) {
            throw new Error("Journal entry not found");
        }

        await tx.delete(journalEntryTagsTable).where(eq(journalEntryTagsTable.entryId, entryId));

        if (!tags || tags.length === 0) {
            return;
        }

        for (const tagNameRaw of tags) {
            const tagName = this.normalizeTagName(tagNameRaw);
            if (!tagName) continue;

            let [tag] = await tx
                .select()
                .from(journalTagsTable)
                .where(and(
                    eq(journalTagsTable.userId, userId),
                    eq(journalTagsTable.name, tagName),
                ))
                .limit(1);

            if (!tag) {
                const createdTags = await tx
                    .insert(journalTagsTable)
                    .values({ userId, name: tagName })
                    .returning();
                tag = createdTags[0];
            }

            if (!tag) continue;

            await tx.insert(journalEntryTagsTable).values({
                entryId,
                tagId: tag.id,
            });
        }
    }

    async getTagsForUser(userId: string): Promise<JournalTag[]> {
        return this.database
            .select()
            .from(journalTagsTable)
            .where(eq(journalTagsTable.userId, userId));
    }

    async createTagForUser(userId: string, name: string): Promise<JournalTag> {
        const normalized = this.normalizeTagName(name);
        if (!normalized) {
            throw new Error("Tag name is required");
        }

        const [existing] = await this.database
            .select()
            .from(journalTagsTable)
            .where(and(
                eq(journalTagsTable.userId, userId),
                eq(journalTagsTable.name, normalized),
            ))
            .limit(1);

        if (existing) return existing;

        const [created] = await this.database
            .insert(journalTagsTable)
            .values({ userId, name: normalized })
            .returning();

        if (!created) {
            throw new Error("Failed to create tag");
        }
        return created;
    }

    async updateTagForUser(tagId: string, userId: string, name: string): Promise<JournalTag> {
        const normalized = this.normalizeTagName(name);
        if (!normalized) {
            throw new Error("Tag name is required");
        }

        const [updated] = await this.database
            .update(journalTagsTable)
            .set({ name: normalized })
            .where(and(
                eq(journalTagsTable.id, tagId),
                eq(journalTagsTable.userId, userId),
            ))
            .returning();

        if (!updated) {
            throw new Error("Tag not found");
        }
        return updated;
    }

    async deleteTagForUser(tagId: string, userId: string): Promise<void> {
        const [tag] = await this.database
            .select({ id: journalTagsTable.id })
            .from(journalTagsTable)
            .where(and(
                eq(journalTagsTable.id, tagId),
                eq(journalTagsTable.userId, userId),
            ))
            .limit(1);

        if (!tag) {
            throw new Error("Tag not found");
        }

        await this.database.delete(journalEntryTagsTable).where(eq(journalEntryTagsTable.tagId, tagId));
        await this.database.delete(journalTagsTable).where(eq(journalTagsTable.id, tagId));
    }

    async addMediaForEntry(entryId: string, userId: string, url: string, type?: string): Promise<JournalMedia> {
        const [entry] = await this.database
            .select({ id: journalEntriesTable.id })
            .from(journalEntriesTable)
            .where(and(
                eq(journalEntriesTable.id, entryId),
                eq(journalEntriesTable.userId, userId),
                isNull(journalEntriesTable.deletedAt),
            ))
            .limit(1);

        if (!entry) {
            throw new Error("Journal entry not found");
        }

        const [created] = await this.database
            .insert(journalMediaTable)
            .values({ entryId, url, type: type ?? null })
            .returning();

        if (!created) {
            throw new Error("Failed to add media");
        }
        return created;
    }

    async listMediaForEntry(entryId: string, userId: string): Promise<JournalMedia[]> {
        const [entry] = await this.database
            .select({ id: journalEntriesTable.id })
            .from(journalEntriesTable)
            .where(and(
                eq(journalEntriesTable.id, entryId),
                eq(journalEntriesTable.userId, userId),
                isNull(journalEntriesTable.deletedAt),
            ))
            .limit(1);

        if (!entry) {
            throw new Error("Journal entry not found");
        }

        return this.database
            .select()
            .from(journalMediaTable)
            .where(eq(journalMediaTable.entryId, entryId));
    }

    async deleteMediaForEntry(entryId: string, userId: string, mediaId: string): Promise<void> {
        const [entry] = await this.database
            .select({ id: journalEntriesTable.id })
            .from(journalEntriesTable)
            .where(and(
                eq(journalEntriesTable.id, entryId),
                eq(journalEntriesTable.userId, userId),
                isNull(journalEntriesTable.deletedAt),
            ))
            .limit(1);

        if (!entry) {
            throw new Error("Journal entry not found");
        }

        const [deleted] = await this.database
            .delete(journalMediaTable)
            .where(and(
                eq(journalMediaTable.id, mediaId),
                eq(journalMediaTable.entryId, entryId),
            ))
            .returning();

        if (!deleted) {
            throw new Error("Media not found");
        }
    }
    
    async softDeleteEntry(_id: string): Promise<boolean> {
        return await this.database.transaction(async (tx) => {
            const [updated] = await tx.update(journalEntriesTable)
                .set({ deletedAt: new Date() })
                .where(eq(journalEntriesTable.id, _id))
                .returning();
            
            if (!updated) {
                throw new Error('Failed to soft delete journal entry');
            }
            return true;
        });
    }

    async softDeleteEntryForUser(_id: string, userId: string): Promise<boolean> {
        return await this.database.transaction(async (tx) => {
            await tx.select({ id: userTable.id }).from(userTable).where(eq(userTable.id, userId)).for("update");
            const [updated] = await tx
                .update(journalEntriesTable)
                .set({ deletedAt: new Date() })
                .where(and(
                    eq(journalEntriesTable.id, _id),
                    eq(journalEntriesTable.userId, userId),
                    isNull(journalEntriesTable.deletedAt),
                ))
                .returning();

            if (!updated) {
                throw new Error('Failed to soft delete journal entry');
            }
            return true;
        });
    }
}

export default JournalRepository;
