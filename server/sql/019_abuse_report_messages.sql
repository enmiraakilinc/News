-- Şikâyetle birlikte saklanan son mesajlar, kapatma zamanı ve hesap silmede temizlik.
BEGIN;
CREATE TABLE IF NOT EXISTS neural.abuse_reports(
  id bigserial PRIMARY KEY,
  reporter text NOT NULL,
  chat_id text NOT NULL,
  members text NOT NULL,
  reason text NOT NULL,
  reported_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE neural.abuse_reports
  ADD COLUMN IF NOT EXISTS messages jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (CASE WHEN jsonb_typeof(messages)='array' THEN jsonb_array_length(messages)<=10 ELSE false END),
  -- NULL: şikâyet hâlâ açık.
  ADD COLUMN IF NOT EXISTS closed_at timestamptz;
CREATE INDEX IF NOT EXISTS abuse_reports_reported_at ON neural.abuse_reports(reported_at);
REVOKE ALL ON neural.abuse_reports FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE,DELETE ON neural.abuse_reports TO neural_api;
GRANT USAGE ON SEQUENCE neural.abuse_reports_id_seq TO neural_api;

-- purge_account hesabı önce deleted_accounts'a yazar; temizlik aynı işlemde burada yapılır.
CREATE OR REPLACE FUNCTION neural.purge_reports() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
  -- Silinen kişinin açtığı ve birebir sohbetine ait şikâyetler tamamen gider.
  DELETE FROM neural.abuse_reports
  WHERE reporter=NEW.uid
    OR (NEW.uid=ANY(string_to_array(members,',')) AND cardinality(string_to_array(members,','))<=2);
  -- Grupta şikâyet kalır; yalnızca silinen kişinin mesajları ve üyeliği çıkarılır.
  UPDATE neural.abuse_reports SET
    members=array_to_string(array_remove(string_to_array(members,','),NEW.uid),','),
    messages=(SELECT COALESCE(jsonb_agg(t.m ORDER BY t.n),'[]'::jsonb)
      FROM jsonb_array_elements(messages) WITH ORDINALITY AS t(m,n)
      WHERE t.m->>'sender' IS DISTINCT FROM NEW.uid)
  WHERE NEW.uid=ANY(string_to_array(members,','))
    OR messages @> jsonb_build_array(jsonb_build_object('sender',NEW.uid));
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS purge_reports ON neural.deleted_accounts;
CREATE TRIGGER purge_reports AFTER INSERT ON neural.deleted_accounts
  FOR EACH ROW EXECUTE FUNCTION neural.purge_reports();
COMMIT;
