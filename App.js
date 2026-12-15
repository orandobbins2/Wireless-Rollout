const tabs=['Rollout','Device review','Timeline','Profile deployment','Recovery'];
/*PLAYER*/
const gap=d=>d.Status==='Complete'&&d.LinkCheck!=='Verified';
const rules={'All devices':d=>true,'Complete':d=>d.Status==='Complete','Failed':d=>d.Status==='Failed','Waiting':d=>['Pending','NeedsRetry'].includes(d.Status),'Link review':gap,'Verified':d=>d.LinkCheck==='Verified','Refunded':d=>d.Rollbacks>0,'Rolled back':d=>d.ProfileRollback>0,'Offline':d=>d.Reachability==='Offline'};
let filter='All devices',wave='All waves',idx=0;
const id=d=>btn(d.Device,'device',d.Device);
const minute=n=>n<0?'—':'+'+n+'m';
const lines=[['Complete','#118069'],['Failed','#c14e3d'],['NeedsRetry','#d88b27'],['Pending','#627fa3']];
function graph(){
 const points=progress?[...frames,final]:frames;
 return plot(lines.map(([l,c])=>[l,c,points.map(f=>f[l])]),devices.length,'Start',minute(run.Minute),run.Frames.length-1,progress);
}
function cards(f){return '<div class="cards">'+card('Migration complete',f.Complete+'/'+devices.length,'Client clear + correct scope','queue','Complete')+card('Link verified',f.Verified,'Confirmed association','queue','Verified')+card('Link review',count(devices,gap),'Compliant with no confirmation','queue','Link review')+card('Hard failures',f.Failed,(100*f.Failed/devices.length).toFixed(1)+'% of fleet · Attempts exhausted','queue','Failed')+'</div>'}
const brief=a=>table(['Device','Scenario','Attempts','State','Link'],a.map(d=>[id(d),d.Scenario,d.Attempts,pill(d.Status),pill(d.LinkCheck)]));
function overview(){
 return head('Deployment overview','Orchard · '+devices.length+' synthetic devices · <span id="elapsed">'+final.Minute+'</span> simulated minutes',btn('Export state ↓','export','devices','primary'))+'<div id="liveCards">'+cards(final)+'</div>'+activity()+'<div id="liveOverview">'+overviewStats()+'</div>'
}
function overviewStats(){
 return (
 '<div class="split">'+panel('Migration over time','<div class="plotbox">'+graph()+'</div>',btn('Replay →','tab',2))+
 panel('Review queues','<div class="plotbox">'+['Failed','Waiting','Offline','Link review','Refunded','Rolled back'].map(s=>{
 const n=count(devices,rules[s]);return btn(`<span>${s}</span><span class="track"><i style="background:${s==='Failed'?'#c14e3d':'#15877b'};width:${100*n/devices.length}%"></i></span><b>${n}</b>`,'queue',s,'bar')}).join('')+'</div>')+'</div>'+
 '<div class="waveTable">'+panel('Rollout waves',table(['Wave','Devices','Complete','Hard failures','Waiting','Link verified','Attempts','Refunds'],[1,2,3].map(w=>{
 const a=devices.filter(d=>d.Wave===w);return [btn('Wave '+w,'wave',w),a.length,...['Complete','Failed','Waiting','Verified'].map(l=>count(a,rules[l])),sum(a,d=>d.Attempts),sum(a,d=>d.Rollbacks)]
 })))+'</div>'+
 '<div class="note">Migration checks the legacy client and all-user profile. A completed device may still need connection verification. Review queues overlap. No endpoint or network changes occur.</div>')
}
function selected(){return devices.filter(d=>rules[filter](d)&&(wave==='All waves'||wave==='Wave '+d.Wave)&&[d.Device,d.Scenario,d.LastResult,d.Profile].join(' ').toLowerCase().includes(q.toLowerCase()))}
function grid(){
 const a=selected();
 return table(['Device','Test case','Wave','Last contact','Attempts','Refunds','State','Link','Last result'],a.slice(pg*25,pg*25+25).map(d=>[id(d),d.Scenario,d.Wave,minute(d.LastSeen),d.Attempts,d.Rollbacks,pill(d.Status),pill(d.LinkCheck),d.LastResult]))+paging(a.length)
}
function review(){
 return head('Device review','Click a device to trace each inspection, attempted migration and connectivity outcome.',btn('Export selection ↓','export','selection','primary'))+
 panel('Filters',`<div class="tools pad">${pick('filter',Object.keys(rules),filter)}${pick('wave',['All waves','Wave 1','Wave 2','Wave 3'],wave)}<input type="search" id="search" value="${esc(q)}" placeholder="Device, scenario or result">${btn('Clear','queue','All devices')}</div><div id="results">${grid()}</div>`)}
function stage(){
 const f=final,recent=events.filter(e=>e.Minute===f.Minute);
 return `<div class="row pad"><h2>${minute(f.Minute)}</h2><span>${f.Complete} complete · ${f.Failed} failed · ${f.NeedsRetry} retrying · ${f.Pending} pending · ${f.Refunds} cumulative refunds</span></div>`+
 table(['Device','Before','After','Attempts','Result'],recent.map(e=>[id(e),e.Before,pill(e.Status),e.Attempts,e.Result]))
}
function timeline(){return head('Replay a scan','Each step advances one scan. The graph and table follow each device observation. Completed and failed devices leave the active queue.',btn('Export events ↓','export','events','primary'))+
 activity()+panel('Scan history',`<div class="plotbox"><div id="liveGraph">${graph()}</div><div class="tools spacer">${btn('Previous','back','','')}<input aria-label="Scan index" type="range" id="scan" min="0" max="${run.Frames.length-1}" value="${idx}">${btn('Next','forward','','')}</div></div><div id="stage">${stage()}</div>`)}
function profiles(){
 return head('Profile deployment',esc(p.Profile)+' · Fictional policy · Automatic connection · First priority',btn('Inspect link review','queue','Link review','primary'))+
 '<div class="cards">'+card('All-user profile',count(devices,d=>d.Profile==='All users'),'Across the entire fleet','queue','All devices')+
 card('Verified link',final.Verified,'Association confirmed','queue','Verified')+card('Profile rollbacks',final.Cleanup,'Fresh imports removed','queue','Rolled back')+card('Link review',count(devices,gap),'Complete without verification','queue','Link review')+'</div>'+
 panel('Compare deployment outcomes',table(['Example','Device','Legacy client','Profile','Automatic','Priority','Connection','Cleanup'],[...new Set(devices.map(d=>d.Scenario))].map(s=>{
 const d=devices.find(x=>x.Scenario===s);return [s,id(d),d.Legacy?'Present':'Clear',d.Profile,d.Auto?'Yes':'No',d.Priority||'—',pill(d.LinkCheck),d.ProfileRollback]
 })))+
 '<div class="note">Only a newly created profile is rolled back after a failed association. Existing profiles are preserved. Final checks inspect connection and profile scope separately.</div>'
}
function recovery(){
 return head('Recovery and retries','Sequential scans every '+p.ScanMinutes+' min · '+p.Cooldown+' min cooldown · '+p.Limit+' charged attempts',btn('Export checkpoints ↓','export','frames','primary'))+
 '<div class="cards">'+card('Charged attempts',final.Attempts,'Across current device budgets','queue','All devices')+card('Refunded attempts',final.Refunds,'Interrupted by a disconnect','queue','Refunded')+card('Last seen offline',final.Offline,'Awaiting another scan','queue','Offline')+card('Hard failures',final.Failed,'Review before resetting','queue','Failed')+'</div>'+
 panel('Periodic checkpoints',table(['Minute','Pending','Retry','Complete','Failed','Offline','Attempts','Refunds'],frames.filter(f=>f.Minute%p.ReportMinutes===0||f===final).map(f=>[minute(f.Minute),f.Pending,f.NeedsRetry,f.Complete,f.Failed,f.Offline,f.Attempts,f.Refunds])))+
 panel('Devices with refunded attempts',brief(devices.filter(rules.Refunded)))+
 '<div class="note">Checkpoint.json stores simulated state, telemetry and the last completed cycle. Resume with the same policy. A selected reset starts a new attempt budget while preserving the earlier trace.</div>'
}
function device(k){
 const d=devices.find(x=>x.Device===k);
 detail(k+' · '+d.Scenario,`<p>Wave ${d.Wave} · ${d.Reachability} · ${d.Status} · ${d.LinkCheck}</p>
 <div class="note">Profile: ${d.Profile} · Legacy client: ${d.Legacy?'present':'clear'} · Wired link: ${d.Wired?'up':'absent'} · Priority: ${d.Priority||'unset'} · Automatic: ${d.Auto?'yes':'no'}</div>
 <h3>Chronological evidence</h3>`+logs.get(k).map(e=>`<div class="block"><div class="row"><b>${minute(e.Minute)} · ${e.Result}</b>${pill(e.Status)}</div><p>${e.Trace}</p><small>Attempts ${e.Attempts} · Refunds ${e.Refunds} · Code ${esc(e.Code)} · ${e.Link}</small></div>`).join(''))
}
function act(a,k){
 if(a==='export')return csv(({devices,events,frames,selection:selected()})[k],k);
 if(a==='device')return device(k);
 wave=a==='wave'?'Wave '+k:'All waves';filter=a==='queue'?k:'All devices';view=1;q='';pg=0;render();window.scrollTo(0,0)
}
document.addEventListener('change',e=>{
 if(e.target.id==='scan'){
  pause();
  showFrame(+e.target.value);
  $('scan').focus({preventScroll:true});
 }
});
document.addEventListener('change',e=>{if(view===1&&['filter','wave'].includes(e.target.id)){filter=$('filter').value;wave=$('wave').value;pg=0;$('results').innerHTML=grid()}});
const views=[overview,review,timeline,profiles,recovery];
$('stamp').textContent='Fictional fleet  /  offline simulation';
if(run===db.Hold)showFrame(run.Frames.length-1);
else{showFrame(0);play()}
