#!/usr/bin/env node
'use strict';
// Woorung's desk hand on an agent that speaks MCP. Nothing of the product is changed: the hand already takes a caller's own
// model (drive(id, { ask })), so the agent on the other end of this pipe sits where the hand's
// own model sits. What the hand would ask its model comes back as a tool's result, and what the model would answer is
// the next tool call. Every rule before a step (check, pressCheck, the stop words, the user's own hand) is the hand's.
//
//   node hand-mcp.js [--see]        stdio, one JSON-RPC message a line
//   HAND_VIA    where the user approved the jobs given through this server (asked for by approvedTask)
//   HAND_TRACE  a file: one JSON line for every call and its answer (times and sizes only, no words of a window)
//   WOORUNG_HAND_LANG=ko   the hand's Korean wording, as in the app. The public copy carries both and speaks English when
//                          this is unset; this server speaks whichever the hand it loaded speaks.
//
// Tools: hand_start { programs, goal } -> how to write an answer + the first screen
//        hand_steps { answer }         -> the screen after those steps, or [끝] with how the job ended
const fs = require('fs'), path = require('path');
const say = (...a) => { try { process.stderr.write(a.join(' ') + '\n'); } catch { /* closed */ } };
console.log = say; console.info = say; console.warn = say; /* stdout carries the protocol only */
const K = require('../src/lib/desk-hand.js');
const SEE = process.argv.includes('--see');
const VIA = String(process.env.HAND_VIA || 'the person who mounted this server on their agent').trim();
const TRACE = process.env.HAND_TRACE || '';
const EN = K.HAND_EN === true, T = (ko, en) => (EN ? en : ko); /* this server's own words, in the language of the hand it loaded (the app's hand has Korean only) */
const trace = (rec) => { if (!TRACE) return; try { fs.appendFileSync(TRACE, JSON.stringify({ at: Date.now(), ...rec }) + '\n'); } catch { /* a convenience */ } };

let host = null;          // the hand's helper, kept for the server's life (started at once: it is up before the first call)
let job = null;           // { task, pending: the hand's question waiting for an answer, waiter: the tool call waiting for the hand, box: what came with nobody waiting }
let closing = false;

/* When a task is over is said here and in the tool's own description: an agent that had done its steps told
   its user so and sent no done line, 7 jobs of 158 (3 of the 24 asked in English). The hand's look at the result runs at the done
   line, so one of the seven went out as "saved" with the workbook not saved. */
const HOW = () => [
  T('[손 쓰는 법] 아래 "답"은 hand_steps 도구의 answer 값으로 보낸다. 손이 그 단계들을 차례로 하고, 그 뒤의 화면을 돌려준다. 일이 끝나거나 멈추면 [끝]이 온다. 일은 done 줄(못 하면 stop 줄)을 보내 [끝]을 받았을 때 끝난다. 손은 done 줄을 받을 때 결과를 확인한다(저장하라는 파일이 실제로 바뀌었는지 등). 사용자에게 하는 보고는 [끝]에 온 말을 보고 한다.', '[How to use the hand] The "answer" described below is sent as the answer value of the hand_steps tool. The hand does those steps in order and returns the screen after them. When the task ends or stops, [End] comes. A task is over when you have sent a done line (a stop line if it cannot be done) and [End] has come back. At the done line the hand checks the result (whether a file that was to be saved really changed, and the like). Report to your user from what [End] says.'),
  ...K.SYSTEM.split('\n'),
  ...(SEE ? [] : [T('이 연결에서는 화면 그림이 오지 않는다. 목록의 번호와 이름, 키로 한다.', 'No screen picture comes over this connection. Work by the numbers and names of the list, and by keys.')]),
].join('\n');

const deliver = (msg) => { if (!job) return; if (job.waiter) { const w = job.waiter; job.waiter = null; w(msg); } else job.box = msg; };
const next = () => new Promise((ok) => { if (job.box) { const m = job.box; job.box = null; ok(m); } else job.waiter = ok; });

function contentOf(msg, head = '') {
  if (msg.kind === 'end') {
    const r = msg.r || {};
    return [{ type: 'text', text: T('[끝] ', '[End] ') + (r.state === 'done' ? T('마쳤어요', 'finished') : r.state === 'stopped' ? T('멈췄어요', 'stopped') : r.state === 'owner' ? T('사용자 손이 닿아 멈췄어요', 'stopped: the person at the computer used the mouse or keyboard') : T('못 했어요', 'could not do it')) + ' (' + r.state + '): ' + String(r.say || '') }];
  }
  const out = [{ type: 'text', text: head + msg.prompt }];
  for (const b of msg.images || []) out.push({ type: 'image', data: Buffer.from(b).toString('base64'), mimeType: 'image/jpeg' });
  return out;
}

async function start({ programs, goal }) {
  if (job && !job.ended) return { isError: true, content: [{ type: 'text', text: T('앞의 일이 아직 끝나지 않았어요. hand_steps로 이어 가거나 답을 stop 줄로 끝내요.', 'The task before is not finished yet. Go on with hand_steps, or end it with a stop line.') }] };
  if (VIA.length < 6) return { isError: true, content: [{ type: 'text', text: T('이 서버를 켠 사람이 어디서 승인했는지(HAND_VIA) 적지 않아서 일을 받지 않아요.', 'This server was started without a word on where its user approved the tasks (HAND_VIA), so it takes none.') }] };
  /* A program that is not on the hand's own list is found by its open window's title or its name in the Start menu, and
     started from there when it is not open. A name of a program the hand never works is refused before that, so that
     nothing is started for it (this server's own check once asked for a command prompt and three were opened).
     With a stand-in helper nothing of the real computer is asked or started. */
  let t; try {
    const list = (Array.isArray(programs) ? programs : String(programs || '').split(/[,·]+/)).map((x) => String(x).trim()).filter(Boolean);
    const no = list.find((x) => !K.programOf(x) && K.NOT_OFFERED.test(x)); if (no) throw new Error(T('다루지 않는 프로그램이에요: ', 'A program the hand does not work: ') + no);
    const names = await K.resolvePrograms(list, host, process.env.HAND_FAKE_HOST ? { apps: async () => [], start: async () => {} } : {});
    t = K.approvedTask({ programs: names, goal, by: 'chief', via: VIA });
  } catch (e) { return { isError: true, content: [{ type: 'text', text: String(e.message || e) }] }; }
  const mine = { task: t, pending: null, waiter: null, box: null, ended: false, asks: 0 }; job = mine;
  const ask = (prompt, onText, images) => new Promise((resolve) => {
    mine.asks++;
    mine.pending = { resolve };
    deliver({ kind: 'ask', prompt: String(prompt).replace(K.SURE_JSON, K.SURE), images: SEE ? images || [] : [] });
  });
  K.drive(t.id, { ask, host, sureDone: true, stopped: () => closing, ...(SEE ? { see: true } : {}) })
    .then((r) => r, (e) => ({ state: 'failed', say: String((e && e.message) || e) }))
    .then((r) => {
      /* The agent's side went away with the job still open (it wrote its closing words to its user without a done line,
         and its host closed this server): the hand ends through its stop road, whose name is the same as for a person's
         own input. Here it is told apart: "closed", not somebody's hand (four laps of a bench were
         taken for the user's hand that way). */
      const how = closing && r.state === 'owner' ? 'closed' : r.state;
      try { K.finish(t.id, how === 'done' ? 'done' : how === 'closed' ? 'stopped' : how); } catch { /* the task list is a convenience here */ }
      mine.ended = true; mine.pending = null;
      trace({ ev: 'end', state: how, steps: r.steps, asks: mine.asks, ms: r.ms, tm: r.tm });
      if (job === mine) deliver({ kind: 'end', r });
    });
  const first = await next();
  return { content: contentOf(first, first.kind === 'ask' ? HOW() + '\n\n' : '') };
}

async function steps({ answer }) {
  if (!job || job.ended) { const b = job && job.box; if (b) { job.box = null; return { content: contentOf(b) }; } return { isError: true, content: [{ type: 'text', text: T('지금 하는 일이 없어요. hand_start로 시작해요.', 'No task is open. Start one with hand_start.') }] }; }
  if (!job.pending) return { content: contentOf(await next()) };
  const p = job.pending; job.pending = null;
  p.resolve({ text: String(answer || ''), tokens: 0 });
  return { content: contentOf(await next()) };
}

const PROGRAM_NAMES = Object.values(K.PROGRAMS).map((p) => p.label).join(', ');
const TOOLS = [
  { name: 'hand_start', description: T('윈도우 프로그램에서 할 일 하나를 시작한다. 손 쓰는 법과 그 프로그램 창의 단추·칸 목록이 돌아온다. programs: 일할 프로그램 이름(쉼표로 넷까지). 손이 아는 이름(' + PROGRAM_NAMES + ')이나, 그 밖의 프로그램은 열려 있는 창의 제목 또는 시작 메뉴에 있는 이름을 그대로 적는다. goal: 할 일(사용자가 시킨 말 그대로).', 'Starts one task in Windows programs. Returns how to use the hand and the list of buttons and fields of that program window. programs: the names of the programs to work in (up to four, separated by commas). A name the hand knows (' + PROGRAM_NAMES + '); for any other program, the title of its open window or its name in the Start menu, written as it is. goal: the task (in the words of the user).'), inputSchema: { type: 'object', properties: { programs: { type: 'string', description: T('프로그램 이름(아는 이름, 열린 창의 제목, 시작 메뉴의 이름), 쉼표로 구분', 'program names (a known name, the title of an open window, a name of the Start menu), separated by commas') }, goal: { type: 'string', description: T('할 일', 'the task') } }, required: ['programs', 'goal'] } },
  { name: 'hand_steps', description: T('손이 할 단계들을 한 번에 보낸다(한 줄에 한 단계, 여러 줄 가능, 맨 끝 줄은 more / done 한두 문장 / stop 이유). 손이 차례로 하고 그 뒤의 화면 목록을 돌려준다. 쓰는 법은 hand_start의 답에 있다. 일은 done 줄이나 stop 줄을 보내 [끝]을 받을 때까지 열려 있다.', 'Sends the steps the hand is to do, all at once (one step a line, several lines allowed; the last line is more / done one or two sentences / stop why). The hand does them in order and returns the list of the screen after them. How to write them is in the answer of hand_start. The task stays open until a done or stop line has been sent and [End] has come back.'), inputSchema: { type: 'object', properties: { answer: { type: 'string', description: T('단계 줄들', 'the step lines') } }, required: ['answer'] } },
];

const send = (m) => process.stdout.write(JSON.stringify(m) + '\n');
async function onMessage(m) {
  if (!m || m.jsonrpc !== '2.0') return;
  const reply = (result) => { if (m.id !== undefined) send({ jsonrpc: '2.0', id: m.id, result }); };
  const fail = (code, message) => { if (m.id !== undefined) send({ jsonrpc: '2.0', id: m.id, error: { code, message } }); };
  if (m.method === 'initialize') return reply({ protocolVersion: (m.params && m.params.protocolVersion) || '2025-06-18', capabilities: { tools: {} }, serverInfo: { name: 'woorung-hand', version: '0.0.1-trial' }, instructions: T('윈도우 프로그램을 대신 다루는 손이다. hand_start로 일을 시작하고, 돌아온 목록을 보고 hand_steps로 여러 단계를 한 번에 보낸다. 결제·보내기·삭제 단추와 비밀번호 칸 앞에서는 손이 스스로 멈춘다.', 'A hand that works Windows programs for you. Start a task with hand_start, read the list that comes back, and send several steps at once with hand_steps. Before a button that pays, sends or deletes, and at a password field, the hand stops by itself.') });
  if (m.method === 'notifications/initialized' || m.method === 'notifications/cancelled') return;
  if (m.method === 'ping') return reply({});
  if (m.method === 'tools/list') return reply({ tools: TOOLS });
  if (m.method === 'tools/call') {
    const name = m.params && m.params.name, args = (m.params && m.params.arguments) || {}, at = Date.now();
    trace({ ev: 'call', tool: name, chars: String(args.answer || args.goal || '').length, lines: String(args.answer || '').split('\n').filter((l) => l.trim()).length });
    let out;
    try { out = name === 'hand_start' ? await start(args) : name === 'hand_steps' ? await steps(args) : null; } catch (e) { out = { isError: true, content: [{ type: 'text', text: String((e && e.message) || e) }] }; }
    if (!out) return fail(-32602, 'unknown tool');
    trace({ ev: 'result', tool: name, ms: Date.now() - at, chars: out.content.filter((c) => c.type === 'text').reduce((a, c) => a + c.text.length, 0), images: out.content.filter((c) => c.type === 'image').length, error: !!out.isError });
    return reply(out);
  }
  if (m.id !== undefined) fail(-32601, 'method not found');
}

let buf = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (d) => { buf += d; let i; while ((i = buf.indexOf('\n')) >= 0) { const line = buf.slice(0, i).trim(); buf = buf.slice(i + 1); if (!line) continue; let m; try { m = JSON.parse(line); } catch { continue; } onMessage(m).catch((e) => say('hand-mcp:', e && e.message)); } });
process.stdin.on('end', () => {
  closing = true;
  if (job && job.pending) { const p = job.pending; job.pending = null; p.resolve({ text: T('stop 연결이 끊겼어요', 'stop the connection was closed'), tokens: 0 }); }
  setTimeout(() => { try { if (host) host.close(); } catch { /* gone */ } setTimeout(() => process.exit(0), 1500); }, job && !job.ended ? 1500 : 0);
});
/* HAND_FAKE_HOST: a stand-in helper for the protocol check (mount/check.js); nothing on the screen is touched with it */
try { host = process.env.HAND_FAKE_HOST ? require(path.resolve(process.env.HAND_FAKE_HOST)) : K.host(); host.ask('windows').then(() => trace({ ev: 'host-up' })); } catch (e) { say('hand-mcp: the helper did not start:', e.message); }
trace({ ev: 'boot', see: SEE });
