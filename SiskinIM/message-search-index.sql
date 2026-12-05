CREATE VIRTUAL TABLE IF NOT EXISTS blabber_message_fts
USING fts5(data, content='chat_history', content_rowid='id', tokenize='unicode61 remove_diacritics 2');

CREATE TRIGGER IF NOT EXISTS blabber_message_search_insert AFTER INSERT ON chat_history BEGIN
    INSERT INTO blabber_message_fts(rowid, data) VALUES (new.id, new.data);
END;
CREATE TRIGGER IF NOT EXISTS blabber_message_search_delete AFTER DELETE ON chat_history BEGIN
    INSERT INTO blabber_message_fts(blabber_message_fts, rowid, data) VALUES ('delete', old.id, old.data);
END;
CREATE TRIGGER IF NOT EXISTS blabber_message_search_update AFTER UPDATE OF data ON chat_history BEGIN
    INSERT INTO blabber_message_fts(blabber_message_fts, rowid, data) VALUES ('delete', old.id, old.data);
    INSERT INTO blabber_message_fts(rowid, data) VALUES (new.id, new.data);
END;

INSERT INTO blabber_message_fts(blabber_message_fts) VALUES ('rebuild');
