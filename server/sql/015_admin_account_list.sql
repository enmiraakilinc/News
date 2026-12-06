-- Yonetim paneli kayitli hesaplari listeler.
-- API rolu (neural_api) satir guvenligi nedeniyle hesap belgelerini goremedigi icin
-- panel listesi bos kaliyordu. Bu fonksiyon yalnizca liste icin gereken alanlari
-- dondurur; cagri panel oturumu dogrulandiktan sonra yapilir.
CREATE OR REPLACE FUNCTION neural.admin_list_accounts()
RETURNS TABLE(uid text, username text, display_name text, email text,
  online boolean, last_seen_at text, activity text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=''
AS $$
  WITH account_uids AS (
   SELECT document_id AS uid FROM neural.documents WHERE collection_id IN
    ('accountLoginNames','accountLoginEmails','accountLoginCodes','chatProfiles') AND parent_path=collection_id
   UNION
   SELECT document #>> '{fields,owner,stringValue}' AS uid FROM neural.documents
    WHERE collection_id IN ('accountUsernames','accountEmailAliases','accountCodeAliases')
     AND document #>> '{fields,owner,stringValue}' IS NOT NULL
  )
  SELECT u.uid,
   names.document #>> '{fields,name,stringValue}' AS username,
   profiles.document #>> '{fields,name,stringValue}' AS display_name,
   emails.document #>> '{fields,email,stringValue}' AS email,
   COALESCE((presence.document #>> '{fields,online,booleanValue}')::boolean,false) AS online,
   presence.document #>> '{fields,lastSeenAt,timestampValue}' AS last_seen_at,
   presence.document #>> '{fields,game,stringValue}' AS activity
  FROM account_uids u
  LEFT JOIN neural.documents names ON names.path='accountLoginNames/'||u.uid
  LEFT JOIN neural.documents profiles ON profiles.path='chatProfiles/'||u.uid
  LEFT JOIN neural.documents emails ON emails.path='accountLoginEmails/'||u.uid
  LEFT JOIN neural.documents presence ON presence.path='chatAccounts/'||u.uid||'/presence/status'
  WHERE NOT EXISTS(SELECT 1 FROM neural.deleted_accounts d WHERE d.uid=u.uid)
  ORDER BY username NULLS LAST, display_name NULLS LAST, u.uid
  LIMIT 1000;
$$;
REVOKE ALL ON FUNCTION neural.admin_list_accounts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION neural.admin_list_accounts() TO neural_api;
