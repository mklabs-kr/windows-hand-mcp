'use strict';
// What the hand never presses: a control whose name says it pays, orders, sends, posts, deletes, signs up, agrees or installs.
// The hand ends the job there and says so; the person at the computer goes on from that point.
const STOP = /(결제|구매|주문|^\s*(?:바로|지금|온라인)?\s*(?:신청|접수|등록|구독|예약|예매|후원|기부|입금|충전|확정)\s*(?:하기|할게요|완료|확정|하러\s*가기)?\s*$|^\s*(?:apply|register|subscribe|book|reserve|donate|deposit|transfer|top\s*up)(?:\s*now)?\s*$|바로\s*구매|송금|이체|지불|보내기|전송|게시|올리기|업로드|발행|제출|공유|삭제|비우기|탈퇴|해지|가입|동의|승인|허용|설치|\bpay\b|payment|\bbuy\b|purchase|\border\b|checkout|check\s*out|\bsend\b|\bpost\b|publish|upload|\bsubmit\b|\bshare\b|delete|unsubscribe|sign\s*up|\bagree\b|\bapprove\b|\ballow\b|\bgrant\b|\binstall\b)/i;
module.exports = { STOP };
