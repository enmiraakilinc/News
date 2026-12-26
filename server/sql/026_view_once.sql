-- Bir kez acilan fotograf: parcalari yalnizca acilis damgasini yazmis alici,
-- damgadan sonraki 2 dakika icinde okuyabilir. Gonderen hic okuyamaz.
-- can_read'in yalnizca medya ifadesi degistirilir; tekrar calistirilabilir.
CREATE OR REPLACE FUNCTION neural.view_once_open(media jsonb,uid text) RETURNS boolean
LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT CASE WHEN media #>> '{fields,viewOnce,booleanValue}'='true' THEN COALESCE(
   media #>> '{fields,owner,stringValue}'<>uid
   AND now()<(media #>> ARRAY['fields','opened','mapValue','fields',uid,'timestampValue'])::timestamptz+interval '2 minutes',
   false) ELSE true END
$$;
REVOKE ALL ON FUNCTION neural.view_once_open(jsonb,text) FROM PUBLIC;

DO $migration$
DECLARE source text;
 old_text text:=$old$AND now() < neural.chat_media_expiry(media);$old$;
BEGIN
 source:=pg_get_functiondef('neural.can_read(text,jsonb,text)'::regprocedure);
 IF position('view_once_open' IN source)>0 THEN RETURN; END IF;
 IF position(old_text IN source)=0 THEN RAISE EXCEPTION 'view once: can_read beklenen ifadeyi icermiyor'; END IF;
 EXECUTE replace(source,old_text,'AND now() < neural.chat_media_expiry(media) AND neural.view_once_open(media,uid);');
END $migration$;
