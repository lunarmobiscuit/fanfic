// Runs inside fanfiction.net's favorites page. Returns a JSON string describing
// the stories on this page and the address of the next page, if there is one.
(() => {
  const clean = (t) => (t || '').replace(/\s+/g, ' ').trim();
  if (document.readyState !== 'complete') return JSON.stringify({ ready: false });
  const signedOut = /login/i.test(location.pathname) || document.querySelector('input[type=password]') ||
    /must be logged in|login required/i.test(document.body?.innerText ?? '');
  if (signedOut) {
    return JSON.stringify({ ready: false, signedOut: true });
  }
  if (!/favorites/i.test(location.pathname)) return JSON.stringify({ ready: false });

  const stories = new Map();
  for (const link of document.querySelectorAll('a[href*="/s/"]')) {
    const url = new URL(link.href, location.href);
    if (!/fanfiction\.net$/i.test(url.hostname)) continue;
    const match = url.pathname.match(/^\/s\/(\d+)(?:\/\d+)?(?:\/([^/]+))?/);
    const title = clean(link.textContent);
    // Skip chapter-number and arrow links; the title link comes first.
    if (!match || title.length < 2 || /^[\d»«<>\s]+$/.test(title)) continue;
    const id = Number(match[1]);
    if (stories.has(id)) continue;

    const row = link.closest('tr, .z-list, li') || link.parentElement;
    const author = clean(row.querySelector('a[href*="/u/"]')?.textContent);
    let summary = '';
    let details = '';
    const body = row.querySelector('.z-indent');
    if (body) {
      const info = body.querySelector('.z-padtop2, .xgray');
      details = clean(info?.textContent);
      summary = clean(body.textContent.replace(info?.textContent ?? '', ''));
    } else {
      details = [...row.querySelectorAll('td')].map((cell) => clean(cell.textContent))
        .filter((text) => text && text !== title && text !== author && !text.includes(title))
        .join(' - ');
    }
    stories.set(id, { id, slug: match[2] || '', title, author, summary, details });
  }

  // The page links at the bottom: follow "Next", and note the highest page number.
  let next = null;
  let pages = 1;
  const numbered = {};
  for (const link of document.querySelectorAll('a[href]')) {
    const text = clean(link.textContent);
    const url = new URL(link.href, location.href);
    if (url.pathname !== location.pathname) continue;
    if (!next && /^next\b/i.test(text)) next = url.href;
    if (/^\d+$/.test(text)) {
      pages = Math.max(pages, Number(text));
      numbered[text] = url.href;
    }
  }
  return JSON.stringify({ ready: true, stories: [...stories.values()], next, pages, numbered });
})()
