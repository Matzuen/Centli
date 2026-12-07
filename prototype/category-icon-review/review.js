(() => {
  const { groups, icons } = JSON.parse(document.getElementById('manifest').textContent);
  const byId = (id) => document.getElementById(id);
  const root = byId('review');
  const grid = byId('icon-grid');
  const search = byId('query');
  const escape = (text) => String(text).replace(/[&<>"']/g, (char) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[char]);
  const headings = { out: '支出', in: '收入', move: '转账', shelf: '主题库' };
  let group = groups[0];
  let selected = icons[group.keys[0]];
  let onlySaved = false;
  const saved = new Set();
  try {
    for (const key of JSON.parse(localStorage.getItem('centli-icon-review-v1') || '[]')) {
      if (Object.hasOwn(icons, key)) saved.add(key);
    }
  } catch (_) { /* Preview still works if browser storage is disabled. */ }

  const glyph = (icon, size = 32) =>
    `<span class="glyph tone-${icon.color}"><svg width="${size}" height="${size}" aria-hidden="true"><use href="#glyph-${icon.id}"></use></svg></span>`;

  for (const [section, title] of Object.entries(headings)) {
    const optgroup = document.createElement('optgroup');
    optgroup.label = title;
    for (const candidate of groups.filter((entry) => entry.section === section)) {
      optgroup.append(new Option(`${candidate.name} · ${candidate.keys.length}`, candidate.id));
    }
    byId('mobile-group').append(optgroup);
  }

  function drawInspector() {
    byId('selected-icon').innerHTML = glyph(selected, 72);
    byId('selected-title').textContent = selected.label;
    byId('selected-key').textContent = selected.id;
    byId('bookmark').textContent = saved.has(selected.id) ? '取消标记' : '标记候选';
    byId('bookmark').setAttribute('aria-pressed', String(saved.has(selected.id)));
    byId('specimens').innerHTML = [16, 24, 32].map((size) =>
      `<div>${glyph(selected, size)}<span>${size}</span></div>`
    ).join('');
    const section = groups.find((item) => item.id === selected.group).section;
    const amount = section === 'in' ? '+¥128.00' : section === 'move' ? '¥128.00' : '−¥28.00';
    byId('transaction').innerHTML = `${glyph(selected, 21)}<div>${escape(selected.label)}<small>演示账单</small></div><b>${amount}</b>`;
  }

  function draw() {
    const term = search.value.trim().toLowerCase();
    const findInAll = term.length > 0;
    const pool = (onlySaved ? [...saved] : findInAll ? Object.keys(icons) : group.keys).map((key) => icons[key]);
    const visible = pool.filter((icon) => `${icon.label} ${icon.id}`.toLowerCase().includes(term));
    if (!visible.some((icon) => icon.id === selected.id) && visible.length) {
      selected = visible[0];
    }
    byId('group-title').textContent = onlySaved ? '已标记' : findInAll ? '搜索结果' : group.name;
    byId('group-caption').textContent = onlySaved ? '收藏在当前浏览器，可以继续挑选' : findInAll ? '在整套新图标中查找' : group.caption;
    const n = groups.indexOf(group) + 1;
    byId('kicker').textContent = onlySaved || findInAll ? '快速查阅' : `${headings[group.section]} / ${String(n).padStart(2, '0')}`;
    byId('results').textContent = `${visible.length} 个候选`;
    byId('saved-count').textContent = saved.size;
    byId('saved').setAttribute('aria-pressed', String(onlySaved));
    byId('mobile-group').value = group.id;
    for (const button of root.querySelectorAll('.group')) {
      button.setAttribute('aria-pressed', String(!findInAll && !onlySaved && button.dataset.group === group.id));
    }
    grid.innerHTML = visible.map((icon) =>
      `<button class="tile" type="button" data-icon="${icon.id}" ${saved.has(icon.id) ? 'data-pinned' : ''} aria-pressed="${icon.id === selected.id}">${glyph(icon)}<span>${escape(icon.label)}</span></button>`
    ).join('');
    byId('empty').hidden = visible.length > 0;
    byId('empty').textContent = onlySaved && !term ? '还没有标记。点开图标后选「标记候选」。' : '没有找到，试试更短的关键词。';
    drawInspector();
  }

  function setGroup(id) {
    group = groups.find((candidate) => candidate.id === id) || groups[0];
    onlySaved = false;
    search.value = '';
    selected = icons[group.keys[0]];
    draw();
  }

  root.addEventListener('click', (event) => {
    const groupButton = event.target.closest('button[data-group]');
    if (groupButton) {
      setGroup(groupButton.dataset.group);
      if (groupButton.classList.contains('hero-icon')) byId('collection').scrollIntoView({ block: 'start' });
      return;
    }
    const tile = event.target.closest('button[data-icon]');
    if (tile) {
      selected = icons[tile.dataset.icon];
      grid.querySelector('[aria-pressed="true"]')?.setAttribute('aria-pressed', 'false');
      tile.setAttribute('aria-pressed', 'true');
      drawInspector();
      if (window.matchMedia('(max-width: 580px)').matches) {
        byId('selected-icon').scrollIntoView({ block: 'center' });
      }
    }
  });
  byId('mobile-group').addEventListener('change', (event) => setGroup(event.target.value));
  search.addEventListener('input', draw);
  byId('size').addEventListener('change', (event) => root.style.setProperty('--size', `${event.target.value}px`));
  byId('theme').addEventListener('click', (event) => {
    const dark = root.dataset.theme !== 'dark';
    root.dataset.theme = dark ? 'dark' : 'light';
    event.target.setAttribute('aria-pressed', String(dark));
    event.target.textContent = dark ? '浅色' : '深色';
  });
  byId('saved').addEventListener('click', () => { onlySaved = !onlySaved; draw(); });
  byId('bookmark').addEventListener('click', () => {
    if (saved.has(selected.id)) saved.delete(selected.id);
    else saved.add(selected.id);
    try { localStorage.setItem('centli-icon-review-v1', JSON.stringify([...saved])); }
    catch (_) { /* Session-only selections. */ }
    draw();
  });
  byId('export').addEventListener('click', () => {
    const styles = getComputedStyle(byId('selected-icon').querySelector('.glyph'));
    const artwork = byId(`glyph-${selected.id}`).innerHTML.replace(/var\(--(ink|accent|wash),[^)]+\)/g,
      (_, name) => styles.getPropertyValue(`--${name}`).trim());
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32"><title>${escape(selected.label)}</title>${artwork}</svg>`;
    const url = URL.createObjectURL(new Blob([svg], { type: 'image/svg+xml' }));
    const link = document.createElement('a');
    link.href = url;
    link.download = `${selected.id}.svg`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  });
  draw();
})();
