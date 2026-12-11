-- Keep a stable detail record when an event drops out of an upstream overview.
CREATE TABLE announcements (
    id TEXT PRIMARY KEY,
    provider TEXT NOT NULL,
    payload TEXT NOT NULL,
    first_seen INTEGER NOT NULL,
    changed_at INTEGER NOT NULL,
    revision INTEGER NOT NULL DEFAULT 1
);

INSERT INTO announcements(id, provider, payload, first_seen, changed_at)
SELECT json_extract(item.value, '$.id'), f.provider, item.value, f.checked, f.checked
FROM feeds f, json_each(f.events) item WHERE f.checked IS NOT NULL;

CREATE TRIGGER record_changed_announcements AFTER UPDATE OF events ON feeds
WHEN OLD.events <> NEW.events
BEGIN
    INSERT INTO announcements(id, provider, payload, first_seen, changed_at)
    SELECT json_extract(value, '$.id'), NEW.provider, value, NEW.checked, NEW.checked
    FROM json_each(NEW.events) WHERE 1
    ON CONFLICT(id) DO UPDATE SET
        payload = excluded.payload,
        changed_at = excluded.changed_at,
        revision = announcements.revision + 1
    WHERE announcements.payload <> excluded.payload;
END;
