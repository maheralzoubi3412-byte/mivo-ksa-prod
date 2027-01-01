import { VoteResults } from './vote.service';

function esc(s: string): string {
  return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

export function countLabel(n: number): string {
  if (n === 0) return 'ولا صوت';
  if (n === 1) return 'صوت واحد';
  if (n === 2) return 'صوتين';
  return n <= 10 ? `${n} أصوات` : `${n} صوت`;
}

const STYLE = `
  :root { color-scheme: light dark; --bg:#faf8f5; --card:#fff; --ink:#0b1320; --muted:#5f6b76; --accent:#006c35; --tint:#e2f0e8; --on:#fff; }
  * { box-sizing: border-box; }
  body { margin:0; padding:24px 16px 48px; background:var(--bg); color:var(--ink); font:16px/1.7 -apple-system, BlinkMacSystemFont, "Segoe UI", Tahoma, Arial, sans-serif; }
  main { max-width:480px; margin:0 auto; }
  h1 { font-size:24px; margin:0 0 4px; }
  p { margin:0 0 20px; color:var(--muted); }
  .option { background:var(--card); border-radius:16px; padding:16px; margin-bottom:12px; }
  .option.mine { outline:2px solid var(--accent); }
  .name { font-size:18px; font-weight:700; overflow-wrap:anywhere; }
  .meta { color:var(--muted); font-size:14px; overflow-wrap:anywhere; }
  .bar { height:8px; border-radius:8px; background:var(--tint); margin:12px 0 6px; overflow:hidden; }
  .bar i { display:block; height:100%; background:var(--accent); border-radius:8px; }
  .row { display:flex; align-items:center; justify-content:space-between; gap:12px; margin-top:12px; }
  button { font:inherit; font-weight:700; border:0; border-radius:12px; padding:10px 20px; background:var(--accent); color:var(--on); cursor:pointer; }
  .mine button { background:var(--tint); color:var(--accent); }
  a { color:var(--accent); }
  footer { text-align:center; color:var(--muted); font-size:14px; margin-top:24px; }
  @media (prefers-color-scheme: dark) { :root { --bg:#0b1320; --card:#151f2e; --ink:#eaf0f4; --muted:#98a5b1; --accent:#4cc38a; --tint:#1b2d2a; --on:#0b1320; } }
`;

function shell(title: string, body: string, refresh = false): string {
  return `<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
${refresh ? '<meta http-equiv="refresh" content="20">\n' : ''}<title>${title}</title>
<meta property="og:title" content="وين نروح؟">
<meta property="og:description" content="اختر المكان اللي يعجبك، والأكثر أصوات يفوز.">
<style>${STYLE}</style>
</head>
<body><main>
${body}
<footer>MIVO · التصويت ينمسح بعد 3 أيام</footer>
</main></body>
</html>
`;
}

/** Works without a script: every choice is a form, and once they have voted
 * the page refreshes itself to show the others' votes. */
export function voteHtml(code: string, r: VoteResults): string {
  const top = Math.max(...r.options.map((o) => o.votes));
  const leaders = r.options.filter((o) => o.votes === top);
  const lead = !r.total
    ? 'اختر المكان اللي يعجبك، والأكثر أصوات يفوز.'
    : leaders.length === 1
      ? `للحين متقدّم: ${esc(leaders[0].name)}`
      : 'للحين تعادل، صوتك يفرق!';
  const options = r.options
    .map((o, i) => {
      const mine = r.mine === i;
      const meta = [o.rating ? `★ ${o.rating.toFixed(1)}` : '', o.address ? esc(o.address) : ''].filter(Boolean).join(' · ');
      return `<div class="option${mine ? ' mine' : ''}">
<div class="name">${esc(o.name)}</div>
${meta ? `<div class="meta">${meta}</div>\n` : ''}<div class="bar"><i style="width:${r.total ? Math.round((o.votes / r.total) * 100) : 0}%"></i></div>
<div class="meta">${countLabel(o.votes)}</div>
<div class="row"><form method="post" action="/vote/${esc(code)}"><input type="hidden" name="option" value="${i}"><button>${mine ? 'هذا اختيارك ✓' : 'أبي هذا'}</button></form>
<a href="https://www.google.com/maps/search/?api=1&amp;query=${o.lat},${o.lng}" rel="noopener">على الخريطة</a></div>
</div>`;
    })
    .join('\n');
  return shell('وين نروح؟ — MIVO', `<h1>وين نروح؟</h1>\n<p>${lead}</p>\n${options}`, r.mine !== null);
}

export function voteGoneHtml(): string {
  return shell('التصويت خلص — MIVO', '<h1>هالتصويت خلص</h1>\n<p>الرابط قديم أو مش مزبوط. اطلب من صاحبك يبعت واحد جديد من التطبيق.</p>');
}
