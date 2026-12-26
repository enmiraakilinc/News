-- Mesaj listesi sentAt'e gore siralanir; 018 yalnizca createdAt'i indeksliyordu.
-- sent_sort, query.mjs'deki alan ifadesiyle ayni degeri uretmelidir.
-- Once bu dosya, sonra query.mjs yayina alinmali. Tekrar calistirilabilir.
CREATE OR REPLACE FUNCTION neural.sent_sort(d jsonb) RETURNS jsonb
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
 SELECT COALESCE(
  to_jsonb(extract(epoch FROM (d #>> '{fields,sentAt,timestampValue}')::timestamptz)),
  d #> '{fields,sentAt,stringValue}',
  to_jsonb((d #>> '{fields,sentAt,integerValue}')::numeric),
  d #> '{fields,sentAt,doubleValue}',
  d #> '{fields,sentAt,booleanValue}',
  d #> '{fields,sentAt,nullValue}')
$$;
GRANT EXECUTE ON FUNCTION neural.sent_sort(jsonb) TO neural_api;
-- Indeks kurulurken yazmalar bekler; kilit alinamazsa dagitim hata verip durur.
SET lock_timeout='5s';
CREATE INDEX IF NOT EXISTS documents_parent_sent
 ON neural.documents(parent_path,(neural.sent_sort(document)),(neural.path_sort(path)));
RESET lock_timeout;
