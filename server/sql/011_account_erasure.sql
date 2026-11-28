CREATE TABLE IF NOT EXISTS neural.deleted_accounts (
  uid text PRIMARY KEY CHECK (uid ~ '^[A-Za-z0-9_-]{1,128}$'),
  deleted_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON neural.deleted_accounts FROM PUBLIC;
GRANT SELECT, INSERT ON neural.deleted_accounts TO neural_api;

CREATE OR REPLACE FUNCTION neural.purge_account(target_uid text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $$
DECLARE
  login_emails text[];
  docs_removed bigint;
  receipts_removed bigint;
  logs_removed bigint;
BEGIN
  IF target_uid <> 'bTEddQwFEFO5nTmg5Mfs4EqXx1j2' THEN
    RAISE EXCEPTION 'target_not_approved' USING ERRCODE='22023';
  END IF;

  INSERT INTO neural.deleted_accounts(uid) VALUES(target_uid)
    ON CONFLICT(uid) DO NOTHING;

  SELECT COALESCE(array_agg(document #>> '{fields,email,stringValue}'), ARRAY[]::text[])
    INTO login_emails FROM neural.documents
    WHERE path='accountLoginEmails/'||target_uid;

  DELETE FROM neural.documents
  WHERE path IN (
    'accountLoginNames/'||target_uid,
    'accountLoginEmails/'||target_uid,
    'accountLoginCodes/'||target_uid,
    'chatProfiles/'||target_uid,
    'updateAccess/'||target_uid
  )
  OR path LIKE 'chatAccounts/'||target_uid||'/%'
  OR (collection_id IN ('accountUsernames','accountEmailAliases','accountCodeAliases')
      AND document #>> '{fields,owner,stringValue}'=target_uid);
  GET DIAGNOSTICS docs_removed = ROW_COUNT;

  DELETE FROM neural.commit_receipts WHERE uid=target_uid;
  GET DIAGNOSTICS receipts_removed = ROW_COUNT;

  DELETE FROM neural.password_reset_logs WHERE email=ANY(login_emails);
  GET DIAGNOSTICS logs_removed = ROW_COUNT;

  RETURN jsonb_build_object('accountDocuments',docs_removed,'commitReceipts',receipts_removed,
    'passwordResetLogs',logs_removed);
END $$;
REVOKE ALL ON FUNCTION neural.purge_account(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION neural.purge_account(text) TO neural_api;
