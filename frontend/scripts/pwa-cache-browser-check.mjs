import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {chromium} from 'playwright';

// Use the production-built service worker with a loopback fixture server.
// Non-public responses explicitly carry private/no-store: browsers do not
// expose every response header to the service worker.
const original=readFileSync(new URL('../dist/sw.js', import.meta.url),'utf8');
let sw=original;
const routes=new Map([
 ['/offline.html',{body:'<!doctype html><title>Offline fixture</title>',type:'text/html',policy:'public, max-age=60'}],
 ['/manifest.webmanifest',{body:'{}',type:'application/manifest+json',policy:'public, max-age=60'}],
 ['/icon.svg',{body:'<svg xmlns="http://www.w3.org/2000/svg"/>',type:'image/svg+xml',policy:'public, max-age=60'}],
 ['/icon-maskable.svg',{body:'<svg xmlns="http://www.w3.org/2000/svg"/>',type:'image/svg+xml',policy:'public, max-age=60'}],
 ['/assets/public-fixture-12345678.js',{body:'// public fixture',type:'text/javascript',policy:'public, max-age=3600'}],
 ['/assets/private-fixture-12345678.js',{body:'// protected fixture',type:'text/javascript',policy:'private, no-store',cookie:true}],
 ['/assets/no-cache-fixture-12345678.js',{body:'// revalidate fixture',type:'text/javascript',policy:'no-cache'}],
 ['/assets/unvisited-fixture-12345678.js',{body:'// unvisited fixture',type:'text/javascript',policy:'public, max-age=3600'}],
 ['/api/fixture',{body:'{}',type:'application/json',policy:'private, no-store'}],
]);
const server=createServer((req,res)=>{
 const pathname=new URL(req.url,'http://127.0.0.1').pathname;
 if(pathname==='/sw.js'){res.writeHead(200,{'Content-Type':'text/javascript','Cache-Control':'no-store'});res.end(sw);return;}
 if(pathname==='/'){res.writeHead(200,{'Content-Type':'text/html','Cache-Control':'no-store'});res.end('<!doctype html><title>Local SW fixture</title>');return;}
 const item=routes.get(pathname);
 if(!item){res.writeHead(404);res.end();return;}
 const headers={'Content-Type':item.type,'Cache-Control':item.policy};
 if(item.cookie)headers['Set-Cookie']='fixture=synthetic; SameSite=Strict';
 res.writeHead(200,headers);res.end(item.body);
});
await new Promise((yes,no)=>{server.once('error',no);server.listen(0,'127.0.0.1',yes)});
const origin='http://127.0.0.1:'+server.address().port;
let browser;
try{
 browser=await chromium.launch({headless:true,channel:'chrome'});
 const context=await browser.newContext({serviceWorkers:'allow'});
 const page=await context.newPage();
 await page.goto(origin);
 await page.evaluate(async()=>{
   window.registration=await navigator.serviceWorker.register('/sw.js',{updateViaCache:'none'});
   await navigator.serviceWorker.ready;
 });
 await page.waitForFunction(()=>navigator.serviceWorker.controller!==null);
 await page.evaluate(()=>{window.initialController=navigator.serviceWorker.controller;});
 const network=await page.evaluate(async()=>{
   const paths=['/assets/public-fixture-12345678.js','/assets/private-fixture-12345678.js','/assets/no-cache-fixture-12345678.js','/api/fixture'];
   return Promise.all(paths.map(async path=>{const r=await fetch(path);return {path,ok:r.ok,body:await r.text()}}));
 });
 assert.ok(network.every(x=>x.ok));
 await page.waitForFunction(async()=>{const names=await caches.keys();for(const name of names){const c=await caches.open(name);if(await c.match('/assets/public-fixture-12345678.js'))return true;}return false;});
 const cached=await page.evaluate(async()=>{const paths=[];for(const name of await caches.keys()){const cache=await caches.open(name);for(const request of await cache.keys())paths.push(new URL(request.url).pathname);}return paths.sort();});
 assert.ok(cached.includes('/assets/public-fixture-12345678.js'));
 for(const path of ['/assets/private-fixture-12345678.js','/assets/no-cache-fixture-12345678.js','/api/fixture'])assert.ok(!cached.includes(path),path+' must not be cached');
 await context.setOffline(true);
 const offline=await page.evaluate(async()=>{
   const paths=['/assets/public-fixture-12345678.js','/assets/private-fixture-12345678.js','/assets/no-cache-fixture-12345678.js','/assets/unvisited-fixture-12345678.js','/api/fixture'];
   return Promise.all(paths.map(async path=>{try{const r=await fetch(path);return {path,ok:r.ok,body:await r.text()}}catch{return {path,ok:false}}}));
 });
 assert.equal(offline[0].body,'// public fixture');
 assert.ok(offline.slice(1).every(item=>!item.ok),'non-public and unvisited assets are not served offline');
 await context.setOffline(false);
 sw=original+'\n// synthetic second install\n';
 await page.evaluate(async()=>{await window.registration.update()});
 await page.waitForFunction(()=>window.registration.waiting!==null);
 assert.equal(await page.evaluate(()=>navigator.serviceWorker.controller===window.initialController),true,'installed update must wait for explicit consent');
 await page.evaluate(()=>window.registration.waiting.postMessage('SKIP_WAITING'));
 await page.waitForFunction(()=>navigator.serviceWorker.controller!==window.initialController);
 await context.close();
 console.log(JSON.stringify({status:'PASS',publicCached:true,privateExcluded:true,noCacheExcluded:true,apiExcluded:true,unvisitedOfflineMiss:true,publicOffline:true,updateWaits:true,explicitActivation:true,fixtureOrigin:'loopback'}));
}finally{
 try { if(browser)await browser.close(); }
 finally { await new Promise(resolve=>server.close(resolve)); }
}
