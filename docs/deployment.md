# Deployment

Run every command from the repo root.

## Server

1. Point the domain at the server.
2. Copy `api-node/.env.example` to `api-node/.env`. Set `DB_PASSWORD` and `MINIO_PASSWORD` (`openssl rand -hex 24` for each) and `DOMAIN`.
3. Run `make deploy`. It starts Postgres, MinIO, the API, and Caddy for HTTPS.
4. Set the admin's login:

   ```sh
   docker compose exec api node scripts/set-admin.ts <10-digit phone> <6-digit PIN>
   ```

The admin app is not part of `make deploy` yet. It answers only the computer it runs on.

## App for the phone

```sh
make mobile-android-build API_URL=https://your-domain
```

Before installing on his phone, set up your own [signing key](https://docs.flutter.dev/deployment/android#sign-the-app)
and keep a copy: updates only install over an app signed with the same key.

## Phone notifications

The owner's phone is told about a new advance request, at 9 am of the money planned for that day, and at 6 pm if the day's attendance is not saved, and the employee's about the answer and when their salary is paid. This needs a free Firebase project. Without it everything else works, and requests show when the app is opened.

1. In the [Firebase console](https://console.firebase.google.com), create a project and add an Android app with the package name `np.byapar.byapar`.
2. Download `google-services.json` into `mobile/android/app/`, then build the app again. This file is not secret.
3. In the project settings, under Service accounts, generate a new private key. **This file is secret:** never commit or share it.
4. Put it in `api-node/.env` on the server as one line, then run `make deploy`:

   ```sh
   echo "FIREBASE_KEY=$(base64 -w0 KEY_FILE.json)" >> api-node/.env
   ```

   Remove the empty `FIREBASE_KEY=` line if there is one, and delete the downloaded key file.
5. Open the app on each phone and allow notifications.

The messages pass through Google. They never contain a name or an amount.

## Backups

`make db-export` saves the database and the bill photos now. For a nightly backup, with cron:

```
0 1 * * * /path/to/byapar/dockerServices/scripts/db-export.sh
```

Backups stay on the same machine, so also copy `dockerServices/backups/` somewhere else. To restore into an empty database:

```sh
docker compose exec -T db pg_restore -U byapar -d byapar --clean --if-exists < dockerServices/backups/FILE.dump
```

Then put the photos back:

```sh
docker compose run --rm -T --no-deps -v "$PWD/dockerServices/backups/photos:/backup:ro" --entrypoint sh minio -c '
  export MC_HOST_store="http://byapar:$MINIO_ROOT_PASSWORD@minio:9000"
  mc mb --ignore-existing store/byapar && mc mirror /backup store/byapar'
```
