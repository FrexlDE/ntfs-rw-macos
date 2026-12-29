// Lokaler Test der UI-Zustände ohne Browser oder Laufwerk: node tests/gui.test.cjs
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const assert=require('node:assert/strict');
const html=fs.readFileSync(path.resolve(__dirname,'../NTFS-RW-Vorschau.html'),'utf8');
const code=html.split('<script>')[1].split('</script>')[0];
class Element {
 constructor(tag){this.tag=tag;this.children=[];this.dataset={};this.disabled=false;this.hidden=false;this.textContent='';this.classList={toggle(){},add(){}};this.selectedOptions=[{text:'FUSE-T'}]}
 append(...nodes){this.children.push(...nodes)}
 replaceChildren(...nodes){this.children=nodes}
 setAttribute(k,v){this[k]=v}
 querySelector(){return this.children.find(x=>x.className?.includes('current'))}
 focus(){}
 click(){if(!this.disabled&&!this.hidden)this.onclick()}
}
function ui(mac){
 const byId={},packets=[];
 for(const a of html.matchAll(/<([\w-]+)[^>]*?\sid="([^"]+)"[^>]*>/g)){
  assert(!byId[a[2]],'Doppelte ID '+a[2]);byId[a[2]]=new Element(a[1]);byId[a[2]].hidden=a[0].includes(' hidden')
 }
 const doc={getElementById:id=>byId[id],createElement:k=>new Element(k),createElementNS:(uri,k)=>new Element(k),
   createTextNode:str=>str,body:new Element('body'),querySelectorAll:()=>[],addEventListener(){}};
 const win=mac?{ntfsDesktop:true,webkit:{messageHandlers:{ntfs:{postMessage:p=>packets.push(p)}}}}:{};
 vm.runInNewContext(code,{document:doc,window:win});
 return {e:byId,send:win.ntfsRender,packets}
}
let {e}=ui(false);
assert.equal(e.devices.children.length,3); assert.equal(e.title.textContent,'Speicherkarte');
assert.equal(e.primary.dataset.action,'importFiles');
assert.equal(e.secondary.dataset.action,'mount'); assert.equal(e.badge.children[1],'Nur lesbar');
e.preview.click();assert.equal(e.cover.hidden,false);assert.equal(e.modalHeading.textContent,'Ablauf ansehen');e.done.click();
e.primary.click();e.cancel.click();assert.equal(e.secondary.dataset.action,'mount');
e.primary.click();e.done.click();assert.equal(e.primary.dataset.action,'transfer');assert.equal(e.finder.hidden,false);
assert.equal(e.status.textContent,'Kopie geprüft');assert(!e.cover.hidden);e.close.click();
e.primary.click();e.done.click();assert.equal(e.status.textContent,'Kopie geprüft');e.close.click();
e.secondary.click();e.done.click();assert.equal(e.status.textContent,'Schreibtest erfolgreich');
e.unmount.click();e.done.click();assert.equal(e.path.textContent,'–');assert(e.unmount.disabled);
assert(!e.probe.hidden);assert(e.finder.hidden);e.probe.click();assert.equal(e.modalHeading.textContent,'Lesezugriff prüfen?');
e.done.click();assert.equal(e.status.textContent,'Leseprüfung erfolgreich');assert.equal(e.path.textContent,'–');e.close.click();
e.eject.click();e.done.click();assert.equal(e.devices.children.length,2);
e.devices.children[0].click();assert.equal(e.title.textContent,'Projekte');e.log.click();assert(e.logbody.children.length>=5);e.done.click();
e.reset.click();assert.equal(e.devices.children.length,3);assert.equal(e.title.textContent,'Speicherkarte');
e.simulateBlock.click();assert(!e.settings.hidden);assert(!e.reveal.hidden);e.close.click();
assert.equal(e.primary.dataset.action,'help');e.access.click();e.done.click();e.done.click();
assert.equal(e.primary.dataset.action,'importFiles');e.secondary.click();e.done.click();
assert.equal(e.primary.dataset.action,'transfer');assert.equal(e.status.textContent,'Schreibzugriff aktiv und getestet');
const m=ui(true);const h=m.e;
assert(!html.match(/Terminalbefehl/));assert(!h.terminal);
assert.equal(m.packets[0].action,'start');assert.equal(h.devices.children.length,0);
const d={node:'/dev/disk4s1',name:'<b>Archiv & Fotos</b>',state:'native-ro',uuid:'FAAA0000',bytes:'4000000000',key:'stable',partition:'AAAA',owner:'-',writable:true,location:'extern',path:'/Volumes/Test'};
m.send({drives:[d],busy:'',ready:true,driver:'fuse-t'});
assert.equal(h.title.textContent,d.name);h.primary.click();assert.equal(m.packets.at(-1).action,'importFiles');
assert.equal(m.packets.at(-1).key,'stable');assert.equal(Object.keys(m.packets.at(-1)).length,3);
assert(h.probe.hidden);assert(!h.access.hidden);
h.access.click();assert.equal(m.packets.at(-1).action,'access');
h.secondary.click();assert.equal(m.packets.at(-1).action,'mount');
m.send({drives:[{...d,state:'native-stale',key:'old'}]});
assert.equal(h.badge.children[1],'Alte Sitzung');assert.equal(h.secondary.dataset.action,'mount');
assert(!h.unmount.disabled&&!h.eject.disabled);
h.primary.click();assert.equal(m.packets.at(-1).action,'importFiles');assert.equal(m.packets.at(-1).key,'old');
m.send({driver:'macfuse'});assert(h.hint.textContent.includes('Kernel'));m.send({driver:'fuse-t'});
m.send({drives:[{...d,state:'offline',path:'-',key:'offlineKey'}]});
assert(!h.probe.hidden);assert(h.finder.hidden&&h.access.hidden);
h.probe.click();assert.equal(m.packets.at(-1).action,'probe');assert.equal(m.packets.at(-1).key,'offlineKey');
m.send({busy:'probe'});assert(h.probe.disabled);
m.send({busy:'',event:{kind:'probe',code:8,text:'Operation not permitted'}});assert(!h.cover.hidden);
assert.equal(h.modalHeading.textContent,'macOS hat den Zugriff verweigert');
assert(!h.settings.hidden);h.settings.click();assert.equal(m.packets.at(-1).action,'settings');
h.reveal.click();assert.equal(m.packets.at(-1).action,'reveal');h.close.click();
assert.equal(h.primary.dataset.action,'help');
const before=m.packets.length;
m.send({drives:[{...d,state:'offline',path:'-',key:'offlineKey'}]});assert.equal(m.packets.length,before);
m.send({event:{kind:'probe',code:0,text:'OK'}});h.close.click();assert.equal(h.primary.dataset.action,'importFiles');
m.send({ready:false});assert(h.probe.hidden);assert.equal(h.primary.dataset.action,'doctor');
m.send({ready:true,drives:[{...d,state:'offline',location:'intern'}]});h.devices.children[0].click();
assert(h.probe.hidden&&h.primary.hidden&&h.eject.hidden);
m.send({drives:[d]});h.devices.children[0].click();assert(h.probe.hidden);
m.send({busy:'importFiles'});assert(h.primary.disabled&&h.eject.disabled&&h.refresh.disabled);
m.send({phase:'Kopiere Datei 1 von 3 …'});assert.equal(h.hint.textContent,'Kopiere Datei 1 von 3 …');assert(!h.working.hidden);
m.send({busy:'',phase:'',event:{kind:'transfer',code:-128,text:'Abgebrochen'}});assert(h.cover.hidden);assert.equal(h.status.textContent,'Abgebrochen');
m.send({busy:'',drives:[{...d,state:'owned-rw',key:'new',owner:'fuse-t'}],event:{kind:'mount',code:0,text:'OK'}});
assert.equal(h.badge.children[1],'RW eingebunden');
m.send({event:{kind:'transfer',code:9,text:'Test nicht bestätigt'}});assert.equal(h.modalHeading.textContent,'Schreibtest fehlgeschlagen');assert(!h.eject.disabled);h.close.click();
assert.equal(h.primary.dataset.action,'transfer');h.primary.click();assert.equal(m.packets.at(-1).key,'new');
assert.equal(m.packets.at(-1).action,'transfer');assert.equal(m.packets.at(-1).value,'');
assert.equal(h.secondary.dataset.action,'test');assert(!h.finder.hidden);assert(h.preview.hidden);
m.send({busy:'transfer'});assert(h.primary.disabled&&h.secondary.disabled&&h.eject.disabled);
m.send({busy:'',event:{kind:'transfer',code:0,text:'Kopie geprüft · 1 Datei(en)\nZielordner · Test'}});assert(!h.cover.hidden);
assert.equal(h.status.textContent,'Kopie geprüft');assert.equal(h.logbody.children.length,2);h.close.click();
m.send({busy:'',drives:[{...d,uuid:'DDDD0000',key:'other'}]});assert(h.tools.hidden);assert(h.details.hidden);
h.devices.children[0].click();assert.equal(h.uuid.textContent,'DDDD0000');
for (const state of ['foreign-ro','foreign-rw','conflict']) {
 m.send({drives:[{...d,uuid:'DDDD0000',state}]});assert(h.primary.dataset.action!=='importFiles'&&h.unmount.disabled&&h.eject.disabled)
}
m.send({drives:[{...d,uuid:'DDDD0000',writable:false}]});assert(h.primary.hidden);
m.send({drives:[{...d,uuid:'DDDD0000'}],ready:false});assert.equal(h.primary.dataset.action,'doctor');
m.send({event:{kind:'doctor',code:3,text:'Treiber fehlt'}});assert(!h.cover.hidden);h.close.click();
m.send({drives:[{...d,uuid:'-'}],ready:true});h.devices.children[0].click();
assert.equal(h.primary.dataset.action,'mount');assert(h.secondary.hidden);
m.send({event:{kind:'mount',code:6,text:'Windows hibernated'}});assert(h.settings.hidden);h.close.click();
m.send({event:{kind:'mount',code:10,text:'Pending'}});assert.equal(h.modalHeading.textContent,'Einbindung noch nicht bestätigt');h.close.click();
m.send({drives:[]});assert(h.tools.hidden);assert.equal(h.title.textContent,'Kein NTFS-Laufwerk');
console.log('OK · App, Freigabe, kombinierte Kopie, Fortschritt, Demo, Identitätswechsel und Fehlerfälle.');
// The bridge sends preferences, never a path or a mount request.
const langApp=ui(true), view=langApp.e;
langApp.send({busy:'',ready:true,drives:[{...d,name:'Gerät'}]});
view.language.onchange({target:{value:'en'}});
assert.equal(langApp.packets.at(-1).action,'language');
assert.equal(langApp.packets.at(-1).value,'en');
langApp.send({language:'en',preference:'en'});
assert.equal(view.title.textContent,'Gerät');
assert.equal(view.badge.children[1],'Read-only');
assert.equal(view.primary.children[1],'Copy files');
assert.equal(view.primary.dataset.action,'importFiles');
langApp.send({event:{kind:'transfer',code:0,text:'Copy verified · 2 file(s)\nDestination · /Volumes/Test'}});
assert.equal(view.modalHeading.textContent,'Copy verified');
assert.equal(view.logbody.children.length,2);
view.close.click();
langApp.send({busy:'mount'});
assert(view.language.disabled);
langApp.send({busy:''});
langApp.send({language:'de',preference:'system'});
assert.equal(view.language.value,'system');
assert.equal(view.badge.children[1],'Nur lesbar');
assert.equal(view.primary.children[1],'Dateien kopieren');
assert.equal(langApp.packets.length,2);
console.log('OK · EN/DE, session identity, copy summary and language lock.');
