-- purge_account davranış testi. Yalnızca deneme veritabanında, sql/*.sql kurulduktan sonra:
-- sudo -u postgres psql -Xq -v ON_ERROR_STOP=1 -d <deneme_db> -f server/test/purge-shared-space.sql
BEGIN;
INSERT INTO neural.documents(path,parent_path,collection_id,document_id,document)
SELECT p, regexp_replace(p,'/[^/]+$',''), split_part(p,'/',CASE WHEN p LIKE '%/%/%' THEN 3 ELSE 1 END),
  regexp_replace(p,'^.*/',''),
  jsonb_build_object('fields',jsonb_build_object('members',jsonb_build_object('arrayValue',jsonb_build_object('values',
    (SELECT jsonb_agg(jsonb_build_object('stringValue',u)) FROM unnest(m) u)))))
FROM (VALUES
  ('couples/__t_shared',ARRAY['__t_gone','__t_stay','__t_third']),
  ('couples/__t_shared/letters/a',ARRAY['__t_gone']),
  ('couples/__t_solo',ARRAY['__t_gone']),
  ('couples/__t_solo/letters/a',ARRAY['__t_gone']),
  ('chats/__t_direct',ARRAY['__t_gone','__t_stay']),
  ('chats/__t_direct/messages/a',ARRAY['__t_stay'])
) AS t(p,m);

SELECT neural.purge_account('__t_gone');

DO $$
DECLARE left_paths text[]; members jsonb;
BEGIN
  SELECT array_agg(path ORDER BY path) INTO left_paths FROM neural.documents WHERE path ~ '^(couples|chats)/__t_';
  IF left_paths IS DISTINCT FROM ARRAY['couples/__t_shared','couples/__t_shared/letters/a'] THEN
    RAISE EXCEPTION 'unexpected_documents: %', left_paths;
  END IF;
  SELECT document #> '{fields,members,arrayValue,values}' INTO members FROM neural.documents WHERE path='couples/__t_shared';
  IF members IS DISTINCT FROM '[{"stringValue":"__t_stay"},{"stringValue":"__t_third"}]'::jsonb THEN
    RAISE EXCEPTION 'unexpected_members: %', members;
  END IF;
END $$;
ROLLBACK;
