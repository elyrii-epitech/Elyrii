-- NULL means the password was never reset; existing access tokens stay valid.
ALTER TABLE "users" ADD COLUMN "password_changed_at" timestamptz;
