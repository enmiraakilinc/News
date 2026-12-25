-- Süreli askı, asıl yönetici banı koruması, profil fotoğrafı gizleme ve grup işlemleri.
-- Sunucu kodundan ÖNCE uygulanmalı: banned_accounts yeni sütunları olmadan oturum denetimi hata verir.
ALTER TABLE neural.banned_accounts ADD COLUMN IF NOT EXISTS until timestamptz;
-- NULL: eski kayıt, asıl yöneticinin banı sayılır.
ALTER TABLE neural.banned_accounts ADD COLUMN IF NOT EXISTS banned_by text;

CREATE TABLE IF NOT EXISTS neural.group_timeouts(
  chat_id text PRIMARY KEY,
  until timestamptz NOT NULL
);
REVOKE ALL ON neural.group_timeouts FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE,DELETE ON neural.group_timeouts TO neural_api;

CREATE OR REPLACE FUNCTION neural.admin_set_photo_hidden(target_uid text,hidden boolean)
RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
  WITH changed AS (
   UPDATE neural.documents SET
     document=jsonb_set(document,'{fields,photoHidden}',jsonb_build_object('booleanValue',hidden)),
     origin='postgres',changed_at=now(),revision=DEFAULT
   WHERE path='chatProfiles/'||target_uid RETURNING 1)
  SELECT EXISTS(SELECT 1 FROM changed);
$$;

CREATE OR REPLACE FUNCTION neural.admin_hidden_photos()
RETURNS TABLE(uid text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT document_id FROM neural.documents
   WHERE collection_id='chatProfiles' AND parent_path='chatProfiles'
     AND document #>> '{fields,photoHidden,booleanValue}'='true';
$$;

-- Yalnızca grup adı ve üyeleri döner; mesaj içeriği dönmez.
CREATE OR REPLACE FUNCTION neural.admin_list_groups()
RETURNS TABLE(id text,title text,members jsonb,names jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT document_id,
   document #>> '{fields,title,stringValue}',
   COALESCE((SELECT jsonb_agg(v->>'stringValue')
     FROM jsonb_array_elements(document #> '{fields,members,arrayValue,values}') v),'[]'::jsonb),
   COALESCE((SELECT jsonb_object_agg(e.key,e.value->>'stringValue')
     FROM jsonb_each(document #> '{fields,names,mapValue,fields}') e),'{}'::jsonb)
  FROM neural.documents
  WHERE collection_id='chats' AND parent_path='chats'
    AND document #>> '{fields,group,booleanValue}'='true'
  ORDER BY changed_at DESC LIMIT 500;
$$;

-- target_chat NULL ise kişi bütün gruplardan çıkarılır. Son üye çıkarılmaz.
CREATE OR REPLACE FUNCTION neural.admin_remove_from_groups(target_uid text,target_chat text)
RETURNS integer LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
  WITH changed AS (
   UPDATE neural.documents d SET
     document=jsonb_set(d.document #- ARRAY['fields','names','mapValue','fields',target_uid],
       '{fields,members,arrayValue,values}',
       (SELECT jsonb_agg(v) FROM jsonb_array_elements(d.document #> '{fields,members,arrayValue,values}') v
         WHERE v->>'stringValue'<>target_uid)),
     origin='postgres',changed_at=now(),revision=DEFAULT
   WHERE d.collection_id='chats' AND d.parent_path='chats'
     AND d.document #>> '{fields,group,booleanValue}'='true'
     AND (target_chat IS NULL OR d.document_id=target_chat)
     AND d.document #> '{fields,members,arrayValue,values}' @> jsonb_build_array(jsonb_build_object('stringValue',target_uid))
     AND jsonb_array_length(d.document #> '{fields,members,arrayValue,values}')>1
   RETURNING 1)
  SELECT count(*)::int FROM changed;
$$;

REVOKE ALL ON FUNCTION neural.admin_set_photo_hidden(text,boolean),neural.admin_hidden_photos(),
  neural.admin_list_groups(),neural.admin_remove_from_groups(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION neural.admin_set_photo_hidden(text,boolean),neural.admin_hidden_photos(),
  neural.admin_list_groups(),neural.admin_remove_from_groups(text,text) TO neural_api;
