import { afterEach, beforeEach, describe, expect, spyOn, test } from "bun:test";
import { mkdir, mkdtemp, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { avatarFileName, deleteReplacedAvatar, deleteUserAvatars, isReplacedAvatar } from "./avatar-files";

const user = crypto.randomUUID(), other = crypto.randomUUID();
const newName = (owner: string, extension = "png") => `${owner}-${crypto.randomUUID()}.${extension}`;
const addressOf = (name: string, host = "http://localhost:3000") => `${host}/uploads/avatars/${name}`;

let folder: string;
let log: ReturnType<typeof spyOn>;
beforeEach(async () => {
    folder = await mkdtemp(`${tmpdir()}/elyrii-avatar-files-`);
    log = spyOn(console, "error").mockImplementation(() => {});
});
afterEach(async () => {
    log.mockRestore();
    await rm(folder, {recursive: true});
});
async function save(name: string) {
    await Bun.write(`${folder}/${name}`, "fixture");
    return name;
}
const files = async () => (await readdir(folder)).sort();

describe("avatarFileName", () => {
    test("finds the file whatever the host, the prefix and the way the address is written", () => {
        for (const extension of ["jpg", "png", "webp", "gif"]) {
            const name = newName(user, extension);
            for (const address of [
                addressOf(name), addressOf(name, "https://api.example/behind/a/proxy"),
                `${addressOf(name)}?size=2#top`, addressOf(name.replaceAll("-", "%2D")),
            ]) expect(avatarFileName(address)).toBe(name);
        }
    });

    test("returns null for anything else", () => {
        for (const address of [
            null, undefined, "", newName(user), "https://api.dicebear.com/9.x/adventurer/png?seed=Fixture",
            addressOf(""), addressOf(newName(user, "svg")), addressOf(`${newName(user)}.txt`), addressOf("%E0%A4%A"),
            addressOf(`..%2F${newName(user)}`), addressOf(`${user}-..%2F${newName(other)}`),
        ]) expect(avatarFileName(address), String(address)).toBeNull();
    });

    test("answers at once for a very long address", () => {
        // A signed-in client chooses this value. A looser pattern needs minutes here.
        expect(avatarFileName(addressOf(`${user}-${"-".repeat(1_000_000)}`))).toBeNull();
    });
});

describe("deleteReplacedAvatar", () => {
    test("deletes the previous picture and nothing else", async () => {
        const previous = await save(newName(user)), current = await save(newName(user)), older = await save(newName(user));
        await deleteReplacedAvatar(user, addressOf(previous), addressOf(current), folder);
        expect(await files()).toEqual([current, older].sort());
        await deleteReplacedAvatar(user, addressOf(current), null, folder);
        expect(await files()).toEqual([older]);
    });

    test("keeps a file that is still the current picture", async () => {
        const name = await save(newName(user));
        await deleteReplacedAvatar(user, addressOf(name), addressOf(name, "https://new-host.example"), folder);
        await deleteReplacedAvatar(user, null, addressOf(name), folder);
        expect(await files()).toEqual([name]);
    });

    test("never deletes another user's picture", async () => {
        const name = await save(newName(other));
        for (const address of [addressOf(name), addressOf(name, "https://elsewhere.example"), addressOf(`${user}-/../${name}`), addressOf(`${user}-..%2F${name}`)]) {
            await deleteReplacedAvatar(user, address, null, folder);
        }
        expect(await files()).toEqual([name]);
    });

    test("ignores a missing file, and only logs the code of another error", async () => {
        const name = newName(user);
        await deleteReplacedAvatar(user, addressOf(name), null, folder);
        expect(log).not.toHaveBeenCalled();
        await mkdir(`${folder}/${name}`); // A folder cannot be deleted like a file, even by root.
        await deleteReplacedAvatar(user, addressOf(name), null, folder);
        expect(log.mock.calls).toEqual([[expect.stringMatching(/^\[Avatars\] Unused picture not deleted: E[A-Z]+$/)]]);
    });
});

describe("deleteUserAvatars", () => {
    test("deletes every picture of this user only", async () => {
        const kept = [await save(newName(other)), await save("notes.txt"), await save(`${user}-notes.txt`)];
        for (const extension of ["jpg", "png", "webp", "gif"]) await save(newName(user, extension));
        await deleteUserAvatars(user, folder);
        expect(await files()).toEqual(kept.sort());
    });

    test("does nothing without a folder, and continues after an error", async () => {
        await deleteUserAvatars(user, `${folder}/missing`);
        expect(log).not.toHaveBeenCalled();
        const blocked = newName(user);
        await mkdir(`${folder}/${blocked}`);
        for (let i = 0; i < 5; i++) await save(newName(user));
        await deleteUserAvatars(user, folder);
        expect(await files()).toEqual([blocked]);
        expect(log).toHaveBeenCalledTimes(1);
    });
});

test("isReplacedAvatar recognizes the user's own uploads, except the current one", () => {
    const old = addressOf(newName(user)), name = newName(user), current = addressOf(name);
    for (const picture of [current, null, "https://api.dicebear.com/9.x/adventurer/png"]) expect(isReplacedAvatar(user, old, picture)).toBe(true);
    for (const address of [current, addressOf(name, "https://new-host.example"), addressOf(newName(other)), "https://api.dicebear.com/9.x/adventurer/png", null, undefined]) {
        expect(isReplacedAvatar(user, address, current), String(address)).toBe(false);
    }
});
