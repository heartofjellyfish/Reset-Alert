CREATE TABLE push_ready (provider TEXT PRIMARY KEY);
INSERT INTO push_ready SELECT provider FROM feeds WHERE checked IS NOT NULL;

CREATE TABLE push_jobs (
    event_id TEXT NOT NULL,
    revision INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    available_at INTEGER NOT NULL DEFAULT 0,
    attempts INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'pending',
    lease TEXT,
    result TEXT,
    PRIMARY KEY(event_id, revision)
);
CREATE INDEX push_due ON push_jobs(status, available_at);

CREATE TRIGGER queue_new_announcement AFTER INSERT ON announcements
WHEN EXISTS (SELECT 1 FROM push_ready WHERE provider = NEW.provider)
  AND json_extract(NEW.payload, '$.kind') <> 'Reset watch'
  AND json_extract(NEW.payload, '$.source') LIKE 'https://%'
  AND unixepoch(json_extract(NEW.payload, '$.announced')) BETWEEN
      (NEW.first_seen / 1000 - 86400) AND (NEW.first_seen / 1000 + 300)
BEGIN
    INSERT OR IGNORE INTO push_jobs(event_id, revision, created_at)
    VALUES(NEW.id, NEW.revision, NEW.changed_at);
END;

CREATE TRIGGER queue_changed_announcement AFTER UPDATE OF payload ON announcements
WHEN EXISTS (SELECT 1 FROM push_jobs WHERE event_id = NEW.id)
  AND (json_extract(NEW.payload,'$.start') IS NOT json_extract(OLD.payload,'$.start')
    OR json_extract(NEW.payload,'$.end') IS NOT json_extract(OLD.payload,'$.end')
    OR json_extract(NEW.payload,'$.expiresOn') IS NOT json_extract(OLD.payload,'$.expiresOn')
    OR json_extract(NEW.payload,'$.audience') IS NOT json_extract(OLD.payload,'$.audience')
    OR json_extract(NEW.payload,'$.kind') IS NOT json_extract(OLD.payload,'$.kind'))
BEGIN
    INSERT OR IGNORE INTO push_jobs(event_id, revision, created_at)
    VALUES(NEW.id, NEW.revision, NEW.changed_at);
END;
