import { readdir, unlink } from "node:fs/promises";

/** Where uploaded pictures are saved. The Compose files mount a volume on the default folder. */
export const AVATAR_UPLOAD_DIR = Bun.env.AVATAR_UPLOAD_DIR ?? "./uploads/avatars";

/**
 * `<user ID>-<random ID>.<extension>`: the only names the server saves, serves and deletes.
 * The exact lengths also keep it fast on the addresses that clients send, which can be very long.
 */
export const AVATAR_FILE_NAME = /^[0-9a-f-]{36}-[0-9a-f-]{36}\.(jpg|png|webp|gif)$/;

/**
 * The file name in a picture address, or null if it is not an uploaded picture.
 * The host is ignored, because it changes with `PUBLIC_URL` while the file stays the same.
 */
export function avatarFileName(address: string | null | undefined): string | null {
    try {
        const name = decodeURIComponent(new URL(address ?? "").pathname.split("/").at(-1)!);
        return AVATAR_FILE_NAME.test(name) ? name : null;
    } catch {
        return null; // Not a valid address.
    }
}

/** A client can save any address, even another user's picture: the name must start with their ID. */
function ownFileName(userId: string, address: string | null | undefined): string | null {
    const name = avatarFileName(address);
    return name?.startsWith(`${userId}-`) ? name : null;
}

/**
 * A picture that stays on the disk must not fail the request: `scripts/clean-avatars.ts` can
 * delete it later. File names contain user IDs, so only the error code is logged.
 */
function logFailure(error: unknown) {
    const code = (error as NodeJS.ErrnoException).code ?? "unknown error";
    if (code !== "ENOENT") console.error(`[Avatars] Unused picture not deleted: ${code}`);
}

/** True if the address is one of the user's own uploads and its file is gone. */
export async function isDeletedAvatar(userId: string, address: string | null | undefined, folder = AVATAR_UPLOAD_DIR) {
    const name = ownFileName(userId, address);
    return name !== null && !(await Bun.file(`${folder}/${name}`).exists());
}

/** Deletes the picture that `current` replaced, if it is one of the user's own uploads. */
export async function deleteReplacedAvatar(
    userId: string, previous: string | null, current: string | null, folder = AVATAR_UPLOAD_DIR,
) {
    const name = ownFileName(userId, previous);
    if (name && name !== avatarFileName(current)) await unlink(`${folder}/${name}`).catch(logFailure);
}

/** Deletes every picture of a deleted account, including older ones that are still on the disk. */
export async function deleteUserAvatars(userId: string, folder = AVATAR_UPLOAD_DIR) {
    const names = await readdir(folder).catch(logFailure) ?? [];
    for (const name of names) {
        if (AVATAR_FILE_NAME.test(name) && name.startsWith(`${userId}-`)) {
            await unlink(`${folder}/${name}`).catch(logFailure);
        }
    }
}
