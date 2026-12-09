# SRE Agent: upgrade guide for Docker installs

Applies to: SRE Agent 1.2.x on Docker Compose (the setup in `teammate-docker-host-setup.md`).
Latest version: **1.2.4**.

## 1. What you need

| Item | SyberViz | AA Solutions |
|---|---|---|
| Image archive | `sre-agent-image-1.2.4-amd64.tar.gz` (or `-arm64`) | the same file name, from the AA release |
| Image name after loading | `sre-agent:1.2.4` | `sre-agent-aa:1.2.4` |
| `SRE_AGENT_IMAGE` in `.env` | `sre-agent` (default) | `sre-agent-aa` |
| Checksum file | `SHA256SUMS` | `SHA256SUMS` |

Use the files of **one** brand. The two brands have the same file names but different content. Do not mix them.

## 2. Rules

Follow these rules for every upgrade.

1. **Download from the release of your own brand.** Check every file with `sha256sum -c SHA256SUMS`. Do not use a file that fails.
2. **Back up the data volume before you start.** The agent also backs up its database when the version changes. This is a second copy, not a replacement.
3. **Decide the open approval cards first.** Approve or reject cards that wait for a person. After an upgrade, old approval links can stop working.
4. **Pin the version.** Set `SRE_AGENT_VERSION=1.2.4` in `.env`. Do not use `latest`.
5. **Change only the version line.** Keep `CONSOLE_URL`, `CONSOLE_AGENT_TOKEN`, `SRE_AGENT_IMAGE` and `DOCKER_GID` as they are.
6. **Run one container for one token.** Never start a second agent with the same `CONSOLE_AGENT_TOKEN`.
7. **Keep the data volume.** Never run `docker compose down -v`. The `-v` option deletes the data volume.
8. **Do not edit the image.** Do not change files inside the container. Change settings in the console or in `.env`.
9. **Update the console first when you want the new pages.** An agent on 1.2.4 works with an older console. The new pages (Decisions, Approvers, Guardrails, Sent to AI, Health) need the new console and the new agent.
10. **Check after the upgrade.** Run the checks in section 4. Do not stop before you see "all required checks passed".
11. **Upgrade in a quiet time.** The agent is stopped for about one minute. Errors in that time are read again when it starts.
12. **Keep the old image and the backup for 7 days.** You need them for a rollback.

## 3. Upgrade steps

Run all commands in the folder that holds your `compose.yaml` and `.env`.

### U1. Download and check the files
```bash
sha256sum -c SHA256SUMS --ignore-missing
```
Every line you use must say `OK`.

### U2. Note the current state
```bash
docker compose ps
docker compose exec sre-agent sre-agent version
grep -E '^(SRE_AGENT_VERSION|SRE_AGENT_IMAGE|DOCKER_GID)=' .env
```
Write down the version. You need it for a rollback.

### U3. Back up the data volume
```bash
docker run --rm -v sre-agent_sre-data:/data -v "$PWD":/backup debian:12-slim \
  tar czf /backup/sre-data-$(date +%F-%H%M).tgz -C /data .
ls -lh sre-data-*.tgz
```
If your volume has another name, find it with `docker volume ls`.

### U4. Load the new image
```bash
docker load -i sre-agent-image-1.2.4-amd64.tar.gz
docker images | grep 1.2.4
```
Use the `-arm64` file on an ARM server. The image name must match `SRE_AGENT_IMAGE` in `.env`.

### U5. Change the version
In `.env`, change the version line only:
```text
SRE_AGENT_VERSION=1.2.4
```

### U6. Start the new version
```bash
docker compose up -d
docker compose logs --tail 40 sre-agent
```
Look for `database backed up` (the agent backs up its database when the version changes) and `Application startup complete`.

## 4. Checks after the upgrade

```bash
docker compose ps                                   # status: Up (healthy)
docker compose exec sre-agent sre-agent version     # sre-agent 1.2.4
docker compose exec sre-agent sre-agent doctor      # no FAIL lines
docker compose exec sre-agent sre-agent run --list  # the list includes "monitor"
docker compose logs sre-agent | grep -c "monitor not installed"   # must be 0
```
Then look at the console:
1. The project shows **Online** and version **1.2.4**.
2. Health shows **Reading** logs and every log source **OK**.
3. Wait 3 minutes. No "Loop stalled" alert must come in Slack.
4. On Configuration, Agent tab, click **Send a test error**. A card must arrive in Slack. Use **Test** on each log source.

## 5. Rollback

Use this only if a check fails and you cannot fix it.

1. Stop the agent: `docker compose stop sre-agent`.
2. In `.env`, set `SRE_AGENT_VERSION` to the version you wrote down in U2. Load that image again if you removed it.
3. If the old version does not start, restore the data volume:
   ```bash
   docker run --rm -v sre-agent_sre-data:/data -v "$PWD":/backup debian:12-slim \
     sh -c "rm -rf /data/* /data/.[!.]* ; tar xzf /backup/<your-backup>.tgz -C /data"
   ```
4. Start the agent: `docker compose up -d`. Do the checks in section 4 again.
5. Tell the support team what failed. Send the output of `docker compose logs sre-agent` and `sre-agent doctor`.

## 6. Your compose file

The compose file must keep these lines for Docker log sources and file log sources:

```yaml
    group_add: ["${DOCKER_GID}"]          # the group of /var/run/docker.sock on the host
    volumes:
      - sre-data:/var/lib/sre-agent
      - /var/run/docker.sock:/var/run/docker.sock       # only if you use docker:<container> sources
      - /srv/app/.logs:/logs/app:ro                     # your log folder, read-only
```

- `DOCKER_GID` is the number you get from `stat -c %g /var/run/docker.sock` on the host.
- The Docker socket gives the container control of the host Docker. Mount it only when you use `docker:` sources.
- Keep `read_only: true`, `cap_drop: [ALL]` and `no-new-privileges`. The agent works with them.

## 7. From 1.2.1 to 1.2.4: what changes for you

- The monitor is found, so log sources start to work. Remove any workaround you added for "monitor not installed".
- Sources named `name@service` no longer raise a false "Loop stalled" alert.
- The image includes the Docker CLI, so `docker:<container>@service` sources work with the socket and the group.
- No change to `compose.yaml` is needed.
- The first start after the upgrade backs up the database to `/var/lib/sre-agent/backups/`. The 5 newest copies stay.

## 8. Problems and fixes

| Symptom | Cause | Fix |
|---|---|---|
| `monitor not installed, auto mode idle` | An old image (1.2.1 to 1.2.3 without the fix) is still running | `docker compose ps` shows the image. Set `SRE_AGENT_VERSION=1.2.4` and run `docker compose up -d` again |
| Console still shows the old version | The container did not restart, or the image name is wrong | `docker compose up -d --force-recreate`. Check `SRE_AGENT_IMAGE` |
| `Loop stalled` for a file source | The file does not exist, or the container cannot read it | Create the file. Mount the folder with `:ro`. Run `sre-agent doctor` |
| `Loop stalled` for a `docker:` source | The container name is wrong, or the group is wrong | Check the name with `docker ps`. Check `DOCKER_GID` |
| `cannot read logs (permission denied)` | The agent user is not in the socket group | Set `group_add` to the host group id and restart |
| `image platform does not match` | You loaded the wrong CPU file | Use `-amd64` for x86-64 and `-arm64` for ARM |
| Approve links do not work after the upgrade | The links are from before the upgrade | Use the buttons in the new card, or the console |
| New console pages are empty | The agent is not on 1.2.4, or the console is not updated | Upgrade the agent. Ask the console owner to update the console |

## 9. Versions

| Version | Notes |
|---|---|
| 1.2.1 | Packages and image carry compiled code only. Problem: the monitor is not found. |
| 1.2.4 | Fixes the monitor, the false stall alerts and Docker log sources. Adds the agent side of the new console pages. |

Versions 1.2.2 and 1.2.3 were not published. Go from 1.2.1 straight to 1.2.4.
