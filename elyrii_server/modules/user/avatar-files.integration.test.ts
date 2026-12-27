import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { mkdir, readdir, unlink, utimes } from "node:fs/promises";
import { db } from "../../config/db.config";
import { userTable } from "../../config/db/user.table";
import AuthRepository from "../../repository/auth.repository";
import { eq, inArray, sql } from "drizzle-orm";
import { Pool } from "pg";

const connected = Bun.env.AUTH_PROFILE_MOOD_INTEGRATION === "1" ? describe : describe.skip;
connected("uploaded pictures through the running API", () => {
    const base = Bun.env.MOBILE_TEST_API_URL!;
    const folder = Bun.env.AVATAR_UPLOAD_DIR!;
    const password = "Secret123";
    const presetAvatar = "https://api.dicebear.com/9.x/adventurer/png?seed=Fixture";
    const created: string[] = [];
    type Account = { id: string; token: string };

    async function newAccount(): Promise<Account> {
        const email = `avatar-${crypto.randomUUID()}@example.test`;
        const { id } = (await new AuthRepository().createUser({
            email, password, firstName: "Avatar", lastName: "Fixture", age: 25, emailVerified: true,
        }))!;
        created.push(id);
        const response = await fetch(`${base}/auth/login`, {
            method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify({email, password}),
        });
        expect(response.status).toBe(200);
        return {id, token: (await response.json() as any).token};
    }
    function sendPicture(owner: Account) {
        const body = new FormData();
        body.append("avatar", new File([crypto.getRandomValues(new Uint8Array(64))], "me.png", {type: "image/png"}));
        return fetch(`${base}/user/avatar`, {method: "POST", headers: {Authorization: `Bearer ${owner.token}`}, body});
    }
    async function upload(owner: Account, stays = true): Promise<string> {
        const response = await sendPicture(owner);
        const value = await response.json() as any;
        expect(response.status, JSON.stringify(value)).toBe(201);
        expect(value.user).toMatchObject({id: owner.id, pfp: value.pfp});
        if (stays) expect(await pictureStatus(value.pfp)).toBe(200);
        return value.pfp;
    }
    async function send(owner: Account, method: string, path: string, body: unknown) {
        const response = await fetch(base + path, {
            method, headers: {Authorization: `Bearer ${owner.token}`, "Content-Type": "application/json"}, body: JSON.stringify(body),
        });
        return {status: response.status, value: await response.json() as any};
    }
    async function saveProfile(owner: Account, body: unknown) {
        const { status, value } = await send(owner, "PUT", "/user/me", body);
        expect(status, JSON.stringify(value)).toBe(200);
        return value;
    }
    const deleteAccount = (owner: Account, secret = password) => send(owner, "DELETE", "/user/account", {password: secret});
    // Same server whatever the host of the saved address, and nobody is signed in.
    const pictureStatus = async (address: string) => (await fetch(base + new URL(address).pathname)).status;
    const fileOf = (address: string) => `${folder}/${address.split("/").at(-1)}`;
    const filesOf = async (owner: Account) => (await readdir(folder)).filter(name => name.startsWith(owner.id));
    async function leftover(userId: string, hours = 0) {
        const address = `${base}/uploads/avatars/${userId}-${crypto.randomUUID()}.jpg`;
        await Bun.write(fileOf(address), "left by an earlier version");
        await makeOlder(address, hours);
        return address;
    }
    async function makeOlder(address: string, hours: number) {
        const date = new Date(Date.now() - hours * 3_600_000);
        await utimes(fileOf(address), date, date);
    }

    beforeAll(async () => {
        if (new URL(base).hostname !== "127.0.0.1" || Bun.env.DB_HOST !== "127.0.0.1" ||
            Bun.env.DB_NAME !== "elyrii_frontend_test" || Bun.env.NODE_ENV !== "test" || !folder) {
            throw new Error("Only the disposable local integration database and folder are allowed");
        }
        await mkdir(folder, {recursive: true});
    });
    afterAll(async () => { await db.delete(userTable).where(inArray(userTable.id, created)); });

    test("a new upload deletes the previous picture", async () => {
        const owner = await newAccount();
        const first = await upload(owner), second = await upload(owner);
        expect(await pictureStatus(first)).toBe(404);
        expect(await pictureStatus(second)).toBe(200);
    });

    test("simultaneous uploads leave only the saved picture", async () => {
        const owner = await newAccount();
        const pictures = await Promise.all(Array.from({length: 8}, () => upload(owner, false)));
        const { pfp } = await saveProfile(owner, {bio: "Fixture"});
        expect(pictures).toContain(pfp);
        expect(await filesOf(owner)).toEqual([pfp.split("/").at(-1)]);
    });

    test("choosing an included avatar, or none, deletes the uploaded picture", async () => {
        const owner = await newAccount();
        for (const pfp of [presetAvatar, null]) {
            const picture = await upload(owner);
            expect((await saveProfile(owner, {pfp})).pfp).toBe(pfp);
            expect(await pictureStatus(picture)).toBe(404);
        }
    });

    test("saving the rest of the profile keeps the current picture", async () => {
        const owner = await newAccount();
        const picture = await upload(owner);
        // The app uploads the picture, then sends its address again with the other fields.
        const saved = await saveProfile(owner, {bio: "Fixture", pfp: picture});
        expect(saved).toMatchObject({bio: "Fixture", pfp: picture});
        expect(saved).not.toHaveProperty("previousPfp");
        await saveProfile(owner, {bio: "Without a picture"});
        // The same file after PUBLIC_URL changed.
        await saveProfile(owner, {pfp: `https://new-host.example${new URL(picture).pathname}`});
        expect(await pictureStatus(picture)).toBe(200);
    });

    test("an outdated profile form cannot bring back a deleted picture or delete the current one", async () => {
        const owner = await newAccount();
        const old = await upload(owner), current = await upload(owner);
        expect(await saveProfile(owner, {bio: "Written elsewhere", pfp: old})).toMatchObject({bio: "Written elsewhere", pfp: current});
        expect((await saveProfile(owner, {pfp: old})).pfp).toBe(current);
        expect(await pictureStatus(current)).toBe(200);
    });

    test("a profile form sent during an upload cannot bring back the replaced picture", async () => {
        const owner = await newAccount();
        const old = await upload(owner);
        const requestsWaiting = async (count: number) => {
            const waiting = sql`SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'`;
            while ((await db.execute(waiting)).rows.length < count) await Bun.sleep(5);
        };
        let newer!: Promise<string>, form!: Promise<any>;
        await db.transaction(async tx => {
            // Both requests wait for this lock, then PostgreSQL lets them continue in the same order.
            await tx.select({id: userTable.id}).from(userTable).where(eq(userTable.id, owner.id)).for("update");
            newer = upload(owner, false);
            await requestsWaiting(1);
            form = saveProfile(owner, {bio: "Written elsewhere", pfp: old});
            await requestsWaiting(2);
        });
        const current = await newer;
        expect(await form).toMatchObject({bio: "Written elsewhere", pfp: current});
        expect(await pictureStatus(current)).toBe(200);
    });

    test("another user's picture survives, whatever address an account saves", async () => {
        const victim = await newAccount(), other = await newAccount();
        const picture = await upload(victim);
        const { pathname } = new URL(picture);
        for (const pfp of [picture, `https://elsewhere.example${pathname}`, `${base}/uploads/avatars/${other.id}-/../${pathname.split("/").at(-1)}`]) {
            expect((await saveProfile(other, {pfp})).pfp).toBe(pfp);
            await upload(other);
            expect((await saveProfile(other, {pfp})).pfp).toBe(pfp);
            await saveProfile(other, {pfp: null});
            expect(await pictureStatus(picture)).toBe(200);
        }
        await saveProfile(other, {pfp: picture});
        expect((await deleteAccount(other)).status).toBe(200);
        expect(await pictureStatus(picture)).toBe(200);
    });

    test("deleting the account deletes all its pictures, and only with the right password", async () => {
        const owner = await newAccount(), other = await newAccount();
        const old = await leftover(owner.id), current = await upload(owner), foreign = await upload(other);
        expect((await deleteAccount(owner, "WrongSecret123")).status).toBe(401);
        for (const picture of [old, current]) expect(await pictureStatus(picture)).toBe(200);
        expect((await deleteAccount(owner)).status).toBe(200);
        for (const picture of [old, current]) expect(await pictureStatus(picture)).toBe(404);
        expect(await pictureStatus(foreign)).toBe(200);
    });

    test("an upload that ends after the account deletion leaves no file", async () => {
        const owner = await newAccount();
        const row = eq(userTable.id, owner.id);
        let response!: Promise<Response>;
        await db.transaction(async tx => {
            // The upload writes its file, then waits for this lock to save the address.
            await tx.select({id: userTable.id}).from(userTable).where(row).for("update");
            response = sendPicture(owner);
            while (!(await filesOf(owner)).length) await Bun.sleep(5);
            await tx.delete(userTable).where(row);
        });
        expect((await response).status).toBe(404);
        expect(await filesOf(owner)).toEqual([]);
    });

    test("a missing file, or one that cannot be deleted, does not fail the request", async () => {
        const owner = await newAccount();
        await unlink(fileOf(await upload(owner)));
        const blocked = fileOf(await upload(owner));
        // A folder in place of the file makes the deletion fail, even for root.
        await unlink(blocked);
        await mkdir(blocked);
        await unlink(fileOf(await upload(owner)));
        expect((await deleteAccount(owner)).status).toBe(200);
    });

    test("the cleanup script lists unused pictures, and deletes them only with --delete", async () => {
        async function clean(options: string[] = [], env = {}) {
            const child = Bun.spawn(["bun", "--no-env-file", "scripts/clean-avatars.ts", ...options],
                {stdout: "pipe", stderr: "pipe", env: {...Bun.env, ...env}});
            const [output, errors, code] = await Promise.all([new Response(child.stdout).text(), new Response(child.stderr).text(), child.exited]);
            return {code, text: output + errors};
        }
        const name = (address: string) => address.split("/").at(-1)!;
        const owner = await newAccount();
        const used = await upload(owner), replaced = await leftover(owner.id, 2), deletedAccount = await leftover(crypto.randomUUID(), 2);
        const uploading = await leftover(owner.id);
        await makeOlder(used, 2);
        const unrelated = `${folder}/notes.txt`;
        await Bun.write(unrelated, "not a picture");
        await utimes(unrelated, new Date(0), new Date(0));
        const all = [used, replaced, deletedAccount, uploading];

        const list = await clean();
        expect(list.code, list.text).toBe(0);
        for (const picture of [replaced, deletedAccount]) expect(list.text).toContain(name(picture));
        for (const kept of [name(used), name(uploading), "notes.txt"]) expect(list.text).not.toContain(kept);

        expect(await clean(["--delete", "--force"])).toMatchObject({code: 1, text: expect.stringContaining("Usage")});
        await db.execute(sql`CREATE DATABASE without_accounts`);
        const empty = new Pool({host: Bun.env.DB_HOST, port: Number(Bun.env.DB_PORT), user: Bun.env.DB_USER, password: Bun.env.DB_PASSWORD, database: "without_accounts"});
        await empty.query("CREATE TABLE users (pfp text)");
        await empty.end();
        expect(await clean(["--delete"], {DB_NAME: "without_accounts"})).toMatchObject({code: 1, text: expect.stringContaining("no accounts")});
        for (const picture of all) expect(await pictureStatus(picture)).toBe(200);

        const deletion = await clean(["--delete"]);
        expect(deletion.code, deletion.text).toBe(0);
        expect(await Promise.all(all.map(pictureStatus))).toEqual([200, 404, 404, 200]);
        expect(await Bun.file(unrelated).exists()).toBe(true);
    });
});
