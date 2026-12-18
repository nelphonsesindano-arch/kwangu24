const fs=require('fs'),vm=require('vm');
const js=require('fs').readdirSync(__dirname+'/../src/js').filter(f=>f.endsWith('.js')&&f!=='99-boot.js').sort().map(f=>fs.readFileSync(__dirname+'/../src/js/'+f,'utf8')).join('\n').replace(/\nboot\(\);\s*$/,'\n');
let seq=0;const B={users:[],pend:{},T:{props:[],reqs:[],convs:[],msgs:[],notifs:[],reports:[],audit:[],pays:[],appeals:[],recov:[],profiles:[],settings:[{key:"public",data:{phone:"+243857498938",banner:"Bannière serveur"}}]},failProps:0,uploads:[]};
function client(){let sess=null,cbs=[];const me=()=>sess&&sess.user.id,emit=(e)=>cbs.forEach(f=>f(e,sess));
const vis=(t,r)=>{const u=me();switch(t){case"props":return r.st==="publiée"||r.owner===u;case"reqs":return !!u&&(r.st==="ouverte"||r.owner===u);case"convs":return !!u&&r.a.includes(u);case"msgs":{const c=B.T.convs.find(c=>c.id===r.conv);return !!u&&!!c&&c.a.includes(u)}case"notifs":case"reports":case"pays":case"appeals":return r.owner===u;case"audit":return false;case"profiles":return r.id===u;case"recov":return false;default:return true}};
const mkU=(ph,pw,m)=>{if(B.users.some(x=>x.phone===ph)||B.T.profiles.some(p=>m.email&&p.email===m.email))return null;const u={id:String(++seq).padStart(8,"0")+"-0000-0000-0000-000000000000",phone:ph,pw,meta:m};return u};
const auth={onAuthStateChange(f){cbs.push(f)},async getSession(){return{data:{session:sess}}},async getUser(){return{data:{user:sess&&{...sess.user,email_confirmed_at:null}}}},
async signUp({phone,email,password,options}){if(phone&&B.users.some(x=>x.phone===phone))return{error:{message:"User already registered"}};if(email&&B.users.some(x=>x.email===email))return{data:{user:{identities:[]}},error:null};B.pend[phone||email]={password,meta:options.data,code:"123456"};return{data:{user:{identities:[{}]}},error:null}},
async verifyOtp({phone,email,token,type}){const k=phone||email,p=B.pend[k];if(p&&token===p.code){let u=B.users.find(x=>(phone&&x.phone===phone)||(email&&x.email===email));if(!u){const ph=phone||p.meta.phone,em=email||p.meta.email||null;if(B.T.profiles.some(q=>(ph&&q.phone===ph)||(em&&q.email===em)))return{error:{message:"Database error saving new user"}};u={id:String(++seq).padStart(8,"0")+"-0000-0000-0000-000000000000",phone:phone||null,email:email||null,pw:p.password,meta:p.meta};B.users.push(u);B.T.profiles.push({id:u.id,phone:ph||null,email:em,role:["locataire","proprietaire","agent","pro"].includes(p.meta.role)?p.meta.role:"locataire",s:"actif",vf:false,watch:false,data:{name:p.meta.name,fav:[]},created_at:new Date().toISOString()})}sess={user:{id:u.id,phone:u.phone},access_token:"tok"};emit("SIGNED_IN");return{error:null}}return{error:{message:"bad"}}},
async signInWithPassword({phone,email,password}){const u=B.users.find(x=>((phone&&x.phone===phone)||(email&&x.email===email))&&x.pw===password);if(!u)return{error:{message:"Invalid"}};sess={user:{id:u.id,phone:u.phone},access_token:"tok"};emit("SIGNED_IN");return{error:null}},
async signInWithOtp({phone,email}){const k=phone||email;if(B.users.some(x=>x.phone===k||x.email===k))B.pend[k]={password:null,meta:{},code:"654321"};return{error:null}},
async updateUser({password}){const u=B.users.find(x=>x.id===me());u.pw=password;return{error:null}},async signOut(){sess=null;emit("SIGNED_OUT");return{error:null}},async resend(){return{error:null}},async resetPasswordForEmail(){return{error:null}},
mfa:{async listFactors(){return{data:{totp:[]}}},async getAuthenticatorAssuranceLevel(){return{data:{nextLevel:"aal1",currentLevel:"aal1"}}}}};
const from=t=>{const mk=(fn)=>{const q={f:()=>true,eq(c,v){const o=q.f;q.f=r=>o(r)&&r[c]===v;return q},in(c,a){const o=q.f;q.f=r=>o(r)&&a.includes(r[c]);return q},order(){return q},limit(){return q},then(ok,ko){try{ok(fn(q))}catch(e){ok({data:null,error:{message:e.message}})}}};return q};
 return{select:()=>mk(q=>{if(t==="pub_profiles")return{data:B.T.profiles.map(p=>({id:p.id,role:p.role,s:p.s,vf:p.vf,created_at:p.created_at,name:p.data.name})),error:null};return{data:B.T[t].filter(r=>vis(t,r)).filter(q.f).map(r=>JSON.parse(JSON.stringify(r))),error:null}}),
 insert:rows=>mk(()=>{rows=[].concat(rows);if(t==="props"&&B.failProps>0){B.failProps--;throw new Error("connexion perdue")}for(const r of rows){if(t==="props"){r.owner=me();const dup=B.T.props.some(o=>(o.data.hashes||[]).some(h=>(r.data.hashes||[]).includes(h)));r.st=dup?"à vérifier":"publiée";r.data.st=r.st}if(t==="msgs"&&r.sender!==me())throw new Error("RLS");B.T[t].push(JSON.parse(JSON.stringify(r)))}return{error:null}}),
 update:o=>mk(q=>{const rs=B.T[t].filter(r=>vis(t,r)||t==="msgs").filter(q.f);if(!rs.length&&t!=="settings")throw new Error("0 ligne");rs.forEach(r=>Object.assign(r,JSON.parse(JSON.stringify(o))));return{error:null}}),
 upsert:o=>mk(()=>{const r=B.T[t].find(x=>x.key===o.key);r?r.data=o.data:B.T[t].push(o);return{error:null}}),
 delete:()=>mk(q=>{B.T[t]=B.T[t].filter(r=>!(vis(t,r)&&q.f(r)));return{error:null}})}};
return{auth,from,rpc:async(n,a)=>{if(n==="inc_views"){const p=B.T.props.find(x=>x.id===a.pid);if(p)p.data.views=(p.data.views|0)+1}return{}}}}
function device(){const els={};const el=()=>({innerHTML:"",value:"",style:{},classList:{toggle(){}},hidden:false,reset(){},dataset:{},insertAdjacentHTML(){},textContent:""});
const sto=()=>{const s={};return{getItem:k=>s[k]??null,setItem:(k,v)=>s[k]=v,removeItem:k=>delete s[k]}};
const ctx={document:{querySelector:s=>els[s]||(els[s]=el()),addEventListener(){},createElement:t=>t==="canvas"?{getContext:()=>({drawImage(){}}),toBlob(cb){cb(new Blob(["img"+Math.random()],{type:"image/jpeg"}))}}:{remove(){},click(){}},body:{append(){}},documentElement:{},activeElement:{tagName:"BODY"},hidden:false},localStorage:sto(),sessionStorage:sto(),location:{pathname:"/",search:"",origin:"https://kwangu.test"},history:{pushState(){}},addEventListener(){},scrollTo(){},setTimeout:(f)=>{f();return 0},clearTimeout(){},setInterval(){},URLSearchParams,FormData:class{},console,crypto:require('crypto').webcrypto,TextEncoder,Image:class{set src(v){setTimeout(()=>this.onload&&this.onload(),0)}get width(){return 800}get height(){return 600}},Blob,URL:{createObjectURL:()=>"blob:x",revokeObjectURL(){}},confirm:()=>true,prompt:()=>"MP1",alert(){},navigator:{},
XMLHttpRequest:class{open(m,u){this.u=u}setRequestHeader(){}get upload(){return this._u||(this._u={})}send(f){B.uploads.push(this.u);setTimeout(()=>{this.status=B.failUpload>0?(B.failUpload--,500):200;this.onload()},0)}}};
ctx.window={KWANGU_CONFIG:{url:"https://x.supabase.co",key:"anon"},supabase:{createClient:()=>client()}};vm.createContext(ctx);vm.runInContext(js,ctx);return ctx}
const run=(c,code)=>vm.runInContext("(async()=>{"+code+"})()",c);
let pass=0,fail=0;const ok=(n,c)=>{console.log(c?"OK  ":"FAIL",n);c?pass++:fail++};
(async()=>{
const A=device(),V=device(),R=device();for(const d of[A,V,R])await run(d,"await boot()");
ok("visiteur voit la bannière du serveur",await run(V,"return db.set.banner")==="Bannière serveur");
// inscription + OTP
await run(A,'await F.reg({consent:"on",name:"Jean",email:"j@x.cd",pw:"password1",role:"proprietaire"})');
ok("inscription e-mail → page OTP",await run(A,"return OTP.kind===\'email\'&&OTP.v")==="j@x.cd");
await run(A,'await F.otp({c:"000000"})');ok("OTP faux refusé",await run(A,"return !SID"));
await run(A,'await F.otp({c:"123456"})');ok("OTP juste → connecté",await run(A,"return !!me()&&me().name==='Jean'"));
await run(R,'await F.reg({consent:"on",name:"Autre",email:"j@x.cd",pw:"password1",role:"locataire"})');ok("e-mail déjà utilisé bloqué",await run(R,"return OTP.v!=='j@x.cd'||!SID"));
// photos : upload ok
await run(A,'await addPh([{type:"image/jpeg"},{type:"image/jpeg"}])');ok("2 photos envoyées",await run(A,"return PH.length===2&&PHH.length===2&&PH[0].includes('/storage/v1/object/public/media/')"));
await run(A,'A.mvph("0:1")');ok("réordonner",await run(A,"return PH.length===2"));
// échec d'envoi puis reprise
B.failUpload=3;await run(A,'await addPh([{type:"image/jpeg"}])');ok("échec d'envoi : photo non ajoutée mais gardée à reprendre",await run(A,"return PH.length===2&&FAILED.length===1"));
await run(A,'A.retry()');await new Promise(r=>setTimeout(r,50));ok("reprise réussie",await run(A,"return PH.length===3&&FAILED.length===0"));
// échec d'enregistrement : rien perdu
const f={t:"Maison Golf",tr:"location",type:"Maison",cur:"USD",pr:200,c:"Golf",q:"Bel-Air",ch:"3",sb:"2",sf:"100",d:"Belle maison propre et calme",pk:"on",sh:"on",lat:"",lng:"",legal:"on"};
B.failProps=1;await run(A,"await F.pub("+JSON.stringify(f)+")");
ok("échec serveur : photos et brouillon conservés, pas de succès affiché",await run(A,"return PH.length===3&&db.props.length===0&&!!me().draft"));
await run(A,"await F.pub("+JSON.stringify(f)+")");
ok("publication confirmée par le serveur",await run(A,"return db.props.length===1&&db.props[0].st==='publiée'&&PH.length===0"));
ok("brouillon supprimé après succès",await run(A,"return !me().draft"));
// autre appareil
await run(V,"await pull()");ok("visiteur (autre appareil) voit l'annonce et ses photos",await run(V,"return db.props.length===1&&db.props[0].ph.length===3"));
await run(V,"await pull();return detail(db.props[0].id).includes('Maison Golf')");
await run(V,"SB.rpc('inc_views',{pid:db.props[0].id})");ok("compteur de vues côté serveur",B.T.props[0].data.views>=1);
// doublon photo détecté par le serveur (mock)
await run(A,'PH=[...db.props[0].ph];PHH=[...db.props[0].hashes];await F.pub('+JSON.stringify({...f,t:"Copie"})+')');
ok("annonce avec photo déjà utilisée → à vérifier (décision serveur)",await run(A,"return db.props.find(p=>p.t==='Copie').st==='à vérifier'"));
// messagerie entre deux comptes
await run(R,'await F.reg({consent:"on",name:"Marie",email:"marie@x.cd",pw:"password2",role:"locataire"});await F.otp({c:"123456"});await pull()');
await run(R,'chat(db.props[0].u,{type:"prop",id:db.props[0].id,t:"Maison Golf"})');
await run(R,'location.search="?c="+db.convs[0].id;F.send({x:"Bonjour, est-elle disponible ?"});await flush()');
await run(A,"await flush();await pull()");ok("le propriétaire reçoit la conversation et le message (la notification est créée par la base)",await run(A,"return db.convs.length===1&&db.msgs.length===1"));
console.log(await run(A,'location.search="?c="+db.convs[0].id;drawM();const r=db.msgs.map(m=>m.r+":"+m.f.slice(0,3));await flush();return r.join()+" | me="+me().id.slice(0,3)'));console.log("server r =",B.T.msgs[0].data.r, JSON.stringify(B.T.msgs[0].data).slice(0,80));await run(R,"await pull()");ok("message marqué lu côté autre appareil",await run(R,"return db.msgs[0].r===1"));
// signalement
await run(R,'F.rep({p:db.props[0].id,r:"Faux agent immobilier",x:"test"});await flush()');ok("signalement enregistré côté serveur",B.T.reports.length===1&&B.T.reports[0].data.st==="nouveau");
// mot de passe oublié par e-mail
await run(A,"await A.out()");ok("déconnexion",await run(A,"return !SID&&db.props.length===1"));
await run(A,'await F.rs_mail({email:"j@x.cd"})');ok("code e-mail envoyé sans révéler l'existence",await run(A,"return OTP.mode==='recovery'"));
await run(A,'await F.otp({c:"654321"})');ok("code e-mail valide → écran nouveau mot de passe",await run(A,"return RECOV&&!!SID"));
await run(A,'await F.rs3({pw:"nouveauPass9",pw2:"autrechose"})');ok("confirmation différente refusée",await run(A,"return RECOV"));
await run(A,'await F.rs3({pw:"nouveauPass9",pw2:"nouveauPass9"})');ok("nouveau mot de passe enregistré",B.users.find(u=>u.email==="j@x.cd").pw==="nouveauPass9");
await run(A,'await A.out();await F.login({id:"j@x.cd",pw:"password1"})');ok("ancien mot de passe refusé",await run(A,"return !SID"));
await run(A,'await F.login({id:"j@x.cd",pw:"nouveauPass9"})');ok("connexion avec le nouveau",await run(A,"return !!me()"));
ok("page de connexion sans champ 2FA",!(await run(A,"return login()")).includes("2FA")&&!(await run(A,"return login()")).includes('name="otp"'));
ok("étape 2 seulement si nécessaire",(await run(A,"location.search='?etape=2';return login()")).includes('data-f="mfa"'));
// pages
ok("pages clés rendent",await run(A,"location.search='';return [home(),list(),publish(),reqs(),dash(),account(),reset(),otp(),verif(),near()].every(x=>typeof x==='string'&&x.length>50)"));
ok("non-staff ne voit pas le super-admin",(await run(A,"return sup()")).includes("réservé"));

// ===== v5
await run(V,'await F.reg({name:"Zoe",phone:"0833333333",email:"zoe@x.cd",pw:"password3",role:"locataire",consent:""})');ok("sans consentement : refusé",await run(V,"return OTP.v!==\"+243833333333\""));
await run(V,'await F.reg({name:"Zoe",email:"zoe@x.cd",consent:"on",pw:"password3",role:"locataire"})');ok("inscription par e-mail → code par e-mail",await run(V,"return OTP.kind==='email'&&OTP.v==='zoe@x.cd'"));
await run(V,'await F.otp({c:"123456"})');ok("code e-mail valide → connecté sans numéro obligatoire",await run(V,"return !!me()&&me().email==='zoe@x.cd'"));
ok("consentement enregistré",await run(V,"return !!me().cgu&&me().cgu.v==='2026-12-18'"));
await run(R,'await A.out();OTP={kind:"email",v:"",mode:"signup"};await F.reg({name:"Dup",email:"zoe@x.cd",consent:"on",pw:"password4",role:"locataire"})');ok("e-mail déjà utilisé : bloqué sans code",await run(R,"return OTP.v===''"));
await run(V,'await A.out();await F.rs_mail({email:"zoe@x.cd"})');ok("récupération par e-mail : code envoyé",await run(V,"return OTP.kind==='email'&&OTP.mode==='recovery'"));
await run(V,'await F.otp({c:"654321"})');ok("code e-mail de récupération valide",await run(V,"return RECOV&&!!SID"));
await run(V,'await F.rs3({pw:"nouveauMail77",pw2:"nouveauMail77"});await A.out();await F.login({id:"zoe@x.cd",pw:"nouveauMail77"})');ok("connexion par e-mail avec le nouveau mot de passe",await run(V,"return !!me()"));
// rappels juridiques
await run(A,"await A.out();await F.login({id:'j@x.cd',pw:'nouveauPass9'})");
const base={t:"Maison B",tr:"location",type:"Maison",cur:"USD",pr:300,c:"Golf",q:"",ch:"2",sb:"1",sf:"90",d:"Maison propre avec cour sécurisée",pk:"on",sh:"on",lat:"",lng:"",legal:"on"};
await run(A,"PH=['https://x.supabase.co/storage/v1/object/public/media/p.jpg'];PHH=['hh'];await F.pub("+JSON.stringify({...base,gar:"6"})+")");ok("garantie 6 mois refusée pour une maison (loi 15/025)",await run(A,"return db.props.every(p=>p.t!=='Maison B')"));
await run(A,"await F.pub("+JSON.stringify({...base,gar:"3",legal:""})+")");ok("sans confirmation légale : refusé",await run(A,"return db.props.every(p=>p.t!=='Maison B')"));
await run(A,"await F.pub("+JSON.stringify({...base,gar:"3"})+")");ok("garantie 3 mois acceptée et enregistrée",await run(A,"return db.props.some(p=>p.t==='Maison B'&&p.gar===3)"));
await run(A,"PH=['https://x.supabase.co/storage/v1/object/public/media/p2.jpg'];PHH=['hh2'];await F.pub("+JSON.stringify({...base,t:"Boutique C",type:"Boutique",gar:"6"})+")");ok("boutique : pas de plafond de la loi résidentielle",await run(A,"return db.props.some(p=>p.t==='Boutique C')"));
ok("rappel légal sur la fiche",(await run(A,"return legalNote(db.props.find(p=>p.t==='Maison B'))")).includes("3 mois")&&(await run(A,"return legalNote(db.props.find(p=>p.t==='Boutique C'))")).includes("OHADA"));
ok("pages juridiques",await run(A,"return [terms(),privacy(),rights(),legalPage()].every(x=>x.length>500)&&rights().includes('15/025')&&privacy().includes('23/010')"));
await run(R,"await A.out()");await run(R,"sessionStorage.removeItem('kw_n');location.pathname='/annonces/xyz';await A.chat(db.props[0].id)");ok("« Discuter » hors connexion : retour prévu après connexion",await run(R,"return (sessionStorage.getItem('kw_n')||'').startsWith('/annonces/xyz')"));

// ===== v7 : sécurité des données reçues
const jid=B.users.find(u=>u.email==="j@x.cd").id;
B.T.props.push({id:'"><img src=x onerror=alert(1)>',owner:jid,st:"publiée",data:{t:"x"}});
B.T.props.push({id:"evil1",owner:jid,st:"publiée",data:{id:"evil1",t:"<b>x</b>",cur:'"><script>',tr:"location",type:"Hack",c:"Nowhere",pr:"abc",ch:"<img>",ph:["https://evil.com/x.png","javascript:alert(1)",'https://a.supabase.co/storage/v1/object/public/media/ok.jpg"onerror="x'],contact:"<x>"}});
B.T.notifs.push({id:"nn1",owner:jid,data:{x:"hi",l:"javascript:alert(1)"}});
await run(A,"await pull()");
ok("identifiant piégé écarté",await run(A,"return db.props.every(p=>/^[A-Za-z0-9_-]+$/.test(p.id))"));
ok("annonce piégée nettoyée (devise, type, commune, photos, chambres, contact)",await run(A,"const p=db.props.find(x=>x.id==='evil1');return p.cur==='USD'&&p.type==='Maison'&&p.c==='Lubumbashi'&&p.ph.length===0&&p.ch===''&&p.contact===''&&p.pr===0"));
ok("lien javascript: dans une notification neutralisé",await run(A,"return db.notifs.find(n=>n.id==='nn1').l==='/dashboard'"));
ok("le propriétaire vient de la colonne serveur, pas du JSON",await run(A,"return db.props.find(p=>p.id==='evil1').u==='"+jid+"'"));
ok("erreurs détaillées cachées (aucune donnée perso)",await run(A,"return safe('Key (phone)=(+243811) already exists','Générique')==='Générique'&&safe('KW: Titre invalide','x')==='Titre invalide'"));
ok("texte alternatif sur les photos",(await run(A,"const p=db.props.find(x=>x.t==='Maison B');return card(p)+detail(p.id)")).includes('alt="Maison B'));
ok("accueil : un seul bouton doré (Rechercher)",(await run(A,"return (home().match(/btn or/g)||[]).length"))===1);
ok("identité du fondateur absente des pages publiques",await run(A,"return ![home(),terms(),privacy(),rights(),legalPage()].join('').includes('Sindano')"));
ok("titre SEO par page",await run(A,"NFD=false;seo('/annonces');return document.title.includes('Annonces')"));

ok("page 2FA obligatoire disponible",await run(A,"return typeof sec2fa==='function'"));
console.log(`\n${pass} réussis, ${fail} échoués`);
if(fail)process.exit(1)})().catch(e=>{console.log("ERR",e);process.exit(1)});
