-- A watch is silent until its source publishes a reset announcement.
CREATE TRIGGER queue_confirmed_watch AFTER UPDATE OF payload ON announcements
WHEN json_extract(OLD.payload, '$.kind') = 'Reset watch'
  AND json_extract(NEW.payload, '$.kind') <> 'Reset watch'
  AND json_extract(NEW.payload, '$.source') LIKE 'https://%'
  AND unixepoch(json_extract(NEW.payload, '$.announced')) BETWEEN
      (NEW.changed_at / 1000 - 86400) AND (NEW.changed_at / 1000 + 300)
BEGIN
    INSERT OR IGNORE INTO push_jobs(event_id, revision, created_at)
    VALUES (NEW.id, NEW.revision, NEW.changed_at);
END;
