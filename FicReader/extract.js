// Runs inside a fanfiction.net page. Returns a JSON string once the expected
// chapter is on screen, or null while it isn't (login page, human check, loading).
((storyId, chapter) => {
  if (document.readyState === 'loading') return null;
  const path = location.pathname.split('/');
  if (path[1] !== 's' || path[2] !== String(storyId) || path[3] !== String(chapter)) return null;
  const source = document.querySelector('#storytext');
  const top = document.querySelector('#profile_top');
  if (!source || !top || !source.textContent.trim()) return null;

  const text = (selector) => (top.querySelector(selector)?.textContent ?? '').replace(/\s+/g, ' ').trim();
  const body = source.cloneNode(true);
  body.querySelectorAll('script,style,iframe,object,embed,form,ins,img,svg,link,meta').forEach((e) => e.remove());

  // Keep only simple formatting tags, and drop every attribute except alignment.
  const allowed = new Set(['P', 'BR', 'HR', 'STRONG', 'B', 'EM', 'I', 'U', 'S', 'SUB', 'SUP',
    'BLOCKQUOTE', 'UL', 'OL', 'LI', 'H1', 'H2', 'H3', 'H4', 'DIV', 'SPAN',
    'TABLE', 'TBODY', 'THEAD', 'TR', 'TD', 'TH']);
  for (const e of [...body.querySelectorAll('*')]) {
    if (!allowed.has(e.tagName)) { e.replaceWith(...e.childNodes); continue; }
    const align = e.style.textAlign || e.getAttribute('align');
    for (const a of [...e.attributes]) e.removeAttribute(a.name);
    if (['center', 'right'].includes(align)) e.style.textAlign = align;
  }

  const menu = document.querySelector('#chap_select');
  return JSON.stringify({
    title: text('b.xcontrast_txt'),
    author: text('a[href^="/u/"]'),
    summary: text('div.xcontrast_txt'),
    details: text('span.xgray'),
    chapters: menu ? [...menu.options].map((o) => o.textContent.replace(/^\s*\d+\.\s*/, '').trim()) : [],
    html: body.innerHTML,
  });
})
