-- Asıl yöneticinin verdiği yetkiler. Sunucu tabloyu ilk kullanımda da oluşturur.
CREATE TABLE IF NOT EXISTS neural.admin_staff(
  uid text PRIMARY KEY,
  perms text[] NOT NULL,
  granted_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON neural.admin_staff FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE,DELETE ON neural.admin_staff TO neural_api;
