#!/usr/bin/env python3
"""Weekly public-room snapshot. Client searches never go to the upstream service."""
import argparse
import datetime
import gzip
import json
import os
from pathlib import Path
import tempfile
import time
import unicodedata
import fcntl
import random
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, build_opener, HTTPRedirectHandler

SOURCE = 'https://search.jabber.network/api/1.0/rooms'
MAX_BYTES = 4 * 1024 * 1024
MAX_ROOMS = 100000


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def text(value, limit):
    if not isinstance(value, str):
        return ''
    return ''.join(c for c in value if not unicodedata.category(c).startswith('C') or c in '\n\t').strip()[:limit]


def normalize(room):
    if not isinstance(room, dict):
        raise ValueError('Invalid room object')
    address = text(room.get('address'), 3071)
    if not address or address.count('@') != 1 or '/' in address or any(c.isspace() for c in address):
        raise ValueError('Invalid room address')
    node, domain = address.split('@')
    if not node or not domain or ':' in domain:
        raise ValueError('Invalid room address')
    users = room.get('nusers')
    return {'address': address, 'name': text(room.get('name'), 512),
            'description': text(room.get('description'), 4096),
            'language': text(room.get('language'), 64),
            'nusers': min(10000000, max(0, users)) if type(users) is int else 0,
            'is_open': room.get('is_open') is True}


def fetch_page(after):
    url = SOURCE + ('?' + urlencode({'after': after}) if after else '')
    request = Request(url, headers={'User-Agent': 'xmpp.de-public-room-mirror/1.0 (+https://xmpp.de/)',
                                    'Accept': 'application/json'})
    opener = build_opener(NoRedirect())
    for attempt in range(3):
        try:
            with opener.open(request, timeout=30) as response:
                raw = response.read(MAX_BYTES + 1)
                if len(raw) > MAX_BYTES:
                    raise ValueError('Upstream page exceeds size limit')
                return json.loads(raw)
        except HTTPError as error:
            if error.code != 429 or attempt == 2:
                raise
            try:
                delay = int(error.headers.get('Retry-After', '60'))
            except ValueError:
                delay = 60
            print('Upstream rate limited; backing off', flush=True)
            time.sleep(min(600, max(60, delay)))
    raise RuntimeError('Rate limit retries exhausted')


def collect(fetch=fetch_page, pause=time.sleep):
    rooms, cursors = {}, set()
    after = None
    for page in range(1000):
        result = fetch(after)
        if not isinstance(result, dict) or not isinstance(result.get('items'), list):
            raise ValueError('Malformed directory response')
        items = result['items']
        if not items:
            break
        for raw in items:
            room = normalize(raw)
            rooms[room['address']] = room
        if len(rooms) > MAX_ROOMS:
            raise ValueError('Room limit exceeded')
        after = normalize(items[-1])['address']
        if after in cursors:
            raise ValueError('Upstream pagination did not advance')
        cursors.add(after)
        print('Directory page', page + 1, 'rooms', len(rooms), flush=True)
        pause(1)
    else:
        raise ValueError('Pagination limit exceeded')
    if not rooms:
        raise ValueError('Empty snapshot; retain the previous directory')
    return {'schema_version': 1,
            'updated_at': datetime.datetime.now(datetime.timezone.utc).isoformat(),
            'source': 'https://search.jabber.network/',
            'rooms': sorted(rooms.values(), key=lambda x: (-x['nusers'], x['address']))}


def publish(snapshot, destination):
    destination = Path(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    raw = json.dumps(snapshot, ensure_ascii=False, separators=(',', ':')).encode()
    if len(raw) > 40 * 1024 * 1024:
        raise ValueError('Snapshot too large')
    if destination.exists():
        old_count = len(json.loads(destination.read_bytes()).get('rooms', []))
        if old_count > 100 and len(snapshot['rooms']) < old_count / 2:
            raise ValueError('Suspiciously incomplete snapshot; retain previous directory')
    # Atomic replacement: clients never see a partially written list.
    for path, data in [(destination.with_suffix('.json.gz'), gzip.compress(raw, mtime=0)), (destination, raw)]:
        fd, temporary = tempfile.mkstemp(prefix='.rooms-', dir=destination.parent)
        try:
            with os.fdopen(fd, 'wb') as stream:
                stream.write(data)
                stream.flush()
                os.fsync(stream.fileno())
            os.chmod(temporary, 0o644)
            os.replace(temporary, path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
    return len(raw)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--state', type=Path)
    parser.add_argument('--scheduled', action='store_true')
    args = parser.parse_args()
    if args.state:
        args.state.parent.mkdir(parents=True, exist_ok=True)
        lock = args.state.with_suffix('.lock').open('a')
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit(0)
        state = json.loads(args.state.read_text()) if args.state.exists() else {}
        if args.scheduled and state.get('next_run', 0) > time.time():
            raise SystemExit(0)
    try:
        snapshot = collect()
        size = publish(snapshot, args.output)
        print('Published', len(snapshot['rooms']), 'public rooms;', size, 'bytes', flush=True)
    except Exception:
        if args.state:
            state['next_run'] = time.time() + random.SystemRandom().uniform(3600, 7200)
        raise
    else:
        if args.state:
            state = {'last_success': time.time(), 'next_run': time.time() + random.SystemRandom().uniform(5 * 86400, 9 * 86400)}
    finally:
        if args.state:
            temporary = args.state.with_suffix('.tmp')
            temporary.write_text(json.dumps(state))
            temporary.chmod(0o640)
            temporary.replace(args.state)
