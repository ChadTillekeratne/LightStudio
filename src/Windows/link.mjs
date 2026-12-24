import {MeshCrypto} from './crypto.mts'

import {DatabaseSync} from 'node:sqlite'
import {mkdirSync,readdirSync,existsSync} from 'node:fs'
import {join} from 'node:path'

const emit = obj => console.log(JSON.stringify(obj))
const dir=join(process.env.LOCALAPPDATA,'Amaran Mini')
mkdirSync(dir,{recursive:true})
const db=new DatabaseSync(join(dir,'controller.sqlite'))
db.exec('CREATE TABLE IF NOT EXISTS pairing(net TEXT PRIMARY KEY, app TEXT, address INTEGER, seq INTEGER, rx INTEGER)')
let row=db.prepare('SELECT * FROM pairing').get()
function importLocal(path){
  let source
  try {
    source=new DatabaseSync(path,{readOnly:true})
    const meshes=source.prepare('SELECT net_key,app_key FROM mesh').all()
    const lights=source.prepare("SELECT node_address FROM fixtures WHERE lower(name) LIKE '%verge max%'").all()
    if(!lights.length || meshes.length!==1)return
    const {net_key,app_key}=meshes[0],address=Number(lights[0].node_address)
    if(!Number.isInteger(address)||address<2||address>=32765)return
    new MeshCrypto(net_key,app_key)
    if(row) {
      const result=db.prepare('UPDATE pairing SET net=?,app=?,address=? WHERE address=0 AND seq=0 AND rx=-1 AND NOT EXISTS(SELECT 1 FROM fixtures_local UNION ALL SELECT 1 FROM enrolled UNION ALL SELECT 1 FROM controllers)').run(net_key,app_key,address)
      if(!result.changes)return
    } else db.prepare('INSERT INTO pairing VALUES (?,?,?,0,-1)').run(net_key,app_key,address)
    row=db.prepare('SELECT * FROM pairing').get()
    db.exec('CREATE TABLE IF NOT EXISTS fixtures_local(address INTEGER PRIMARY KEY,name TEXT,rx INTEGER NOT NULL DEFAULT -1)')
    for(const device of source.prepare("SELECT node_address,name FROM fixtures WHERE lower(name) LIKE '%verge max%'").all()){
      const id=Number(device.node_address)
      if(Number.isInteger(id)&&id>1&&id<32765)db.prepare('INSERT OR IGNORE INTO fixtures_local VALUES(?,?,-1)').run(id,device.name)
    }
  }catch{}finally{source?.close()}
}
if(!row?.address && process.argv[2]) importLocal(process.argv[2])
if(!row?.address && !process.argv[2]){
  for(const base of [process.env.APPDATA,process.env.LOCALAPPDATA]){
    const root=join(base,'amaran Desktop')
    if(!existsSync(root))continue
    for(const child of readdirSync(root)){
      if(!row?.address && child.endsWith('_secure_id'))importLocal(join(root,child,'amaran.db'))
    }
  }
}
if(!row||!row.address)emit({setup:true})
else emit({ready:true})
db.close()
await import('./controller.mjs')
