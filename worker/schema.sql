-- D1 schema for owner-only admin and extra-child codes.
-- Apply with:
--   wrangler d1 execute netlock-admin --remote --file=worker/schema.sql

CREATE TABLE IF NOT EXISTS owner_sessions (
  token_hash TEXT PRIMARY KEY,
  password_version TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_owner_sessions_expires
  ON owner_sessions(expires_at);

CREATE TABLE IF NOT EXISTS extra_child_codes (
  id TEXT PRIMARY KEY,
  code_hash TEXT NOT NULL UNIQUE,
  extra_children INTEGER NOT NULL CHECK (extra_children BETWEEN 1 AND 100),
  note TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  revoked_at INTEGER,
  redeemed_at INTEGER,
  redeemed_by_family_id TEXT
);

CREATE INDEX IF NOT EXISTS idx_extra_child_codes_created
  ON extra_child_codes(created_at DESC);

CREATE INDEX IF NOT EXISTS idx_extra_child_codes_family
  ON extra_child_codes(redeemed_by_family_id);

CREATE TABLE IF NOT EXISTS family_credits (
  family_id TEXT PRIMARY KEY,
  extra_children INTEGER NOT NULL CHECK (extra_children BETWEEN 0 AND 500),
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS owner_audit (
  id TEXT PRIMARY KEY,
  at INTEGER NOT NULL,
  action TEXT NOT NULL,
  target_id TEXT,
  family_id TEXT,
  detail TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_owner_audit_at
  ON owner_audit(at DESC);

-- A code can be used only once. This trigger makes the state change and the
-- credit change one atomic step. If the family would exceed 500 extra places,
-- RAISE(ABORT) rolls the whole statement back.
CREATE TRIGGER IF NOT EXISTS credit_redeemed_code
AFTER UPDATE OF redeemed_at ON extra_child_codes
WHEN OLD.redeemed_at IS NULL AND NEW.redeemed_at IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'FAMILY_LIMIT')
  WHERE COALESCE(
    (SELECT extra_children FROM family_credits WHERE family_id = NEW.redeemed_by_family_id),
    0
  ) + NEW.extra_children > 500;

  INSERT INTO family_credits (family_id, extra_children, updated_at)
  VALUES (NEW.redeemed_by_family_id, NEW.extra_children, NEW.redeemed_at)
  ON CONFLICT(family_id) DO UPDATE SET
    extra_children = family_credits.extra_children + excluded.extra_children,
    updated_at = excluded.updated_at;

  INSERT INTO owner_audit (id, at, action, target_id, family_id, detail)
  VALUES (
    lower(hex(randomblob(16))),
    NEW.redeemed_at,
    'code_redeemed',
    NEW.id,
    NEW.redeemed_by_family_id,
    'Extra-child code redeemed.'
  );
END;

-- Parent email accounts. One account owns one family (accounts.family_id).
CREATE TABLE IF NOT EXISTS accounts (
  email TEXT PRIMARY KEY,
  name TEXT NOT NULL DEFAULT '',
  password_hash TEXT NOT NULL,
  family_id TEXT NOT NULL,
  verified_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_accounts_family
  ON accounts(family_id);

-- 6-digit codes for email verify and password reset. Stored hashed.
CREATE TABLE IF NOT EXISTS email_codes (
  email TEXT NOT NULL,
  purpose TEXT NOT NULL,
  code_hash TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  tries INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (email, purpose)
);

-- Email invitations to join a family as another parent phone. The invitee
-- signs up with this email and joins the inviting family after verification,
-- or signs in with an existing account and joins the inviting family.
CREATE TABLE IF NOT EXISTS family_invites (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL,
  family_id TEXT NOT NULL,
  invited_by TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  accepted_at INTEGER,
  revoked_at INTEGER
);

CREATE INDEX IF NOT EXISTS idx_family_invites_email
  ON family_invites(email);
CREATE INDEX IF NOT EXISTS idx_family_invites_family
  ON family_invites(family_id);

-- Short-lived rate limit counters. Each row counts hits for one key in one
-- window. One upsert updates the count, so two requests cannot both pass a
-- limit at the same moment.
CREATE TABLE IF NOT EXISTS rate_limits (
  key TEXT PRIMARY KEY,
  count INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_rate_limits_expires
  ON rate_limits(expires_at);
