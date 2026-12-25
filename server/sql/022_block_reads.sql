-- Arama ve uyandirma servisi engel listesini okuyabilsin. Bu politika yoksa
-- servis listeyi bos gorur ve engel uygulanmaz.
DROP POLICY IF EXISTS service_block_reads ON neural.documents;
CREATE POLICY service_block_reads ON neural.documents FOR SELECT TO neural_service
 USING(path ~ '^chatAccounts/[^/]+/personalConfig/blocked$');
