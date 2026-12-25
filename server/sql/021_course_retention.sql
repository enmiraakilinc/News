-- Ortak ders dosyalarinda saklama suresi: ders kaydindaki keepDays alani
-- yoksa/7 ise 1 hafta, 30 ise 1 ay, 0 ise suresiz. 007 (can_read) ve 006
-- (prune_expired) uzerine yazar.
CREATE OR REPLACE FUNCTION neural.course_expiry(d jsonb) RETURNS timestamptz
LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT CASE d #>> '{fields,keepDays,integerValue}'
  WHEN '0' THEN CASE WHEN d IS NOT NULL THEN 'infinity'::timestamptz END
  WHEN '30' THEN (d #>> '{fields,createdAt,timestampValue}')::timestamptz+interval '30 days'
  ELSE (d #>> '{fields,createdAt,timestampValue}')::timestamptz+interval '7 days' END
$$;
REVOKE ALL ON FUNCTION neural.course_expiry(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION neural.course_expiry(jsonb) TO neural_writer;
CREATE OR REPLACE FUNCTION neural.can_read(p text,d jsonb,uid text) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE parts text[]:=string_to_array(p,'/'); n integer:=cardinality(parts); media jsonb;
BEGIN
 IF n=2 AND parts[1]='config' AND parts[2] IN ('app_version','wakeup','voice_calls') THEN RETURN true; END IF;
 IF uid IS NULL OR uid='' THEN RETURN false; END IF;
 IF parts[1]='couples' THEN
  IF n=8 AND parts[3]='courses' AND parts[5]='entries' AND parts[7]='chunks' THEN
   RETURN neural.member('couples',parts[2],uid) AND
    now()<neural.course_expiry(neural.raw_document(array_to_string(parts[1:6],'/')));
  END IF;
  RETURN neural.member('couples',parts[2],uid);
 END IF;
 IF parts[1]='chats' THEN RETURN (n=2 OR (n=4 AND parts[3] IN ('messages','typing'))) AND neural.member('chats',parts[2],uid); END IF;
 -- Engelleyen de engellenen de digerinin cevrimici/son gorulme bilgisini goremez.
 IF n=4 AND parts[1]='chatAccounts' AND parts[3]='presence' AND parts[4]='status' THEN RETURN parts[2]=uid OR neural.share_conversation(parts[2],uid)
   AND COALESCE(neural.raw_document('chatAccounts/'||parts[2]||'/personalConfig/presence') #> '{fields,peers,arrayValue,values}' @> jsonb_build_array(jsonb_build_object('stringValue',uid)),false)
   AND NOT COALESCE(neural.raw_document('chatAccounts/'||parts[2]||'/personalConfig/blocked') #> '{fields,peers,arrayValue,values}' @> jsonb_build_array(jsonb_build_object('stringValue',uid)),false)
   AND NOT COALESCE(neural.raw_document('chatAccounts/'||uid||'/personalConfig/blocked') #> '{fields,peers,arrayValue,values}' @> jsonb_build_array(jsonb_build_object('stringValue',parts[2])),false); END IF;
 IF parts[1]='chatAccounts' THEN
  IF parts[2]<>uid THEN RETURN false; END IF;
  IF n=6 AND parts[3]='personalFiles' AND parts[5]='chunks' THEN
   media:=neural.raw_document(array_to_string(parts[1:4],'/'));
   RETURN media #>> '{fields,ready,booleanValue}'='true' AND
    (media #>> '{fields,expiresAt,timestampValue}' IS NULL OR now()<(media #>> '{fields,expiresAt,timestampValue}')::timestamptz);
  END IF;
  RETURN n=4 AND parts[3] IN ('contacts','starredMessages','callDevices','wakeDevices','wakePermissions','chatDevices','personalData','personalFiles','personalConfig');
 END IF;
 IF n=2 AND parts[1] IN ('invites','chatInvites','chatProfiles') THEN RETURN true; END IF;
 IF n=4 AND parts[3]='names' AND parts[1] IN ('chatContactLabels','coupleContactLabels') THEN
  RETURN neural.member(CASE parts[1] WHEN 'chatContactLabels' THEN 'chats' ELSE 'couples' END,parts[2],uid);
 END IF;
 IF parts[1]='voiceCalls' THEN
  IF n=2 THEN RETURN neural.call_participant(d,uid); END IF;
  RETURN n=4 AND parts[3]='candidates' AND neural.call_participant(neural.raw_document('voiceCalls/'||parts[2]),uid);
 END IF;
 IF parts[1]='chatMedia' THEN
  IF n=2 THEN RETURN (d #>> '{fields,owner,stringValue}')=uid OR neural.media_member(d,uid); END IF;
  IF n<>4 OR parts[3] NOT IN ('chunks','preview') THEN RETURN false; END IF;
  media:=neural.raw_document('chatMedia/'||parts[2]);
  RETURN neural.media_member(media,uid) AND media #>> '{fields,ready,booleanValue}'='true'
   AND now() < neural.chat_media_expiry(media);
 END IF;
 IF n=2 AND parts[1]='sharedLocations' THEN RETURN neural.media_member(d,uid) AND now()<(d #>> '{fields,createdAt,timestampValue}')::timestamptz+interval '1 hour'; END IF;
 IF n=2 AND parts[1]='mediaDownloadRequests' THEN RETURN uid IN (d #>> '{fields,ownerUid,stringValue}',d #>> '{fields,requesterUid,stringValue}'); END IF;
 IF n=2 AND parts[1]='accountCodeAliases' THEN RETURN d #>> '{fields,owner,stringValue}'=uid; END IF;
 IF n=2 AND parts[1]='accountLoginCodes' THEN RETURN parts[2]=uid; END IF;
 RETURN false;
END $$;
CREATE OR REPLACE FUNCTION neural.prune_expired(batch_size integer DEFAULT 500)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE removed integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM neural.settings WHERE key='primary_writes' AND value='true'::jsonb)
 THEN RETURN 0; END IF;
 WITH expired_media AS MATERIALIZED (
  SELECT path FROM neural.documents
  WHERE collection_id='chatMedia' AND neural.chat_media_expiry(document)<=now()
  ORDER BY path LIMIT greatest(1,least(batch_size,2000))
  FOR UPDATE SKIP LOCKED
 ), expired AS (
 SELECT d.path FROM neural.documents d
 WHERE
  (split_part(d.path,'/',1)='chatMedia' AND
   ('chatMedia/'||split_part(d.path,'/',2) IN (SELECT path FROM expired_media)
    OR NOT EXISTS(SELECT 1 FROM neural.documents parent WHERE parent.path='chatMedia/'||split_part(d.path,'/',2))
      AND d.changed_at+interval '2 days'<=now()))
  OR (d.collection_id='sharedLocations' AND
   COALESCE((d.document #>> '{fields,createdAt,timestampValue}')::timestamptz,d.changed_at)<now()-interval '1 hour')
  OR (d.path ~ '^couples/[^/]+/courses/[^/]+/entries/[^/]+/chunks/[^/]+$' AND
   COALESCE(neural.course_expiry(neural.raw_document(regexp_replace(d.path,'/chunks/[^/]+$',''))),
    d.changed_at+interval '7 days')<now())
  OR (d.path ~ '^chatAccounts/[^/]+/personalFiles/[^/]+(/chunks/[^/]+)?$' AND
   (neural.raw_document(array_to_string((string_to_array(d.path,'/'))[1:4],'/')) #>> '{fields,expiresAt,timestampValue}')::timestamptz<now())
 ORDER BY d.path DESC LIMIT greatest(1,least(batch_size,2000))
 ), removed_rows AS (
 DELETE FROM neural.documents d USING expired e WHERE d.path=e.path RETURNING d.path
 )
 SELECT count(*)::integer INTO removed FROM removed_rows;
 RETURN removed;
END $$;
REVOKE ALL ON FUNCTION neural.prune_expired(integer) FROM PUBLIC;

-- Uzun sureli (1 ay + suresiz) ders dosyalari sunucu genelinde en fazla 1 GiB ham
-- veri tutar; parcalar base64 saklandigi icin diskteki karsiligi 4/3 katidir.
-- Her gunluk yedek bunlari yeniden kopyaladigindan sinir dusuk tutuldu.
CREATE OR REPLACE FUNCTION neural.guard_course_quota() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
DECLARE parts text[]:=string_to_array(NEW.path,'/'); keep text; entry text; extra bigint; used bigint;
BEGIN
 IF current_user<>'neural_writer' OR parts[1]<>'couples' OR parts[3] IS DISTINCT FROM 'courses'
   OR parts[5] IS DISTINCT FROM 'entries' THEN RETURN NEW; END IF;
 IF cardinality(parts)=8 AND parts[7]='chunks' THEN
  entry:=array_to_string(parts[1:6],'/');
  SELECT document #>> '{fields,keepDays,integerValue}' INTO keep FROM neural.documents WHERE path=entry;
  IF keep IS NULL OR keep NOT IN ('0','30') THEN RETURN NEW; END IF;
  extra:=pg_column_size(NEW.document);
 ELSIF cardinality(parts)=6 THEN
  -- Kayit uzun sureli oluyor: parcalari onceden yuklenmis olabilir (INSERT)
  -- ya da var olan 1 haftalik dosyanin suresi uzatiliyor (UPDATE).
  IF COALESCE(NEW.document #>> '{fields,keepDays,integerValue}','7') NOT IN ('0','30') THEN RETURN NEW; END IF;
  IF TG_OP='UPDATE' THEN
   IF COALESCE(OLD.document #>> '{fields,keepDays,integerValue}','7') IN ('0','30') THEN RETURN NEW; END IF;
  END IF;
  SELECT COALESCE(sum(pg_column_size(document)),0) INTO extra FROM neural.documents
   WHERE parent_path=NEW.path||'/chunks';
 ELSE RETURN NEW; END IF;
 SELECT COALESCE(sum(pg_column_size(c.document)),0) INTO used
  FROM neural.documents e JOIN neural.documents c ON c.parent_path=e.path||'/chunks'
  WHERE e.collection_id='entries' AND e.document #>> '{fields,keepDays,integerValue}' IN ('0','30')
   AND neural.course_expiry(e.document)>now() AND c.path<>NEW.path
   -- Kaydin kendi parcalari "extra" icinde; iki kez sayilmasin.
   AND c.parent_path IS DISTINCT FROM NEW.path||'/chunks';
 IF used+extra>1431655765 THEN
  RAISE EXCEPTION 'course storage quota' USING ERRCODE='NH001';
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS guard_course_quota ON neural.documents;
CREATE TRIGGER guard_course_quota BEFORE INSERT OR UPDATE ON neural.documents
 FOR EACH ROW EXECUTE FUNCTION neural.guard_course_quota();

-- Eski uygulamalar 7 gunu gecen ders dosyasinin parcalarini kendisi siler.
-- Suresi uzatilmis dosyada silme yalnizca kayit once 'deleting' isaretlendiyse olur.
CREATE OR REPLACE FUNCTION neural.guard_course_delete() RETURNS trigger
LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF current_user='neural_writer' AND OLD.path ~ '^couples/[^/]+/courses/[^/]+/entries/[^/]+/chunks/[^/]+$'
   AND EXISTS(SELECT 1 FROM neural.documents e
    WHERE e.path=regexp_replace(OLD.path,'/chunks/[^/]+$','')
     AND e.document #>> '{fields,keepDays,integerValue}' IN ('0','30')
     AND neural.course_expiry(e.document)>now()
     AND e.document #>> '{fields,deleting,booleanValue}' IS DISTINCT FROM 'true') THEN
  RAISE EXCEPTION 'course file is still kept' USING ERRCODE='NH002';
 END IF;
 RETURN OLD;
END $$;
DROP TRIGGER IF EXISTS guard_course_delete ON neural.documents;
CREATE TRIGGER guard_course_delete BEFORE DELETE ON neural.documents
 FOR EACH ROW EXECUTE FUNCTION neural.guard_course_delete();
