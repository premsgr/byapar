#!/bin/sh
# Saves the database to dockerServices/backups/ (the newest 60 files) and copies new bill photos to backups/photos/.
set -eu
umask 077
cd "$(dirname "$0")/.."
mkdir -p backups/photos
file="backups/byapar-$(date +%F-%H%M%S).dump"
docker compose -f ../compose.yaml exec -T db pg_dump -U byapar -Fc byapar > "$file.part"
mv "$file.part" "$file"
ls -1t backups/*.dump | tail -n +61 | xargs -r rm --
# After the database, so every photo it mentions already exists.
docker compose -f ../compose.yaml run --rm -T --no-deps -u "$(id -u):$(id -g)" -v "$PWD/backups/photos:/backup" \
  --entrypoint sh minio -c 'export MC_CONFIG_DIR=/tmp/mc MC_HOST_store="http://byapar:$MINIO_ROOT_PASSWORD@minio:9000"
    mc mb -q --ignore-existing store/byapar && mc mirror -q store/byapar /backup'
echo "Saved $file and photos/"
