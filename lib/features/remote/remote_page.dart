/// Die Seite, die das Handy im Browser öffnet. Eine einzige Datei ohne
/// externe Ressourcen, damit sie im Heimnetz ohne Internet funktioniert.
const remotePage = r'''<!DOCTYPE html>
<html lang="de"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, user-scalable=no">
<title>Fernbedienung</title>
<style>
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;background:#05060d;color:#f5f6fd;font:17px system-ui,sans-serif;min-height:100vh;
background-image:radial-gradient(ellipse at 0 100%,#0b2e36,transparent 60%),radial-gradient(ellipse at 100% 0,#261b4b,transparent 60%)}
main{max-width:420px;margin:0 auto;padding:20px}
h1{font-size:22px;margin:0 0 16px}
.card{background:rgba(24,26,43,.8);border:1px solid rgba(255,255,255,.12);border-radius:22px;padding:18px;margin-bottom:16px}
button{font:inherit;color:#fff;background:#20233a;border:1px solid rgba(255,255,255,.14);border-radius:16px;padding:16px 0;width:100%;touch-action:manipulation}
button:active{background:#3b3589}
.pad{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}
.ok{background:linear-gradient(90deg,#0e9db5,#7c4deb,#d6337f);font-weight:700}
.row{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;margin-top:10px}
input{font:inherit;color:#fff;background:#0b0c18;border:1px solid rgba(255,255,255,.2);border-radius:14px;padding:14px;width:100%}
.msg{color:#a3a7cb;font-size:14px;min-height:20px;margin-top:8px}
.hide{display:none}
</style></head><body><main>
<h1>Denn's IPTV</h1>
<div id="login" class="card">
  <p>PIN vom Fernseher eingeben:</p>
  <input id="pin" inputmode="numeric" maxlength="6" autocomplete="off" placeholder="PIN">
  <div style="height:10px"></div>
  <button class="ok" id="go">Verbinden</button>
  <div class="msg" id="err"></div>
</div>
<div id="remote" class="hide">
  <div class="card">
    <div class="pad">
      <span></span><button data-k="up">▲</button><span></span>
      <button data-k="left">◀</button><button class="ok" data-k="ok">OK</button><button data-k="right">▶</button>
      <span></span><button data-k="down">▼</button><span></span>
    </div>
    <div class="row">
      <button data-k="back">Zurück</button><button data-k="menu">Menü</button><button data-k="playPause">⏯</button>
    </div>
    <div class="row">
      <button data-k="channelDown">Kanal −</button><button data-k="rewind">⏪</button><button data-k="channelUp">Kanal +</button>
    </div>
    <div class="row">
      <span></span><button data-k="forward">⏩</button><span></span>
    </div>
  </div>
  <div class="card">
    <p style="margin-top:0">Text ins aktive Feld senden:</p>
    <input id="text" autocomplete="off" placeholder="Text">
    <div style="height:10px"></div>
    <button id="send">Senden</button>
  </div>
  <div class="msg" id="state"></div>
</div>
<script>
const $=id=>document.getElementById(id);
async function call(path,body){
  const r=await fetch(path,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)});
  return r;
}
function show(){ $('login').classList.add('hide'); $('remote').classList.remove('hide'); }
$('go').onclick=async()=>{
  const r=await call('/api/login',{pin:$('pin').value});
  if(r.ok){show();}
  else if(r.status===429){$('err').textContent='Zu viele Versuche. Bitte kurz warten.';}
  else{$('err').textContent='Falsche PIN.';}
};
document.querySelectorAll('[data-k]').forEach(b=>b.onclick=async()=>{
  if(navigator.vibrate)navigator.vibrate(12);
  const r=await call('/api/key',{key:b.dataset.k});
  $('state').textContent=r.ok?'':'Verbindung getrennt. Seite neu laden.';
});
$('send').onclick=async()=>{
  const r=await call('/api/text',{text:$('text').value});
  $('state').textContent=r.ok?'Gesendet.':'Kein Textfeld aktiv.';
};
call('/api/ping',{}).then(r=>{if(r.ok)show();});
</script></main></body></html>''';
