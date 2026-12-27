import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';

const journal = readFileSync(new URL('../lib/journal.dart', import.meta.url), 'utf8');
const db = new DatabaseSync(':memory:');
db.exec("CREATE TABLE notes(day TEXT PRIMARY KEY, body TEXT NOT NULL)");
db.exec("INSERT INTO notes VALUES ('2026-12-31', 'old note')");
for (const [, sql] of journal.matchAll(/db\s*\.execute\(\s*"""([\s\S]*?)"""\)/g)) db.exec(sql);
assert.equal(db.prepare('SELECT body FROM notes').get().body, 'old note');

db.exec(`INSERT INTO activities(id,title,habit,start_day,interval_days) VALUES
  (1, 'Read', 0, '2026-12-31', 1),
  (2, 'Run', 1, '2026-12-31', 2)`);
const query = db.prepare(journal.match(/activitiesForDay = """([\s\S]*?)"""/)[1]);
const list = day => query.all({1:day}).map(row => [row.id, row.done]);
db.exec("INSERT INTO completions VALUES (2, '2026-12-31')");
db.exec("INSERT OR IGNORE INTO completions VALUES (2, '2026-12-31')");
assert.deepEqual(list('2026-12-30'), []);
assert.deepEqual(list('2026-12-31'), [[1, 0], [2, 1]]);
assert.deepEqual(list('2027-01-01'), [[1, 0]]);
assert.deepEqual(list('2027-01-02'), [[1, 0], [2, 0]]);
db.exec("DELETE FROM completions WHERE activity_id = 2 AND day = '2026-12-31'");
assert.deepEqual(list('2026-12-31'), [[1, 0], [2, 0]]);



