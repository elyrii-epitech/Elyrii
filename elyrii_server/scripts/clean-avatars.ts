import { readdir, stat, unlink } from "node:fs/promises";
import { db } from "../config/db.config";
import { userTable } from "../config/db/user.table";
import { AVATAR_FILE_NAME, AVATAR_UPLOAD_DIR, avatarFileName } from "../utils/avatar-files";

// Lists the uploaded pictures that no account uses. Deletes them only with --delete.
// Uses the same DB_* and AVATAR_UPLOAD_DIR settings as the server, which can keep running.
const options = process.argv.slice(2);
if (options.some(option => option !== "--delete")) {
    console.error("Usage: clean-avatars.ts [--delete]");
    process.exit(1);
}

const names = (await readdir(AVATAR_UPLOAD_DIR)).filter(name => AVATAR_FILE_NAME.test(name));
const accounts = await db.select({pfp: userTable.pfp}).from(userTable);
if (!accounts.length) {
    // Every picture would look unused.
    console.error("This database has no accounts. Check the DB_* settings.");
    process.exit(1);
}

const used = new Set(accounts.map(account => avatarFileName(account.pfp)));
// An upload writes its file just before the database, so a recent file may still get its account.
const anHourAgo = Date.now() - 60 * 60 * 1000;
const unused: string[] = [];
let recent = 0;
for (const name of names) {
    if (used.has(name)) continue;
    const file = await stat(`${AVATAR_UPLOAD_DIR}/${name}`).catch(() => null);
    if (!file) continue; // The server has just deleted it.
    if (file.mtimeMs > anHourAgo) recent++;
    else unused.push(name);
}

for (const name of unused) console.log(name);
console.log(`${unused.length} of ${names.length} pictures are not used by any account.`);
if (recent) console.log(`Left out because they are less than an hour old: ${recent}. Run this again later.`);
if (!options.length) {
    if (unused.length) console.log("Nothing was deleted. Add --delete to delete them.");
    process.exit(0);
}

let failed = 0;
for (const name of unused) {
    await unlink(`${AVATAR_UPLOAD_DIR}/${name}`).catch(error => {
        failed++;
        console.error(`${name}: ${error.code}`);
    });
}
console.log(`${unused.length - failed} deleted${failed ? `, ${failed} failed` : ""}.`);
process.exit(failed ? 1 : 0);
