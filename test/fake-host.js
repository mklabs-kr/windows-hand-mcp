'use strict';
// A stand-in for the hand's helper: one Notepad window with a text field and a button.
// For mount/check.js only: nothing on the screen is read or touched.
const sent = [];
let text = '';
module.exports = {
  sent,
  ask: async (op, args = {}) => {
    sent.push({ op, ...args });
    if (op === 'arm') return { ok: true };
    if (op === 'input') return { owner: false };
    if (op === 'front') return { hwnd: 11, proc: 'Notepad' };
    if (op === 'windows') return { windows: [{ hwnd: 7, proc: 'Explorer', title: '', cls: 'Shell_TrayWnd', shown: true }, { hwnd: 11, proc: 'Notepad', title: '제목 없음 - 메모장', cls: 'Notepad', shown: true }] };
    if (op === 'read') return { title: '제목 없음 - 메모장', dialog: '', controls: [{ ref: 'd1', kind: 'field', name: '본문', value: text, on: true }, { ref: 'd3', kind: 'button', name: '새 탭', on: true }, { ref: 'd4', kind: 'button', name: '삭제', on: true }] };
    if (op === 'act' && args.how === 'type') { text = String(args.text || ''); return { done: true, landed: true, now: { value: text } }; }
    if (op === 'text') { text += String(args.text || ''); return { done: true, landed: true }; }
    return { done: true, landed: true };
  },
  close() {},
};
