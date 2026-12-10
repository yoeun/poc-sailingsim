const {chromium}=require('playwright');
const http=require('http'),fs=require('fs'),path=require('path');
const root='/home/claude/c55';
const types={'.html':'text/html','.js':'text/javascript','.glb':'model/gltf-binary'};
const srv=http.createServer((q,s)=>{const p=path.join(root,decodeURIComponent(q.url.split('?')[0]));
 fs.readFile(fs.realpathSync(p),(e,d)=>{if(e){s.writeHead(404);s.end();return;}s.writeHead(200,{'Content-Type':types[path.extname(p)]||'application/octet-stream'});s.end(d);});}).listen(8765);
const outDir=process.argv[2];
const views=JSON.parse(fs.readFileSync(process.argv[3]));
(async()=>{const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
const p=await b.newPage({viewport:{width:1600,height:1000}});
p.on('console',m=>console.log('console',m.text()));p.on('pageerror',e=>console.log('err',e.message));
await p.goto('http://localhost:8765/view/index.html?f='+(process.argv[4]||'cruiser55.glb'));
console.log(await p.evaluate(()=>window.ready));
for(const [name,v] of Object.entries(views)){await p.evaluate(v=>window.shot(v.pos,v.tgt,v.opts||{}),v);
 await p.locator('canvas').screenshot({path:`${outDir}/${name}.png`});}
await b.close();srv.close();})();
