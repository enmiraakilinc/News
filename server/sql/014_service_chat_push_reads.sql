-- Bildirim servisi sohbet mesajlarını ve chatDevices cihaz kayıtlarını okuyabilsin.
-- RLS servis rolüne bu yolları kapalı tuttuğu için push hedefleri boş kalıyordu.
DROP POLICY IF EXISTS service_reads ON neural.documents;
CREATE POLICY service_reads ON neural.documents FOR SELECT TO neural_service
 USING((collection_id IN ('accountCodeAliases','accountUsernames','accountEmailAliases','updateAccess','config','voiceCalls','chats','couples') AND parent_path=collection_id)
  OR (collection_id='messages' AND parent_path ~ '^chats/[^/]+/messages$')
  OR (path ~ '^chatAccounts/[^/]+/(callDevices|wakeDevices|wakePermissions|chatDevices)/[^/]+$'));
