/// Tabellenschemata (DDL) der Datenbank-Adapter.
module neko.workspace.persistence.records.schema;

immutable sqliteSchema = `
CREATE TABLE IF NOT EXISTS users(
  name TEXT PRIMARY KEY, display_name TEXT NOT NULL, password_hash TEXT NOT NULL, is_admin INTEGER NOT NULL,
  roles TEXT NOT NULL DEFAULT '', disabled INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS access_roles(
  id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL, permissions TEXT NOT NULL,
  builtin INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS spaces(
  space_key TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL, public_read INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS members(
  space_key TEXT NOT NULL REFERENCES spaces(space_key) ON DELETE CASCADE,
  username TEXT NOT NULL, role INTEGER NOT NULL, PRIMARY KEY(space_key, username));
CREATE TABLE IF NOT EXISTS pages(
  id TEXT PRIMARY KEY, space_key TEXT NOT NULL REFERENCES spaces(space_key) ON DELETE CASCADE,
  parent_id TEXT NOT NULL,
  full_width INTEGER NOT NULL DEFAULT 0, hide_sidebar INTEGER NOT NULL DEFAULT 0, hide_toc INTEGER NOT NULL DEFAULT 0,
  icon TEXT NOT NULL DEFAULT '', cover_id TEXT NOT NULL DEFAULT '',
  view_users TEXT NOT NULL DEFAULT '', edit_users TEXT NOT NULL DEFAULT '');
CREATE TABLE IF NOT EXISTS versions(
  page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE, number INTEGER NOT NULL,
  title TEXT NOT NULL, body TEXT NOT NULL, author TEXT NOT NULL, note TEXT NOT NULL, created_at TEXT NOT NULL,
  PRIMARY KEY(page_id, number));
CREATE TABLE IF NOT EXISTS comments(
  page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE, idx INTEGER NOT NULL,
  author TEXT NOT NULL, text TEXT NOT NULL, created_at TEXT NOT NULL, PRIMARY KEY(page_id, idx));
CREATE TABLE IF NOT EXISTS templates(
  id TEXT PRIMARY KEY, space_key TEXT NOT NULL REFERENCES spaces(space_key) ON DELETE CASCADE,
  name TEXT NOT NULL, description TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL,
  author TEXT NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS audit(
  id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL, actor TEXT NOT NULL, action TEXT NOT NULL,
  space_key TEXT NOT NULL, target TEXT NOT NULL, details TEXT NOT NULL);
CREATE TRIGGER IF NOT EXISTS audit_no_update BEFORE UPDATE ON audit BEGIN SELECT RAISE(ABORT, 'audit ist append-only'); END;
CREATE TRIGGER IF NOT EXISTS audit_no_delete BEFORE DELETE ON audit BEGIN SELECT RAISE(ABORT, 'audit ist append-only'); END;
CREATE TABLE IF NOT EXISTS attachments(
  id TEXT PRIMARY KEY, page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
  filename TEXT NOT NULL, mime TEXT NOT NULL, size INTEGER NOT NULL, uploader TEXT NOT NULL,
  created_at TEXT NOT NULL, data BLOB NOT NULL);
CREATE TABLE IF NOT EXISTS files(
  id TEXT PRIMARY KEY, scope INTEGER NOT NULL, owner TEXT NOT NULL, folder TEXT NOT NULL, filename TEXT NOT NULL,
  mime TEXT NOT NULL, size INTEGER NOT NULL, uploader TEXT NOT NULL, created_at TEXT NOT NULL, storage_key TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS files_owner ON files(scope, owner);
`;

immutable postgresSchema = `
CREATE TABLE IF NOT EXISTS users(
  name TEXT PRIMARY KEY, display_name TEXT NOT NULL, password_hash TEXT NOT NULL, is_admin INTEGER NOT NULL,
  roles TEXT NOT NULL DEFAULT '', disabled INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS access_roles(
  id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL, permissions TEXT NOT NULL,
  builtin INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS spaces(
  space_key TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL, public_read INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS members(
  space_key TEXT NOT NULL REFERENCES spaces(space_key) ON DELETE CASCADE,
  username TEXT NOT NULL, role INTEGER NOT NULL, PRIMARY KEY(space_key, username));
CREATE TABLE IF NOT EXISTS pages(
  id TEXT PRIMARY KEY, space_key TEXT NOT NULL REFERENCES spaces(space_key) ON DELETE CASCADE,
  parent_id TEXT NOT NULL,
  full_width INTEGER NOT NULL DEFAULT 0, hide_sidebar INTEGER NOT NULL DEFAULT 0, hide_toc INTEGER NOT NULL DEFAULT 0,
  icon TEXT NOT NULL DEFAULT '', cover_id TEXT NOT NULL DEFAULT '',
  view_users TEXT NOT NULL DEFAULT '', edit_users TEXT NOT NULL DEFAULT '');
CREATE TABLE IF NOT EXISTS versions(
  page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE, number INTEGER NOT NULL,
  title TEXT NOT NULL, body TEXT NOT NULL, author TEXT NOT NULL, note TEXT NOT NULL, created_at TEXT NOT NULL,
  PRIMARY KEY(page_id, number));
CREATE TABLE IF NOT EXISTS comments(
  page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE, idx INTEGER NOT NULL,
  author TEXT NOT NULL, content TEXT NOT NULL, created_at TEXT NOT NULL, PRIMARY KEY(page_id, idx));
CREATE TABLE IF NOT EXISTS attachments(
  id TEXT PRIMARY KEY, page_id TEXT NOT NULL REFERENCES pages(id) ON DELETE CASCADE,
  filename TEXT NOT NULL, mime TEXT NOT NULL, size BIGINT NOT NULL, uploader TEXT NOT NULL,
  created_at TEXT NOT NULL, data BYTEA NOT NULL);
CREATE TABLE IF NOT EXISTS templates(
  id TEXT PRIMARY KEY, space_key TEXT NOT NULL REFERENCES spaces(space_key) ON DELETE CASCADE,
  name TEXT NOT NULL, description TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL,
  author TEXT NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS audit(
  id BIGSERIAL PRIMARY KEY, at TEXT NOT NULL, actor TEXT NOT NULL, action TEXT NOT NULL,
  space_key TEXT NOT NULL, target TEXT NOT NULL, details TEXT NOT NULL);
CREATE SEQUENCE IF NOT EXISTS page_ids;
CREATE SEQUENCE IF NOT EXISTS attachment_ids;
CREATE SEQUENCE IF NOT EXISTS template_ids;
CREATE SEQUENCE IF NOT EXISTS file_ids;
CREATE TABLE IF NOT EXISTS files(
  id TEXT PRIMARY KEY, scope INTEGER NOT NULL, owner TEXT NOT NULL, folder TEXT NOT NULL, filename TEXT NOT NULL,
  mime TEXT NOT NULL, size BIGINT NOT NULL, uploader TEXT NOT NULL, created_at TEXT NOT NULL, storage_key TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS files_owner ON files(scope, owner);
-- Migration älterer Datenbanken (bestehende Benutzer behalten das Recht, Spaces anzulegen)
ALTER TABLE users ADD COLUMN IF NOT EXISTS roles TEXT NOT NULL DEFAULT 'author';
ALTER TABLE users ADD COLUMN IF NOT EXISTS disabled INTEGER NOT NULL DEFAULT 0;
CREATE OR REPLACE FUNCTION audit_readonly() RETURNS trigger LANGUAGE plpgsql AS
  $$ BEGIN RAISE EXCEPTION 'audit ist append-only'; END $$;
DROP TRIGGER IF EXISTS audit_no_change ON audit;
CREATE TRIGGER audit_no_change BEFORE UPDATE OR DELETE ON audit
  FOR EACH ROW EXECUTE FUNCTION audit_readonly();
`;
