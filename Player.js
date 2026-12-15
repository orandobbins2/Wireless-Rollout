const runs=db.Runs||[db];
// Keep each device's complete PowerShell history together. Never reroll a retry.
function tally(records,Minute){
 const f={Minute,Pending:0,NeedsRetry:0,Complete:0,Failed:0,Offline:0,Verified:0,Refunds:0,Cleanup:0,Attempts:0};
 for(const d of records){
  f[d.Status]++;
  if(d.Reachability==='Offline')f.Offline++;
  if(d.LinkCheck==='Verified')f.Verified++;
  f.Refunds+=d.Rollbacks;
  f.Cleanup+=d.ProfileRollback;
  f.Attempts+=d.Attempts;
 }
 return f;
}
function compose(code){
 const longest=runs.reduce((a,b)=>a.Minute>=b.Minute?a:b);
 const gate={...longest.Gate,ReleasedAt:null};
 const source=new Map();
 const initial=runs[0].Initial.map((device,i)=>{
  const r=runs[Number(code[i%9])];
  source.set(device.Device,r);
  return r.Initial[i];
 });
 // Only count observed pilot completions. A completed scan authorizes the next one.
 const records=[];
 const times=[];
 for(const r of runs)r.Events.forEach((e,i)=>{
  const d=r.Changes[i];
  if(d.Wave!==1||source.get(e.Device)!==r)return;
  records.push([e,d]);
  if(d.Status==='Complete')times.push(e.Minute);
 });
 times.sort((a,b)=>a-b);
 if(times.length>=gate.Required){
  const release=Math.max(Math.ceil(gate.MinimumMinutes/longest.Policy.ScanMinutes)*longest.Policy.ScanMinutes,
   times[gate.Required-1])+longest.Policy.ScanMinutes;
  if(release<=longest.Minute)gate.ReleasedAt=release;
 }
 // Keep each follow-on history relative to its own release. Never borrow an
 // event from before eligibility or invent a result beyond the observation window.
 if(gate.ReleasedAt!=null)for(const r of runs){
  if(r.Gate.ReleasedAt==null)continue;
  const delta=gate.ReleasedAt-r.Gate.ReleasedAt;
  r.Events.forEach((e,i)=>{
   const d=r.Changes[i];
   if(d.Wave===1||source.get(e.Device)!==r||e.Minute+delta>longest.Minute)return;
   if(!delta){records.push([e,d]);return}
   const moved={...d};
   for(const key of ['LastChecked','LastSeen','LastAttempt','StartMinute','Arrival','OutageStart','OnlineAgain','Changed']){
    if(moved[key]>=0&&(key!=='Changed'||moved[key]>0))moved[key]+=delta;
   }
   records.push([{...e,Minute:e.Minute+delta},moved]);
  });
 }
 records.sort(([a],[b])=>a.Minute-b.Minute||a.Device.localeCompare(b.Device));
 const latest=new Map(initial.map(d=>[d.Device,d]));
 let offset=0;
 const checkpoints=longest.Frames.map(({Minute})=>{
  while(offset<records.length&&records[offset][0].Minute<=Minute){
   const [e,d]=records[offset++];
   latest.set(e.Device,d);
  }
  return tally(latest.values(),Minute);

 });
 return {Gate:gate,Initial:initial,Devices:[...latest.values()],Frames:checkpoints,Minute:longest.Minute,
  Events:records.map(pair=>pair[0]),Changes:records.map(pair=>pair[1]),
  Policy:{...longest.Policy,Seed:code},mix:code};
}
function draw(previous){
 if(runs.length===1)return runs[0];
 if(runs.length>10)return runs.filter(r=>r!==previous)[Math.floor(Math.random()*(runs.length-1))];
 let code;
 do{
  code=Array.from(crypto.getRandomValues(new Uint32Array(9)),v=>v%runs.length).join('');
 }while(code===previous?.mix);
 return compose(code);
}
function initialRun(){
 const query=new URLSearchParams(location.search);
 if(query.get('scenario')==='hold'&&db.Hold)return db.Hold;
 const seed=runs.find(r=>String(r.Policy.Seed)===query.get('seed'));
 if(seed)return seed;
 const code=query.get('mix')||'';
 if(/^\d{9}$/.test(code)&&[...code].every(i=>Number(i)<runs.length))return compose(code);
 return draw();
}
let run=initialRun(), timer=null, speed=1, cursor=0;
let progress=0, positions, devices,events,frames,final,p,logs;
function showFrame(n){
 idx=Math.max(0,Math.min(n,run.Frames.length-1));
 frames=run.Frames.slice(0,idx+1);
 final=frames.at(-1);
 p=run.Policy;
 const state=new Map(run.Initial.map(d=>[d.Device,d]));
 logs=new Map(run.Initial.map(d=>[d.Device,[]]));
 events=[];
 for(let i=0;i<run.Events.length;i++){
  const e=run.Events[i];
  if(e.Minute>final.Minute)break;
  events.push(e);
  state.set(e.Device,run.Changes[i]);
  logs.get(e.Device).push(e);
 }
 devices=[...state.values()];
 cursor=events.length;
 progress=0;
 positions=new Map(devices.map((d,i)=>[d.Device,i]));
 if(idx===run.Frames.length-1)pause();
 pg=0;
 render();
 $('foot').textContent='Offline simulation · '+(run.mix?'Mix ':'Seed ')+p.Seed+' · '+events.length+' observations · '+frames.length+' scans';
}
function pause(){
 clearTimeout(timer);
 timer=null;
 if($('play'))$('play').textContent='Play';
}
// Apply exactly one observed device state. Keep completed frames immutable.
function advance(e){
 devices[positions.get(e.Device)]=run.Changes[cursor++];
 events.push(e);
 logs.get(e.Device).push(e);
 final=tally(devices,e.Minute);
 const before=events.findIndex(x=>x.Minute===e.Minute);
 let end=cursor;
 while(end<run.Events.length&&run.Events[end].Minute===e.Minute)end++;
 progress=(cursor-before)/(end-before);
}
function refreshLive(){
 if(view===1){
  pg=Math.min(pg,Math.max(0,Math.ceil(selected().length/25)-1));
  $('results').innerHTML=grid();
 }else if(view===0){
  $('liveCards').innerHTML=cards(final);
  $('liveOverview').innerHTML=overviewStats();
  $('elapsed').textContent=final.Minute;
 }else if(view===2){
  $('liveGraph').innerHTML=graph();
  $('stage').innerHTML=stage();
 }else $('view').innerHTML=views[view]();
 $('player').querySelector('b').textContent=clockLabel();
 $('foot').textContent='Offline simulation · '+events.length+' observations · '+frames.length+' completed scans';
}
function clockLabel(){
 return 'Simulation · '+minute(final.Minute)+' / '+minute(run.Minute)+' · '+(run.mix?'Mix ':'Seed ')+p.Seed;
}
function gateSummary(){
 const gate=run.Gate;
 if(!gate)return '';
 const pilot=devices.filter(d=>d.Wave===1);
 const done=count(pilot,rules.Complete);
 const released=gate.ReleasedAt!=null&&final.Minute>=gate.ReleasedAt;
 const third=gate.ReleasedAt+gate.Delay;
 const failed=count(pilot,rules.Failed);
 const possible=pilot.length-failed;
 const closed=idx===run.Frames.length-1;
 const status=!released&&possible<gate.Required?
  'Waves 2 and 3 held · At most '+possible+' can complete. Review hard failures before resetting affected devices.':
  !released&&closed&&done<gate.Required?
  'Waves 2 and 3 held · '+(gate.Required-done)+' more completions needed. Review pending devices and retries.':
  released?'Wave 2 released at '+minute(gate.ReleasedAt)+' · Wave 3 '+(final.Minute>=third?'released at ':'scheduled for ')+minute(third):
  'Waves 2 and 3 on hold · Requires '+gate.MinimumMinutes+' min and '+gate.Required+' completed migrations';
 return '<div class="gate"><strong>Pilot · '+done+'/'+pilot.length+' complete ('+(100*done/pilot.length).toFixed(1)+'%)</strong> · Target '+gate.Percent+'% · '+failed+' hard failures · '+status+'</div>';
}
function releaseLine(t){
 const gate=run.Gate;
 if(!gate||gate.ReleasedAt==null)return '';
 const label=t===gate.ReleasedAt?'Pilot threshold met · Wave 2 released':t===gate.ReleasedAt+gate.Delay?'Wave 3 released after observation period':'';
 return label?'<div><strong>'+minute(t)+' · '+label+'</strong></div>':'';
}
function line(e){
 const wave=devices[positions.get(e.Device)].Wave;
 const steps=e.Trace.split(' → ');
 const action=steps.find(x=>/Rolled back|Preserved|refund|Evidence missing|Deferred before/i.test(x))||
  steps.find(x=>/Staged|Reused|Charged|External change/i.test(x))||steps[0];
 const detail=e.Result==='Cooldown'?'Waiting for retry window':action;
 return '<div><time>'+minute(e.Minute)+'</time>W'+wave+' · '+id(e)+' · '+esc(detail)+' → <b>'+esc(e.Result)+'</b> · '+esc(e.Status)+' · Attempts '+e.Attempts+'/'+p.Limit+
 (e.Refunds?' · Refunds '+e.Refunds:'')+(e.Code!=null?' · Code '+esc(e.Code):'')+'</div>';
}
function schedule(delay){
 timer=setTimeout(tick,delay/speed);
}
function tick(){
 const next=run.Frames[idx+1];
 if(!next){pause();return}
 const e=run.Events[cursor];
 if(!e||e.Minute>next.Minute){
  if(view===1){
   idx++;progress=0;frames=run.Frames.slice(0,idx+1);final=frames.at(-1);
   if(idx===run.Frames.length-1)pause();
   refreshLive();
  }else showFrame(idx+1);
  if(timer)schedule(final.Minute%p.ReportMinutes===0?2000:500);
  return;
 }
 advance(e);
 refreshLive();
 const feed=$('feed');
 if(feed){
  feed.insertAdjacentHTML('beforeend',(run.Events[cursor-2]?.Minute!==e.Minute?releaseLine(e.Minute):'')+line(e));
  if(feed.childElementCount>80)feed.firstElementChild.remove();
  feed.scrollTo({top:feed.scrollHeight,behavior:speed>1||matchMedia('(prefers-reduced-motion: reduce)').matches?'instant':'smooth'});
  $('pilotStatus').innerHTML=gateSummary();
  $('progress').textContent='Scanning '+minute(e.Minute)+' · '+Math.round(progress*100)+'% of scan';
 }
 schedule(320);
}
function play(){
 pause();
 if(idx===run.Frames.length-1)showFrame(0);
 if(run.Frames.length===1)return;
 schedule(320);
 $('play').textContent='Pause';
}
function controls(){
 const buttons=btn(run===db.Hold?'Reset pilot':'Reset','reset')+btn('Final','end')+
 '<select aria-label="Playback speed" id="speed">'+[0.5,1,2,4,8].map(rate=>'<option value="'+rate+'" '+(speed===rate?'selected':'')+'>'+rate+'×</option>').join('')+'</select>'+
 (runs.length>1?btn('New run','nextRun'):'');
 $('player').innerHTML='<b>Simulation · '+minute(final.Minute)+' / '+minute(run.Minute)+' · '+(run.mix?'Mix ':'Seed ')+p.Seed+'</b><div class="tools"><button class="primary" id="play" data-act="play">'+(timer?'Pause':'Play')+'</button>'+buttons+'</div>';
 $('speed').onchange=e=>{speed=Number(e.target.value);if(timer)play()};
 const feed=$('feed');
 if(feed)feed.scrollTop=feed.scrollHeight;
}
function activity(){
 const recent=[];
 for(const f of frames){
  if(releaseLine(f.Minute))recent.push(releaseLine(f.Minute));
  for(const e of events){
   if(e.Minute===f.Minute)recent.push(line(e));
  }
  if(f.Minute%p.ReportMinutes===0)recent.push('<div><strong>'+minute(f.Minute)+' · '+(f.Minute?'Hourly summary':'Initial scan')+' · '+f.Complete+' complete · '+f.Failed+' failed · '+f.NeedsRetry+' retrying · '+f.Pending+' pending</strong></div>');
 }
 if(progress&&releaseLine(final.Minute))recent.push(releaseLine(final.Minute));
 if(progress)for(const e of events)if(e.Minute===final.Minute)recent.push(line(e));
 const label=progress?'Scanning '+minute(final.Minute)+' · '+Math.round(progress*100)+'% of scan':'Scan complete · '+minute(final.Minute);
 return panel('Controller activity <span id="progress">'+label+'</span>','<div id="pilotStatus">'+gateSummary()+'</div><div class="feed" id="feed">'+recent.slice(-80).join('')+'</div>',btn('Scan history →','tab',2));
}
function stalled(){
 if(!run.Gate||run.Gate.ReleasedAt!=null)return false;
 const pilot=devices.filter(d=>d.Wave===1);
 return idx===run.Frames.length-1||pilot.length-count(pilot,rules.Failed)<run.Gate.Required;
}
function recoveryRun(){
 const candidates=runs.filter(r=>{
  const g=r.Gate;
  if(!g||g.ReleasedAt==null||g.ReleasedAt<=g.MinimumMinutes)return false;
  const completed=new Set(r.Events.filter(e=>e.Minute<g.ReleasedAt&&e.Status==='Complete').map(e=>e.Device));
  return completed.size>=g.Required&&[2,3].every(w=>r.Changes.some(d=>d.Wave===w));
 });
 return candidates[Math.floor(Math.random()*candidates.length)];
}
function playbackAction(a){
 if(a==='play'){if(timer)pause();else play();return true}
 if(!['reset','end','nextRun','back','forward'].includes(a))return false;
 pause();
 const restarting=a==='reset'||a==='nextRun';
 if(restarting&&stalled()){
  const recovery=recoveryRun();
  if(!recovery){$('foot').textContent='No qualifying recovery run is available. Review the pilot before rebuilding.';return true}
  run=recovery;
 }else if(a==='nextRun')run=draw(run);
 if(a==='reset'||a==='nextRun'){q='';wave='All waves';filter='All devices';view=0}
 showFrame(a==='end'?run.Frames.length-1:a==='back'?idx-1:a==='forward'?idx+1:0);
 if(restarting)play();
 return true;
}
document.addEventListener('pointerdown',e=>{
 if(e.target.closest('#feed,#scan,[data-act="device"]'))pause();
});
document.addEventListener('visibilitychange',()=>{if(document.hidden)pause()});
