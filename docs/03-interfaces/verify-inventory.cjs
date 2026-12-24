// ChatNet source inventory verifier, version 1.0.0, 2026-12-15.
// Baseline: 16071abb866ca2483818fd154038063e6f3d56fd. Initial Level A drift check.
// Sources: backend/cmd/* production handlers and Go net/http status constants.
const fs=require('fs'),path=require('path'),cp=require('child_process');
const dir='docs/03-interfaces/';
const src={};for(const f of cp.execFileSync('git',['ls-files','backend/cmd'],{encoding:'utf8'}).trim().split('\n'))if(f.endsWith('.go')&&!f.endsWith('_test.go'))src[f]=fs.readFileSync(f,'utf8');
const routes=new Map, proxy=[], health=[];function add(f,m,p){const svc=f.split('/')[2];if(p.startsWith('/api/')){const id=m+' '+p;if(routes.has(id))throw Error('duplicate '+id);routes.set(id,{f,m,p,svc});}else health.push([svc,m,p,f]);}
for(const [f,s] of Object.entries(src)){
  for(const q of s.matchAll(/\b(?:mux\.Handle(?:Func)?|mount)\("(GET|POST|PUT|PATCH|DELETE|OPTIONS|HEAD) (\/[^"]+)"/g)){if((f.includes('/gateway/')&&q[2]==='/api/link-preview')||q[2]==='/api/feed/mentions/{id}/')continue;add(f,q[1],q[2]);}
  for(const q of s.matchAll(/\badd\("(GET|POST|PUT|PATCH|DELETE)", "(\/[^"]+)"/g))add(f,q[1],q[2]);
  if(f.endsWith('/scheduled_messages_http.go')){const q=s.match(/const queue = "([^"]+)"/)[1];for(const m of s.matchAll(/"(GET|POST|PATCH|DELETE) " \+ queue(?: \+ "([^"]+)")?\s*:/g))add(f,m[1],q+(m[2]||''));}
  if(f==='backend/cmd/feed/main.go'){const q=s.match(/for _, action := range \[\]string\{([^}]+)\}\s*\{\s*mux\.Handle\("POST (\/[^"]+)"/);if(!q)throw Error('notification action registrations moved');for(const a of q[1].matchAll(/"([^"]+)"/g))add(f,'POST',q[2]+a[1]);}
  if(f.includes('/gateway/'))for(const q of s.matchAll(/\bmux\.Handle\("(?:(GET|POST|PUT|PATCH|DELETE) )?(\/[^"]+)", (\w+)Proxy\)/g))proxy.push([q[1],q[2],q[3]]);
}
const events=new Map;function evt(type,f){if(!events.has(type))events.set(type,new Set);events.get(type).add(f);}
for(const [f,s] of Object.entries(src)){
 for(const q of s.matchAll(/(?:realtimeEvent|callEvent)\s*\{\s*Type:\s*"([^"]+)"/g))evt(q[1],f);
 for(const q of s.matchAll(/publishCallEvent\([^\n]*?,\s*"(call\.[^"]+)"/g))evt(q[1],f);
 for(const q of s.matchAll(/\.Publish\([^\n]*?,\s*\x60\{"type":"([^"]+)"/g))evt(q[1],f);
}
const err={}; const status={}; const goRoot=cp.execFileSync('go',['env','GOROOT'],{encoding:'utf8'}).trim();
for(const q of fs.readFileSync(path.join(goRoot,'src/net/http/status.go'),'utf8').matchAll(/\b(Status\w+)\s*=\s*(\d+)/g))status[q[1]]=+q[2];
for(const [f,s] of Object.entries(src)){const svc=f.split('/')[2]; err[svc]??=new Set;
 for(const q of s.matchAll(/(?:httpx\.(?:Error|JSON)|http\.Error|writeJSON)\(([^\n]*)/g)){
 const m=q[1].match(/^w,\s*(?:(\d{3})|http\.(Status\w+))/)?? q[1].match(/,\s*http\.(Status\w+)\)/);
 if(m){const c=+m[1]||status[m[2]||m[1]];if(c>=400)err[svc].add(c);}
 }
}
const read=f=>fs.readFileSync(dir+f,'utf8'); const j=f=>JSON.parse(read(f));

const sorted=[...routes.entries()].sort(([a],[b])=>a.localeCompare(b));const bad=[];for(const [id,{svc,m,p}] of sorted){if(svc==='gateway')continue;const out=proxy.filter(([g,q])=>(!g||g===m)&&(q.endsWith('/')?p.startsWith(q):q===p)).sort((a,b)=>b[1].length-a[1].length)[0];if(!out||out[2]!==svc)bad.push(id);}
if(bad.length)throw Error('No matching gateway proxy: '+bad);
const counts={};for(const [,q] of sorted)counts[q.svc]=(counts[q.svc]||0)+1;


const tally=n=>Object.fromEntries(Object.entries(n).sort()); const N=routes.size; const rawTypes=[...events.keys()].sort();

// Gateway aggregate health chooses the status in a local variable and passes
// it to writeJSON; the generic literal-call scanner cannot see that status.
const gatewaySource=src['backend/cmd/gateway/main.go'];
if (/code\s*=\s*http\.StatusServiceUnavailable\b/.test(gatewaySource)&&/writeJSON\(w,\s*code,/.test(gatewaySource))err.gateway.add(status.StatusServiceUnavailable);
const oa=j('openapi.json'), ai=j('realtime.asyncapi.json'), api=read('API_CATALOG.md'), re=read('REALTIME_EVENT_CATALOG.md'), er=read('ERROR_CATALOG.md');
const spec=new Map(Object.entries(oa.paths).flatMap(([p,ops])=>Object.entries(ops).map(([m,q])=>[m.toUpperCase()+' '+p,q])));
const catalog=new Map([...api.matchAll(/^\| (GET|POST|PATCH|PUT|DELETE) \| (\/api\/[^ ]+) \| \[[^\]]+\]\(\.\.\/\.\.\/([^)]+)\) \|$/gm)].map(q=>[q[1]+' '+q[2],q[3]]));const ids=[...spec.values()].map(q=>q.operationId);
const diff=(a,b)=>[...[...a].filter(k=>!b.has(k)),...[...b].filter(k=>!a.has(k))];
const failures=[...diff(new Set(routes.keys()),new Set(spec.keys())),...diff(new Set(routes.keys()),new Set(catalog.keys()))];
for(const [id,q] of routes) if(spec.get(id)?.['x-source']!==q.f||catalog.get(id)!==q.f)failures.push('source mismatch '+id);
for(const [id,q] of spec){const p=id.split(' ')[1], names=[...p.matchAll(/\{([^}]+)\}/g)].map(q=>q[1]);for(const n of names)if(!q.parameters?.some(v=>v.name===n&&v.in==='path'&&v.required===true))failures.push('path parameter '+id+' '+n);}
if(new Set(ids).size!==ids.length)failures.push('duplicate operationId');
const norm=x=>x.replace(/\{[^}]+\}/g,'{}');if(new Set(Object.keys(oa.paths).map(norm)).size!==Object.keys(oa.paths).length)failures.push('equivalent path templates');
failures.push(...diff(new Set(rawTypes),new Set(ai.components.messages.ChatUpdate['x-observed-types'])));
failures.push(...diff(new Set(rawTypes),new Set([...re.matchAll(/^\| ([a-z]+(?:\.[a-z0-9-]+)*) \| \[/gm)].map(q=>q[1]))));
for(const [svc,name] of Object.entries({auth:'Auth',chat:'Chat',feed:'Feed',call:'Call',translate:'Translation',gateway:'Gateway'})){const line=er.match(new RegExp('^\\| '+name+' \\| ([0-9, ]+) \\|$','m'));failures.push(...diff(err[svc],new Set((line?.[1]??'').split(/,\s*/).filter(Boolean).map(Number))).map(n=>name+' '+n));}

const chatStream=src['backend/cmd/chat/main.go'];
const observedFrames=new Set([...chatStream.matchAll(/"event: ([a-z-]+)\\ndata:/g)].map(m=>m[1]));
const documentedFrames=new Set(Object.values(ai.components.messages).map(m=>m.name));
failures.push(...diff(observedFrames,documentedFrames).map(f=>'SSE frame: '+f));
if(!/^\| session-revoked \|/m.test(re))failures.push('missing revocation frame in realtime catalog');

const databaseDir='backend/internal/database/';
const migrationSource=fs.readFileSync(databaseDir+'migrate.go','utf8');
const scheduleSource=fs.readFileSync(databaseDir+'scheduled_messages.go','utf8');
function migrations(source){
  const embedded=new Map([...source.matchAll(/\/\/go:embed\s+(migrations\/[^\s]+)\s*\r?\nvar\s+(\w+)\s+string/g)].map(q=>[q[2],q[1]]));
  return [...source.matchAll(/tx\.Exec\(ctx,\s*(\w+)\)/g)].map(q=>embedded.get(q[1])).filter(Boolean);
}
const sharedSQL=migrations(migrationSource);
const scheduledSQL=migrations(scheduleSource);
const docsMigration=fs.readFileSync('docs/04-backend/DATABASE_MIGRATIONS.md','utf8');
const docOrder=[...docsMigration.matchAll(/^\d+\.\s+([\w]+\.sql)\s*$/gm)].map(q=>'migrations/'+q[1]);
if(JSON.stringify(sharedSQL)!==JSON.stringify(docOrder))failures.push('shared migration execution order');
if(!/database\.MigrateScheduledMessages\(ctx, db\)/.test(src['backend/cmd/chat/main.go'])||
   scheduledSQL.length!==1||!docsMigration.includes(scheduledSQL[0].split('/').pop()))failures.push('Chat-only scheduled migration');
const tables=sql=>new Set([...sql.matchAll(/\bCREATE TABLE(?: IF NOT EXISTS)?\s+([a-z_][a-z_0-9]*)/gi)].map(q=>q[1]));
const baseTables=tables(fs.readFileSync(databaseDir+'schema.sql','utf8'));
const addedTables=tables([...sharedSQL,...scheduledSQL].map(f=>fs.readFileSync(databaseDir+f,'utf8')).join('\n'));
for(const name of baseTables)addedTables.delete(name);
const schemaDocs=fs.readFileSync('docs/04-backend/DATABASE_SCHEMA.md','utf8');
const valuesOn=(doc, prefix)=>new Set([...(doc.split(/\r?\n/).find(line=>line.startsWith(prefix))||'').matchAll(/`([a-z_][a-z_0-9]*)`/g)].map(q=>q[1]));
for(const [name,got,want] of [
  ['base tables',valuesOn(schemaDocs,'Base table names ('),baseTables],
  ['migration-added tables',valuesOn(schemaDocs,'Additional table names introduced'),addedTables],
]){
  failures.push(...diff(got,want).map(k=>name+': '+k));
}
const internal=fs.readdirSync('backend/internal',{withFileTypes:true}).filter(x=>x.isDirectory()).map(x=>x.name);
const backendDocs=fs.readFileSync('docs/04-backend/BACKEND_OVERVIEW.md','utf8');
const packageTable=backendDocs.split('| Package | Purpose |')[1]?.split(/\r?\n\r?\n/)[0]||'';
const listed=new Set([...packageTable.matchAll(/^\| ([a-z]+) \|/gm)].map(q=>q[1]));
failures.push(...diff(new Set(internal),listed).map(k=>'backend/internal package: '+k));
const envName=new Set();
const goPaths=cp.execFileSync('git',['ls-files','backend/cmd','backend/internal'],{encoding:'utf8'}).trim().split(/\r?\n/);
for(const f of goPaths.filter(f=>f.endsWith('.go')&&!f.endsWith('_test.go'))){
  const s=fs.readFileSync(f,'utf8');
  for(const q of s.matchAll(/(?:config\.Env|os\.(?:Getenv|LookupEnv))\("([A-Z][A-Z0-9_]+)"/g))envName.add(q[1]);
  for(const q of s.matchAll(/firstEnvDefault\("[^"]+", "([A-Z][A-Z0-9_]+)"/g))envName.add(q[1]);
}
const envDocs=fs.readFileSync('docs/08-operations/ENVIRONMENT_CONFIGURATION.md','utf8');
const documentedEnv=new Set([...envDocs.matchAll(/`([A-Z][A-Z0-9_]+)`/g)].map(q=>q[1]));
for(const k of envName)if(!documentedEnv.has(k))failures.push('undocumented literal Go env: '+k);
if(failures.length){console.error(failures);process.exitCode=1;}
else console.log('PASS: '+N+' public operations, '+(N-1)+' gateway mappings, '+rawTypes.length+' SSE update types, six HTTP-status inventories; '+sharedSQL.length+' shared migrations + '+scheduledSQL.length+' Chat-only; '+baseTables.size+' base + '+addedTables.size+' incremental tables; '+internal.length+' backend packages; '+envName.size+' literal Go env names covered; 0 diff.');
