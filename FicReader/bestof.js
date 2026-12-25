// Runs inside a fanfiction.net story list, such as the Harry Potter page with filters set.
// Returns a JSON string with the stories in the page's order, or null while there are none
// to read, for instance during a human check.
(() => {
  const clean = (t) => (t || '').replace(/\s+/g, ' ').trim();
  if (document.readyState === 'loading') return null;
  const stories = [];
  for (const row of document.querySelectorAll('.z-list')) {
    const link = row.querySelector('a.stitle');
    const match = link?.pathname.match(/^\/s\/(\d+)(?:\/\d+)?(?:\/([^/]+))?/);
    if (!match) continue;
    const body = row.querySelector('.z-indent');
    const info = body?.querySelector('.z-padtop2');
    const details = clean(info?.textContent);
    const summary = clean([...(body?.childNodes ?? [])]
      .filter((node) => node !== info).map((node) => node.textContent).join(' '));
    stories.push({
      id: Number(match[1]), slug: match[2] || '', title: clean(link.textContent),
      author: clean(row.querySelector('a[href^="/u/"]')?.textContent), summary, details,
    });
  }
  return stories.length ? JSON.stringify(stories) : null;
})()
