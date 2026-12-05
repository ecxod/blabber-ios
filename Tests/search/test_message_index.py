from pathlib import Path
import json
import re
import sqlite3
import unittest

ROOT = Path(__file__).resolve().parents[2]


class MessageIndexTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.row_factory = sqlite3.Row
        self.db.executescript('''
            PRAGMA user_version=18;
            CREATE TABLE chat_history(id INTEGER PRIMARY KEY, account TEXT, jid TEXT, author_nickname TEXT, data TEXT, timestamp INTEGER, item_type INTEGER);
            CREATE TABLE chats(account TEXT, jid TEXT);
            INSERT INTO chats VALUES('one@example.test', 'room@muc.example');
            INSERT INTO chat_history VALUES
                (1, 'one@example.test', 'friend@example.test', NULL, 'Hallo schöne Welt', 1, 0),
                (2, 'two@example.test', 'friend@example.test', NULL, 'Bună ziua școală', 2, 0),
                (3, 'one@example.test', 'room@muc.example', 'Someone', 'hello world', 3, 0),
                (4, 'one@example.test', 'left@muc.example', 'Someone', 'hello hidden', 4, 0);
        ''')
        self.db.executescript((ROOT / 'SiskinIM/message-search-index.sql').read_text())
        source = (ROOT / 'SiskinIM/database/DBChatHistoryStore.swift').read_text()
        query = next(line for line in source.splitlines() if 'static let messageSearchHistory = Query(' in line)
        query = query.replace(r'\(ItemType.message.rawValue)', '0')
        self.query = json.loads(re.search(r'Query\((".*")\)', query)[1])

    def tearDown(self):
        self.db.close()

    def ids(self, expression, account=None, jid=None):
        return [r['id'] for r in self.db.execute(self.query, {'query': expression, 'account': account, 'jid': jid})]

    def test_existing_history_unicode_and_account_boundaries(self):
        self.assertEqual(self.ids('"schone"*'), [1])
        self.assertEqual(self.ids('"scoala"*'), [2])
        self.assertEqual(self.ids('"hello"*'), [3])  # departed group is excluded
        self.assertEqual(self.ids('"hello"*', 'two@example.test'), [])
        self.assertEqual(self.ids('"hello"*', 'one@example.test', 'room@muc.example'), [3])
        self.assertEqual(self.db.execute('PRAGMA user_version').fetchone()[0], 18)

    def test_updates_deletions_and_newly_recovered_text(self):
        self.db.execute("UPDATE chat_history SET data='Neue Nachricht' WHERE id=1")
        self.db.execute('DELETE FROM chat_history WHERE id=2')
        self.assertEqual(self.ids('"schone"*'), [])
        self.assertEqual(self.ids('"Nachricht"*'), [1])
        self.assertEqual(self.ids('"scoala"*'), [])

    def test_result_limit_and_literal_operators(self):
        self.db.executemany("INSERT INTO chat_history VALUES(?, 'one@example.test', 'friend@example.test', NULL, 'many messages', ?, 0)", [(i, i) for i in range(10, 310)])
        self.assertEqual(len(self.ids('"many"*')), 200)
        self.assertEqual(self.ids('"OR"* AND "not"*'), [])


if __name__ == '__main__':
    unittest.main()
