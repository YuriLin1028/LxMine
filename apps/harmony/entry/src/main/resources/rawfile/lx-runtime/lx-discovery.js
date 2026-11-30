/* Public discovery protocols referenced from LX Music musicSdk (Apache-2.0).
 * Independent normalization; no provider account or playback URL is used. */
(function(root){'use strict';
const _discCache = new Map();
function _cached(key, ttlMs, fn){
 const now=Date.now();
 const hit=_discCache.get(key);
 if(hit&&hit.exp>now)return hit.promise;
 const p=Promise.resolve().then(fn).then(val=>{
  _discCache.set(key,{promise:Promise.resolve(val),exp:Date.now()+ttlMs});
  if(_discCache.size>160)_discCache.delete(_discCache.keys().next().value);
  return val;
 }).catch(err=>{
  const cur=_discCache.get(key);
  if(cur&&cur.promise===p)_discCache.delete(key);
  throw err;
 });
 _discCache.set(key,{promise:p,exp:now+15000});
 return p;
}

const JUNK_VERSION_RE = /\b(?:dj|remix|sped\s*up|slowed|8d|ringtone|karaoke|instrumental|acapella)\b|(?:伴奏|纯音乐|铃声|片段|翻唱|变速|降调|升调|慢摇|串烧|喊麦|广场舞|抖音热播|热播版|吉他版|钢琴版|唢呐版|古筝版|女声版|男声版|童声版|烟嗓版|人声版|卡拉OK)/i;
const LIVE_VERSION_RE = /\blive\b|现场版?|演唱会|音乐节|巡演|unplugged|不插电/i;

function splitArtists(singer){
 return String(singer||'')
  .replace(/&amp;/g,'&').replace(/&quot;/g,'"').replace(/<[^>]*>/g,'')
  .replace(/\b(?:feat\.?|ft\.?|featuring)\b/gi,'、')
  .split(/[、/,，;&|]+/)
  .map(s=>s.trim())
  .filter(s=>s&&s!=='未知'&&s!=='未知歌手'&&s!=='未知艺术家'&&s!=='本地文件'&&s!=='群星'&&s.toLowerCase()!=='unknown'&&s.toLowerCase()!=='various artists');
}

function normArtistToken(name){
 return String(name||'').normalize('NFKC').toLowerCase().replace(/[\s\-_·.,，。!?！？'"`()（）[\]【】]+/g,'').trim();
}

function canonicalSongKey(name, singer, fallbackId){
 const cleanTitle = String(name||'')
  .replace(/&amp;/g,'&').replace(/&quot;/g,'"').replace(/<[^>]*>/g,'')
  .normalize('NFKC').toLowerCase()
  .replace(/[(\（\[\【][^)\）\]\】]*[)\）\]\】]/g,'')
  .replace(/[\s\-_·.,，。!?！？'"`~～:：;；]+/g,'')
  .trim();
 const primary = splitArtists(singer)[0] || String(singer||'').split(/[、/,，;&]+/)[0] || '';
 const cleanSinger = normArtistToken(primary);
 const t = cleanTitle || String(fallbackId||'').trim().toLowerCase();
 return t + '|' + cleanSinger;
}

function isArtistBlocked(singer, blockedArtistNormSet){
 if(!blockedArtistNormSet || !blockedArtistNormSet.size) return false;
 const tokens = splitArtists(singer);
 for(const t of tokens){
  const n = normArtistToken(t);
  if(n && blockedArtistNormSet.has(n)) return true;
 }
 const rawNorm = normArtistToken(singer);
 return !!(rawNorm && blockedArtistNormSet.has(rawNorm));
}

function isJunkCandidate(item, allowLive, allowSpecial){
 const name = String(item?.name || '');
 const album = String(item?.albumName || '');
 const dur = Number(item?.durationMs || 0);
 if(dur > 0 && (dur < 45000 || dur > 720000)) return true;
 if(!allowSpecial && (JUNK_VERSION_RE.test(name) || JUNK_VERSION_RE.test(album))) return true;
 if(!allowLive && LIVE_VERSION_RE.test(name)) return true;
 return false;
}

function hashSeed(str){
 let h = 2166136261 >>> 0;
 const s = String(str||'');
 for(let i=0;i<s.length;i++){
  h ^= s.charCodeAt(i);
  h = Math.imul(h, 16777619) >>> 0;
 }
 return (h % 10000) / 10000;
}

function createDiscovery(io){
 const json=io.json, normalize=io.normalizeSong;
 const collect=io.collectAll;
 const headers=source=>({headers:{Referer:source==='tx'?'https://y.qq.com/':'https://music.163.com/','User-Agent':'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'}});
 const wySearch=async(query, limit=20)=>{
  const formBody=new URLSearchParams({s:String(query||''),type:'1',offset:'0',limit:String(limit)}).toString();
  let r=await json('https://music.163.com/api/cloudsearch/pc',{
   method:'POST',
   body:formBody,
   headers:{...headers('wy').headers,'Content-Type':'application/x-www-form-urlencoded'}
  }).catch(()=>null);
  let list=r&&r.code===200&&Array.isArray(r.result?.songs)?r.result.songs:[];
  if(!list.length){
   r=await json('https://music.163.com/api/search/get/web?'+formBody,headers('wy')).catch(()=>null);
   list=Array.isArray(r?.result?.songs)?r.result.songs:[];
  }
  return list;
 };
 const qq=(module,method,param)=>json('https://u.y.qq.com/cgi-bin/musicu.fcg?format=json&data='+encodeURIComponent(JSON.stringify({comm:{cv:1602,ct:20},request:{module,method,param}})),headers('tx')).then(r=>{if(r.code||r.request?.code)throw Error('QQ 公开推荐暂不可用');return r.request.data;});
 const clean=v=>String(v||'').replace(/&amp;/g,'&').replace(/&quot;/g,'"').replace(/<[^>]*>/g,'');
 const art=v=>clean(v).replace('{size}','400').replace(/^\/\//,'https://').replace(/^http:/,'https:');
 function playlist(raw,source,kind='songlist'){
  const basic=raw.basic||raw.Playlist?.basic||raw;
  const rawCover=basic.cover?.medium_url||basic.cover?.default_url||basic.coverImgUrl||basic.picUrl||basic.frontPicUrl||basic.headPicUrl||basic.mbFrontPicUrl||basic.listenPicUrl||basic.banner_9||basic.banner7url||basic.imgurl||basic.img||basic.pic5||basic.pic2||basic.pic||'';
  return {source,kind,id:String(basic.tid||basic.specialid||basic.topId||basic.rankid||basic.id||''),name:clean(basic.title||basic.specialname||basic.name||basic.rankname),cover:art(rawCover),count:Number(basic.song_cnt||basic.trackCount||basic.songcount||basic.total||basic.totalNum)||0,playCount:Number(basic.play_cnt||basic.playCount||basic.listencnt||basic.playcount)||0,period:basic.period||''};
 }
 async function section({source='wy',type='hot',category='',page=1,limit=36}){
  if(!['wy','tx','kw','kg'].includes(source))throw Error('未知首页平台');
  const cacheKey=`sec:${source}:${type}:${category}:${page}:${limit}`;
  return _cached(cacheKey, type==='charts'?180000:120000, async()=>{
  let items=[],total=0;
  if(type==='charts'){
   if(source==='wy'){const r=await json('https://music.163.com/api/toplist/detail',headers(source));items=(r.list||[]).map(x=>playlist(x,source));}
   if(source==='tx'){const r=await qq('musicToplist.ToplistInfoServer','GetAll',{});items=(r.group||[]).flatMap(g=>g.toplist||[]).map(x=>playlist(x,source,'chart'));}
   if(source==='kg'){const r=await json('http://mobilecdnbj.kugou.com/api/v5/rank/list?version=9108&plat=0&showtype=2&parentid=0&apiver=6&area_code=1&withsong=1');items=(r.data?.info||[]).map(x=>playlist(x,source,'chart'));}
   if(source==='kw'){const r=await json('http://wapi.kuwo.cn/api/pc/bang/list');const seen=new Set();function walk(node){if(node.sourceid&&String(node.source)==='2'&&!seen.has(String(node.sourceid))){seen.add(String(node.sourceid));items.push(playlist({...node,id:node.sourceid,coverImgUrl:node.pic5||node.pic2||node.pic},source,'chart'));}for(const child of node.child||[])walk(child);}walk(r);}
   return {items,total:items.length,hasMore:false};
  }
  if(source==='wy'){
   if(type==='quality'){
    let before=0,r;for(let n=1;n<=page;n++){r=await json('https://music.163.com/api/playlist/highquality/list?'+new URLSearchParams({cat:category||'全部',limit:String(limit),before:String(before)}),headers(source));if(r.code!==200)throw Error('网易云精品歌单暂不可用');if(n<page&&!r.more)return {items:[],total:Number(r.total)||0,hasMore:false};before=Number(r.lasttime||r.playlists?.at(-1)?.updateTime)||0;}
    return {items:(r.playlists||[]).map(x=>playlist(x,source)),total:Number(r.total)||0,hasMore:r.more};
   }
   if(type==='recommend'&&!category){const r=await json('https://music.163.com/api/personalized/playlist?limit='+limit,headers(source));items=(r.result||[]).map(x=>playlist(x,source));total=items.length;return {items,total,hasMore:false};}
   const r=await json('https://music.163.com/api/playlist/list?'+new URLSearchParams({cat:category||'全部',order:type==='latest'?'new':'hot',offset:String((page-1)*limit),limit:String(limit)}),headers(source));if(r.code!==200)throw Error('网易云歌单暂不可用');items=(r.playlists||[]).map(x=>playlist(x,source));total=Number(r.total)||items.length;
  }else if(source==='kw'){
   const r=await json('http://wapi.kuwo.cn/api/pc/classify/playlist/'+(category?'getTagPlayList':'getRcmPlayList')+'?loginUid=0&loginSid=0&appUid=76039576&'+new URLSearchParams({pn:String(page),rn:String(limit),order:type==='latest'?'new':'hot',...(category?{id:category}:{})}));
   if(r.code!==200)throw Error('酷我推荐暂不可用');items=(r.data?.data||[]).map(x=>playlist(x,source));total=Number(r.data?.total)||items.length;
  }else if(source==='kg'){
   const r=await json('http://www2.kugou.kugou.com/yueku/v9/special/getSpecial?is_ajax=1&cdn=cdn&'+new URLSearchParams({t:({recommend:'5',latest:'7',favorite:'3',rising:'8'})[type]||'6',p:String(page),...(category?{c:category}:{})}));
   items=(r.special_db||[]).map(x=>playlist(x,source));total=Number(r.total||r.total_count)||0;
  }else{
   if(type==='recommend'&&!category){const r=await qq('music.playlist.PlaylistSquare','GetRecommendWhole',{IsReqFeed:true,FeedReq:{From:(page-1)*limit,Size:limit}});items=(r.FeedRsp?.List||[]).map(x=>playlist(x,source));total=Number(r.FeedRsp?.FromLimit)||items.length;return {items,total,hasMore:!!r.FeedRsp?.HasMore};}
   const id=Number(category)||(type==='latest'?2:3),r=await qq('playlist.PlayListCategoryServer','get_category_content',{titleid:id,caller:'0',category_id:id,size:limit,page:page-1,use_page:1});items=(r.content?.v_item||[]).map(x=>playlist(x,source));total=Number(r.content?.total_cnt)||items.length;
  }
  return {items:items.filter(x=>x.id&&x.name),total,page,limit};
  });
 }
 async function categories(source){
  if(source==='wy')return ['华语','欧美','粤语','流行','民谣','电子','轻音乐','古风'].map(name=>({id:name,name}));
  return _cached(`cat:${source}`, 600000, async()=>{
   if(source==='tx'){const r=await qq('playlist.PlaylistAllCategoriesServer','get_all_categories',{qq:''});return (r.v_group||[]).flatMap(g=>g.v_item||[]).filter(x=>x.id&&x.name).map(x=>({id:String(x.id),name:clean(x.name)}));}
   if(source==='kw'){const r=await json('http://wapi.kuwo.cn/api/pc/classify/playlist/getTagList?cmd=rcm_keyword_playlist&user=0&prod=kwplayer_pc_9.0.5.0&vipver=9.0.5.0&source=kwplayer_pc_9.0.5.0&loginUid=0&loginSid=0&appUid=76039576');return (r.data||[]).flatMap(g=>g.data||[]).filter(x=>x.id&&x.name&&String(x.digest)!=='43').map(x=>({id:String(x.id),name:clean(x.name)}));}
   const r=await json('http://www2.kugou.kugou.com/yueku/v9/special/getSpecial?is_smarty=1&cdn=cdn&t=5');
   const list=[];function walk(x){if(!x||typeof x!=='object')return;if(x.special_id&&x.special_name)list.push({id:String(x.special_id),name:clean(x.special_name)});for(const v of Object.values(x))if(typeof v==='object')if(Array.isArray(v))v.forEach(walk);else walk(v);}walk(r);return list;
  });
 }
 async function tracks(item){
  const source=item.source||'wy',id=item.id;
  if(item.kind!=='chart'||source==='wy'){
   if(source==='wy'){
    if(typeof io.importPlaylist==='function'){
     try{const lists=await io.importPlaylist(String(id),'wy');const pl=lists&&lists[0];if(pl&&Array.isArray(pl.songs)&&pl.songs.length)return {items:pl.songs,total:pl.songs.length,complete:true,warning:pl.warning||''};}catch(_){}
    }
    let r;
    try{r=await json('https://music.163.com/api/v6/playlist/detail?id='+encodeURIComponent(id)+'&n=1000&s=0',headers(source));}catch(_){r=null;}
    if((!r||r.code!==200||!r.playlist)&&typeof io.linuxEncrypt==='function'){
     try{r=await json('https://music.163.com/api/linux/forward',{method:'POST',headers:{...headers(source).headers,'Content-Type':'application/x-www-form-urlencoded'},body:'eparams='+io.linuxEncrypt({method:'POST',url:'https://music.163.com/api/v3/playlist/detail',params:{id,n:100000,s:0}})});}catch(_){}
    }
    if(!r||r.code!==200||!r.playlist)throw Error('网易云歌单暂不可用');
    const ids=(r.playlist.trackIds||[]).map(x=>String(x.id)),byId=new Map((r.playlist.tracks||[]).map(x=>[String(x.id),x]));
    const missingBatches=[];
    for(let offset=0;offset<ids.length;offset+=50){const batch=ids.slice(offset,offset+50).filter(id=>!byId.has(id));if(batch.length)missingBatches.push(batch);}
    for(let bi=0;bi<missingBatches.length;bi+=3){
     const group=await Promise.all(missingBatches.slice(bi,bi+3).map(batch=>json('https://music.163.com/api/song/detail?ids='+encodeURIComponent(JSON.stringify(batch)),headers(source))));
     for(const detail of group){if(detail.code!==200)throw Error('歌曲详情暂不可用');for(const song of detail.songs||[])byId.set(String(song.id),song);}
    }
    const songs=(ids.length?ids.map(id=>byId.get(id)).filter(Boolean):Array.from(byId.values())).map(x=>normalize(x,source));const missing=ids.length-songs.length;
    return {items:songs,total:ids.length,complete:true,unavailable:missing,warning:missing>0?missing+' 首歌曲的平台资料暂不可获取，已显示其余全部歌曲':''};
   }
   if(source==='kg')return collect(async(page,limit)=>{const r=await json('http://mobilecdnbj.kugou.com/api/v3/special/song?specialid='+encodeURIComponent(id)+'&page='+page+'&pagesize='+limit+'&version=9108&plat=0');if(!Array.isArray(r.data?.info))throw Error('酷狗歌单暂不可用');return {items:r.data.info.map(x=>kgSong(x)),total:Number(r.data.total||r.data.songcount)||0};},{limit:100});
   const lists=await io.importPlaylist(String(id),source);return {items:lists[0]?.songs||[],complete:true};
  }
  return collect(async(page,limit)=>{
   if(source==='kw'){const r=await json('http://kbangserver.kuwo.cn/ksong.s?'+new URLSearchParams({from:'pc',fmt:'json',pn:String(page-1),rn:String(limit),type:'bang',data:'content',id,show_copyright_off:'0',pcmp4:'1',isbang:'1'}));if(!Array.isArray(r.musiclist))throw Error('酷我榜单暂不可用');return {items:r.musiclist.map(x=>normalize(x,source)),total:Number(r.num)||0};}
   if(source==='kg'){const r=await json('http://mobilecdnbj.kugou.com/api/v3/rank/song?version=9108&ranktype=1&plat=0&pagesize='+limit+'&area_code=1&page='+page+'&rankid='+id+'&with_res_tag=0&show_portrait_mv=1');if(!Array.isArray(r.data?.info))throw Error('酷狗榜单暂不可用');return {items:r.data.info.map(kgSong),total:Number(r.data.total)||0};}
   const r=await qq('musicToplist.ToplistInfoServer','GetDetail',{topId:Number(id),offset:(page-1)*limit,num:limit,period:item.period||''});return {items:(r.songInfoList||[]).map(x=>normalize(x,'tx')),total:Number(r.data?.totalNum||r.totalNum)||0};
  },{limit:100});
 }
 function kgSong(x){const parts=String(x.filename||x.name||'').split(' - ');return normalize({...x,name:x.songname||x.song_name||(parts.length>1?parts.slice(1).join(' - '):parts[0]),singer:x.singername||x.singer_name||(parts.length>1?parts[0]:''),hashes:{'128k':x.hash,'320k':x['320hash'],flac:x.sqhash}},'kg');}
 async function home(source){
  const specs=source==='wy'?[['playlists','推荐歌单','recommend'],['hot','热门歌单','hot'],['quality','精品歌单','quality'],['charts','排行榜','charts']]:source==='tx'?[['playlists','为你推荐歌单','recommend'],['hot','热门歌单','hot'],['latest','最新歌单','latest'],['charts','巅峰榜','charts']]:source==='kg'?[['playlists','精选歌单','recommend'],['hot','最热歌单','hot'],['latest','最新歌单','latest'],['favorite','热藏歌单','favorite'],['rising','飙升歌单','rising'],['charts','酷狗榜单','charts']]:[['playlists','热门推荐','recommend'],['latest','新晋歌单','latest'],['charts','酷我榜单','charts']];
  let tags=[];try{tags=await categories(source);}catch(_){}
  tags.slice(0,6).forEach(tag=>specs.push(['category-'+tag.id,tag.name,'hot',tag.id]));
  const sections=await Promise.all(specs.map(async([id,title,type,category])=>{try{const r=await section({source,type,category});return {id,title,kind:'playlist',items:r.items,request:{source,type,category:category||''}};}catch(e){return {id,title,kind:'playlist',items:[],error:e.message,request:{source,type,category:category||''}};}}));
  let newSongs=[];try{
   if(source==='wy'){const r=await json('https://music.163.com/api/personalized/newsong?limit=30',headers(source));newSongs=(r.result||[]).map(x=>normalize(x.song||x,source));}
   else {const chart=sections.find(x=>x.id==='charts').items[0];if(chart){const r=await tracks(chart);newSongs=r.items.slice(0,30);}}
  }catch(_){}
  sections.splice(1,0,{id:'newSongs',title:source==='wy'?'新歌速递':source==='tx'?'巅峰榜精选':source==='kg'?'TOP500 精选':'酷我榜单精选',kind:'song',items:newSongs});
  return {source,sections,playlists:sections[0].items,newSongs,charts:sections.find(x=>x.id==='charts').items,similar:[]};
 }
 // 合并首页用的轻量协议：并发拉取推荐/热门/榜单/分类与网易云新歌，减少串行往返延迟。
 async function homeLite(source){
  if(!['wy','tx','kw','kg'].includes(source))throw Error('未知首页平台');
  const catsPromise=categories(source).catch(()=>[]);
  const wyNewPromise=source==='wy'
   ? _cached('wy:newsong',120000,()=>json('https://music.163.com/api/personalized/newsong?limit=30',headers(source)).then(r=>(r.result||[]).map(x=>normalize(x.song||x,source)))).catch(()=>[])
   : null;
  const sections=await Promise.all([['recommend','recommend',''],['hot','hot',''],['charts','charts','']].map(async([id,type,category])=>{
   try{const r=await section({source,type,category});return {id,items:r.items.filter(x=>x.id&&x.name)};}
   catch(e){return {id,items:[]};}
  }));
  const pick=id=>(sections.find(x=>x.id===id)||{items:[]}).items;
  let newSongs=[];
  if(wyNewPromise){
   newSongs=await wyNewPromise;
  }else{
   try{const first=pick('charts')[0];if(first){const r=await tracks(first);newSongs=r.items.slice(0,30);}}catch(_){}
  }
  const cats=await catsPromise;
  return {source,recommend:pick('recommend'),hot:pick('hot'),charts:pick('charts'),newSongs,categories:cats.slice(0,8)};
 }

 async function resolveWyId(target){
  if(target.source==='wy'&&/^\d+$/.test(String(target.id||''))) return String(target.id);
  const name=clean(target.name||'').trim();
  const singer=clean(target.singer||target.artist||'').trim();
  if(!name) return '';
  const primaryArtist=splitArtists(singer)[0]||'';
  const origNorm=canonicalSongKey(name,singer,target.id);
  const cacheKey='wyid:'+origNorm;
  return _cached(cacheKey, 600000, async()=>{
   const q=primaryArtist?`${name} ${primaryArtist}`:name;
   const list=await wySearch(q, 8).catch(()=>[]);
   if(!list.length) return '';
   const exact=list.find(x=>canonicalSongKey(x.name,(x.ar||x.artists||[]).map(a=>a.name).join('、'),x.id)===origNorm);
   if(exact&&exact.id) return String(exact.id);
   const origArtistNorm=normArtistToken(primaryArtist);
   const byArtist=origArtistNorm?list.find(x=>splitArtists((x.ar||x.artists||[]).map(a=>a.name).join('、')).some(a=>normArtistToken(a)===origArtistNorm)):null;
   return String((byArtist||list[0]).id||'');
  }).catch(()=>'');
 }

 async function fetchWyPlaylistSample(plId, limit=60){
  return _cached('wypl:'+plId+':'+limit, 900000, async()=>{
   const r=await json('https://music.163.com/api/v6/playlist/detail?id='+encodeURIComponent(plId)+'&n='+limit+'&s=0',headers('wy')).catch(()=>null);
   const rawTracks=Array.isArray(r?.playlist?.tracks)?r.playlist.tracks:[];
   const out=[];
   for(const raw of rawTracks.slice(0, limit)){
    try{ out.push(normalize(raw,'wy')); }catch(_){}
   }
   return out;
  }).catch(()=>[]);
 }

 /** Item-Item 协同过滤召回：simiSong + 动态轮换 simiPlaylist 歌单共现图谱 + 严格歌手校验兜底。 */
 async function recallForSeed(song, allowLive=false, allowSpecial=false, rotationSlot=0){
  const target=song&&typeof song==='object'?song:{};
  const name=clean(target.name||'').trim();
  const singer=clean(target.singer||target.artist||'').trim();
  const primaryArtist=splitArtists(singer)[0]||'';
  const primaryNorm=normArtistToken(primaryArtist);
  const origKey=`${target.source||''}:${target.id||''}`;
  const origNorm=canonicalSongKey(name,singer,target.id);
  const seenKey=new Set([origKey]);
  const seenNorm=new Set(origNorm!=='|'?[origNorm]:[]);
  const out=[];
  const pushList=(list, src, channel, weight, reasonTag)=>{
   let added=0;
   for(const raw of list||[]){
    let item;
    try{ item=raw&&raw.source&&raw.id?raw:normalize(raw,src||'wy'); }catch(_){ continue; }
    if(!item||!item.id||!item.name) continue;
    if(isJunkCandidate(item, allowLive, allowSpecial)) continue;
    const k=`${item.source}:${item.id}`;
    const nk=canonicalSongKey(item.name,item.singer,item.id);
    if(seenKey.has(k)||seenNorm.has(nk)) continue;
    seenKey.add(k);seenNorm.add(nk);
    out.push({ item, channel, weight, reasonTag });
    added++;
    if(out.length>=56) break;
   }
   return added;
  };

  const wyId = await resolveWyId(target);
  if(wyId){
   const [simiSongList, simiPlaylists] = await Promise.all([
    _cached('simiSong:'+wyId, 600000, ()=>json('https://music.163.com/api/discovery/simiSong?'+new URLSearchParams({id:wyId,limit:'30'}),headers('wy')).then(r=>Array.isArray(r?.songs)?r.songs:[]).catch(()=>[])),
    _cached('simiPl:'+wyId, 600000, ()=>json('https://music.163.com/api/discovery/simiPlaylist?'+new URLSearchParams({id:wyId,limit:'8'}),headers('wy')).then(r=>Array.isArray(r?.playlists)?r.playlists:[]).catch(()=>[])),
   ]);
   pushList(simiSongList, 'wy', 'simiSong', 3.8, name?`与「${name}」曲风相近`:'相似曲风推荐');
   // 按时间与批次轮换不同相似歌单及采样起点，避免每天反复命中同 2 张歌单的前 36 首。
   const validPls = (simiPlaylists||[]).filter(p=>p&&p.id);
   if(validPls.length){
    const plStart = Math.abs(Math.floor(Number(rotationSlot) || 0)) % validPls.length;
    const chosenPls = [];
    for(let k=0;k<Math.min(2, validPls.length);k++) chosenPls.push(validPls[(plStart + k) % validPls.length]);
    const plTrackBatches = await Promise.all(chosenPls.map(p=>fetchWyPlaylistSample(String(p.id), 60)));
    for(let i=0;i<plTrackBatches.length;i++){
     const batch = plTrackBatches[i] || [];
     const trackShift = batch.length > 24 ? (Math.abs((rotationSlot * 11 + i * 7)) % batch.length) : 0;
     const rotated = trackShift > 0 ? batch.slice(trackShift).concat(batch.slice(0, trackShift)) : batch;
     const plName = clean(chosenPls[i].name||'').trim();
     pushList(rotated.slice(0, 36), 'wy', 'simiPlaylist', 2.6, plName?`来自相似品味歌单「${plName.slice(0,14)}」`:(name?`与「${name}」同歌单共现`:'猜你喜欢'));
    }
   }
  }
  // 仅当协同过滤召回不足 12 首时，补充该歌手本人正版曲目（严格校验歌手匹配，拒绝翻唱/标题蹭热度杂音）。
  if(out.length<12 && primaryArtist && primaryNorm){
   const rawSearch = await _cached('wyArt:'+primaryNorm, 300000, ()=>wySearch(primaryArtist, 24)).catch(()=>[]);
   const verified = (rawSearch||[]).filter(raw=>{
    const artists = splitArtists((raw.ar||raw.artists||[]).map(a=>a.name).join('、'));
    return artists.some(a=>normArtistToken(a)===primaryNorm);
   });
   pushList(verified, 'wy', 'artist', 1.4, `因为你常听「${primaryArtist}」`);
  }
  return out;
 }

 async function similarSongs(song, excludeKeys, blockedArtists){
  const target=song&&typeof song==='object'?song:{};
  const allowLive=LIVE_VERSION_RE.test(String(target.name||''));
  const allowSpecial=JUNK_VERSION_RE.test(String(target.name||''));
  const blockedSet=new Set(Array.isArray(excludeKeys)?excludeKeys:[]);
  const blockedArtSet=new Set((Array.isArray(blockedArtists)?blockedArtists:[]).map(normArtistToken).filter(Boolean));
  const recalled=await recallForSeed(target, allowLive, allowSpecial);
  const items=[];
  for(const entry of recalled){
   const item=entry.item;
   const k=`${item.source}:${item.id}`;
   const nk=canonicalSongKey(item.name,item.singer,item.id);
   if(blockedSet.has(k)||blockedSet.has(nk)||isArtistBlocked(item.singer,blockedArtSet)) continue;
   items.push(item);
   if(items.length>=30) break;
  }
  return {items, total:items.length};
 }

 /**
  * 升级版协同过滤 + 隐式反馈画像 + Bandit 探索 + MMR 多样性重排引擎。
  * 兼容旧签名 personalizedMix(seeds, excludeKeys) 与新选项 personalizedMix(seeds, excludeKeys, options)。
  */
 async function personalizedMix(seeds, excludeKeys, options){
  const opts = options && typeof options === 'object' ? options : {};
  const rawSeedList = Array.isArray(seeds) ? seeds.filter(s => s && s.name).slice(0, 16) : [];
  const limit = Math.max(8, Math.min(60, Number(opts.limit) || 36));
  const exploreRatio = Number.isFinite(Number(opts.exploreRatio)) ? Math.max(0.1, Math.min(0.65, Number(opts.exploreRatio))) : 0.34;
  const rawSeedOffset = Number(opts.seedOffset != null ? opts.seedOffset : (opts.batchSeed != null ? opts.batchSeed : 0)) || 0;
  const hourSlot = Math.floor(Date.now() / 3600000);
  const halfHourSlot = Math.floor(Date.now() / 1800000);
  const rotationSlot = Math.abs(Math.floor(rawSeedOffset * 3 + hourSlot));
  // 保留前 2 首实时种子（当前在播 / 最近刚听），其余从种子池按时间+批次轮换选取，防止永远固定前 6 首收藏。
  let list = rawSeedList;
  if(rawSeedList.length > 6){
   const head = rawSeedList.slice(0, 2);
   const tail = rawSeedList.slice(2);
   const shift = rotationSlot % tail.length;
   const rotatedTail = tail.slice(shift).concat(tail.slice(0, shift));
   list = head.concat(rotatedTail.slice(0, 4));
  }
  const blockedKeys = new Set();
  const allExcludes = []
   .concat(Array.isArray(excludeKeys) ? excludeKeys : [])
   .concat(Array.isArray(opts.dislikedKeys) ? opts.dislikedKeys : []);
  for(const raw of allExcludes){
   if(!raw) continue;
   const s = String(raw).trim();
   if(!s) continue;
   blockedKeys.add(s);
   if(s.includes('::')){
    const parts = s.split('::');
    blockedKeys.add(canonicalSongKey(parts[0], parts[1]));
   } else if(s.includes('|') && !s.includes(':')){
    const parts = s.split('|');
    blockedKeys.add(canonicalSongKey(parts[0], parts[1]));
   }
  }
  const blockedArtistSet = new Set(
   (Array.isArray(opts.blockedArtists) ? opts.blockedArtists : []).map(normArtistToken).filter(Boolean)
  );
  const artistScoreMap = new Map();
  if(opts.artistScores && typeof opts.artistScores === 'object'){
   for(const [k, v] of Object.entries(opts.artistScores)){
    const norm = normArtistToken(k);
    const num = Number(v);
    if(norm && Number.isFinite(num)) artistScoreMap.set(norm, num);
   }
  }
  const allowLive = list.some(s => LIVE_VERSION_RE.test(String(s.name || '')));
  const allowSpecial = list.some(s => JUNK_VERSION_RE.test(String(s.name || '')));
  const seedKeySet = new Set();
  const seedNormSet = new Set();
  const seedArtistCount = new Map();
  for(const s of list){
   if(s.source && s.id) seedKeySet.add(`${s.source}:${s.id}`);
   const nk = canonicalSongKey(s.name, s.singer || s.artist || '', s.id);
   if(nk !== '|') seedNormSet.add(nk);
   for(const a of splitArtists(s.singer || s.artist || '')){
    const na = normArtistToken(a);
    if(na) seedArtistCount.set(na, (seedArtistCount.get(na) || 0) + 1);
   }
  }
  // 召回池聚合（多路种子共现打分）
  const candMap = new Map();
  const registerCand = (item, scoreDelta, seedIdx, channel, reason) => {
   if(!item || !item.id || !item.name) return;
   if(isJunkCandidate(item, allowLive, allowSpecial)) return;
   const k = `${item.source}:${item.id}`;
   const nk = canonicalSongKey(item.name, item.singer || item.artist || '', item.id);
   if(blockedKeys.has(k) || blockedKeys.has(nk) || seedKeySet.has(k) || seedNormSet.has(nk)) return;
   if(isArtistBlocked(item.singer || item.artist || '', blockedArtistSet)) return;
   // 严过滤重度负反馈歌手（频繁秒切或不感兴趣）
   const arts = splitArtists(item.singer || item.artist || '');
   let artAffinity = 0;
   let heavilyDisliked = false;
   for(const a of arts){
    const sc = artistScoreMap.get(normArtistToken(a)) || 0;
    if(sc <= -3.5) heavilyDisliked = true;
    if(sc > artAffinity) artAffinity = sc;
   }
   if(heavilyDisliked) return;
   let rec = candMap.get(nk);
   if(!rec){
    rec = {
     item,
     nk,
     primaryArtist: normArtistToken(arts[0] || ''),
     albumNorm: normArtistToken(item.albumName || ''),
     cfScore: 0,
     seedHits: new Set(),
     channels: new Set(),
     artAffinity,
     reason: reason || '猜你喜欢',
     bestChannelWeight: -1,
    };
    candMap.set(nk, rec);
   }
   rec.cfScore += scoreDelta;
   if(seedIdx >= 0) rec.seedHits.add(seedIdx);
   rec.channels.add(channel);
   if(scoreDelta > rec.bestChannelWeight && reason){
    rec.bestChannelWeight = scoreDelta;
    rec.reason = reason;
   }
   if(!rec.item.coverUrl && item.coverUrl) rec.item = item;
  };

  if(list.length){
   const settled = await Promise.allSettled(list.map((seed, idx) => recallForSeed(seed, allowLive, allowSpecial, rotationSlot + idx)));
   settled.forEach((res, idx) => {
    if(res.status !== 'fulfilled' || !Array.isArray(res.value)) return;
    res.value.forEach((entry, rank) => {
     const posDecay = 1 / (1 + rank * 0.08);
     // 实时种子（前 2 首：当前/刚听完的歌）给予更高实时权重，实现听完即刻牵引推荐方向。
     const recencyBoost = idx === 0 ? 1.28 : (idx === 1 ? 1.14 : 1.0);
     registerCand(entry.item, entry.weight * posDecay * recencyBoost, idx, entry.channel, entry.reasonTag);
    });
   });
  }

  // 常驻实时探索池：即便老用户召回充足，也按时段/批次动态抽取不同精选歌单与新歌注入探索候选，打破信息茧房。
  const explorePool = await _cached('wy:live_explore:' + (rotationSlot % 6), 180000, async()=>{
   const [newR, plR] = await Promise.all([
    json('https://music.163.com/api/personalized/newsong?limit=30',headers('wy')).catch(()=>null),
    json('https://music.163.com/api/personalized/playlist?limit=12',headers('wy')).catch(()=>null),
   ]);
   const pool = [];
   for(const x of (newR?.result || [])){ try{ pool.push({ item: normalize(x.song || x, 'wy'), reason: '新鲜发行探索' }); }catch(_){} }
   const pls = (plR?.result || []).filter(p => p && p.id);
   if(pls.length){
    const start = rotationSlot % pls.length;
    const pickPls = [];
    for(let k=0;k<Math.min(2, pls.length);k++) pickPls.push(pls[(start + k) % pls.length]);
    const plSongs = await Promise.all(pickPls.map(p => fetchWyPlaylistSample(String(p.id), 40)));
    for(let i=0;i<plSongs.length;i++){
     const batch = plSongs[i] || [];
     const pName = clean(pickPls[i].name || '').trim();
     const shift = batch.length > 16 ? ((rotationSlot * 7 + i * 5) % batch.length) : 0;
     const rot = shift > 0 ? batch.slice(shift).concat(batch.slice(0, shift)) : batch;
     for(const s of rot.slice(0, 18)){
      pool.push({ item: s, reason: pName ? `探索歌单「${pName.slice(0,12)}」` : '为你发现的新声' });
     }
    }
   }
   return pool;
  }).catch(()=>[]);
  explorePool.forEach((entry, idx) => {
   const w = (candMap.size < limit ? 1.45 : (0.95 + exploreRatio * 1.6)) / (1 + idx * 0.035);
   registerCand(entry.item, w, -1, 'coldExplore', entry.reason || '为你发现的新声');
  });

  // 计算每首候选的综合相关性分（CF 共现 + 多种子交叉加权 + 隐式画像亲和度 + UCB 跨歌手探索奖励 + 实时时段轮换扰动）
  const scored = [];
  for(const rec of candMap.values()){
   const multiSeedBonus = rec.seedHits.size >= 2 ? (rec.seedHits.size - 1) * 2.2 : 0;
   const simiSongBonus = rec.channels.has('simiSong') ? 0.9 : 0;
   const affinityNorm = Math.max(-3.0, Math.min(4.2, Math.log1p(Math.max(0, rec.artAffinity)) * 1.12 + Math.min(0, rec.artAffinity * 0.65)));
   const isNovelArtist = rec.primaryArtist && !seedArtistCount.has(rec.primaryArtist);
   const exploreBonus = isNovelArtist ? (exploreRatio * 3.6) : 0;
   const coverBonus = rec.item.coverUrl ? 0.25 : 0;
   const jitter = hashSeed(`${rec.nk}|${rawSeedOffset}|${halfHourSlot}`) * (rawSeedOffset > 0 ? 2.85 : 2.15);
   const baseScore = rec.cfScore + multiSeedBonus + simiSongBonus + affinityNorm + exploreBonus + coverBonus + jitter;
   scored.push({ rec, baseScore });
  }
  scored.sort((a, b) => b.baseScore - a.baseScore);

  // MMR（最大边际相关性）贪心多样性重排：限制同歌手扎堆、同专辑相邻，让推荐流既准又耐听。
  const maxPerArtist = opts.maxPerArtist ? Number(opts.maxPerArtist) : 2;
  const recentWindow = 4;
  const chosen = [];
  const remaining = scored.slice(0, Math.max(limit * 4, 120));
  const artistCounts = new Map();
  const recentArtists = [];

  while(chosen.length < limit && remaining.length){
   let bestIdx = -1;
   let bestMmr = -Infinity;
   for(let i = 0; i < remaining.length; i++){
    const { rec, baseScore } = remaining[i];
    const artKey = rec.primaryArtist;
    const artCnt = artKey ? (artistCounts.get(artKey) || 0) : 0;
    if(artKey && artCnt >= maxPerArtist) continue;
    let penalty = 0;
    if(artKey && recentArtists.includes(artKey)) penalty += 5.0;
    else if(artKey && artCnt > 0) penalty += 1.6 * artCnt;
    if(rec.albumNorm && chosen.length && chosen[chosen.length - 1].albumNorm === rec.albumNorm) penalty += 3.0;
    const mmr = baseScore - penalty;
    if(mmr > bestMmr){
     bestMmr = mmr;
     bestIdx = i;
    }
   }
   if(bestIdx < 0) break;
   const picked = remaining.splice(bestIdx, 1)[0].rec;
   chosen.push(picked);
   if(picked.primaryArtist){
    artistCounts.set(picked.primaryArtist, (artistCounts.get(picked.primaryArtist) || 0) + 1);
    recentArtists.push(picked.primaryArtist);
    if(recentArtists.length > recentWindow) recentArtists.shift();
   }
  }
  const items = chosen.map(rec => Object.assign({}, rec.item, {
   recommendationReason: rec.reason,
   recommendReason: rec.reason,
  }));
  return { items, total: items.length };
 }

 async function roamBatch(params){
  const p = params && typeof params === 'object' ? params : {};
  const mergedExcludes = []
   .concat(Array.isArray(p.excludeKeys) ? p.excludeKeys : [])
   .concat(Array.isArray(p.dislikedKeys) ? p.dislikedKeys : []);
  const effSeed = Number(p.seedOffset != null ? p.seedOffset : (p.batchSeed != null ? p.batchSeed : 0)) || 0;
  return personalizedMix(p.seeds, mergedExcludes, {
   blockedArtists: p.blockedArtists,
   artistScores: p.artistScores,
   limit: Number(p.limit) || 24,
   exploreRatio: Number.isFinite(Number(p.exploreRatio)) ? Number(p.exploreRatio) : 0.42,
   seedOffset: effSeed,
   maxPerArtist: 2,
  });
 }

 return {home,homeLite,section,categories,tracks,similarSongs,personalizedMix,roamBatch,canonicalSongKey,splitArtists,normArtistToken};
}
const api={createDiscovery,canonicalSongKey,splitArtists,normArtistToken};if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.LxDiscovery=api;
})(typeof window!=='undefined'?window:globalThis);
