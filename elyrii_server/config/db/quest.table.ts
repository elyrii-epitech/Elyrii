import { pgTable, uuid, text, timestamp, jsonb, index, integer, boolean } from "drizzle-orm/pg-core";
import { userTable } from "./user.table";

export const generationRequestsTable = pgTable("quest_generation_requests", {
    requestId: uuid("request_id").primaryKey(),
    userId: uuid("user_id").notNull().references(() => userTable.id, {onDelete: "cascade"}),
    fulfilled: boolean("fulfilled").notNull().default(false),
    requestedAt: timestamp("requested_at", {withTimezone: true}),
}, table => [index("quest_generation_requests_user_idx").on(table.userId)]);

export const challengesTable = pgTable("challenges", {
    id: uuid("id").primaryKey().defaultRandom(),
    title: text("title").notNull(),
    description: text("description"),
    source: text("source").notNull(), // 'AI' | 'SYSTEM'
    rewardPoints: integer("reward_points").notNull().default(50),
    conditions: jsonb("conditions").notNull(),
    aggregator: text("aggregator").notNull().default('ALL'),
    constraints: jsonb("constraints"),
    createdAt: timestamp("created_at").defaultNow(),
    updatedAt: timestamp("updated_at").defaultNow().$onUpdate(() => new Date()),
});

export const userChallengesTable = pgTable("user_challenges", {
    id: uuid("id").primaryKey().defaultRandom(),
    userId: uuid("user_id").notNull(),
    challengeId: uuid("challenge_id").references(() => challengesTable.id).notNull(),
    status: text("status").notNull().default('PENDING'), // PENDING, ACTIVE, COMPLETED, SKIPPED, EXPIRED, REJECTED
    progress: jsonb("progress"), // Store current progress state
    createdAt: timestamp("created_at").defaultNow(),
    updatedAt: timestamp("updated_at").defaultNow().$onUpdate(() => new Date()),
    completedAt: timestamp("completed_at"),
    rewardGrantedAt: timestamp("reward_granted_at"),
}, (table) => [
    index("user_challenges_user_id_idx").on(table.userId),
    index("user_challenges_status_idx").on(table.status),
]);

export type Challenge = typeof challengesTable.$inferSelect;
export type NewChallenge = typeof challengesTable.$inferInsert;
export type UserChallenge = typeof userChallengesTable.$inferSelect;
export type NewUserChallenge = typeof userChallengesTable.$inferInsert;
