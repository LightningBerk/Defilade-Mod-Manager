// Prototype: tries the songs' page in the manager's real window (Linux, with webkit2gtk-driver,
// xvfb, openbox and ffmpeg). Sounds are made up noise.
//   cargo build --features music
//   node dev/music/window.mjs <the built program>
// A build without optimization takes half a minute for a .flac, so give dmm-music and its
// symphonia parts opt-level 3 with --config 'profile.dev.package.dmm-music.opt-level=3' and so on.
import { spawn, spawnSync } from "node:child_process";
import * as fs from "node:fs";
import { join } from "node:path";
const W = fs.mkdtempSync("/tmp/dmm-music-"), R = W + "/pc", S = W + "/s";
fs.mkdirSync(S);
for (const f of ["a.mp3", "b.ogg", "c.flac"])
  spawnSync("ffmpeg", ["-loglevel", "error", "-f", "lavfi", "-i", "anoisesrc=d=300:c=pink:a=0.2:r=44100", "-ac", "2", "-metadata", "title=Night_Drive", "-metadata", "artist=Nobody", ...(f === "b.ogg" ? ["-c:a", "libvorbis"] : []), `${S}/${f}`]);
fs.writeFileSync(S + "/p_random.mp3", Buffer.from(Array.from({ length: 50000 }, () => Math.random() * 256)));
fs.writeFileSync(S + "/s.txt", "no song");
const steam=join(R,"home/.local/share/Steam/steamapps"), game=join(steam,"common/Defilade");
const roam=join(steam,"compatdata/5246700/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Defilade");
const mod=join(game,"mods/defilade_radio");
for (const d of [mod+"/ambience",roam,R+"/conf",R+"/songs/deep"]) fs.mkdirSync(d,{recursive:true});
for (const f of ["Defilade.exe","Defilade.pck","libsentry.windows.release.x86_64.dll"]) fs.writeFileSync(join(game,f),"");
fs.writeFileSync(mod+"/mod.json",JSON.stringify({id:"defilade_radio",name:"Defilade - Radio",version:"0.1.0"}));
fs.writeFileSync(mod+"/main.gd","extends Node\n");
fs.writeFileSync(mod+"/manager_page.json",JSON.stringify({format:1,title:"Defilade - Radio",tabs:[{title:"Music",parts:[{type:"music"}]}]}));
fs.copyFileSync(S+"/a.mp3",mod+"/ambience/low.mp3");
fs.writeFileSync(mod+"/ambience/library.json",JSON.stringify({format:1,number:1,songs:[{id:"ambience-low-sun",file:"low.mp3",kind:"mp3",title:"Low sun",artist:"",album:"",seconds:300,gain:0,shape:"ACFKM"}],playlist:{id:"ambience",name:"Ambience",dial:45,songs:["ambience-low-sun"]}}));
fs.writeFileSync(R+"/conf/settings.json",JSON.stringify({game_dir:game,check_updates:false}));
for (const f of ["a.mp3","b.ogg","c.flac","p_random.mp3","s.txt"]) fs.copyFileSync(S+"/"+f,R+"/songs/"+(f==="c.flac"?"deep/":"")+f);
const env={...process.env,HOME:R+"/home",DMM_CONFIG_DIR:R+"/conf",TAURI_AUTOMATION:"true",TAURI_WEBVIEW_AUTOMATION:"true",DISPLAY:":77"};
const port=4555, wait=ms=>new Promise(d=>setTimeout(d,ms));
const kids=[spawn("Xvfb",[":77","-screen","0","1100x800x24"],{stdio:"ignore"})]; await wait(600);
kids.push(spawn("openbox",[],{env,stdio:"ignore"}),spawn("WebKitWebDriver",["--port="+port],{env,stdio:"ignore"})); await wait(800);
let ses="";
const ask=async(p,b,m=b===undefined?"GET":"POST")=>{const r=await fetch(`http://127.0.0.1:${port}/session${ses&&"/"+ses}${p}`,{method:m,body:b&&JSON.stringify(b),signal:AbortSignal.timeout(20000)});const {value}=await r.json();if(value?.error)throw Error(value.error+": "+value.message);return value};
const run=(s,...a)=>ask("/execute/sync",{script:s,args:a});
const later=(s,...a)=>ask("/execute/async",{script:`const done=arguments[arguments.length-1];(async()=>{${s}})().then(done,e=>done("ERR "+e))`,args:a});
const until=async(f,s=10)=>{const e=Date.now()+s*1000;for(;;){const g=await (async()=>f())().catch(()=>null);if(g||Date.now()>e)return g;await wait(100)}};
const ok=(w,g,m="")=>console.log((g?"ok      ":"FAILED  ")+w+(m!==""?"  ["+m+"]":""));
const text=()=>run("return document.getElementById('radio')?.innerText??''");
const rows=()=>run("return [...document.querySelectorAll('#radio .radio-row[data-id]')].map(r=>[r.dataset.id,r.querySelector('b').innerText])");
// A real click on a button with this text or this id.
const press=async t=>{const e=await until(()=>run(`return [...document.querySelectorAll('#radio button, .radio-choice button, dialog[open] button')].find(b=>(b.innerText.trim()===arguments[0]||b.dataset.focus===arguments[0])&&b.checkVisibility()&&!b.disabled)??null`,t),12);if(!e)return ok("button "+t,false,(await text()).slice(0,200).replace(/\n/g," | "));await ask(`/element/${Object.values(e)[0]}/click`,{})};
const says=(t,s=5)=>until(async()=>(await text()).includes(t),s);
const pic=async n=>fs.writeFileSync(`${W}/${n}.png`,Buffer.from(await ask("/screenshot"),"base64"));
try{
 const made=await until(()=>ask("",{capabilities:{alwaysMatch:{"webkitgtk:browserOptions":{binary:process.argv[2]}}}}),20); ses=made.sessionId; await wait(2500);
 await run("document.getElementById('tab-pages').click()");
 await press("All songs"); ok("the page shows Ambience",await says("Low sun"),(await text()).slice(0,150).replace(/\n/g," | "));
 // As a drop does it, with paths. The folder becomes the first station.
 const t0=Date.now(); await run("dropSongs({type:'drop',paths:[arguments[0]]})",R+"/songs");
 ok("three songs come in",await until(async()=>(await rows()).length===4,20),((Date.now()-t0)/1000).toFixed(1)+" s");
 ok("a bad file is named",await says("p_random.mp3"),(await text()).split("\n").find(l=>l.includes("damaged"))??""); await pic("added");
 const L=join(roam,"mod_music/defilade_radio"); console.log("        ",fs.readdirSync(L).join(" "),"|",fs.readdirSync(L+"/songs").join(", "));
 const station=()=>{const d=L+"/playlists/";const f=fs.readdirSync(d)[0];return f&&[d+f,JSON.parse(fs.readFileSync(d+f))]};
 ok("they are a station, called like the folder",station()?.[1].songs.length===3&&station()[1].name==="songs",JSON.stringify(station()?.[1].name)); await press("radio work close");
 // Listening
 await run(`const old=HTMLMediaElement.prototype.play;HTMLMediaElement.prototype.play=function(){window.A=this;return old.call(this)}`);
 for(const [id,name] of await rows()){ const t=Date.now(); await run("document.querySelector(`#radio [data-id='${arguments[0]}'] button`).click()",id);
  const at=await until(()=>run("return window.A&&!A.paused&&A.currentTime>0.3?[A.currentTime,A.duration]:null"),15);
  ok("listen: "+name,!!at,at?`${at.map(x=>x.toFixed(1)).join(" of ")} after ${Date.now()-t} ms`:(await text()).slice(0,200)+" err "+await run("return window.A?.error?.message??''"));
  if(at){await run("const s=document.querySelector('#radio .radio-bar input');s.value=700;s.oninput();s.onchange()");await wait(500);const p=await run("return [A.currentTime/A.duration,A.paused]");ok("   jump",p[0]>0.69&&p[0]<0.75,p.join());}
  await press("radio quiet"); await run("window.A=null"); }
 // One song
 const [first,firstName]=(await rows()).find(r=>r[0]!=="ambience-low-sun"); const inLibrary=()=>JSON.parse(fs.readFileSync(L+"/library.json"));
 await run("document.querySelector(`#radio [data-id='${arguments[0]}'] .radio-names`).click()",first); ok("a song opens at the side",await says("On these stations")); await pic("song");
 await run("const i=document.querySelector('[data-focus=\"radio title\"]');i.value='New name';i.onchange()"); ok("its title changes",await until(()=>inLibrary().songs.find(s=>s.id===first)?.title==="New name")); await press("Undo"); ok("and back",await until(()=>inLibrary().songs.find(s=>s.id===first)?.title===firstName));
 await run("document.querySelector('[data-focus=\"radio tick even\"]').click()"); ok("not as loud as the others",await until(()=>inLibrary().songs.find(s=>s.id===first)?.gain===0));
 await press("Remove"); ok("a song is removed",await until(async()=>(await rows()).length===3),(await rows()).length); await press("Undo"); ok("and back, on its station",await until(async()=>(await rows()).length===4)&&station()[1].songs.includes(first));
 // A lost file, and the same one dropped again
 const lost=inLibrary().songs[0]; fs.rmSync(L+"/songs/"+lost.file); ok("a lost file is noticed",await says("The file is gone")); await pic("lost");
 await run("dropSongs({type:'drop',paths:[arguments[0]]})",R+"/songs"); ok("dropped again, it is back",await until(async()=>!(await text()).includes("The file is gone"),20)); await press("radio work close");
 // The game's side changes the list
 const [f,j]=station(); j.name="Changed in game"; j.number++; fs.writeFileSync(f+".x",JSON.stringify(j)); fs.renameSync(f+".x",f); let t=Date.now();
 ok("a change from the game shows up",await says("Changed in game"),Date.now()-t+" ms");
 // hostile ids
 for(const id of ["../../x","a/b",""]) console.log("         id",JSON.stringify(id),"->",await later(`try{await invoke('music_listen',{key:keyOf(currentEntry()),song:arguments[0]});return 'READ'}catch(e){return String(e)}`,id));
 await pic("all");
}catch(e){console.log("STOPPED",e.message)}
finally{ if(ses)await ask("",undefined,"DELETE").catch(()=>{}); kids.reverse().forEach(k=>k.kill()); }
console.log("Pictures: "+W);
process.exit();
