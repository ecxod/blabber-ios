"""Exercise the actual production quote lookup SQL against isolated chat histories."""
from pathlib import Path
import re
import sqlite3

root = Path(__file__).resolve().parents[1]
source = (root / 'SiskinIM/database/DBChatHistoryStore.swift').read_text()
resolver = source.split('func resolveQuotedAttachment(', 1)[1]
query = re.search(r'database.select\("([^"\n]+)"', resolver)[1]
attachment = int(re.search(r'case attachment = (\d+)', source)[1])
db = sqlite3.connect(':memory:')
db.execute('CREATE TABLE chat_history(id INTEGER,account TEXT,jid TEXT,item_type INTEGER,stanza_id TEXT,server_msg_id TEXT,remote_msg_id TEXT,timestamp REAL)')
for row in [
    (1, 'alice', 'bob', attachment, 'photo', None, None, 1),
    (2, 'alice', 'carol', attachment, 'photo', None, None, 2),
    (3, 'other-account', 'bob', attachment, 'photo', None, None, 3),
    (4, 'alice', 'bob', -1, 'photo', None, None, 4),
    (5, 'alice', 'bob', attachment, None, 'server-photo', None, 5),
    (6, 'alice', 'bob', attachment, None, None, 'remote-photo', 6),
    (7, 'alice', 'bob', attachment, "photo' OR 1=1 --", None, None, 7),
]:
    db.execute('INSERT INTO chat_history VALUES(?,?,?,?,?,?,?,?)', row)
for reference, expected in [('photo',[1]),('server-photo',[5]),('remote-photo',[6]),("photo' OR 1=1 --",[7]),('missing',[])]:
    rows = db.execute(query, {'account':'alice','jid':'bob','type':attachment,'ref':reference}).fetchall()
    assert [row[0] for row in rows] == expected, (reference, rows)
print('PASS: production quote SQL isolates accounts/chats, matches origin/server/remote IDs and binds opaque IDs safely')
