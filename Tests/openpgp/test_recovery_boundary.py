"""Exercise the actual recovery selector against colliding, unrelated history."""
import re
import sqlite3
import unittest
from pathlib import Path


class RecoveryBoundaryTests(unittest.TestCase):
    def setUp(self):
        source = (Path(__file__).resolve().parents[2] / 'SiskinIM/openpgp/OpenPGPArchiveStore.swift').read_text()
        self.where = re.search(r'static let pendingSelection = """(.*?)"""', source, re.S)[1]
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        self.db.execute('CREATE TABLE chat_history(id INTEGER PRIMARY KEY,account,jid,stanza_id,encryption,fingerprint,state,timestamp,author_nickname,author_jid,data)')
        self.params = dict(account='alice@xmpp.de', jid='bob@xmpp.de', id='same-id', direction=0,
                           before=100000, after=101000, group=0, sender='bob@xmpp.de', nickname=None)

    def insert(self, **changes):
        row = dict(account='alice@xmpp.de', jid='bob@xmpp.de', stanza_id='same-id', encryption=2,
                   fingerprint='-373', state=2, timestamp=100500, author_nickname=None, author_jid=None,
                   data='Unverified ciphertext placeholder')
        row.update(changes)
        return self.db.execute('INSERT INTO chat_history(' + ','.join(row) + ') VALUES (' + ','.join('?' for _ in row) + ')', list(row.values())).lastrowid

    def repair(self):
        self.db.execute("UPDATE chat_history SET data='Authenticated OpenPGP payload' WHERE " + self.where, self.params)
        return [r[0] for r in self.db.execute("SELECT id FROM chat_history WHERE data='Authenticated OpenPGP payload'")]

    def test_only_exact_failed_ox_message_is_repaired(self):
        wanted = self.insert()
        for changes in [dict(account='other@xmpp.de'), dict(jid='carol@xmpp.de'), dict(stanza_id='different'),
                        dict(encryption=0), dict(encryption=1), dict(encryption=4), dict(fingerprint='0'),
                        dict(state=1), dict(state=3), dict(timestamp=99000), dict(timestamp=101000),
                        dict(author_nickname='Someone')]:
            self.insert(**changes)
        self.assertEqual(self.repair(), [wanted])

    def test_group_cannot_repair_another_senders_colliding_message(self):
        self.params.update(jid='room@conference.xmpp.de', group=1, nickname='Bob')
        base = dict(jid='room@conference.xmpp.de')
        wanted = self.insert(**base, author_nickname='Bob', author_jid='bob@xmpp.de')
        self.insert(**base, author_nickname='Bob', author_jid='carol@xmpp.de')
        self.insert(**base, author_nickname='Carol')
        self.insert(**base, author_nickname='Bob', author_jid='bob@xmpp.de', state=1)
        self.assertEqual(self.repair(), [wanted])

    def test_known_nickname_is_only_a_fallback_when_real_jid_is_missing(self):
        self.params.update(jid='room@conference.xmpp.de', group=1, nickname='Bob')
        wanted = self.insert(jid=self.params['jid'], author_nickname='Bob')
        self.assertEqual(self.repair(), [wanted])


if __name__ == '__main__':
    unittest.main()
