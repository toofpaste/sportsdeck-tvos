'use strict'
const $=id=>document.getElementById(id)
let token=localStorage.getItem('deck')||'', data, catalog, timeout
function toast(text){
  $('toast').textContent=text
  $('toast').hidden=false
  clearTimeout(timeout)
  timeout=setTimeout(()=>$('toast').hidden=true,6000)
}
window.addEventListener('unhandledrejection',e=>toast(e.reason.message||'Connection unavailable'))
async function api(path,body){
  const r=await fetch('/v1/'+path,{method:body?'POST':'GET',headers:{'Content-Type':'application/json',Authorization:'Bearer '+token},body:body?JSON.stringify(body):undefined})
  if(!r.ok){
    if(r.status===401){$('desk').hidden=true;$('login').hidden=false}
    throw Error((await r.json()).detail||'Request failed')
  }
  return path.endsWith('qr')?r.blob():r.json()
}
function node(parent,tag,text,cls=''){
  const el=document.createElement(tag)
  el.textContent=text;el.className=cls;parent.append(el);return el
}
function button(parent,name,fn,cls='sub'){node(parent,'button',name,cls).onclick=fn}
function list(id,rows,empty,render){
  const container=$(id);container.replaceChildren()
  if(!rows.length) node(container,'p',empty)
  rows.forEach(row=>render(container,row))
}
function options(id,rows,label){
  const sel=$(id),start=sel.value;sel.replaceChildren()
  for(const item of rows) node(sel,'option',label(item)).value=item.id
  if(rows.some(x=>x.id===start))sel.value=start
}
const split=s=>s.split(',').map(x=>x.trim()).filter(Boolean)
function download(name,info){
 const a=document.createElement('a')
 a.href=URL.createObjectURL(new Blob([JSON.stringify(info,null,2)],{type:'application/json'}))
 a.download=name+'.json';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),500)
}
async function change(route,body){
 const reply=await api('admin/'+route,body)
 await render();toast('Saved');return reply
}
function setPrefs(p){
 const f=$('prefs').elements
 f.favorites.value=p.favorites.join(', ');f.order.value=p.order.join(', ')
 f.aliases.value=Object.entries(p.aliases).map(row=>row.join(' = ')).join('\n');f.reserve.checked=p.reserve
}
function activity(){
 list('sessions',data.sessions,'No active streams',(el,s)=>node(el,'div',s.state+'  '+s.reason,'line'))
 list('history',data.history,'No recent failures',(el,x)=>node(el,'div',new Date(x[0]*1000).toLocaleString()+'   '+x[1],'line'))
}
async function render(){
 data=await api('admin/dashboard');catalog=(await api('catalog')).catalog
 $('status').textContent='Hub '+data.version+'  •  API 1'
 $('login').hidden=true;$('desk').hidden=false
 const stats=$('stats');stats.replaceChildren()
 for(const [name,value] of [['Sources',data.providers.length],['Channels',catalog.channels.length],['Sessions',data.sessions.length]])node(node(stats,'div',name,'stat'),'b',value)
 list('cards',data.providers,'Add a playlist, public catalog or personal server to get started.',(el,p)=>{
  const card=node(el,'article','')
  node(card,'small',p.kind.toUpperCase()+(p.enabled?'':' • DISABLED'))
  node(card,'h2',p.name)
  node(card,'p',p.count+' channels  •  '+p.used+' of '+p.limit+' connections  •  '+(p.error||new Date(p.updated*1000).toLocaleString()))
  if(p.caps.length)node(card,'p',p.caps.join(' · '))
  for(const [action,label] of [['refresh','Refresh'],['toggle',p.enabled?'Disable':'Enable'],['delete','Remove']]){
    button(card,label,()=>{if(action!=='delete'||confirm('Remove this import?'))return change('change',{id:p.id,action})},action==='delete'?'danger':'sub')
  }
 })
 list('clients',data.clients,'',(el,d)=>{
  const row=node(el,'article','','row');node(row,'strong',d.name+' • '+d.role)
  button(row,'Revoke',()=>change('revoke',{id:d.id}),'danger')
 })
 const recorder=data.providers.filter(p=>p.caps.includes('DVR'))
 const dvrIds=new Set(catalog.channels.filter(c=>recorder.some(p=>p.id===c.account)).map(c=>c.id))
 options('events',catalog.events.filter(e=>dvrIds.has(e.channel)&&e.end>Date.now()/1000),e=>e.title+' • '+new Date(e.start*1000).toLocaleString())
 list('records',recorder.flatMap(p=>p.records.map(r=>({...r,provider:p.id}))),'No Dispatcharr recordings',(el,r)=>{
   const line=node(el,'div',r.state+' • '+new Date(r.start*1000).toLocaleString()+'  ','line')
   if(['recording','scheduled'].includes(r.state))button(line,'Cancel',()=>change('cancel',{id:r.provider,record:r.id}))
 })
 $('storage').textContent=(data.free/1e9).toFixed(1)+' GB free on companion. Check the DVR server for recording space.'
 for(const key of ['channel','map'])options(key,catalog.channels,c=>c.name+' • '+c.group)
 $('map').onchange();setPrefs(data.prefs);activity()
}
$('map').onchange=()=>{$('guide').value=catalog.channels.find(x=>x.id===$('map').value)?.guide||''}
$('remap').onclick=()=>change('change',{action:'map',channel:$('map').value,id:catalog.channels.find(x=>x.id===$('map').value).account,guide:$('guide').value})
$('record').onclick=async()=>{await api('record',{event:$('events').value,pre:$('pre').value,post:$('post').value});toast('Scheduled');await render()}
$('send').onclick=async()=>{await api('admin/send',{id:$('channel').value});toast('Queued for paired TVs')}
$('prefs').onsubmit=async e=>{
 e.preventDefault()
 const f=e.target.elements
 const aliases=Object.fromEntries(f.aliases.value.split('\n').map(l=>l.split('=').map(v=>v.trim())).filter(row=>row.length===2))
 await change('preferences',{favorites:split(f.favorites.value),order:split(f.order.value),reserve:f.reserve.checked,aliases})
}
$('backup').onclick=()=>download('SportsDeck-preferences',data.prefs)
$('restore').onchange=async e=>{setPrefs(JSON.parse(await e.target.files[0].text()));toast('Check preferences and save')}
$('export').onclick=()=>download('SportsDeck-diagnostics',{version:data.version,history:data.history,streams:data.sessions.length})
$('auth').onsubmit=async e=>{
 e.preventDefault()
 const result=await api('pair',{code:e.target.elements.code.value,name:'Browser'})
 if(result.role!=='admin')return toast('Use a phone or computer code')
 token=result.token;localStorage.setItem('deck',token);e.target.reset();await render()
}
$('logout').onclick=()=>{localStorage.removeItem('deck');location.reload()}
$('add').onclick=()=>{$('editor').hidden=false;$('editor').scrollIntoView()}
$('close').onclick=()=>$('editor').hidden=true
$('reload').onclick=render
for(const b of document.querySelectorAll('[data-tab]'))b.onclick=async()=>{
 document.querySelectorAll('.page').forEach(p=>p.hidden=p.id!==b.dataset.tab)
 document.querySelectorAll('[data-tab]').forEach(x=>x.classList.toggle('active',x===b))
 if(b.dataset.tab==='devices')$('qr').src=URL.createObjectURL(await api('admin/qr'))
 if(b.dataset.tab==='activity')await render()
}
for(const n of ['tv','phone'])$(n).onclick=async()=>{
 const res=await api('admin/code',{admin:n==='phone'})
 $('code').textContent=res.code
 setTimeout(()=>{if($('code').textContent===res.code)$('code').textContent='Expired'},300000)
}
for(const action of ['pair','finish','launch','up','left','select','right','down','play_pause','menu']){
 button($('commands'),action.replace('_',' '),async()=>toast((await api('admin/remote',{action,host:$('host').value,pin:$('pin').value})).result))
}
const provider=$('provider')
provider.elements.kind.onchange=()=>{
 const kind=provider.elements.kind.value
 $('help').textContent=({community:'Leave the address empty to try Sportsurge.net. For another directory use its public HTTPS address. If a browser check blocks the list, paste links or upload a saved page. Use its original address to resolve relative links. Only use sources you can access. Web pages need the optional resolver.',public:'Filter by country, language and category. Availability varies by region.',m3u:'Use a subscription address or upload a playlist.',tunarr:'Enter the server root. Channels are labeled personal.',schedule:'Enter a league ID and TheSportsDB key. A schedule does not include playback.',web:'Requires the optional resolver and Node. Playback uses the companion.',addon:'Enter a manifest URL. Only sports or replay catalogs and HTTP streams are supported.',direct:'Register a direct HLS or MP4 link.',xtream:'Enter the server root and your account details.'})[kind]||'Enter the server root and API token.'
 for(const label of provider.querySelectorAll('[data-for]')){
  label.hidden=!label.dataset.for.split(' ').includes(kind)
  for(const input of label.querySelectorAll('input,textarea'))input.disabled=label.hidden
 }
}
provider.elements.kind.onchange()
provider.onsubmit=async e=>{
 e.preventDefault()
 const values=Object.fromEntries(new FormData(provider));values.local=!!values.local
 if(values.kind==='community'){
   if(values.links.trim() && values.listing?.size)return toast('Choose pasted links or a file')
   if(values.listing?.size>2000000 || values.links.length>2000000)return toast('Directory exceeds 2 MB')
   values.file=values.listing?.size?values.listing:new Blob([values.links.trim()])
   delete values.links;delete values.listing
 }
 for(const n of ['file','xml']){
   const file=values[n];delete values[n]
   if(file?.size){
     if(file.size>16000000)return toast('File exceeds 16 MB')
     values[n]=await new Promise((ok,fail)=>{const reader=new FileReader();reader.onload=()=>ok(reader.result.split(',')[1]);reader.onerror=fail;reader.readAsDataURL(file)})
   }
 }
 if(values.kind==='community' && !values.file && !values.url)values.url='https://sportsurge.net/'
 values.test=e.submitter.value==='test';toast('Checking source…')
 const res=await api('admin/provider',values)
 toast(res.count+' channels, '+res.events+' programs')
 if(!values.test){provider.reset();provider.elements.kind.onchange();$('editor').hidden=true;await render()}
}
if(token)render()
setInterval(async()=>{if(!$('activity').hidden&&!$('desk').hidden){data=await api('admin/dashboard');activity()}},10000)
