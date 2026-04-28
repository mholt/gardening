package httpapi

import "net/http"

func (s *Server) handleWebApp(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	_, _ = w.Write([]byte(`<!doctype html>
<html>
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Gardening MVP</title>
  <style>
    body { font-family: sans-serif; margin: 16px; }
    .row { display: flex; gap: 12px; flex-wrap: wrap; }
    .card { border: 1px solid #ccc; border-radius: 8px; padding: 12px; width: 360px; }
    canvas { border: 1px solid #555; touch-action: none; }
    input, button { margin: 4px 0; width: 100%; padding: 8px; }
    pre { background: #f5f5f5; padding: 8px; max-height: 180px; overflow: auto; }
  </style>
</head>
<body>
  <h1>Gardening MVP</h1>
  <p>Register/login, draw a polygon, save an area, and log an entry.</p>
  <div class="row">
    <div class="card">
      <h3>Account</h3>
      <input id="email" placeholder="email" />
      <input id="name" placeholder="name (register)" />
      <input id="password" type="password" placeholder="password (min 8)" />
      <button onclick="register()">Register</button>
      <button onclick="login()">Login</button>
      <button onclick="me()">Me</button>
      <button onclick="logout()">Logout</button>
      <pre id="authOut"></pre>
    </div>
    <div class="card">
      <h3>Draw Area</h3>
      <canvas id="canvas" width="320" height="220"></canvas>
      <input id="areaName" placeholder="Area name" value="Back Bed" />
      <button onclick="clearPoints()">Clear Points</button>
      <button onclick="saveArea()">Save Area</button>
      <button onclick="listAreas()">List Areas</button>
      <pre id="areasOut"></pre>
    </div>
    <div class="card">
      <h3>Log Entry</h3>
      <input id="areaId" placeholder="Area ID from list" />
      <input id="eventType" placeholder="Event type" value="till" />
      <input id="eventPayload" placeholder='Payload JSON' value='{"depthInches":6}' />
      <button onclick="createEvent()">Create Event</button>
      <button onclick="listEvents()">List Events</button>
      <pre id="eventsOut"></pre>
    </div>
  </div>
<script>
let token = localStorage.getItem('token') || '';
let points = [];
const canvas = document.getElementById('canvas');
const ctx = canvas.getContext('2d');
canvas.addEventListener('click', (e) => {
  const rect = canvas.getBoundingClientRect();
  points.push([Math.round(e.clientX - rect.left), Math.round(e.clientY - rect.top)]);
  redraw();
});
function redraw(){
  ctx.clearRect(0,0,canvas.width,canvas.height);
  ctx.fillStyle = '#2e7d32';
  for (const p of points){
    ctx.beginPath(); ctx.arc(p[0], p[1], 3, 0, Math.PI*2); ctx.fill();
  }
  if (points.length > 1){
    ctx.strokeStyle = '#2e7d32';
    ctx.beginPath(); ctx.moveTo(points[0][0], points[0][1]);
    for (let i=1;i<points.length;i++) ctx.lineTo(points[i][0], points[i][1]);
    ctx.stroke();
  }
}
function authHeader(){ return token ? {Authorization: 'Bearer ' + token} : {}; }
async function api(path, method='GET', body){
  const res = await fetch(path, {
    method,
    headers: {'Content-Type':'application/json', ...authHeader()},
    body: body ? JSON.stringify(body) : undefined
  });
  return {status: res.status, json: await res.json()};
}
function out(id, v){ document.getElementById(id).textContent = JSON.stringify(v, null, 2); }
async function register(){
  const r = await api('/api/v1/auth/register','POST',{email:email.value,name:name.value,password:password.value});
  if (r.json.token){ token=r.json.token; localStorage.setItem('token', token); }
  out('authOut', r);
}
async function login(){
  const r = await api('/api/v1/auth/login','POST',{email:email.value,password:password.value});
  if (r.json.token){ token=r.json.token; localStorage.setItem('token', token); }
  out('authOut', r);
}
async function me(){ out('authOut', await api('/api/v1/auth/me')); }
async function logout(){ const r = await api('/api/v1/auth/logout','POST'); token=''; localStorage.removeItem('token'); out('authOut', r); }
function clearPoints(){ points=[]; redraw(); }
function areaGeoJson(){ return JSON.stringify({type:'Polygon',coordinates:[points.map(p=>[p[0],p[1]])]}); }
function randomId(){ return Math.random().toString(16).slice(2) + Date.now().toString(16); }
async function saveArea(){
  if (points.length < 3) return out('areasOut', {error:'Need at least 3 points'});
  const r = await api('/api/v1/areas','POST',{id:randomId(),name:areaName.value,areaType:'bed',geometryJson:areaGeoJson()});
  out('areasOut', r);
}
async function listAreas(){
  const r = await api('/api/v1/areas');
  out('areasOut', r);
}
async function createEvent(){
  let payload={};
  try { payload = JSON.parse(eventPayload.value); } catch(e){ return out('eventsOut', {error:'Invalid payload JSON'}); }
  const r = await api('/api/v1/activity-events','POST',{id:randomId(),areaId:areaId.value,eventType:eventType.value,payloadJson:JSON.stringify(payload)});
  out('eventsOut', r);
}
async function listEvents(){
  const q = areaId.value ? ('?areaId=' + encodeURIComponent(areaId.value)) : '';
  const r = await api('/api/v1/activity-events'+q);
  out('eventsOut', r);
}
redraw();
</script>
</body>
</html>`))
}
