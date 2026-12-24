import {DatabaseSync} from 'node:sqlite'
import {mkdtempSync,mkdirSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {spawnSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=mkdtempSync(join(tmpdir(),'mini-test-'))
const account=join(root,'amaran Desktop','123_secure_id')
const file=join(account,'amaran.db')
function run(local,...args){
  const result=spawnSync(process.execPath,['--experimental-strip-types',join(import.meta.dirname,'bin/release-win/Mesh/link.mjs'),...args],{input:'',encoding:'utf8',env:{...process.env,LOCALAPPDATA:join(root,local),APPDATA:root,LIGHTSTUDIO_WINDOWS_TEST:"1"}})
  assert.equal(result.status,0,result.stderr)
  return result
}
assert.match(run('first').stdout,/"setup":true/)
mkdirSync(account,{recursive:true})
const db=new DatabaseSync(file)
db.exec(`CREATE TABLE mesh(net_key,app_key); INSERT INTO mesh VALUES ('${'12'.repeat(16)}','${'ab'.repeat(16)}');
CREATE TABLE fixtures(name,node_address); INSERT INTO fixtures VALUES ('amaran Verge Max #1',2),('amaran Verge Max #2',5)`)
db.close()
assert.match(run('first').stdout,/"ready":true/)
assert.match(run('manual',file).stdout,/"id":5/)
assert.match(run('manual','missing.db').stdout,/"ready":true/)
assert.match(run('invalid','missing.db').stdout,/"setup":true/)
console.log('Pairing setup, automatic and manual import, persistence and missing file checks passed')
