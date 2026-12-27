# Avatars

Users pick an avatar included in the app or upload their own picture. The server saves the
uploaded pictures as files. The database only keeps their address.

`docker-compose-vm.yml` and `elyrii_server/docker-compose.yml` both store these files in a
Docker volume, so they stay when the `server` container is recreated.

- **The first update is an exception.** Before this volume existed, the pictures were stored in
  the container itself. Follow [the steps below](#first-update-of-a-server-that-has-pictures)
  before you recreate it.
- **Deleting the volume deletes the pictures**, for example with `docker compose down -v`.
- **A database backup does not contain them.** Step 3 below also makes a backup, and step 5
  restores it.
- **In a folder named `Elyrii`, both files use the same volume**, `elyrii_avatar_data`, as they
  do for the database.

## First update of a server that has pictures

Recreating the old container deletes its pictures for good. Copy them out first, then into the
volume. This is only needed once.

Get the new version of the repository and run these commands from its root. Adapt the two
`docker compose` commands to the one you normally use:

- the same `-f` and `--env-file` options, for example with the
  [HTTPS setup](password-reset.md#https-for-a-vps-ip-or-domain);
- the same services, if you only update some of them;
- `elyrii_server/docker-compose.yml` if you run the server without the AI.

**1. Build the new version.** The server keeps running:

```bash
docker compose -f docker-compose-vm.yml build
```

**2. Stop the server**, so that nobody uploads a picture during the copy:

```bash
docker stop server
```

**3. Copy the pictures out**, to a folder outside the repository:

```bash
docker cp server:/app/uploads/. ~/elyrii-uploads
```

If Docker could not find `/app/uploads`, nobody has uploaded a picture since this container was
created. There is nothing to keep, so skip step 5.

Otherwise, check that the pictures are in `~/elyrii-uploads/avatars`: **the next step deletes the
old container**. To stop here instead, restart it with `docker start server`.

**4. Start the new version:**

```bash
docker compose -f docker-compose-vm.yml up -d
```

**5. Copy the pictures into the volume:**

```bash
docker cp ~/elyrii-uploads/. server:/app/uploads
```

**6. Check that they are all there:**

```bash
docker exec server ls uploads/avatars
```

Then delete `~/elyrii-uploads`, because it contains photos of your users.

Pictures lost in an earlier update do not come back. The app shows the Elyrii logo instead, until
the user chooses another avatar.
