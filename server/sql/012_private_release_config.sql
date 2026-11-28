CREATE OR REPLACE FUNCTION neural.set_private_app_version(
  release_name text, release_code bigint, release_sha256 text,
  release_notes text, release_url text, release_filename text,
  release_abi text, firebase_project text
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $$
DECLARE
  abi_values jsonb;
  stamped text;
  fields jsonb;
BEGIN
  IF release_name !~ '^[0-9]+\.[0-9]+\.[0-9]+$'
    OR release_code < 1
    OR release_sha256 !~ '^[a-f0-9]{64}$'
    OR release_filename !~ '^Neural-Haber-[0-9]+\.[0-9]+\.[0-9]+-(arm64|universal)\.apk$'
    OR release_abi !~ '^(arm64-v8a|arm64-v8a,x86_64)$'
    OR firebase_project !~ '^[a-z0-9:-]{3,128}$'
    OR release_url <> '/updates/apk?version='||release_name THEN
    RAISE EXCEPTION 'invalid_private_release' USING ERRCODE='22023';
  END IF;
  abi_values:=jsonb_build_array('arm64-v8a');
  IF release_abi='arm64-v8a,x86_64' THEN abi_values:=abi_values||jsonb_build_array('x86_64'); END IF;
  stamped:=to_char(clock_timestamp() AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"');
  fields:=jsonb_build_object(
    'name',jsonb_build_object('stringValue',release_name),
    'code',jsonb_build_object('integerValue',release_code::text),
    'sha256',jsonb_build_object('stringValue',release_sha256),
    'notes',jsonb_build_object('stringValue',release_notes),
    'url',jsonb_build_object('stringValue',release_url),
    'downloadUrl',jsonb_build_object('stringValue',release_url),
    'filename',jsonb_build_object('stringValue',release_filename),
    'asset',jsonb_build_object('mapValue',jsonb_build_object('fields',jsonb_build_object(
      'filename',jsonb_build_object('stringValue',release_filename),
      'sha256',jsonb_build_object('stringValue',release_sha256),
      'abi',jsonb_build_object('arrayValue',jsonb_build_object('values',
        (SELECT jsonb_agg(jsonb_build_object('stringValue',v)) FROM jsonb_array_elements_text(abi_values) v)))
    )))
  );
  INSERT INTO neural.documents(path,parent_path,collection_id,document_id,document,origin)
  VALUES('config/private_app_version','config','config','private_app_version',
    jsonb_build_object('name','projects/'||firebase_project||'/databases/(default)/documents/config/private_app_version',
      'fields',fields,'createTime',stamped,'updateTime',stamped),'postgres')
  ON CONFLICT(path) DO UPDATE SET
    document=jsonb_set(EXCLUDED.document,'{createTime}',neural.documents.document->'createTime',true),
    origin='postgres',changed_at=now(),revision=DEFAULT;
END $$;
REVOKE ALL ON FUNCTION neural.set_private_app_version(text,bigint,text,text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION neural.set_private_app_version(text,bigint,text,text,text,text,text,text) TO neural_service;
