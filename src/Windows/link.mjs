import {MeshCrypto} from './crypto.mts'
import {brightnessPacket,cctPacket,powerPacket,readStatePacket,decodeState} from './telink.mts'
import {DatabaseSync} from 'node:sqlite'
import {mkdirSync,readdirSync,existsSync} from 'node:fs'
import {join} from 'node:path'
import {createInterface} from 'node:readline'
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
    if(lights.length!==1 || meshes.length!==1)return
    const {net_key,app_key}=meshes[0],address=Number(lights[0].node_address)
    if(!Number.isInteger(address)||address<1||address>=32765)return
    new MeshCrypto(net_key,app_key)
    db.prepare('INSERT INTO pairing VALUES (?,?,?,0,-1)').run(net_key,app_key,address)
    row=db.prepare('SELECT * FROM pairing').get()
  }catch{}finally{source?.close()}
}
if(!row && process.argv[2]) importLocal(process.argv[2])
if(!row && !process.argv[2]){
  for(const base of [process.env.APPDATA,process.env.LOCALAPPDATA]){
    const root=join(base,'amaran Desktop')
    if(!existsSync(root))continue
    for(const child of readdirSync(root)){
      if(!row && child.endsWith('_secure_id'))importLocal(join(root,child,'amaran.db'))
    }
  }
}
if(!row){emit({setup:true});process.exitCode=2}
else run(row)
function run(row){
const mesh=new MeshCrypto(row.net,row.app)
const source=0x7ffd, target=row.address
emit({ready:true})
let iv,phase=0
function transmit(payload,proxy=false){
  const {seq}=db.prepare('UPDATE pairing SET seq=seq+1 RETURNING seq').get()
  const transport=proxy?payload:mesh.access(Buffer.concat([Buffer.from([0x26]),payload]),seq,source,target,iv)
  const bytes=mesh.network({source,destination:proxy?0:target,sequence:seq,iv,control:proxy,transport},proxy)
  emit({write:Buffer.concat([Buffer.from([proxy?2:0]),bytes]).toString('base64')})
}
function receive(bytes){
  const kind=bytes[0], data=bytes.subarray(1)
  if(kind===1){
    const index=mesh.readBeacon(data)
    if(!phase||iv!==index){
      iv=index; phase=1; transmit(Buffer.from([0,0]),true)
    }
    return
  }
  if(!phase||![0,2].includes(kind))return
  const msg=mesh.readNetwork(data,iv,kind===2), t=msg.transport
  if(kind===2){
    if(phase===1&&t.equals(Buffer.from([3,0,0,0]))){
      phase=2; transmit(Buffer.from([1,source>>8,source&255,0,1]),true)
    }else if(phase===2&&t.equals(Buffer.from([3,0,0,2]))){
      phase=3; emit({status:'Reading light'}); transmit(readStatePacket())
    }
    return
  }
  if(msg.source!==target||![1,source].includes(msg.destination)||msg.control||t[0]!== (64|mesh.aid))return
  const access=mesh.readAccess(t.subarray(1),msg)
  if(![0x26,0x27].includes(access[0]))return
  const state=decodeState(access.subarray(1))
  if(!state||!state.cct||state.intensity>1000)return
  const rx=msg.iv*16777216+msg.sequence
  if(rx<=row.rx)return
  db.prepare('UPDATE pairing SET rx=?').run(rx)
  row.rx=rx
  emit({on:!state.sleep,brightness:state.intensity/10,temp:state.cct})
}
createInterface({input:process.stdin}).on('line',line=>{
  const m=JSON.parse(line)
  if(m.reset){phase=0;return}
  if(m.ad){
    if(mesh.matchesAdvertisement(Buffer.from(m.ad,'base64'),[target]))emit({match:m.id})
    return
  }
  if(m.rx){
    try{receive(Buffer.from(m.rx,'base64'))}catch{emit({status:'Checking mesh response'})}
    return
  }
  if(phase!==3)return
  if(m.poll)transmit(readStatePacket())
  else if(typeof m.on==='boolean')transmit(powerPacket(m.on))
  else if(m.temp!==undefined)transmit(cctPacket(m.temp,m.brightness*10))
  else transmit(brightnessPacket(m.brightness*10))
}).on('close',()=>process.exit())
}
