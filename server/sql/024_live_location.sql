-- Canli konum: sharedLocations kaydi liveMinutes (15/60/480) kadar, alan yoksa
-- eskisi gibi 1 saat okunur ve saklanir. can_read ve prune_expired'in yalnizca
-- ilgili ifadesi degistirilir; diger kurallar oldugu gibi kalir.
CREATE OR REPLACE FUNCTION neural.location_expiry(d jsonb) RETURNS timestamptz
LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT (d #>> '{fields,createdAt,timestampValue}')::timestamptz + CASE d #>> '{fields,liveMinutes,integerValue}'
  WHEN '15' THEN interval '15 minutes' WHEN '480' THEN interval '8 hours' ELSE interval '1 hour' END
$$;
REVOKE ALL ON FUNCTION neural.location_expiry(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION neural.location_expiry(jsonb) TO neural_writer;

DO $migration$
DECLARE target record; source text;
BEGIN
 FOR target IN SELECT * FROM (VALUES
  ('neural.can_read(text,jsonb,text)',
   $old$(d #>> '{fields,createdAt,timestampValue}')::timestamptz+interval '1 hour'$old$,
   'neural.location_expiry(d)'),
  ('neural.prune_expired(integer)',
   $old$COALESCE((d.document #>> '{fields,createdAt,timestampValue}')::timestamptz,d.changed_at)<now()-interval '1 hour'$old$,
   $new$COALESCE(neural.location_expiry(d.document),d.changed_at+interval '1 hour')<now()$new$)
 ) AS t(signature,old_text,new_text)
 LOOP
  source:=pg_get_functiondef(target.signature::regprocedure);
  IF position(target.new_text IN source)>0 THEN CONTINUE; END IF;
  IF position(target.old_text IN source)=0 THEN RAISE EXCEPTION 'live location: % beklenen ifadeyi icermiyor',target.signature; END IF;
  EXECUTE replace(source,target.old_text,target.new_text);
 END LOOP;
END $migration$;
