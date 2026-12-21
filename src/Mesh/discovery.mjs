// One controller sequence for this mesh, independent incoming counters per light.
export function catalog(db, row, root, fs, DatabaseSync) {
  db.exec(
    'CREATE TABLE IF NOT EXISTS fixtures_local(address INTEGER PRIMARY KEY,name TEXT,rx INTEGER NOT NULL DEFAULT -1)',
  );
  if (valid(row.address))
    db.prepare('INSERT OR IGNORE INTO fixtures_local VALUES (?,?,?)').run(row.address, 'Verge Max', row.rx);
  if (fs.existsSync(root))
    for (const account of fs.readdirSync(root)) {
      if (!account.endsWith('_secure_id')) continue;
      const file = root + account + '/amaran.db';
      if (!fs.existsSync(file)) continue;
      let desktop;
      try {
        desktop = new DatabaseSync(file, { readOnly: true });
        const meshes = desktop.prepare('select net_key,app_key from mesh').all();
        if (
          meshes.length !== 1 ||
          meshes[0].net_key.toLowerCase() !== row.net.toLowerCase() ||
          meshes[0].app_key.toLowerCase() !== row.app.toLowerCase()
        )
          continue;
        for (const f of desktop.prepare('select name,node_address from fixtures where state=3').all()) {
          const addr = Number(f.node_address);
          if (!valid(addr)) continue;
          db.prepare(
            'INSERT INTO fixtures_local(address,name) VALUES(?,?) ON CONFLICT(address) DO UPDATE SET name=excluded.name',
          ).run(addr, f.name || 'amaran ' + addr);
        }
      } catch {
      } finally {
        desktop?.close();
      }
    }
  return new Map(
    db
      .prepare('select address,name from fixtures_local')
      .all()
      .map((f) => [f.address, f.name]),
  );
}
export function valid(addr) {
  return Number.isInteger(addr) && addr > 1 && addr < 0x7ffd;
}
export function acceptReading(db, row, devices, id, rx) {
  if (!valid(id)) return false;
  const name = devices.get(id) || 'amaran ' + id;
  const changed = db
    .prepare(
      'INSERT INTO fixtures_local VALUES (?,?,?) ON CONFLICT(address) DO UPDATE SET rx=excluded.rx WHERE fixtures_local.rx<excluded.rx',
    )
    .run(id, name, rx);
  if (!changed.changes) return false;
  if (id === row.address) db.prepare('UPDATE pairing SET rx=max(rx,?)').run(rx);
  devices.set(id, name);
  return true;
}
