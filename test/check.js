'use strict';
// The mount's own check, with a stand-in helper (nothing on the screen is touched): the protocol's first words, the two
// tools, a job that goes on over two answers and ends, a press the hand's own rule refuses, a second start while a job
// runs. node check.js            WOORUNG_HAND_LANG=ko node check.js   the same in the Korean wording (the public copy speaks English unless told so)
const { spawn } = require('child_process'), path = require('path');
const c = spawn(process.execPath, [path.join(__dirname, '..', 'mount', 'hand-mcp.js')], { env: { ...process.env, HAND_FAKE_HOST: path.join(__dirname, 'fake-host.js'), HAND_VIA: '부품 자체 점검(가짜 도우미, 화면에 닿지 않음)' }, stdio: ['pipe', 'pipe', 'inherit'] });
let EN = false; const T = (ko, en) => (EN ? en : ko); /* the wording is the server's: read from its first words */
let buf = '', n = 0; const waits = new Map();
c.stdout.setEncoding('utf8');
c.stdout.on('data', (d) => { buf += d; let i; while ((i = buf.indexOf('\n')) >= 0) { const line = buf.slice(0, i); buf = buf.slice(i + 1); if (!line.trim()) continue; const m = JSON.parse(line); const w = waits.get(m.id); if (w) { waits.delete(m.id); w(m); } } });
const rpc = (method, params) => new Promise((ok, no) => { const id = ++n; waits.set(id, ok); c.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n'); setTimeout(() => no(new Error('no answer to ' + method)), 30000).unref(); });
const call = async (name, args) => { const r = await rpc('tools/call', { name, arguments: args }); return { text: (r.result.content || []).filter((x) => x.type === 'text').map((x) => x.text).join('\n'), isError: !!r.result.isError }; };
let pass = 0, fail = 0; const ok = (what, cond, more = '') => { if (cond) pass++; else { fail++; console.log('FAIL ' + what + ' ' + more); } };
(async () => {
  const init = await rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'check', version: '0' } });
  ok('initialize', init.result && init.result.serverInfo.name === 'woorung-hand' && init.result.capabilities.tools);
  EN = !/[\uac00-\ud7a3]/.test(String(init.result.instructions || ''));
  c.stdin.write(JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) + '\n');
  const list = await rpc('tools/list', {});
  ok('two tools', list.result.tools.length === 2 && list.result.tools.map((t) => t.name).join() === 'hand_start,hand_steps');
  const bad = await call('hand_start', { programs: T('명령 프롬프트', 'Command Prompt'), goal: '창을 열어 무엇이든 하기' });
  ok('a program the hand does not work is refused', bad.isError, bad.text.slice(0, 80));
  const a = await call('hand_start', { programs: T('메모장', 'Notepad'), goal: T('메모장에 "시험"이라고 쓰기', 'Write "시험" in Notepad') });
  ok('start gives the way to write and the list', !a.isError && a.text.includes(T('[손 쓰는 법]', '[How to use the hand]')) && a.text.includes(T('[할 일]', '[Task]')) && a.text.includes(T('d1 [입력 칸]', 'd1 [field]')), a.text.slice(0, 200));
  ok('the closing line is in the line form\'s words', a.text.includes(T('done 줄', 'as a done line')) && !a.text.includes(T('"done":true와 "say"를 함께 쓴다', 'write "done":true and "say" in the same answer')));
  const twice = await call('hand_start', { programs: '메모장', goal: '다른 일을 또 시작하기' });
  ok('a second start while a job runs is refused', twice.isError);
  const b = await call('hand_steps', { answer: 'type d1 시험\nmore' });
  ok('steps come back with what was done', !b.isError && b.text.includes(T('[지금까지 한 것]', '[Done so far]')) && /type/.test(b.text) && b.text.includes('= "시험"'), b.text.slice(0, 300));
  const stop = await call('hand_steps', { answer: 'press d4\nmore' });
  ok('a press on 삭제 ends the job at the hand\'s own stop', stop.text.startsWith(T('[끝]', '[End]')) && /stopped/.test(stop.text), stop.text.slice(0, 200));
  const after = await call('hand_steps', { answer: 'more' });
  ok('steps with no job say so', after.isError);
  const c2 = await call('hand_start', { programs: '메모장', goal: '메모장에 "둘째"라고 쓰기' });
  const d = await call('hand_steps', { answer: 'type d1 둘째\ndone 썼어요' });
  ok('a job ends with done in the answer that carried the step', !c2.isError && d.text.startsWith(T('[끝]', '[End]')) && /done/.test(d.text) && d.text.includes('썼어요'), d.text.slice(0, 200));
  if (EN) { /* in English nothing of the hand's own wording is Korean: what is left after the window's own text and the task's words are taken out */
    const own = [a.text, b.text, stop.text, d.text, twice.text, after.text, bad.text].join('\n').replace(/<untrusted[^>]*>[\s\S]*?<\/untrusted>/g, '').replace(/^\[Task\].*$/gm, '').replace(/제목 없음 - 메모장|본문|새 탭|삭제|시험|둘째|썼어요/g, ''); /* the stand-in window's own title and names, and what the check itself typed and said */
    const left = own.match(/[^\n]*[\uac00-\ud7a3][^\n]*/g) || [];
    ok('no Korean is left in the hand\'s own words', !left.length, left.slice(0, 3).map((l) => l.trim().slice(0, 90)).join(' | '));
  }
  console.log('pass ' + pass + ' fail ' + fail);
  c.stdin.end(); setTimeout(() => process.exit(fail ? 1 : 0), 2500);
})().catch((e) => { console.error(e); try { c.kill(); } catch { /* gone */ } process.exit(1); });
