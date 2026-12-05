# Public XMPP room mirror

Clients fetch a static compressed snapshot from
`https://xmpp.de/api/public-rooms/rooms.json.gz` and search it locally. Neither
the upstream service nor xmpp.de receives client search terms. The directory
contains public room metadata indexed by search.jabber.network, not every XMPP
room, private message or XMPP user.

The upstream's documented complete-list API permits full downloads for local
filtering: <https://search.jabber.network/docs/api>. The collector paginates by
address, waits between pages, honors HTTP 429 backoff, limits response sizes and
rejects malformed, empty or suspiciously incomplete snapshots. Atomic writes
retain the last successful list on failure. Source attribution and snapshot time
are included in the output and client UI.

On obsi (Devuan, using cron), install the collector root-owned under
`/opt/xmpp-room-directory/sync_rooms.py`, the cron file as
`/etc/cron.d/xmpp-room-directory`, and `htaccess` as
`/var/web/xmpp-de/public/api/public-rooms/.htaccess`. The collector runs as
`www-data`, which owns only the new output directory and private scheduling
directory `/var/lib/xmpp-room-directory`. It needs no XMPP credentials.

The hourly cron invocation checks a private due date. Successful runs schedule
the next refresh randomly 5–9 days later (weekly on average); failures retry
after 1–2 hours. A file lock prevents concurrent collectors. The first collection
can be forced without `--scheduled`:

```sh
runuser -u www-data -- /usr/bin/python3 /opt/xmpp-room-directory/sync_rooms.py \
  --output /var/web/xmpp-de/public/api/public-rooms/rooms.json \
  --state /var/lib/xmpp-room-directory/schedule.json
```

Do not expose scheduling files or logs through the web root. Check
`/var/log/xmpp-room-directory.log` for collection failures. Clients retain their
last downloaded snapshot for offline use and show its date.

The initial deployment on 5 December 2026 collected 2,244 public rooms. JSON and
gzip endpoints both returned HTTP 200 with the same snapshot. No website PHP,
existing jobs, XMPP accounts or room memberships were modified.
