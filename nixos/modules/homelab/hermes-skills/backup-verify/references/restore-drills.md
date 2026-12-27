# Restore drills

The user runs these; Hermes has no access to the backup data. Send one drill at a time, wait for the output, and record the result. Every drill restores to a scratch place and leaves the live service alone. Commands are for fish.

## Authentik (shikisha)

Loads the newest dump into a throwaway PostgreSQL and compares a row count with the live database.

```fish
set dump (sudo ls -t "/var/lib/nextcloud/data/patrick/files/Tech/Backups/Authentik (monthly)/" | head -1)
set major (sudo docker exec authentik-postgresql-1 postgres --version | string match -r '\d+' | head -1)
echo "$dump, PostgreSQL $major"

sudo docker run -d --name authentik-drill --network none -e POSTGRES_USER=authentik -e POSTGRES_PASSWORD=drill -e POSTGRES_DB=authentik postgres:$major-alpine
sleep 15
sudo cat "/var/lib/nextcloud/data/patrick/files/Tech/Backups/Authentik (monthly)/$dump" | sudo docker exec -i authentik-drill psql -q -v ON_ERROR_STOP=1 -U authentik authentik

for c in authentik-drill authentik-postgresql-1
    sudo docker exec $c psql -tA -U authentik authentik -c 'select count(*) from authentik_core_user'
end

sudo docker rm -f -v authentik-drill
```

Pass: the load reports no error, and the two counts are equal or differ only by users added since the dump. An error naming an extension means the live image is not plain PostgreSQL; use the live image instead.

## Immich (wopr)

The config paths are not in this repository, so find them first:

```fish
systemctl cat borgmatic@hetzner.service | grep -i config
```

Then, with that path in place of `CONFIG`:

```fish
sudo borgmatic --config CONFIG list --last 3
mkdir -p /tmp/borg-drill; cd /tmp/borg-drill
sudo borgmatic --config CONFIG extract --archive latest --path PATH/TO/ONE/ALBUM/FOLDER --destination /tmp/borg-drill
```

Compare a few files with the originals using `sha256sum`, open one photo, then delete `/tmp/borg-drill`. Do the Hetzner and Unraid targets separately. Also check that the newest archive includes a recent database dump: photos without the database restore as loose files.

Pass: checksums match, and the database dump is present and recent.

Confirm too that the Borg passphrase and key are stored somewhere other than wopr. Without them the copy is useless.

## Hermes (badgey)

```fish
set snap (sudo ls /.snapshots/hermes-agent | grep '^20' | tail -1)
sudo diff -rq /.snapshots/hermes-agent/$snap /var/lib/hermes-agent 2>/dev/null | wc -l
for db in (sudo find /.snapshots/hermes-agent/$snap -maxdepth 2 -name '*.db')
    sudo cp $db /tmp/drill.db; and sudo nix shell nixpkgs#sqlite -c sqlite3 /tmp/drill.db 'pragma integrity_check'
end
sudo rm -f /tmp/drill.db
```

Pass: every database prints `ok`. Some differing files are normal, because Hermes keeps writing.
