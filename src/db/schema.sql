PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS users (
    id         TEXT PRIMARY KEY,              -- IdP sub (opaque string)
    name       TEXT NOT NULL,
    email      TEXT NOT NULL UNIQUE,
    created_at TEXT NOT NULL,                 -- RFC3339 (UTC)
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS recipes (
    id          TEXT PRIMARY KEY,             -- UUID
    user_id     TEXT NOT NULL REFERENCES users(id),
    title       TEXT NOT NULL,
    description TEXT NOT NULL,
    visibility  TEXT NOT NULL CHECK (visibility IN ('public', 'private')),
    created_at  TEXT NOT NULL,
    updated_at  TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS relation_tuples (
    id          TEXT PRIMARY KEY,             -- UUID
    object_type TEXT NOT NULL,
    object_id   TEXT NOT NULL,
    relation    TEXT NOT NULL CHECK (relation IN ('owner', 'editor')),
    user_id     TEXT NOT NULL,
    created_at  TEXT NOT NULL,
    UNIQUE (object_type, object_id, relation, user_id)
);

CREATE INDEX IF NOT EXISTS idx_recipes_created_id
    ON recipes (created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS idx_tuples_subject
    ON relation_tuples (object_type, user_id, relation);
