CREATE TABLE feeds (
    provider TEXT PRIMARY KEY CHECK(provider IN ('Codex', 'Claude')),
    attempt INTEGER NOT NULL DEFAULT 0,
    checked INTEGER,
    retry_after INTEGER NOT NULL DEFAULT 0,
    state TEXT NOT NULL DEFAULT 'pending',
    events TEXT NOT NULL DEFAULT '[]'
);
INSERT INTO feeds(provider) VALUES ('Codex'), ('Claude');
