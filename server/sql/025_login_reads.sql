-- 021 can_read'i bastan yazarken 010'un ekledigi giris adi/e-posta okumalari
-- dusmustu: profil adi goremiyor, kullanici adi ve e-posta islemleri 403 aliyordu.
DO $migration$
DECLARE source text;
 old_text text:=$old$IF n=2 AND parts[1]='accountLoginCodes' THEN RETURN parts[2]=uid; END IF;$old$;
BEGIN
 source:=pg_get_functiondef('neural.can_read(text,jsonb,text)'::regprocedure);
 IF position('accountLoginNames' IN source)>0 THEN RETURN; END IF;
 IF position(old_text IN source)=0 THEN RAISE EXCEPTION 'login reads: can_read beklenen ifadeyi icermiyor'; END IF;
 EXECUTE replace(source,old_text,old_text||$new$
 IF n=2 AND parts[1] IN ('accountUsernames','accountEmailAliases') THEN RETURN d #>> '{fields,owner,stringValue}'=uid; END IF;
 IF n=2 AND parts[1] IN ('accountLoginNames','accountLoginEmails') THEN RETURN parts[2]=uid; END IF;$new$);
END $migration$;
