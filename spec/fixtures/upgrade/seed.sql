-- Synthetic rows for every table, written against the schema of the release bin/smoke-container
-- upgrades from (SMOKE_UPGRADE_FROM, Phase 1.4) before the current migrations run on top. The same
-- file runs on SQLite and PostgreSQL: no ids (PostgreSQL's sequences stay right), rows found by
-- natural keys, TRUE/FALSE for booleans, times as plain literals or copied columns. NOT NULL columns
-- are all given. admin@example.test exists already (the old release's create_admin); the reader
-- gets the admin's password hash, so the smoke test signs in as the reader with the same password.
-- When SMOKE_UPGRADE_FROM moves to a newer release, keep the columns it has.

INSERT INTO users (email, password, admin, theme, locale, time_zone, created_at, updated_at)
SELECT 'reader@example.test', password, FALSE, 'dark', 'de', 'Europe/Berlin',
       '2026-11-20 08:00:00.000', '2026-11-20 08:00:00.000'
FROM users WHERE email = 'admin@example.test';

INSERT INTO invitations (token_digest, expires_at, used_at, created_at, created_by_id, used_by_id)
SELECT '1111111111111111111111111111111111111111111111111111111111111111', '2026-11-27 07:00:00.000',
       '2026-11-20 08:00:00.000', '2026-11-20 07:00:00.000', a.id, r.id
FROM users a, users r WHERE a.email = 'admin@example.test' AND r.email = 'reader@example.test';

INSERT INTO invitations (token_digest, expires_at, created_at, created_by_id)
SELECT '2222222222222222222222222222222222222222222222222222222222222222', '2026-12-31 07:00:00.000',
       '2026-11-24 07:00:00.000', id
FROM users WHERE email = 'admin@example.test';

INSERT INTO sessions (key_digest, data, expires_at, created_at, updated_at, user_id)
SELECT '3333333333333333333333333333333333333333333333333333333333333333', '{}', '2026-12-20 08:00:00.000',
       '2026-11-20 08:00:00.000', '2026-11-20 08:00:00.000', id
FROM users WHERE email = 'reader@example.test';

INSERT INTO sessions (key_digest, data, expires_at, created_at, updated_at, user_id)
SELECT '4444444444444444444444444444444444444444444444444444444444444444', '{}', '2026-12-24 08:00:00.000',
       '2026-11-24 08:00:00.000', '2026-11-24 08:00:00.000', id
FROM users WHERE email = 'admin@example.test';

INSERT INTO sessions (key_digest, data, expires_at, created_at, updated_at)
VALUES ('5555555555555555555555555555555555555555555555555555555555555555', '{"locale":"de"}',
        '2026-12-24 08:00:00.000', '2026-11-24 08:00:00.000', '2026-11-24 08:00:00.000');

INSERT INTO feeds (url, url_key, site_url, title, language, active, next_fetch_at, locked_until,
                   failure_count, last_fetched_at, last_success_at, last_parsed_at, created_at, updated_at)
VALUES ('https://feeds.example/upgrade-a.xml', 'feeds.example/upgrade-a.xml', 'https://feeds.example/',
        'Upgrade Feed A', 'en', TRUE, '2026-11-24 09:30:00.000', '1970-01-01 00:00:00.000', 0,
        '2026-11-24 09:00:00.000', '2026-11-24 09:00:00.000', '2026-11-24 09:00:00.000',
        '2026-11-20 08:00:00.000', '2026-11-24 09:00:00.000');

INSERT INTO feeds (url, url_key, title, active, next_fetch_at, locked_until, failure_count, last_error,
                   last_fetched_at, created_at, updated_at)
VALUES ('https://feeds.example/upgrade-b.xml', 'feeds.example/upgrade-b.xml', 'Upgrade Feed B', TRUE,
        '2026-11-25 09:00:00.000', '1970-01-01 00:00:00.000', 2, 'timeout', '2026-11-24 09:00:00.000',
        '2026-11-20 08:00:00.000', '2026-11-24 09:00:00.000');

INSERT INTO entries (guid, url, title, author, content_html, summary_text, content_hash, published_at,
                     last_seen_at, created_at, updated_at, feed_id)
SELECT 'upgrade-a1', 'https://feeds.example/a/1', 'Upgrade check: an unread entry', 'Ada',
       '<p>Still unread after the upgrade.</p>', 'Still unread after the upgrade.',
       'aaaa1', '2026-11-23 10:00:00.000', '2026-11-24 09:00:00.000',
       '2026-11-23 10:05:00.000', '2026-11-23 10:05:00.000', id
FROM feeds WHERE url_key = 'feeds.example/upgrade-a.xml';

INSERT INTO entries (guid, title, summary_text, content_hash, published_at, last_seen_at,
                     created_at, updated_at, feed_id)
SELECT 'upgrade-a2', 'Upgrade check: a read entry', 'Read before the upgrade.', 'aaaa2',
       '2026-11-22 10:00:00.000', '2026-11-24 09:00:00.000', '2026-11-22 10:05:00.000',
       '2026-11-22 10:05:00.000', id
FROM feeds WHERE url_key = 'feeds.example/upgrade-a.xml';

INSERT INTO entries (guid, title, summary_text, content_hash, published_at, last_seen_at,
                     created_at, updated_at, feed_id)
SELECT 'upgrade-a3', 'Upgrade check: a starred entry', 'Starred and read.', 'aaaa3',
       '2026-11-21 10:00:00.000', '2026-11-24 09:00:00.000', '2026-11-21 10:05:00.000',
       '2026-11-21 10:05:00.000', id
FROM feeds WHERE url_key = 'feeds.example/upgrade-a.xml';

INSERT INTO entries (guid, title, summary_text, content_hash, published_at, last_seen_at,
                     created_at, updated_at, feed_id)
SELECT 'upgrade-b1', 'Upgrade check: unread in feed B', 'Unread in the second folder.', 'bbbb1',
       '2026-11-23 12:00:00.000', '2026-11-24 09:00:00.000', '2026-11-23 12:05:00.000',
       '2026-11-23 12:05:00.000', id
FROM feeds WHERE url_key = 'feeds.example/upgrade-b.xml';

INSERT INTO entries (guid, title, summary_text, content_hash, published_at, last_seen_at,
                     created_at, updated_at, feed_id)
SELECT 'upgrade-b2', 'Upgrade check: starred in feed B', 'Starred, not read.', 'bbbb2',
       '2026-11-20 12:00:00.000', '2026-11-24 09:00:00.000', '2026-11-20 12:05:00.000',
       '2026-11-20 12:05:00.000', id
FROM feeds WHERE url_key = 'feeds.example/upgrade-b.xml';

INSERT INTO folders (name, position, created_at, updated_at, user_id)
SELECT 'Upgrade folder', 0, '2026-11-20 08:10:00.000', '2026-11-20 08:10:00.000', id
FROM users WHERE email = 'reader@example.test';

INSERT INTO folders (name, position, created_at, updated_at, user_id)
SELECT 'Second folder', 1, '2026-11-20 08:11:00.000', '2026-11-20 08:11:00.000', id
FROM users WHERE email = 'reader@example.test';

-- The reader: feed A in "Upgrade folder" (renamed), feed B in "Second folder". The admin: feed A, no folder.
INSERT INTO subscriptions (title, created_at, updated_at, user_id, feed_id, folder_id)
SELECT 'My upgrade feed', '2026-11-20 08:20:00.000', '2026-11-20 08:20:00.000', u.id, f.id, d.id
FROM users u, feeds f, folders d
WHERE u.email = 'reader@example.test' AND f.url_key = 'feeds.example/upgrade-a.xml'
  AND d.user_id = u.id AND d.name = 'Upgrade folder';

INSERT INTO subscriptions (created_at, updated_at, user_id, feed_id, folder_id)
SELECT '2026-11-20 08:21:00.000', '2026-11-20 08:21:00.000', u.id, f.id, d.id
FROM users u, feeds f, folders d
WHERE u.email = 'reader@example.test' AND f.url_key = 'feeds.example/upgrade-b.xml'
  AND d.user_id = u.id AND d.name = 'Second folder';

INSERT INTO subscriptions (created_at, updated_at, user_id, feed_id)
SELECT '2026-11-24 08:20:00.000', '2026-11-24 08:20:00.000', u.id, f.id
FROM users u, feeds f
WHERE u.email = 'admin@example.test' AND f.url_key = 'feeds.example/upgrade-a.xml';

-- One row per subscriber and entry, as Feeds::Ingest writes them: a1 and b1 unread, a2 read,
-- a3 starred and read, b2 starred and unread; the admin's copies of feed A the same.
INSERT INTO user_entries (published_at, read, starred, starred_at, created_at, updated_at,
                          user_id, entry_id, feed_id)
SELECT e.published_at,
       CASE WHEN e.guid IN ('upgrade-a2', 'upgrade-a3') THEN TRUE ELSE FALSE END,
       CASE WHEN e.guid IN ('upgrade-a3', 'upgrade-b2') THEN TRUE ELSE FALSE END,
       CASE WHEN e.guid IN ('upgrade-a3', 'upgrade-b2') THEN e.created_at ELSE NULL END,
       e.created_at, e.updated_at, s.user_id, e.id, e.feed_id
FROM subscriptions s JOIN entries e ON e.feed_id = s.feed_id;
