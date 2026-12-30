// atomic: Woorung's state files written so a crash cannot leave them half-written, and read so a damaged one is kept
// aside instead of being silently replaced. It writes through a temp file, fsync and a rename, and sets a broken file aside before anything is rebuilt.
//
//   writeText(file, text)          temp file in the same folder, fsync, rename over the old one (on Windows a rename
//                                  onto a file another program holds open can fail for a moment: tried again briefly).
//                                  A crash leaves either the old file or the new one, never a torn one.
//   readJson(file, fallback)       absent -> fallback, as before. Present but unreadable (cut short, empty, garbage) ->
//                                  its bytes are copied to <file>.broken-<YYYYMMDD-HHMMSS> first, a notice says so, and
//                                  the fallback is returned (so the next save cannot destroy what was there unseen).
//                                  Only the newest three such copies of one file are kept. Present but not to be opened
//                                  (held by another program, after ten tries) -> the fallback, and the next writeText of
//                                  that file is refused, so an empty list is never saved over a full one.
//   appendCapped(file, text, max, keep)   a log line (keeper.jsonl, engine-retries.jsonl); past max lines the newest keep stay
//   readLines(file)                a JSONL ledger: lines that cannot be read are skipped (as the readers did) but copied
//                                  once into <file>.broken-lines.jsonl with a notice. The ledger itself is never
//                                  rewritten. A last line written in the last two seconds may still be in flight and
//                                  is only skipped.
//   appendLine(file, text)         one ledger line. If a killed writer left the last line without its end, the new line
//                                  starts on a fresh line, so a good record is never glued onto a torn one.
// Never used for the decision ledger (data/decisions.jsonl: hash-chained, the app only) or the key vault.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const ROOT = path.resolve(__dirname, '..', '..');
const nap = (ms) => { try { Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms); } catch { /* no wait */ } };
const stamp = () => { const d = new Date(), z = (n) => String(n).padStart(2, '0'); return d.getFullYear() + z(d.getMonth() + 1) + z(d.getDate()) + '-' + z(d.getHours()) + z(d.getMinutes()) + z(d.getSeconds()); };
// named in a notice relative to the workspace when it is in it (project/projects.json), else to the platform
const shown = (file) => { let w = ''; try { w = path.resolve(require('./paths.js').ws()); } catch { /* platform only */ } const abs = path.resolve(file); return path.relative(w && abs.startsWith(w + path.sep) ? w : ROOT, abs).split(path.sep).join('/'); };
const sha = (b) => crypto.createHash('sha1').update(b).digest('hex');
const isDecisions = (file) => /[\\/]data[\\/]decisions\.jsonl$/.test(String(file));
const KEEP_BROKEN = 3; // copies of a damaged file kept beside it, newest first

/* A file that is there but would not open (another program holds it: an antivirus look, a backup) is read as the fallback,
   an empty list. A caller that adds to that list and saves would wipe what the user had. So the file is remembered as unread, and
   the save that follows is refused instead; the next good read clears it. An absent file is not unread. */
const unread = new Map(), UNREAD_MS = 10 * 60 * 1000;
const keyOf = (f) => path.resolve(String(f));
const holdsWords = (f) => { try { return fs.statSync(f).size > 0; } catch (e) { return e.code !== 'ENOENT'; } };
function refuseUnread(file) {
  const k = keyOf(file), at = unread.get(k); if (!at) return;
  unread.delete(k);
  if (Date.now() - at < UNREAD_MS && holdsWords(file)) throw Object.assign(new Error('저장하지 않았습니다. 다른 프로그램이 ' + shown(file) + ' 파일을 잡고 있어 안의 내용을 읽지 못했습니다. 잠시 뒤에 다시 해 주세요.'), { code: 'EUNREAD' });
}

function writeText(file, text) {
  if (isDecisions(file)) throw new Error('결정 장부는 이 길로 쓰지 않습니다.');
  refuseUnread(file);
  const dir = path.dirname(file), base = path.basename(file);
  fs.mkdirSync(dir, { recursive: true });
  const tmp = path.join(dir, '.' + base + '.' + process.pid + '-' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6) + '.tmp');
  const fd = fs.openSync(tmp, 'w');
  const all = Buffer.from(String(text)); let shut = false;
  try { for (let n = 0; n < all.length;) n += fs.writeSync(fd, all, n); fs.fsyncSync(fd); } catch (e) { shut = true; fs.closeSync(fd); try { fs.unlinkSync(tmp); } catch { /* gone */ } throw e; /* a full disk: the file as it was stays, and no half copy takes what room is left */ } finally { if (!shut) fs.closeSync(fd); }
  for (let i = 0; ; i++) {
    try { fs.renameSync(tmp, file); break; } catch (e) {
      if (i >= 20 || !/^(EPERM|EBUSY|EACCES)$/.test(e.code)) { try { fs.unlinkSync(tmp); } catch { /* gone */ } throw e; }
      nap(20 * (i + 1));
    }
  }
  // temp files a killed writer left behind (older than ten minutes) go away on the next good write
  try { for (const n of fs.readdirSync(dir)) if (n.startsWith('.' + base + '.') && n.endsWith('.tmp')) { const p = path.join(dir, n); if (Date.now() - fs.statSync(p).mtimeMs > 600000) fs.unlinkSync(p); } } catch { /* tidy later */ }
}

/* The same safe write for what a timer writes again and again (a run's "still here"): the wait for the disk is done beside the
   app, not on its thread. While a big copy runs, that wait is 27 ms at the middle and up to half a second here, and once
   it held the app 7.7 s. still(): asked just before the new file takes the old one's place; false when something newer was written
   meanwhile, and then this one is dropped. A mark, never the only copy of anything. */
async function writeLater(file, text, still = () => true) {
  if (isDecisions(file)) throw new Error('결정 장부는 이 길로 쓰지 않습니다.');
  const fp = fs.promises, dir = path.dirname(file), tmp = path.join(dir, '.' + path.basename(file) + '.' + process.pid + '-' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6) + '.tmp');
  let h = null;
  try {
    h = await fp.open(tmp, 'w'); await h.writeFile(String(text)); await h.sync(); await h.close(); h = null;
    if (!still()) { await fp.unlink(tmp); return false; }
    fs.renameSync(tmp, file); return true;
  } catch { if (h) await h.close().catch(() => { /* closed */ }); await fp.unlink(tmp).catch(() => { /* gone */ }); return false; }
}

function appendLine(file, text) {
  if (isDecisions(file)) throw new Error('결정 장부는 이 길로 쓰지 않습니다.');
  fs.mkdirSync(path.dirname(file), { recursive: true });
  let lead = '';
  try {
    const fd = fs.openSync(file, 'r');
    try { const size = fs.fstatSync(fd).size; if (size) { const b = Buffer.alloc(1); fs.readSync(fd, b, 0, 1, size - 1); if (b[0] !== 10) lead = '\n'; } } finally { fs.closeSync(fd); }
  } catch { /* a new ledger */ }
  const t = String(text);
  fs.appendFileSync(file, lead + (t.endsWith('\n') ? t : t + '\n'));
}
// A log that would otherwise grow for good (the keeper's record, the engine's waits): one line added, and past max lines
// only the newest keep lines stay. Not for ledgers the user keeps (decisions, outgoing, asks): those are never cut.
/* lines counted at the last whole read of a capped log, in this process: the next appends add to the count by bytes instead
   of reading the whole file again (the app's freeze record, 510 KB, was read and split on every line it wrote,
   inside the freezes it was writing about; its lines are ~170 bytes, so the "max lines of eight bytes" look never passed) */
const capSeen = new Map();
function appendCapped(file, text, max = 2000, keep = 1000) {
  if (isDecisions(file) || /[\\/](outgoing|asks)\.jsonl$/.test(String(file))) throw new Error('이 장부는 줄이지 않습니다.');
  appendLine(file, text);
  try {
    const size = fs.statSync(file).size;
    if (size < max * 8) return; // cheap first look: fewer bytes than max lines of eight cannot be past max
    const k = capSeen.get(file);
    if (k && size >= k.size && k.lines > 0) { // grown since the count (by us or another process): lines guessed from the bytes added
      k.lines += Math.max(1, Math.round((size - k.size) / (k.size / k.lines))); k.size = size;
      if (k.lines <= max) return;
    }
    const lines = fs.readFileSync(file, 'utf8').split('\n').filter(Boolean);
    if (lines.length > max) { const out = lines.slice(-keep).join('\n') + '\n'; writeText(file, out); capSeen.set(file, { lines: keep, size: Buffer.byteLength(out) }); }
    else capSeen.set(file, { lines: lines.length, size });
  } catch { capSeen.delete(file); /* trimmed next time */ }
}

function notice(text) {
  try { require('./notices.js').add('failed', text, '/help.html'); } catch { /* a notice is a convenience */ }
}
// keep the damaged bytes beside the file, once per content
function setAside(file, raw) {
  const dir = path.dirname(file), base = path.basename(file), h = sha(raw);
  try { for (const n of fs.readdirSync(dir)) if (n.startsWith(base + '.broken-') && !n.endsWith('.broken-lines.jsonl')) { if (sha(fs.readFileSync(path.join(dir, n))) === h) return null; } } catch { /* the folder is there: we just read from it */ }
  const to = path.join(dir, base + '.broken-' + stamp());
  try { fs.writeFileSync(to, raw); } catch { return null; }
  // only the newest three copies of one file are kept, so a file that keeps breaking cannot fill the folder
  try { const old = fs.readdirSync(dir).filter((n) => n.startsWith(base + '.broken-') && /\.broken-\d{8}-\d{6}$/.test(n)).sort().reverse().slice(KEEP_BROKEN); for (const n of old) fs.unlinkSync(path.join(dir, n)); } catch { /* tidy next time */ }
  if (!/notices\.jsonl$/.test(base)) notice('저장 파일이 망가져 따로 두었습니다: ' + shown(file) + ' (그 파일은 기본값으로 다시 시작합니다. 망가진 내용은 ' + path.basename(to) + ')');
  return to;
}

// on Windows a file being replaced can refuse to open for a moment: tried again briefly, so a busy file is not taken for an absent one
function readRaw(file) {
  for (let i = 0; ; i++) {
    try { return fs.readFileSync(file); } catch (e) { if (i >= 10 || !/^(EPERM|EBUSY|EACCES)$/.test(e.code)) throw e; nap(10 * (i + 1)); }
  }
}

/* One writer at a time for a small file that more than one process reads, changes and writes back:
   the app took the first job off the waiting line while a job's own process put one in, and the one
   put in was gone. fn reads, changes and saves the file inside its turn. A turn lasts milliseconds; one that is ten seconds old
   was left by a process that died. After three seconds of waiting fn goes on without it (as it always did), or, with must, is refused. */
const inTurn = new Set();
function turn(file, fn, { must = false } = {}) {
  const lock = path.join(path.dirname(path.resolve(file)), '.' + path.basename(file) + '.turn'), me = process.pid + '-' + Math.random().toString(36).slice(2);
  if (inTurn.has(lock)) return fn(); // already in it (a function that calls another)
  let got = false; try { fs.mkdirSync(path.dirname(lock), { recursive: true }); } catch { /* said by the write below */ }
  for (const end = Date.now() + 3000; !got;) {
    try { fs.writeFileSync(lock, me, { flag: 'wx' }); got = true; break; } catch (e) { if (!/^(EEXIST|EPERM|EACCES|EBUSY)$/.test(e.code)) break; }
    try {
      if (Date.now() - fs.statSync(lock).mtimeMs > 10000) { const aside = lock + '.' + me; fs.renameSync(lock, aside); fs.unlinkSync(aside); continue; } // only one of those waiting can move it
    } catch { /* let go of meanwhile */ }
    if (Date.now() > end) break;
    nap(8);
  }
  if (!got && must) throw new Error('다른 곳에서 ' + shown(file) + ' 파일을 쓰고 있어 저장하지 않았습니다. 잠시 뒤에 다시 해 주세요.');
  inTurn.add(lock);
  try { return fn(); } finally { inTurn.delete(lock); if (got) { try { if (fs.readFileSync(lock, 'utf8') === me) fs.unlinkSync(lock); } catch { /* gone */ } } }
}

function readJson(file, fallback) {
  let raw;
  try { raw = readRaw(file); unread.delete(keyOf(file)); } catch (e) { if (/^(ENOENT|ENOTDIR)$/.test(String(e && e.code))) unread.delete(keyOf(file)); else unread.set(keyOf(file), Date.now()); return fallback; }
  try {
    const text = raw.toString('utf8').replace(/^﻿/, '');
    if (!text.trim()) throw new Error('empty');
    return JSON.parse(text);
  } catch {
    setAside(file, raw);
    return fallback;
  }
}

const seenBad = new Map(); // file -> Set of line hashes already copied aside (this process)
function readLines(file) {
  let raw;
  try { raw = fs.readFileSync(file, 'utf8'); } catch { return []; }
  const lines = raw.split('\n'), out = [], bad = [];
  let fresh = false; try { fresh = Date.now() - fs.statSync(file).mtimeMs < 2000; } catch { /* gone meanwhile */ }
  lines.forEach((l, i) => {
    const t = l.trim(); if (!t) return;
    try { out.push(JSON.parse(t)); } catch { if (!(fresh && i >= lines.length - 2)) bad.push(t); }
  });
  if (bad.length && !isDecisions(file)) {
    const side = file + '.broken-lines.jsonl';
    let known = seenBad.get(file);
    if (!known) { known = new Set(); try { for (const s of fs.readFileSync(side, 'utf8').split('\n')) { if (!s) continue; try { known.add(sha(JSON.parse(s).line)); } catch { /* skip */ } } } catch { /* none yet */ } seenBad.set(file, known); }
    const add = bad.filter((t) => !known.has(sha(t)));
    if (add.length) {
      try { fs.appendFileSync(side, add.map((t) => JSON.stringify({ at: new Date().toISOString(), line: t })).join('\n') + '\n'); for (const t of add) known.add(sha(t)); } catch { /* keep reading */ }
      if (!/notices\.jsonl$/.test(file)) notice('장부에 읽을 수 없는 줄 ' + add.length + '개를 건너뛰고 따로 두었습니다: ' + shown(file));
    }
  }
  return out;
}

const couldNotRead = (file) => unread.has(keyOf(file)); // another program held it: what was read is the fallback, and a save would be refused
module.exports = { writeLater, turn, couldNotRead, writeText, readJson, readLines, appendLine, appendCapped, setAside, KEEP_BROKEN };
