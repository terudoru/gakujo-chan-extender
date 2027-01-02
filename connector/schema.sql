CREATE TABLE IF NOT EXISTS shares (
  owner TEXT PRIMARY KEY,
  grant_id TEXT NOT NULL UNIQUE,
  snapshot TEXT NOT NULL,
  expires INTEGER NOT NULL,
  pairing TEXT UNIQUE,
  pairing_expires INTEGER,
  read_token TEXT UNIQUE,
  token_expires INTEGER
);

CREATE INDEX IF NOT EXISTS shares_expiry ON shares(expires);

-- Keep the counters in the same transaction as every change to shares.
CREATE TABLE IF NOT EXISTS share_usage (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  total INTEGER NOT NULL,
  bytes INTEGER NOT NULL
);

-- Large snapshots store their unique version marker in shares.snapshot.
-- The old counters already charge for the marker, so deduct it exactly once.
CREATE TABLE IF NOT EXISTS share_parts (
  version TEXT NOT NULL,
  part INTEGER NOT NULL,
  payload TEXT NOT NULL,
  extra_bytes INTEGER GENERATED ALWAYS AS
    (length(CAST(payload AS BLOB)) - CASE WHEN part=0 THEN length(version) ELSE 0 END) STORED,
  PRIMARY KEY (version, part)
) WITHOUT ROWID;

CREATE TRIGGER IF NOT EXISTS part_insert AFTER INSERT ON share_parts BEGIN
  UPDATE share_usage SET bytes=bytes+NEW.extra_bytes;
END;

CREATE TRIGGER IF NOT EXISTS part_delete AFTER DELETE ON share_parts BEGIN
  UPDATE share_usage SET bytes=bytes-OLD.extra_bytes;
END;

CREATE TRIGGER IF NOT EXISTS parts_replace AFTER UPDATE OF snapshot ON shares
WHEN substr(OLD.snapshot,1,1)='@' AND OLD.snapshot<>NEW.snapshot BEGIN
  DELETE FROM share_parts WHERE version=OLD.snapshot;
END;

CREATE TRIGGER IF NOT EXISTS parts_remove AFTER DELETE ON shares
WHEN substr(OLD.snapshot,1,1)='@' BEGIN
  DELETE FROM share_parts WHERE version=OLD.snapshot;
END;

-- Track only generations that might have OAuth grants. A NULL due time
-- means the generation has not been retired yet.
CREATE TABLE IF NOT EXISTS grant_cleanup (
  grant_id TEXT PRIMARY KEY,
  due INTEGER,
  confirm INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS grant_cleanup_due ON grant_cleanup(due);

-- Both versions issue codes this way. Register before consent, including
-- shares created by the old Worker between this migration and cutover.
CREATE TRIGGER IF NOT EXISTS share_pairing AFTER UPDATE OF pairing ON shares
WHEN NEW.pairing IS NOT NULL BEGIN
  INSERT OR IGNORE INTO grant_cleanup (grant_id) VALUES (NEW.grant_id);
END;

CREATE TRIGGER IF NOT EXISTS share_insert AFTER INSERT ON shares BEGIN
  UPDATE share_usage SET total=total+1, bytes=bytes+length(CAST(NEW.snapshot AS BLOB));
END;

CREATE TRIGGER IF NOT EXISTS share_update AFTER UPDATE OF snapshot ON shares BEGIN
  UPDATE share_usage SET bytes=bytes-length(CAST(OLD.snapshot AS BLOB))+length(CAST(NEW.snapshot AS BLOB));
END;

CREATE TRIGGER IF NOT EXISTS share_rotate AFTER UPDATE OF grant_id ON shares
WHEN OLD.grant_id <> NEW.grant_id BEGIN
  UPDATE grant_cleanup SET due=unixepoch() WHERE grant_id=OLD.grant_id;
END;

CREATE TRIGGER IF NOT EXISTS share_delete AFTER DELETE ON shares BEGIN
  UPDATE share_usage SET total=total-1, bytes=bytes-length(CAST(OLD.snapshot AS BLOB));
  UPDATE grant_cleanup SET due=unixepoch() WHERE grant_id=OLD.grant_id;
END;

-- We cannot tell which existing shares have already issued grants.
INSERT OR IGNORE INTO grant_cleanup (grant_id) SELECT grant_id FROM shares;

-- One scan on installation or upgrade, including shares awaiting expiry cleanup.
INSERT OR REPLACE INTO share_usage (id, total, bytes)
SELECT 1, count(*), coalesce(sum(length(CAST(snapshot AS BLOB))), 0)
  + coalesce((SELECT sum(extra_bytes) FROM share_parts), 0) FROM shares;

-- Reapplying the schema must not reset the operator's choice.
CREATE TABLE IF NOT EXISTS server_policy (
  id INTEGER PRIMARY KEY CHECK (id=1),
  mode TEXT NOT NULL CHECK (mode IN ('legacy','personal','multi')),
  personal_owner TEXT
);

INSERT OR IGNORE INTO server_policy(id,mode) VALUES (1,'legacy');

CREATE TABLE IF NOT EXISTS members (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  created_at INTEGER NOT NULL DEFAULT (unixepoch()),
  quota INTEGER NOT NULL CHECK (quota BETWEEN 1 AND 67108864),
  suspended INTEGER NOT NULL DEFAULT 0 CHECK (suspended IN (0,1)),
  invitation TEXT UNIQUE,
  invite_expires INTEGER
);

CREATE TABLE IF NOT EXISTS member_devices (
  owner TEXT PRIMARY KEY,
  member_id TEXT NOT NULL REFERENCES members(id)
);

CREATE INDEX IF NOT EXISTS devices_by_member ON member_devices(member_id);

-- A link identifies a single device/account pair, not every device on
-- the member's invitation. The email only lives in the pending request.
CREATE TABLE IF NOT EXISTS google_links (
  owner TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  label TEXT NOT NULL,
  linked INTEGER NOT NULL DEFAULT (unixepoch())
) WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS google_subject ON google_links(subject);

CREATE TABLE IF NOT EXISTS google_pending (
  owner TEXT PRIMARY KEY,
  attempt TEXT NOT NULL,
  ticket TEXT UNIQUE,
  label TEXT NOT NULL,
  comparison TEXT NOT NULL,
  state TEXT UNIQUE,
  browser TEXT,
  subject TEXT,
  email TEXT,
  expires INTEGER NOT NULL DEFAULT (unixepoch()+600)
) WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS google_pending_expiry ON google_pending(expires);

CREATE TRIGGER IF NOT EXISTS forget_google_device AFTER DELETE ON member_devices BEGIN
  DELETE FROM google_links WHERE owner=OLD.owner;
  DELETE FROM google_pending WHERE owner=OLD.owner;
END;

-- KV can lag transaction consumption. Use the same database as live_shares
-- to decide which Google consent can claim a grant, exactly once.
CREATE TABLE IF NOT EXISTS google_consents (
  handle TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  choices TEXT NOT NULL,
  expires INTEGER NOT NULL DEFAULT (unixepoch()+600)
) WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS google_consent_expiry ON google_consents(expires);

-- Public operation references, independent of the one-time invitation secret.
-- A retry can locate the original user even after the invitation was consumed.
CREATE TABLE IF NOT EXISTS member_receipts (
  member_id TEXT PRIMARY KEY REFERENCES members(id) ON DELETE CASCADE,
  request_id TEXT UNIQUE,
  invite_id TEXT
) WITHOUT ROWID;

INSERT OR IGNORE INTO member_receipts(member_id,invite_id)
  SELECT id, CASE WHEN invitation IS NOT NULL THEN lower(hex(randomblob(16))) END FROM members;

CREATE TRIGGER IF NOT EXISTS receipt_insert AFTER INSERT ON members BEGIN
  INSERT INTO member_receipts(member_id,invite_id)
    VALUES (NEW.id, CASE WHEN NEW.invitation IS NOT NULL THEN lower(hex(randomblob(16))) END);
END;

CREATE TRIGGER IF NOT EXISTS receipt_invite AFTER UPDATE OF invitation ON members
WHEN NEW.invitation IS NOT OLD.invitation BEGIN
  UPDATE member_receipts SET invite_id=CASE WHEN NEW.invitation IS NOT NULL THEN lower(hex(randomblob(16))) END
    WHERE member_id=NEW.id;
END;

-- Opaque confirmation versions. The empty key covers the mode and the
-- identities eligible for personal use. User rows have independent versions
-- so one person's upload cannot block another person's administration.
CREATE TABLE IF NOT EXISTS admin_revisions (
  subject TEXT PRIMARY KEY,
  revision TEXT NOT NULL DEFAULT (lower(hex(randomblob(16))))
) WITHOUT ROWID;

INSERT OR IGNORE INTO admin_revisions(subject) SELECT '' UNION ALL SELECT id FROM members;

CREATE TRIGGER IF NOT EXISTS revision_policy AFTER UPDATE ON server_policy
WHEN NEW.mode<>OLD.mode OR NEW.personal_owner IS NOT OLD.personal_owner BEGIN
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16)))
    WHERE subject='' OR NEW.mode<>OLD.mode;
END;

CREATE TRIGGER IF NOT EXISTS revision_member_insert AFTER INSERT ON members BEGIN
  INSERT INTO admin_revisions(subject) VALUES (NEW.id);
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16))) WHERE subject='';
END;

-- The visible revision already changes at expiry. Removing the hidden code
-- later must not invalidate a confirmation made after it expired.
CREATE TRIGGER IF NOT EXISTS revision_member_change AFTER UPDATE ON members
WHEN NOT (OLD.invite_expires IS NOT NULL AND OLD.invite_expires<=unixepoch()
  AND NEW.invitation IS NULL AND NEW.invite_expires IS NULL
  AND NEW.name=OLD.name AND NEW.created_at=OLD.created_at
  AND NEW.quota=OLD.quota AND NEW.suspended=OLD.suspended) BEGIN
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16))) WHERE subject=NEW.id;
END;

-- Upgrades replace the original unconditional trigger only after installing its successor.
DROP TRIGGER IF EXISTS revision_member_update;

CREATE TRIGGER IF NOT EXISTS revision_member_delete AFTER DELETE ON members BEGIN
  DELETE FROM admin_revisions WHERE subject=OLD.id;
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16))) WHERE subject='';
END;

-- consume_invitation also updates the member on every device registration.
CREATE TRIGGER IF NOT EXISTS revision_device_insert AFTER INSERT ON member_devices BEGIN
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16))) WHERE subject='';
END;

CREATE TRIGGER IF NOT EXISTS revision_device_delete AFTER DELETE ON member_devices BEGIN
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16))) WHERE subject IN ('',OLD.member_id);
END;

CREATE TRIGGER IF NOT EXISTS revision_share_insert AFTER INSERT ON shares BEGIN
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16)))
    WHERE subject=coalesce((SELECT member_id FROM member_devices WHERE owner=NEW.owner),'');
END;

CREATE TRIGGER IF NOT EXISTS revision_share_update AFTER UPDATE OF snapshot ON shares BEGIN
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16)))
    WHERE subject=coalesce((SELECT member_id FROM member_devices WHERE owner=NEW.owner),'');
END;

CREATE TRIGGER IF NOT EXISTS revision_share_delete AFTER DELETE ON shares BEGIN
  UPDATE admin_revisions SET revision=lower(hex(randomblob(16)))
    WHERE subject=coalesce((SELECT member_id FROM member_devices WHERE owner=OLD.owner),'');
END;

CREATE TRIGGER IF NOT EXISTS consume_invitation AFTER INSERT ON member_devices BEGIN
  UPDATE members SET invitation=NULL, invite_expires=NULL WHERE id=NEW.member_id;
END;

CREATE TRIGGER IF NOT EXISTS remove_member BEFORE DELETE ON members BEGIN
  DELETE FROM shares WHERE owner IN (SELECT owner FROM member_devices WHERE member_id=OLD.id);
  DELETE FROM member_devices WHERE member_id=OLD.id;
END;

-- Removing the sole registered owner must not reopen first-device enrollment.
CREATE TRIGGER IF NOT EXISTS close_personal_slot AFTER DELETE ON members BEGIN
  UPDATE server_policy SET mode='multi', personal_owner=NULL WHERE id=1 AND mode='personal';
END;

CREATE TRIGGER IF NOT EXISTS suspend_member AFTER UPDATE OF suspended ON members
WHEN NEW.suspended=1 BEGIN
  UPDATE members SET invitation=NULL, invite_expires=NULL WHERE id=NEW.id;
  UPDATE shares SET pairing=NULL, pairing_expires=NULL WHERE owner IN
    (SELECT owner FROM member_devices WHERE member_id=NEW.id);
END;

-- Keep the slot across expiration. Only an explicit disconnect releases it.
CREATE TRIGGER IF NOT EXISTS claim_personal_slot AFTER INSERT ON shares BEGIN
  UPDATE server_policy SET personal_owner=NEW.owner
    WHERE id=1 AND mode='personal' AND personal_owner IS NULL AND NOT EXISTS (SELECT 1 FROM members);
END;

-- After switching modes, the first upload may reuse a row awaiting expiry cleanup.
CREATE TRIGGER IF NOT EXISTS claim_renewed_slot AFTER UPDATE OF grant_id ON shares
WHEN OLD.grant_id<>NEW.grant_id BEGIN
  UPDATE server_policy SET personal_owner=NEW.owner
    WHERE id=1 AND mode='personal' AND personal_owner IS NULL AND NOT EXISTS (SELECT 1 FROM members);
END;

CREATE TABLE IF NOT EXISTS revoked_connections (
  grant_id TEXT NOT NULL,
  connection_id TEXT NOT NULL,
  PRIMARY KEY(grant_id,connection_id)
) WITHOUT ROWID;

-- A later KV listing can lag behind the one the user saw. Remember only
-- the opaque references, never OAuth tokens, client names or redirect URLs.
CREATE TABLE IF NOT EXISTS listed_connections (
  grant_id TEXT NOT NULL,
  connection_id TEXT NOT NULL,
  PRIMARY KEY(grant_id,connection_id)
) WITHOUT ROWID;

CREATE TRIGGER IF NOT EXISTS forget_revocations AFTER DELETE ON shares BEGIN
  DELETE FROM revoked_connections WHERE grant_id=OLD.grant_id;
  DELETE FROM listed_connections WHERE grant_id=OLD.grant_id;
END;

CREATE TRIGGER IF NOT EXISTS rotate_revocations AFTER UPDATE OF grant_id ON shares
WHEN OLD.grant_id<>NEW.grant_id BEGIN
  DELETE FROM revoked_connections WHERE grant_id=OLD.grant_id;
  DELETE FROM listed_connections WHERE grant_id=OLD.grant_id;
END;

CREATE VIEW IF NOT EXISTS share_sizes AS
  SELECT owner, length(CAST(snapshot AS BLOB)) + CASE WHEN substr(snapshot,1,1)='@'
    THEN coalesce((SELECT sum(extra_bytes) FROM share_parts WHERE version=snapshot),0)
    ELSE 0 END AS bytes FROM shares;

CREATE VIEW IF NOT EXISTS member_usage AS
  SELECT member_id, count(*) AS devices, coalesce(sum(bytes),0) AS used
  FROM member_devices LEFT JOIN share_sizes USING(owner) GROUP BY member_id;

-- Check membership on every read, code exchange and token issuance.
CREATE VIEW IF NOT EXISTS live_shares AS
  SELECT s.* FROM shares s JOIN server_policy p ON p.id=1
    LEFT JOIN member_devices d ON d.owner=s.owner LEFT JOIN members m ON m.id=d.member_id
  WHERE s.expires>unixepoch() AND (m.suspended=0 OR (d.owner IS NULL AND
    (p.mode='legacy' OR (p.mode='personal' AND p.personal_owner=s.owner))));

-- Keep the provider's random grant ID only until cleanup. A stale listing
-- may initially leave just the opaque connection ID to look up later.
CREATE TABLE IF NOT EXISTS connection_cleanup (
  grant_id TEXT NOT NULL,
  connection_id TEXT NOT NULL,
  provider_id TEXT,
  due INTEGER NOT NULL DEFAULT (unixepoch()+120),
  PRIMARY KEY(grant_id,connection_id),
  FOREIGN KEY(grant_id,connection_id) REFERENCES revoked_connections ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS connection_cleanup_due ON connection_cleanup(due);

-- Commit the denial and the retry together, even if the Worker stops before
-- calling KV. Retiring the generation already removes its revocations.
CREATE TRIGGER IF NOT EXISTS queue_connection_cleanup AFTER INSERT ON revoked_connections BEGIN
  INSERT INTO connection_cleanup (grant_id, connection_id) VALUES (NEW.grant_id, NEW.connection_id);
END;

-- One published grant per share generation and registered client. The
-- provider's random ID lets us clean up even if KV never lists the old grant.
CREATE TABLE IF NOT EXISTS current_oauth_grants (
  grant_id TEXT NOT NULL REFERENCES shares(grant_id) ON DELETE CASCADE,
  client_key TEXT NOT NULL,
  connection_id TEXT,
  provider_id TEXT,
  CHECK ((connection_id IS NULL) = (provider_id IS NULL)),
  PRIMARY KEY(grant_id,client_key),
  UNIQUE(grant_id,connection_id)
) WITHOUT ROWID;

CREATE TRIGGER IF NOT EXISTS rotate_oauth_grants BEFORE UPDATE OF grant_id ON shares
WHEN OLD.grant_id<>NEW.grant_id BEGIN
  DELETE FROM current_oauth_grants WHERE grant_id=OLD.grant_id;
END;

-- Remember the client until this share generation ends. Removing the marker
-- would revive pre-upgrade grants absent from the KV list at consent time.
CREATE TRIGGER IF NOT EXISTS forget_oauth_grant AFTER INSERT ON revoked_connections BEGIN
  UPDATE current_oauth_grants SET connection_id=NULL, provider_id=NULL
    WHERE grant_id=NEW.grant_id AND connection_id=NEW.connection_id;
END;

-- Publish, deny and enqueue as a single write. Only the previous connection
-- is denied, so the deletion trigger above leaves the replacement intact.
CREATE TRIGGER IF NOT EXISTS replace_oauth_grant AFTER UPDATE ON current_oauth_grants
WHEN OLD.connection_id IS NOT NULL AND NEW.connection_id IS NOT NULL AND OLD.connection_id<>NEW.connection_id BEGIN
  INSERT INTO revoked_connections (grant_id,connection_id) VALUES (OLD.grant_id,OLD.connection_id);
  UPDATE connection_cleanup SET provider_id=OLD.provider_id
    WHERE grant_id=OLD.grant_id AND connection_id=OLD.connection_id;
END;
