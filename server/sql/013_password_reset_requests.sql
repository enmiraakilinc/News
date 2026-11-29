ALTER TABLE neural.password_reset_logs
  ADD COLUMN IF NOT EXISTS uid text;

CREATE INDEX IF NOT EXISTS password_reset_pending_uid_idx
  ON neural.password_reset_logs(uid, requested_at DESC)
  WHERE status = 'pending';
