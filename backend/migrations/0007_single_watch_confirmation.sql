-- A watch confirmation belongs to queue_confirmed_watch. The generic update
-- rule could see its new job and try to insert that same revision again.
DROP TRIGGER queue_changed_announcement;

CREATE TRIGGER queue_changed_announcement AFTER UPDATE OF payload ON announcements
WHEN json_extract(OLD.payload, '$.kind') <> 'Reset watch'
  AND json_extract(NEW.payload, '$.kind') <> 'Reset watch'
  AND EXISTS (SELECT 1 FROM push_jobs WHERE event_id = NEW.id)
  AND (json_extract(NEW.payload,'$.start') IS NOT json_extract(OLD.payload,'$.start')
    OR json_extract(NEW.payload,'$.end') IS NOT json_extract(OLD.payload,'$.end')
    OR json_extract(NEW.payload,'$.expiresOn') IS NOT json_extract(OLD.payload,'$.expiresOn')
    OR json_extract(NEW.payload,'$.audience') IS NOT json_extract(OLD.payload,'$.audience')
    OR json_extract(NEW.payload,'$.kind') IS NOT json_extract(OLD.payload,'$.kind'))
BEGIN
    INSERT INTO push_jobs(event_id, revision, created_at)
    VALUES(NEW.id, NEW.revision, NEW.changed_at)
    ON CONFLICT(event_id, revision) DO NOTHING;
END;
