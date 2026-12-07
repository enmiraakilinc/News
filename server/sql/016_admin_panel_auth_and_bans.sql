-- Yonetim paneli sifresi ve hesap engelleme tablolari.
-- Sunucu bu tablolari ilk kullanimda kendisi de olusturur (CREATE TABLE IF NOT EXISTS);
-- bu dosya elle kurulum ve kayit icindir.

-- Panelden degistirilen panel sifresinin scrypt ozeti (tek satir).
CREATE TABLE IF NOT EXISTS neural.admin_panel_auth(
  id smallint PRIMARY KEY CHECK(id=1),
  salt text NOT NULL,
  hash text NOT NULL,
  changed_at timestamptz NOT NULL DEFAULT now()
);

-- Panelden engellenen hesaplar. Hesap ve verileri silinmez.
CREATE TABLE IF NOT EXISTS neural.banned_accounts(
  uid text PRIMARY KEY,
  reason text NOT NULL DEFAULT '',
  banned_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT,INSERT,UPDATE ON neural.admin_panel_auth TO neural_api;
GRANT SELECT,INSERT,UPDATE,DELETE ON neural.banned_accounts TO neural_api;
