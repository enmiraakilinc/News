-- Hesap silinirken başka üyesi olan ortak alan (couples) artık silinmez, silinen yalnızca üyelikten çıkar.
-- 017'deki fonksiyonun yerine geçer; tek fark couples ile ilgili kısımdır.
CREATE OR REPLACE FUNCTION neural.purge_account(target_uid text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $$
DECLARE
  login_emails text[];
  me jsonb;
  removed bigint;
  docs_removed bigint := 0;
BEGIN
  IF target_uid IS NULL OR target_uid !~ '^[A-Za-z0-9_-]{1,128}$' THEN
    RAISE EXCEPTION 'invalid_target' USING ERRCODE='22023';
  END IF;
  me := jsonb_build_array(jsonb_build_object('stringValue',target_uid));

  INSERT INTO neural.deleted_accounts(uid) VALUES(target_uid)
    ON CONFLICT(uid) DO NOTHING;

  SELECT COALESCE(array_agg(document #>> '{fields,email,stringValue}'), ARRAY[]::text[])
    INTO login_emails FROM neural.documents
    WHERE path='accountLoginEmails/'||target_uid;

  -- Üyelik sayılırken alana yeni biri katılamasın diye satırlar kilitlenir.
  PERFORM 1 FROM neural.documents
    WHERE collection_id='couples' AND parent_path='couples'
      AND document #> '{fields,members,arrayValue,values}' @> me
    ORDER BY path FOR UPDATE;

  -- Birebir sohbetler iki taraftan silinir; ortak alan yalnızca başka üyesi yoksa silinir.
  WITH gone AS (
    SELECT path FROM neural.documents
    WHERE collection_id IN ('chats','couples') AND parent_path=collection_id
      AND document #> '{fields,members,arrayValue,values}' @> me
      AND document #>> '{fields,group,booleanValue}' IS DISTINCT FROM 'true'
      AND (collection_id='chats' OR NOT EXISTS(
        SELECT 1 FROM jsonb_array_elements(document #> '{fields,members,arrayValue,values}') v
        WHERE v->>'stringValue'<>target_uid))
  )
  DELETE FROM neural.documents d USING gone
  WHERE d.path=gone.path OR starts_with(d.path, gone.path||'/');
  GET DIAGNOSTICS removed = ROW_COUNT; docs_removed := docs_removed+removed;

  -- Kalan ortak alanlardan yalnızca üyelik çıkar; içerik durur.
  UPDATE neural.documents SET document = jsonb_set(document,'{fields,members,arrayValue,values}',
    (SELECT COALESCE(jsonb_agg(v),'[]'::jsonb) FROM jsonb_array_elements(document #> '{fields,members,arrayValue,values}') v
      WHERE v->>'stringValue'<>target_uid))
  WHERE collection_id='couples' AND parent_path='couples'
    AND document #> '{fields,members,arrayValue,values}' @> me;

  -- Gruplarda yalnizca kendi mesajlari silinir ve uyelikten cikar.
  DELETE FROM neural.documents
  WHERE collection_id='messages' AND document #>> '{fields,sender,stringValue}'=target_uid;
  GET DIAGNOSTICS removed = ROW_COUNT; docs_removed := docs_removed+removed;

  UPDATE neural.documents SET document = jsonb_set(document #- ARRAY['fields','names','mapValue','fields',target_uid],
    '{fields,members,arrayValue,values}',
    (SELECT COALESCE(jsonb_agg(v),'[]'::jsonb) FROM jsonb_array_elements(document #> '{fields,members,arrayValue,values}') v
      WHERE v->>'stringValue'<>target_uid))
  WHERE collection_id='chats' AND parent_path='chats'
    AND document #> '{fields,members,arrayValue,values}' @> me;

  WITH gone AS (
    SELECT path FROM neural.documents
    WHERE (collection_id='chatMedia' AND document #>> '{fields,owner,stringValue}'=target_uid)
       OR (collection_id='voiceCalls' AND target_uid IN
            (document #>> '{fields,caller,stringValue}', document #>> '{fields,callee,stringValue}'))
       OR (collection_id='chatInvites' AND document #>> '{fields,owner,stringValue}'=target_uid)
  )
  DELETE FROM neural.documents d USING gone
  WHERE d.path=gone.path OR starts_with(d.path, gone.path||'/');
  GET DIAGNOSTICS removed = ROW_COUNT; docs_removed := docs_removed+removed;

  DELETE FROM neural.documents
  WHERE path IN ('accountLoginNames/'||target_uid,'accountLoginEmails/'||target_uid,
      'accountLoginCodes/'||target_uid,'chatProfiles/'||target_uid,'updateAccess/'||target_uid)
    OR starts_with(path,'chatAccounts/'||target_uid||'/')
    OR (collection_id IN ('accountUsernames','accountEmailAliases','accountCodeAliases')
        AND document #>> '{fields,owner,stringValue}'=target_uid);
  GET DIAGNOSTICS removed = ROW_COUNT; docs_removed := docs_removed+removed;

  DELETE FROM neural.wake_jobs WHERE payload->>'uid'=target_uid OR payload->>'recipientUid'=target_uid;
  DELETE FROM neural.commit_receipts WHERE uid=target_uid;
  DELETE FROM neural.password_reset_logs WHERE uid=target_uid OR email=ANY(login_emails);

  RETURN jsonb_build_object('accountDocuments',docs_removed);
END $$;
REVOKE ALL ON FUNCTION neural.purge_account(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION neural.purge_account(text) TO neural_api;
