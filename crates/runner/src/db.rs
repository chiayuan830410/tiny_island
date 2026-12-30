//! SQLite persistence: append-only event log + yearly snapshots.
//! One .db file per run; backup = copy the file (SPEC §12).

use rusqlite::Connection;

pub struct Db {
    pub conn: Connection,
}

impl Db {
    pub fn open(path: &str) -> Self {
        let conn = Connection::open(path).expect("open db");
        conn.pragma_update(None, "journal_mode", "WAL").ok();
        conn.execute_batch(
            "CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT);
             CREATE TABLE IF NOT EXISTS snapshots(
                 year INTEGER PRIMARY KEY, clock_h INTEGER, blob BLOB);
             CREATE TABLE IF NOT EXISTS events(
                 id INTEGER PRIMARY KEY AUTOINCREMENT,
                 clock_h INTEGER, kind TEXT, person INTEGER,
                 tribe INTEGER, data TEXT);
             CREATE INDEX IF NOT EXISTS ev_clock ON events(clock_h);",
        )
        .expect("schema");
        Db { conn }
    }

    pub fn put_meta(&self, key: &str, value: &str) {
        self.conn
            .execute(
                "INSERT INTO meta(key,value) VALUES(?1,?2)
                 ON CONFLICT(key) DO UPDATE SET value=?2",
                (key, value),
            )
            .unwrap();
    }

    pub fn get_meta(&self, key: &str) -> Option<String> {
        self.conn
            .query_row("SELECT value FROM meta WHERE key=?1", [key], |r| r.get(0))
            .ok()
    }

    pub fn save_snapshot(&self, year: u64, clock_h: u64, blob: &[u8]) {
        self.conn
            .execute(
                "INSERT OR REPLACE INTO snapshots(year, clock_h, blob) VALUES(?1,?2,?3)",
                (year, clock_h, blob),
            )
            .unwrap();
    }

    pub fn last_snapshot(&self) -> Option<Vec<u8>> {
        self.conn
            .query_row(
                "SELECT blob FROM snapshots ORDER BY year DESC LIMIT 1",
                [],
                |r| r.get(0),
            )
            .ok()
    }

    pub fn add_event(&self, clock_h: u64, kind: &str, person: i64, tribe: i64, data: &str) {
        self.conn
            .execute(
                "INSERT INTO events(clock_h, kind, person, tribe, data)
                 VALUES(?1,?2,?3,?4,?5)",
                (clock_h, kind, person, tribe, data),
            )
            .unwrap();
    }

    pub fn event_count(&self) -> i64 {
        self.conn
            .query_row("SELECT COUNT(*) FROM events", [], |r| r.get(0))
            .unwrap_or(0)
    }
}
