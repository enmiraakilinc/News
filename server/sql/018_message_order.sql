-- Uzun sohbetlerde son mesajlar, butun sohbet taranmadan indeksten okunur.
-- created_sort, query.mjs'deki alan ifadesiyle ayni degeri uretmelidir.
CREATE OR REPLACE FUNCTION neural.created_sort(d jsonb) RETURNS jsonb
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
 SELECT COALESCE(
  to_jsonb(extract(epoch FROM (d #>> '{fields,createdAt,timestampValue}')::timestamptz)),
  d #> '{fields,createdAt,stringValue}',
  to_jsonb((d #>> '{fields,createdAt,integerValue}')::numeric),
  d #> '{fields,createdAt,doubleValue}',
  d #> '{fields,createdAt,booleanValue}',
  d #> '{fields,createdAt,nullValue}')
$$;
CREATE OR REPLACE FUNCTION neural.path_sort(p text) RETURNS jsonb
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$ SELECT to_jsonb(p) $$;
GRANT EXECUTE ON FUNCTION neural.created_sort(jsonb),neural.path_sort(text) TO neural_api;
CREATE INDEX IF NOT EXISTS documents_parent_created
 ON neural.documents(parent_path,(neural.created_sort(document)),(neural.path_sort(path)));
