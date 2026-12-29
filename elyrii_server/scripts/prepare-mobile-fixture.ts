// Disposable mobile tests use plain PostgreSQL. Follow Drizzle's migration order
// (some prefixes are shared) and leave pgvector coverage to test-context-db.sh.
import journal from "../migrations/meta/_journal.json";

if (Bun.env.DB_NAME !== "elyrii_frontend_test" || Bun.env.NODE_ENV !== "test" ||
    Bun.env.DB_HOST !== "127.0.0.1") {
    throw new Error("Disposable mobile fixture required");
}

const migrations: string[] = [];
for (const {tag} of journal.entries) {
    if (tag === "0004_memory_embeddings_jobs") continue;
    const sql = await Bun.file(`migrations/${tag}.sql`).text();
    migrations.push(tag === "0001_three_context_storage"
        ? sql.split("--> statement-breakpoint")
            .filter(statement => !statement.includes("CREATE EXTENSION IF NOT EXISTS vector") &&
                !statement.includes('"memory_embeddings"'))
            .join("\n")
        : sql);
}
await Bun.write(Bun.stdout, migrations.join("\n"));
