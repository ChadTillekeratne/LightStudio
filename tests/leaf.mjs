import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';

const token = randomUUID();
const root = '/api/v1/' + token;
const writes = [];
const server = createServer(async (req, res) => {
  if (req.url === '/api/v1/new' && req.method === 'POST') {
    return res.end(JSON.stringify({auth_token:token}));
  }
  if (req.url === root + '/' && req.method === 'GET') {
    return res.end(JSON.stringify({
      state:{on:{value:true}, brightness:{value:40}, colorMode:'hs', hue:{value:120},
        sat:{value:75}, ct:{value:3000,min:2200,max:6200}},
      effects:{effectsList:['Test scene']}
    }));
  }
  if (req.url === root + '/effects/select' && req.method === 'GET') return res.end('Test scene');
  if (req.url === root + '/redirect') {
    return res.writeHead(302,{Location:root}).end();
  }
  if (req.method === 'PUT' && [root+'/state',root+'/effects'].includes(req.url)) {
    let body = '';
    for await (const chunk of req) body += chunk;
    if (req.url === root+'/effects' && JSON.parse(body).write?.command === 'requestAll') {
      return res.end(JSON.stringify({animations:[{animName:'Test scene'},{animName:'Blue',hexPalette:['002EFF','#00EDFF','bad']},{animName:'Blue',hexPalette:[1]}]}));
    }
    writes.push(JSON.parse(body));
    return res.writeHead(204).end();
  }
  res.writeHead(403).end();
});
server.listen(0,'127.0.0.1',()=>{
  const child = spawn('.build/tests/LeafChecks',[String(server.address().port)],{stdio:'inherit'});
  child.on('exit',code=>{
    server.close();
    assert.equal(code,0);
    assert.deepEqual(writes,[{on:{value:true}},
      {brightness:{value:40},hue:{value:120},sat:{value:75}},
      {brightness:{value:25},ct:{value:6200}},{select:'Test scene'}]);
  });
});
