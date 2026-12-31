import fs from 'fs';
export function parse(t) {
  let i = 0;
  const ws = () => {
    for (;;) {
      while (i < t.length && /[\s,;\uFEFF]/.test(t[i])) i++;
      if (t.startsWith('/*', i)) { i = t.indexOf('*/', i) + 2; continue; }
      if (t.startsWith('//', i)) { while (i < t.length && t[i] !== '\n') i++; continue; }
      return;
    }
  };
  const str = () => {
    if (t.startsWith('"""', i)) { const e = t.indexOf('"""', i + 3); const s = t.slice(i + 3, e); i = e + 3; return s; }
    if (t.startsWith('[=[', i)) { const e = t.indexOf(']=]', i + 3); const s = t.slice(i + 3, e); i = e + 3; return s; }
    if (t[i] === '"') { let s = ''; i++; while (t[i] !== '"') { if (t[i] === '\\') { s += t[i++]; } s += t[i++]; } i++; return s; }
    const b = i; while (i < t.length && !/[\s,;={}\[\]:]/.test(t[i])) i++;
    if (b === i) throw new Error('bad token at ' + i + ' ' + t.slice(i, i + 40));
    return t.slice(b, i);
  };
  const obj = (end) => {
    const o = {};
    for (;;) { ws(); if (i >= t.length || t[i] === end) { i++; return o; } const k = str(); ws(); if (t[i] === '=' || t[i] === ':') i++; ws(); o[k] = val(); }
  };
  const val = () => {
    ws();
    if (t[i] === '{') { i++; return obj('}'); }
    if (t[i] === '[' && !t.startsWith('[=[', i)) { i++; const a = []; for (;;) { ws(); if (t[i] === ']') { i++; return a; } a.push(val()); } }
    const q = t[i] === '"' || t[i] === '['; const s = str();
    if (!q) { if (s === 'true') return true; if (s === 'false') return false; if (s !== '' && !isNaN(+s)) return +s; }
    return s;
  };
  ws(); if (t[i] === '{') { i++; return obj('}'); } return obj('\0');
}
export const load = (f) => parse(fs.readFileSync(f, 'utf8'));
export const idx = (a) => Object.fromEntries(a.map((e) => [e.Name, e]));
export const ZC = process.env.ZAGREUS_ARMS_ASSET_ROOT + '/build/content/Game/';
export const H2 = process.env.HADES2_SHIP + '/../Content/Game/';
export function resolve(ix, name, seen = new Set()) {
  if (seen.has(name) || !ix[name]) return {};
  seen.add(name);
  const e = ix[name]; let p = e.InheritFrom; if (Array.isArray(p)) p = p[0];
  const b = p ? resolve(ix, p, seen) : {};
  const r = { ...b, ...e };
  if (b.Thing && e.Thing) r.Thing = { ...b.Thing, ...e.Thing };
  return r;
}
