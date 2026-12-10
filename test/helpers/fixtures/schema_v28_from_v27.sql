ALTER TABLE conversations ADD COLUMN selected_world_book_ids_json TEXT NOT NULL DEFAULT '[]';
ALTER TABLE conversations DROP COLUMN selected_world_book_id;
PRAGMA user_version = 28;
