/* The journal layout uses the same Centli data model and editors as the first prototype. */
window.CentliJournal = function (api) {
  const { $, esc, isoDay, dayHeader, timeLabel, monthRange, amountText, groupByDay } = api;
  const iconPaths = {
    book: '<path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2Z"/><path d="M8 7h8m-8 4h5"/>',
    chart: '<path d="M3 3v18h18M8 16v-3m5 3V9m5 7V5"/>',
    wallet: '<path d="M20 8V5H5a2 2 0 0 0 0 4h15a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H5a2 2 0 0 1-2-2V7m18 6h-5a1.5 1.5 0 0 0 0 3h5"/>',
    settings: '<circle cx="12" cy="12" r="3"/><path d="M12 2v3m0 14v3M2 12h3m14 0h3M5 5l2 2m10 10 2 2M5 19l2-2M17 7l2-2"/><circle cx="12" cy="12" r="7"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    left: '<path d="m15 18-6-6 6-6"/>',
    right: '<path d="m9 18 6-6-6-6"/>',
    eye: '<path d="M2 12s3.6-6 10-6 10 6 10 6-3.6 6-10 6-10-6-10-6Z"/><circle cx="12" cy="12" r="2.5"/>',
    hidden: '<path d="m3 3 18 18M10.6 6.1 12 6c6.4 0 10 6 10 6a16 16 0 0 1-3.1 3.4M6.1 7.7A16 16 0 0 0 2 12s3.6 6 10 6a11 11 0 0 0 4.1-.8"/>',
    search: '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>',
    calendar: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M16 3v4M8 3v4M3 10h18m-13 5h2m4 0h2"/>',
    inbox: '<path d="M4 4h16l2 9v6a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1v-6l2-9Zm-2 9h6l2 3h4l2-3h6"/>',
    down: '<path d="M17 7 7 17M7 7v10h10"/>',
    up: '<path d="M7 17 17 7M7 7h10v10"/>',
    check: '<path d="m5 12 4 4L19 6"/>',
    close: '<path d="m6 6 12 12M18 6 6 18"/>',
  };
  const icon = (name, size = 20) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${iconPaths[name]}</svg>`;
  const tabs = [
    ["home", "book", "账簿"], ["stats", "chart", "统计"],
    ["assets", "wallet", "资产"], ["me", "settings", "设置"],
  ];
  const categoryAssets = {
    restaurant: "food/restaurant", directions_car: "transport/directions_car",
    shopping_bag: "life/shopping_bag", home: "home/home", sports_esports: "life/sports_esports",
    local_hospital: "life/local_hospital", menu_book: "life/menu_book", payments: "money/payments",
    red_packet: "money/red_packet", trending_up: "money/trending_up", transfer: "money/transfer",
    more_horiz: "other/more_horiz",
  };
  let selectedDay = null;
  let filter = "all";

  function tool(action, glyph, label, extra = "") {
    return `<button class="j-icon" data-action="${action}" aria-label="${label}" title="${label}" ${extra}>${icon(glyph)}</button>`;
  }

  function monthControls(date) {
    return `<div class="j-month" aria-label="切换月份">
      ${tool("month-prev", "left", "上个月")}
      <button class="j-month__date" data-action="journal-current" title="回到本月">${icon("calendar", 16)} ${date.getFullYear()} 年 ${date.getMonth() + 1} 月</button>
      ${tool("month-next", "right", "下个月")}
    </div>`;
  }

  function renderChrome(state) {
    $("#topbar").innerHTML = `
      <a class="j-brand" href="./journal.html"><img src="../logo/logo.png" width="36" height="36" alt=""><strong>Centli <span>厘记</span></strong></a>
      <div class="j-tools">
        ${tool("open-search", "search", "搜索流水")}
        ${tool("toggle-hide", state.hideAmounts ? "hidden" : "eye", state.hideAmounts ? "显示金额" : "隐藏金额")}
        <button class="j-add j-add--desktop" data-action="quick-add" data-type="out">${icon("plus", 19)} 记一笔</button>
      </div>`;
    $("#tabbar").innerHTML = `
      <div class="j-navtitle">个人空间</div>
      ${tabs.map(([id, glyph, label], i) => `${i === 2 ? `<button class="j-add j-add--mobile" id="tab-add" data-action="quick-add" data-type="out" aria-label="记一笔">${icon("plus", 24)}<span>记一笔</span></button>` : ""}
        <button class="j-navitem" data-action="tab" data-tab="${id}" ${state.currentTab === id ? 'aria-current="page"' : ""}>${icon(glyph)}<span>${label}</span></button>`).join("")}
      <div class="j-navfoot"><span class="j-ledger-icon">${icon("book", 18)}</span><div><strong>${esc(state.bundle.ledger.name)}账本</strong><small>${esc(state.bundle.ledger.baseCurrency)} · 本地账本</small></div></div>`;
  }

  function renderHome(state) {
    const { viewMonth, bundle, hideAmounts } = state;
    const [start, end] = monthRange(viewMonth);
    const rows = api.activeTxns().filter((t) => t.happenAt >= start && t.happenAt <= end);
    const { income, expense } = api.sumByType(rows.filter((t) => t.includeInStat === 1));
    const filtered = rows.filter((t) => (filter === "all" || t.type === filter) && (!selectedDay || isoDay(t.happenAt) === selectedDay));
    const pending = api.pendingList();
    const base = bundle.ledger.baseCurrency;
    const budget = api.budgetTotal(viewMonth);
    const spend = api.sumByType(rows.filter((t) => t.includeInBudget === 1)).expense;
    const pct = budget ? Math.round(spend / budget * 100) : 0;
    const remaining = budget - spend;

    return `
      <div class="j-heading"><div><div class="j-eyebrow">${esc(bundle.ledger.name)}账本</div><h1>生活账簿</h1></div>${monthControls(viewMonth)}</div>
      <div class="j-overview" aria-label="月度收支">
        <div class="j-metric j-metric--balance"><span>月度结余</span><strong>${amountText(base, income - expense)}</strong></div>
        <div class="j-metric"><span><i class="j-metric-icon j-metric-icon--in">${icon("up", 14)}</i> 月收入</span><strong>${amountText(base, income)}</strong></div>
        <div class="j-metric"><span><i class="j-metric-icon j-metric-icon--out">${icon("down", 14)}</i> 月支出</span><strong>${amountText(base, expense)}</strong></div>
      </div>
      <button class="j-budget-compact" data-action="open-budget"><img src="../assets/icons/money/piggy_bank.svg" width="18" height="18" alt=""><span>${budget ? (remaining < 0 ? "已超预算" : "预算剩余") : "月度预算"}</span><strong>${budget ? amountText(base, Math.abs(remaining)) : "设置"}</strong>${icon("right", 15)}</button>
      <div class="j-columns">
        <div class="j-feed">
          <button class="j-inbox" data-action="journal-inbox">
            <span class="j-inbox-icon">${icon(pending.length ? "inbox" : "check", 21)}</span>
            <span><strong>待确认</strong><small>${pending.length ? '支付通知 · ' + pending.length + ' 笔待处理' : '已全部处理'}</small></span>
            ${pending.length ? `<span class="j-count">${pending.length}</span>` : ""}${icon("right", 18)}
          </button>
          <div class="j-feed-head"><h2>账单明细 <small>${filtered.length} 笔</small></h2>
            ${selectedDay ? `<button class="j-day-reset" data-action="journal-clear-day">${esc(dayHeader(new Date(selectedDay + "T12:00:00").getTime()))} ${icon("close", 15)}</button>` : ""}
          </div>
          <div class="j-filters" aria-label="流水类型">${[["all", "全部"], ["out", "支出"], ["in", "收入"], ["transfer", "转账"]].map(([type, label]) =>
            `<button data-action="journal-filter" data-type="${type}" aria-pressed="${filter === type}">${label}</button>`).join("")}
            <button class="j-calendar-toggle" data-action="journal-calendar">${icon("calendar", 16)} 日历</button>
          </div>
          ${filtered.length ? groupByDay(filtered).map((g) => dayRows(g, base)).join("") : `<div class="j-empty">${icon("book", 30)}<p>${filter !== "all" ? "没有符合条件的账单" : selectedDay ? "这一天还没有账单" : "这个月还没有账单"}</p><button class="j-add" data-action="quick-add" data-type="${filter === "all" ? "out" : filter}">${icon("plus", 17)} 记一笔</button></div>`}
        </div>
        <aside class="j-rail">
          ${calendar(viewMonth, rows)}
          <section class="j-budget">
            <div class="j-budget-title"><h2>本月预算</h2>${tool("open-budget", "settings", "调整预算")}</div>
            <img class="j-budget-art" src="../assets/icons/money/piggy_bank.svg" width="64" height="64" alt="">
            <span class="j-budget-label">${budget ? (remaining < 0 ? "已超预算" : "剩余可用") : "尚未设置"}</span>
            <strong>${budget ? amountText(base, Math.abs(remaining)) : "—"}</strong>
            ${budget && !hideAmounts ? `<div class="j-meter" role="progressbar" aria-label="预算用量" aria-valuenow="${Math.min(100, pct)}"><i style="width:${Math.min(100, pct)}%"></i></div><small>已用 ${pct}% <span>总预算 ${amountText(base, budget)}</span></small>` : ""}
          </section>
        </aside>
      </div>`;
  }

  function dayRows(g, base) {
    const { income, expense } = api.sumByType(g.list);
    const total = [income ? "收 " + amountText(base, income) : "", expense ? "支 " + amountText(base, expense) : ""].filter(Boolean).join(" · ");
    const date = new Date(g.list[0].happenAt);
    const today = g.day === isoDay(Date.now());
    return `<section class="j-day"><header><time datetime="${g.day}"><b>${String(date.getDate()).padStart(2, "0")}</b><span>${today ? "今天" : "周" + "日一二三四五六"[date.getDay()]}</span></time><small>${total}</small></header>${g.list.map(txnRow).join("")}</section>`;
  }

  function txnRow(t) {
    const category = api.categoryById(t.categoryId);
    const account = api.accountById(t.accountId);
    const to = api.accountById(t.toAccountId);
    const cat = t.type === "transfer" ? "转账" : category?.name || "未分类";
    const asset = categoryAssets[t.type === "transfer" ? "transfer" : category?.icon] || categoryAssets.more_horiz;
    const location = t.type === "transfer" ? `${account?.name || "账户"} → ${to?.name || "账户"}` : account?.name;
    return `<button class="j-txn" data-action="open-txn" data-id="${esc(t.id)}">
      <span class="j-txn-icon j-txn-icon--${t.type}"><img src="../assets/icons/${asset}.svg" width="20" height="20" alt=""></span>
      <span class="j-txn-copy"><strong>${esc(t.note || cat)}</strong><small>${esc([cat, location, timeLabel(t.happenAt)].filter(Boolean).join(" · "))}</small></span>
      <b class="j-txn-amount j-txn-amount--${t.type}">${t.type === "in" ? "+" : t.type === "out" ? "−" : ""}${amountText(t.currency, t.amountMinor)}</b>
    </button>`;
  }

  function calendar(date, rows) {
    const days = new Set(rows.map((t) => isoDay(t.happenAt)));
    const today = isoDay(Date.now());
    const y = date.getFullYear(), m = date.getMonth();
    const offset = (new Date(y, m, 1).getDay() + 6) % 7;
    const length = new Date(y, m + 1, 0).getDate();
    return `<section class="j-calendar"><div class="j-calendar-title"><h2>账单日历</h2><span>${m + 1} 月</span></div>
      <div class="j-calendar-grid">${[..."一二三四五六日"].map((d) => `<span class="j-weekday">${d}</span>`).join("")}
        ${'<span></span>'.repeat(offset)}${Array.from({length}, (_, i) => {
          const key = isoDay(new Date(y, m, i + 1));
          return `<button data-action="journal-day" data-id="${key}" class="${days.has(key) ? 'has-entries' : ''}" aria-label="${m + 1}月${i + 1}日${days.has(key) ? '，有账单' : ''}" aria-pressed="${selectedDay === key}" ${today === key ? 'aria-current="date"' : ''}>${i + 1}</button>`;
        }).join("")}
      </div></section>`;
  }

  function showInbox() {
    const pending = api.pendingList();
    api.openModal(`<div class="j-dialog-head"><h2>待确认 <small>${pending.length}</small></h2>${tool("journal-close", "close", "关闭")}</div>
      ${pending.length ? pending.map((p) => `<article class="j-capture"><div><strong>${esc(p.note || p.rawTitle || "支付通知")}</strong><small>${esc(p.rawTitle || "通知")} · ${timeLabel(p.happenAt || p.createdAt)}</small></div>
        <b>${p.amountMinor ? amountText(p.currency || "CNY", p.amountMinor) : "待补金额"}</b>
        <div class="j-capture-actions"><button class="btn-soft" data-action="journal-ignore" data-id="${esc(p.id)}">忽略</button><button class="j-add" data-action="journal-review" data-id="${esc(p.id)}">核对入账 ${icon("right", 15)}</button></div></article>`).join("") : `<div class="j-empty">${icon("check", 28)}<p>没有待处理的通知</p></div>`}`);
  }

  const titles = { stats: ["账单统计", "收支分析"], assets: ["资产账户", "账户余额"], me: ["账本设置", "偏好与数据"] };
  return {
    render(state) {
      renderChrome(state);
      const view = $("#main");
      if (state.currentTab === "home") view.innerHTML = renderHome(state);
      else {
        api.renderTab(state.currentTab);
        const [title, label] = titles[state.currentTab];
        view.insertAdjacentHTML("afterbegin", `<div class="j-heading"><div><div class="j-eyebrow">${label}</div><h1>${title}</h1></div>${state.currentTab === "stats" ? monthControls(state.viewMonth) : ""}</div>`);
      }
    },
    draft(type) {
      const { currentTab, viewMonth } = api.state();
      const now = new Date();
      if (currentTab !== "home") return { type, date: now.getTime() };
      const day = selectedDay || (isoDay(viewMonth).slice(0, 7) === isoDay(now).slice(0, 7) ? isoDay(now) : isoDay(viewMonth));
      return { type, date: new Date(`${day}T${timeLabel(now)}:00`).getTime() };
    },
    action(action, el) {
      const { id, type } = el.dataset;
      const state = api.state();
      if (["month-prev", "month-next", "confirm-reset"].includes(action)) selectedDay = null;
      if (action === "confirm-reset") filter = "all";
      if (action === "tab") $("#main").scrollTop = 0;
      switch (action) {
        case "journal-current": selectedDay = null; api.setMonth(new Date()); break;
        case "journal-filter": filter = type; api.refresh(); break;
        case "journal-clear-day": selectedDay = null; api.refresh(); break;
        case "journal-day":
          selectedDay = selectedDay === id ? null : id;
          api.closeModal();
          api.refresh();
          $(".j-feed-head")?.scrollIntoView({block: "nearest"});
          break;
        case "journal-calendar": {
          const [start, end] = monthRange(state.viewMonth);
          api.openModal(`<div class="j-dialog-head"><h2>选择日期</h2>${tool("journal-close", "close", "关闭")}</div>${calendar(state.viewMonth, api.activeTxns().filter((t) => t.happenAt >= start && t.happenAt <= end))}`);
          break;
        }
        case "journal-inbox": showInbox(); break;
        case "journal-ignore": api.pendingIgnore(id); showInbox(); break;
        case "journal-review": {
          const p = api.pendingList().find((item) => item.id === id);
          if (!p) break;
          const direction = p.direction === "in" || p.direction === "refund" ? "in" : "out";
          api.closeModal();
          api.openBook({
            type: direction, pendingId: p.id, expr: p.amountMinor ? String(p.amountMinor / 100) : "",
            accountId: p.suggestedAccountId, categoryId: api.categoryById(p.suggestedCategoryId)?.kind === direction ? p.suggestedCategoryId : null,
            note: p.note, date: p.happenAt || p.createdAt || Date.now(),
          });
          break;
        }
        case "journal-close": api.closeModal(); break;
        default: return false;
      }
      return true;
    },
  };
};
