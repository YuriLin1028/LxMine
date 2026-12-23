'use strict';
const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto');
const root = process.argv[2] || path.resolve(__dirname,'../..');
const raw = path.join(root,'apps/harmony/entry/src/main/resources/rawfile');
const out = path.join(__dirname,'AppleResources');
const manifest = {};
function copy(src, rel) {
  if (/((^|\/)(sources|音源)\/|dev-source\.js|lx-sources-default\.json|private-test-sources\.json)/i.test(rel)) throw Error('禁止打包 '+rel);
  if (fs.lstatSync(src).isDirectory()) {
    for (const entry of fs.readdirSync(src).sort()) copy(path.join(src,entry),rel+'/'+entry);
    return;
  }
  if (!fs.lstatSync(src).isFile()) throw Error('不支持的资源 '+rel);
  const file=path.join(out,rel);
  fs.mkdirSync(path.dirname(file), {recursive:true});
  const size=fs.statSync(src).size;
  let data;
  for(let attempt=0;attempt<4;attempt++){
    data=fs.readFileSync(src);
    if (data.length===size && (!/\.(js|css|html|json)$/.test(rel)||!data.includes(0))) break;
    if(attempt===3)throw Error('读取异常 '+rel);
  }
  fs.writeFileSync(file,data);
  manifest[rel]=crypto.createHash('sha256').update(data).digest('hex');
}
for(const name of ['lx-runtime','mine-stage/folia-stage','mine-stage/assets','mine-stage/css','mine-stage/vendor']) copy(path.join(raw,name),name);
for(const item of fs.readdirSync(path.join(raw,'mine-stage')).sort()){
  if (/^(?:mine-stage-[\w-]+\.js|sonic-[\w-]+\.js|manifest\.json|harmony-stage\.html|plain-stage\.html|LICENSE|NOTICE.md)$/.test(item)) copy(path.join(raw,'mine-stage',item),'mine-stage/'+item);
}
const media=path.resolve(raw,'../base/media');
const catalog=path.join(__dirname,'Sources/Assets.xcassets/Harmony');
for (const file of fs.readdirSync(media).sort()) {
  if(!/^(?:ic_\w+|chip_\w+|fullscreen|refresh|symbol_clock|scan|history|memory|workspace|workbench|shrink|mic|rotate)\.svg$/.test(file)) continue;
  copy(path.join(media,file),'icons/'+file);
  const dir=path.join(catalog,path.basename(file,'.svg')+'.imageset');
  fs.mkdirSync(dir,{recursive:true});
  fs.copyFileSync(path.join(out,'icons',file),path.join(dir,file));
  fs.writeFileSync(path.join(dir,'Contents.json'),JSON.stringify({
    images:[{idiom:'universal',filename:file}],info:{author:'xcode',version:1},
    properties:{'preserves-vector-representation':true}
  })+'\n');
}
for(const pid of ['lm','hw','tx','wy','kg','kw'])copy(path.join(root,'apps/desktop/public/lxmine/logo-'+pid+'.png'),'logo-'+pid+'.png');
fs.writeFileSync(path.join(out,'resources.sha256'),Object.entries(manifest).map(([n,v])=>v+'  '+n+'\n').join(''));
console.log(Object.keys(manifest).length,'项共享资源');
