// NovaPhoto AI service worker: keeps the app shell available offline.
// Only same-origin GET requests are handled; API calls, Supabase and payments always go to the network.
const CACHE='novaphoto-v1';
const OFFLINE_URL='/offline.html';

self.addEventListener('install',e=>{
 e.waitUntil(caches.open(CACHE).then(c=>c.addAll([OFFLINE_URL,'/icons/icon-192.png'])).then(()=>self.skipWaiting()));
});

self.addEventListener('activate',e=>{
 e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim()));
});

self.addEventListener('fetch',e=>{
 const req=e.request;
 if(req.method!=='GET')return;
 const url=new URL(req.url);
 if(url.origin!==self.location.origin||url.pathname.startsWith('/api/'))return;
 // Pages: network first, offline page if the network is down.
 if(req.mode==='navigate'){
  e.respondWith(fetch(req).catch(()=>caches.match(OFFLINE_URL)));
  return;
 }
 // Build assets and icons never change for a given URL: cache first.
 if(url.pathname.startsWith('/_next/static/')||url.pathname.startsWith('/icons/')){
  e.respondWith(caches.match(req).then(hit=>hit||fetch(req).then(res=>{
   if(res.ok){const copy=res.clone();caches.open(CACHE).then(c=>c.put(req,copy))}
   return res;
  })));
 }
});
