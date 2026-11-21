/* Centli 厘记 — 交互原型
 * 数据在浏览器本地存储中维护，结构严格对齐 Centli 的 centli-export JSON。
 */
(function () {
  "use strict";

  const journalFactory = window.CentliJournal;
  const STORAGE_KEY = journalFactory ? "centli_journal_v1" : "centli_prototype_v1";
  const LEDGER_ID = journalFactory ? "ledger-centli-journal-demo" : "ledger-demo-0001";
  const $ = (sel, root) => (root || document).querySelector(sel);
  const $$ = (sel, root) => Array.from((root || document).querySelectorAll(sel));

  const currencyDecimals = {
    CNY: 2,
    USD: 2,
    HKD: 2,
    TWD: 2,
    EUR: 2,
    JPY: 0,
  };

  function decimals(ccy) {
    return Object.prototype.hasOwnProperty.call(currencyDecimals, ccy)
      ? currencyDecimals[ccy]
      : 2;
  }

  function fmtMinor(ccy, minor) {
    const d = decimals(ccy);
    const sign = minor < 0 ? "-" : "";
    const abs = Math.abs(Math.round(minor || 0));
    const str = abs.toString().padStart(d + 1, "0");
    const int = str.slice(0, -d);
    const frac = str.slice(-d);
    return sign + int + (d > 0 ? "." + frac : "");
  }

  function fmtMoney(ccy, minor, options) {
    const d = decimals(ccy);
    const major = (minor || 0) / Math.pow(10, d);
    const nf = new Intl.NumberFormat("zh-CN", {
      style: "currency",
      currency: ccy,
      minimumFractionDigits: d,
      maximumFractionDigits: d,
      ...(options || {}),
    });
    return nf.format(major);
  }

  const CNY = (minor, options) => fmtMoney("CNY", minor, options);

  function uid(prefix) {
    return (
      prefix +
      "-" +
      Date.now().toString(36) +
      "-" +
      Math.random().toString(36).slice(2, 7)
    );
  }

  function nowMs() {
    return Date.now();
  }

  const today = new Date();
  const nowYear = today.getFullYear();
  const nowMonth = today.getMonth();
  const nowDate = today.getDate();
  const todayMidnight = new Date(nowYear, nowMonth, nowDate).getTime();

  function atDaysAgo(daysAgo, hh, mm) {
    return new Date(nowYear, nowMonth, nowDate - daysAgo, hh || 0, mm || 0, 0, 0).getTime();
  }

  const CATEGORY_VISUALS = {
    "餐饮": ["🍜", "#ffdcd6", "#e5533d"],
    "交通": ["🚇", "#e0edff", "#2f6fd8"],
    "日用": ["🛒", "#e7f4e6", "#3d9950"],
    "居住": ["🏠", "#f0e6ff", "#7857d8"],
    "娱乐": ["🎮", "#ffe6f0", "#d84c8a"],
    "医疗": ["💊", "#e6f4f2", "#159d98"],
    "教育": ["📚", "#fff0d9", "#c9821f"],
    "购物": ["🛍️", "#fbe4f2", "#c25fa5"],
    "通讯": ["📱", "#e0edff", "#3a75c8"],
    "人情": ["❤️", "#ffe3e3", "#d94b4b"],
    "工资": ["💰", "#e5f6e8", "#2d9b4f"],
    "红包": ["🧧", "#ffdede", "#d83a3a"],
    "理财": ["📈", "#e3f3f1", "#159d98"],
    "兼职": ["💼", "#ecebfb", "#6d55d9"],
    "转账": ["🔁", "#e6f0ff", "#2878d6"],
    "其他": ["✨", "#eef0f4", "#667085"],
  };

  const ACCOUNT_VISUALS = {
    "现金": ["💵", "#fdf0d9", "#c9821f"],
    "支付宝": ["💙", "#e3efff", "#2878d6"],
    "微信": ["💚", "#e3f6e8", "#159d65"],
    "招商银行": ["🏦", "#e8ecf7", "#4d5f9e"],
  };

  function categoryVisual(cat) {
    const key = (cat && cat.name) || "其他";
    return CATEGORY_VISUALS[key] || ["🏷️", "#eef0f4", "#667085"];
  }

  function accountVisual(acc) {
    const key = (acc && acc.name) || "";
    return ACCOUNT_VISUALS[key] || ["💳", "#eef0f4", "#667085"];
  }

  function isoDay(ts) {
    const d = new Date(ts);
    return (
      d.getFullYear() +
      "-" +
      String(d.getMonth() + 1).padStart(2, "0") +
      "-" +
      String(d.getDate()).padStart(2, "0")
    );
  }

  function monthLabel(date) {
    return date.getFullYear() + "年" + (date.getMonth() + 1) + "月";
  }

  function dayHeader(ts) {
    const d = new Date(ts);
    const week = "日一二三四五六"[d.getDay()];
    return `${d.getMonth() + 1}月${d.getDate()}日 周${week}`;
  }

  function timeLabel(ts) {
    const d = new Date(ts);
    return (
      String(d.getHours()).padStart(2, "0") +
      ":" +
      String(d.getMinutes()).padStart(2, "0")
    );
  }

  function monthRange(date) {
    const start = new Date(date.getFullYear(), date.getMonth(), 1).getTime();
    const end = new Date(date.getFullYear(), date.getMonth() + 1, 1).getTime() - 1;
    return [start, end];
  }

  function yearRange(date) {
    const start = new Date(date.getFullYear(), 0, 1).getTime();
    const end = new Date(date.getFullYear() + 1, 0, 1).getTime() - 1;
    return [start, end];
  }

  function seedBundle() {
    const ts = nowMs();
    const ledger = {
      id: LEDGER_ID,
      name: "个人",
      baseCurrency: "CNY",
      createdAt: atDaysAgo(200),
      archived: 0,
    };

    const assetTypes = [
      { id: "atype-cash", ledgerId: LEDGER_ID, name: "现金", icon: "cash", sortOrder: 0, archived: 0, createdAt: ts, updatedAt: ts },
      { id: "atype-bank", ledgerId: LEDGER_ID, name: "银行卡", icon: "bank_card", sortOrder: 1, archived: 0, createdAt: ts, updatedAt: ts },
      { id: "atype-ewallet", ledgerId: LEDGER_ID, name: "电子钱包", icon: "wallet", sortOrder: 2, archived: 0, createdAt: ts, updatedAt: ts },
      { id: "atype-credit", ledgerId: LEDGER_ID, name: "信用卡", icon: "credit_card", sortOrder: 3, archived: 0, createdAt: ts, updatedAt: ts },
      { id: "atype-other", ledgerId: LEDGER_ID, name: "其他", icon: "wallet", sortOrder: 4, archived: 0, createdAt: ts, updatedAt: ts },
    ];

    const accounts = [
      { id: "acct-cash", ledgerId: LEDGER_ID, name: "现金", currency: "CNY", type: "atype-cash", icon: "cash", openingBalanceMinor: 0, sortOrder: 0, archived: 0, createdAt: ts, updatedAt: ts },
      { id: "acct-alipay", ledgerId: LEDGER_ID, name: "支付宝", currency: "CNY", type: "atype-ewallet", icon: "alipay", openingBalanceMinor: 0, sortOrder: 1, archived: 0, createdAt: ts, updatedAt: ts },
      { id: "acct-wechat", ledgerId: LEDGER_ID, name: "微信", currency: "CNY", type: "atype-ewallet", icon: "wechat", openingBalanceMinor: 0, sortOrder: 2, archived: 0, createdAt: ts, updatedAt: ts },
      { id: "acct-cmb", ledgerId: LEDGER_ID, name: "招商银行", currency: "CNY", type: "atype-bank", icon: "bank_cmb", openingBalanceMinor: 1200000, sortOrder: 3, archived: 0, createdAt: ts, updatedAt: ts },
    ];

    const cat = (id, name, kind, icon, sortOrder) => ({
      id,
      ledgerId: LEDGER_ID,
      name,
      parentId: null,
      kind,
      icon,
      sortOrder,
      archived: 0,
      createdAt: ts,
    });

    const categories = [
      cat("cat-food", "餐饮", "out", "restaurant", 0),
      cat("cat-traffic", "交通", "out", "directions_car", 1),
      cat("cat-daily", "日用", "out", "shopping_bag", 2),
      cat("cat-shopping", "购物", "out", null, 3),
      cat("cat-housing", "居住", "out", "home", 4),
      cat("cat-fun", "娱乐", "out", "sports_esports", 5),
      cat("cat-comm", "通讯", "out", null, 6),
      cat("cat-medical", "医疗", "out", "local_hospital", 7),
      cat("cat-education", "教育", "out", "menu_book", 8),
      cat("cat-social", "人情", "out", null, 9),
      cat("cat-other", "其他", "out", "more_horiz", 10),
      cat("cat-salary", "工资", "in", "payments", 20),
      cat("cat-redpacket", "红包", "in", "red_packet", 21),
      cat("cat-invest", "理财", "in", "trending_up", 22),
      cat("cat-parttime", "兼职", "in", null, 23),
      cat("cat-in-other", "其他", "in", "more_horiz", 24),
      cat("cat-transfer", "转账", "transfer", "transfer", 30),
    ];

    const subTypes = [
      { id: "sub-aa", name: "AA", sign: 1, iconKey: null, sortOrder: 0, createdAt: ts, updatedAt: ts, deletedAt: null },
      { id: "sub-refund", name: "退款", sign: 1, iconKey: null, sortOrder: 1, createdAt: ts, updatedAt: ts, deletedAt: null },
      { id: "sub-cashback", name: "返现", sign: 1, iconKey: null, sortOrder: 2, createdAt: ts, updatedAt: ts, deletedAt: null },
      { id: "sub-fee", name: "手续费", sign: -1, iconKey: null, sortOrder: 3, createdAt: ts, updatedAt: ts, deletedAt: null },
      { id: "sub-diff", name: "补差价", sign: -1, iconKey: null, sortOrder: 4, createdAt: ts, updatedAt: ts, deletedAt: null },
    ];

    let seq = 0;
    function txn(type, amount, accountId, categoryId, note, daysAgo, hh, mm, extra) {
      seq += 1;
      const happenAt = atDaysAgo(daysAgo, hh, mm);
      const e = extra || {};
      return {
        id: "txn-demo-" + String(seq).padStart(3, "0"),
        ledgerId: LEDGER_ID,
        type,
        amountMinor: Math.round(amount * 100),
        currency: "CNY",
        accountId,
        toAccountId: e.toAccountId || null,
        categoryId: categoryId || null,
        note: note || null,
        tags: e.tags ? JSON.stringify(e.tags) : null,
        happenAt,
        includeInStat: e.includeInStat === undefined ? 1 : e.includeInStat,
        includeInBudget: e.includeInBudget === undefined ? 1 : e.includeInBudget,
        transferGroupId: e.transferGroupId || null,
        fxRate: e.fxRate || null,
        toAmountMinor: e.toAmountMinor || null,
        source: e.source || "manual",
        pendingId: e.pendingId || null,
        occurrenceKey: null,
        parentId: null,
        subTypeId: null,
        createdAt: happenAt,
        updatedAt: happenAt,
        deletedAt: null,
      };
    }

    const transactions = [
      txn("out", 28.5, "acct-alipay", "cat-food", "楼下面馆", 0, 12, 32, { source: "manual" }),
      txn("out", 4, "acct-alipay", "cat-traffic", "地铁通勤", 0, 8, 55),
      txn("out", 19.9, "acct-wechat", "cat-daily", "便利店早餐", 0, 8, 12),
      txn("out", 46.8, "acct-wechat", "cat-food", "和朋友晚餐", 1, 19, 20),
      txn("out", 18, "acct-alipay", "cat-food", "瑞幸咖啡", 1, 9, 41),
      txn("out", 126.4, "acct-wechat", "cat-daily", "超市采购", 2, 18, 5),
      txn("out", 45, "acct-alipay", "cat-fun", "电影票", 3, 20, 30),
      txn("out", 32, "acct-alipay", "cat-food", "外卖午餐", 4, 12, 18),
      txn("out", 23, "acct-alipay", "cat-traffic", "打车回家", 5, 22, 10),
      txn("out", 68, "acct-wechat", "cat-education", "电子书", 6, 21, 5),
      txn("out", 2600, "acct-cmb", "cat-housing", "11月房租", 8, 10, 0),
      txn("out", 156.2, "acct-alipay", "cat-housing", "水电燃气", 9, 11, 25),
      txn("out", 52, "acct-wechat", "cat-medical", "感冒药", 10, 15, 48),
      txn("out", 380, "acct-cmb", "cat-food", "请朋友吃饭", 11, 12, 30),
      txn("transfer", 500, "acct-wechat", "cat-transfer", "微信转招行", 12, 9, 30, { toAccountId: "acct-cmb" }),
      txn("in", 88.88, "acct-alipay", "cat-redpacket", "周末红包", 13, 14, 5),
      txn("out", 35.5, "acct-wechat", "cat-daily", "零食", 14, 16, 22),
      txn("out", 100, "acct-alipay", "cat-comm", "话费充值", 15, 10, 2),
      txn("in", 12000, "acct-cmb", "cat-salary", "11月工资", 16, 9, 0),
      txn("out", 78, "acct-alipay", "cat-shopping", "日用品网购", 17, 20, 11),
      txn("out", 42, "acct-wechat", "cat-food", "奶茶蛋糕", 18, 15, 30),
      txn("out", 258, "acct-alipay", "cat-shopping", "换季衣服", 19, 13, 40),
      txn("in", 300, "acct-alipay", "cat-parttime", "设计私活", 20, 18, 0),
      txn("out", 66.6, "acct-wechat", "cat-fun", "视频会员", 21, 11, 12),
      txn("out", 96, "acct-cmb", "cat-social", "给爸妈买水果", 22, 10, 30),
      txn("out", 29.9, "acct-alipay", "cat-food", "咖啡外卖", 23, 9, 12),
      txn("out", 12, "acct-alipay", "cat-traffic", "共享单车", 24, 8, 20),
      txn("out", 136, "acct-wechat", "cat-daily", "洗衣液纸巾", 25, 17, 5),
      txn("in", 68.5, "acct-cmb", "cat-invest", "零钱理财收益", 26, 8, 30),
      txn("out", 59, "acct-alipay", "cat-food", "周末早午餐", 27, 11, 0),
      txn("out", 30, "acct-wechat", "cat-comm", "视频彩铃", 28, 10, 40),
      txn("out", 48, "acct-alipay", "cat-medical", "体检挂号", 30, 9, 15),
      txn("out", 320, "acct-cmb", "cat-housing", "宽带年费", 33, 10, 0),
      txn("out", 88, "acct-wechat", "cat-shopping", "给猫买猫粮", 35, 20, 20),
      txn("out", 25, "acct-alipay", "cat-fun", "线上课程", 38, 13, 10),
      txn("out", 150, "acct-alipay", "cat-daily", "洗护用品", 41, 16, 0),
      txn("out", 28, "acct-wechat", "cat-food", "公司下午茶", 43, 15, 20),
      txn("out", 12.5, "acct-alipay", "cat-traffic", "地铁", 45, 9, 5),
      txn("in", 520, "acct-cmb", "cat-parttime", "报销到账", 48, 14, 0),
      txn("out", 76, "acct-wechat", "cat-shopping", "保温杯", 52, 11, 30),
      txn("out", 210, "acct-cmb", "cat-education", "知识星球", 56, 10, 0),
    ];

    const pending = [
      {
        id: "pend-001",
        ledgerId: LEDGER_ID,
        sourcePkg: "com.eg.android.AlipayGphone",
        rawTitle: "支付宝",
        rawText: "你已成功付款 28.50 元",
        amountMinor: 2850,
        currency: "CNY",
        note: "盒马鲜生",
        happenAt: atDaysAgo(0, 14, 32),
        suggestedCategoryId: "cat-daily",
        suggestedAccountId: "acct-alipay",
        status: "pending",
        dedupeKey: "alipay:2850:boxing",
        parseOk: 1,
        direction: "out",
        createdAt: atDaysAgo(0, 14, 32),
        updatedAt: atDaysAgo(0, 14, 32),
      },
      {
        id: "pend-002",
        ledgerId: LEDGER_ID,
        sourcePkg: "com.tencent.mm",
        rawTitle: "微信支付",
        rawText: "支付成功 12.00 元",
        amountMinor: 1200,
        currency: "CNY",
        note: "喜茶",
        happenAt: atDaysAgo(0, 12, 10),
        suggestedCategoryId: "cat-food",
        suggestedAccountId: "acct-wechat",
        status: "pending",
        dedupeKey: "wechat:1200:xicha",
        parseOk: 1,
        direction: "out",
        createdAt: atDaysAgo(0, 12, 10),
        updatedAt: atDaysAgo(0, 12, 10),
      },
      {
        id: "pend-003",
        ledgerId: LEDGER_ID,
        sourcePkg: "com.eg.android.AlipayGphone",
        rawTitle: "支付宝",
        rawText: "收款 88.00 元",
        amountMinor: 8800,
        currency: "CNY",
        note: "朋友还钱",
        happenAt: atDaysAgo(0, 11, 4),
        suggestedCategoryId: "cat-redpacket",
        suggestedAccountId: "acct-alipay",
        status: "pending",
        dedupeKey: "alipay:8800:repay",
        parseOk: 1,
        direction: "in",
        createdAt: atDaysAgo(0, 11, 4),
        updatedAt: atDaysAgo(0, 11, 4),
      },
    ];

    const merchantRules = [
      { id: "rule-001", ledgerId: LEDGER_ID, merchantKey: "瑞幸咖啡", categoryId: "cat-food", accountId: "acct-alipay", hitCount: 8, updatedAt: ts },
      { id: "rule-002", ledgerId: LEDGER_ID, merchantKey: "盒马鲜生", categoryId: "cat-daily", accountId: "acct-alipay", hitCount: 5, updatedAt: ts },
      { id: "rule-003", ledgerId: LEDGER_ID, merchantKey: "滴滴出行", categoryId: "cat-traffic", accountId: "acct-alipay", hitCount: 12, updatedAt: ts },
    ];

    const yearMonth = nowYear + "-" + String(nowMonth + 1).padStart(2, "0");
    const budgets = [
      { id: "budget-total", ledgerId: LEDGER_ID, yearMonth, categoryId: "", amountMinor: 500000, createdAt: ts, updatedAt: ts },
      { id: "budget-food", ledgerId: LEDGER_ID, yearMonth, categoryId: "cat-food", amountMinor: 150000, createdAt: ts, updatedAt: ts },
    ];

    const settings = {
      current_ledger_id: LEDGER_ID,
      auto_capture_enabled: "true",
      onboarding_done: "true",
      hide_amount: "false",
      app_lock: "false",
      app_lock_biometric: "false",
      base_currency: "CNY",
    };

    const exportBundle = {
      format: "centli-export",
      export_version: 1,
      schema_version: 4,
      exported_at: new Date().toISOString(),
      app_version: "prototype-2.0.0",
      ledger,
      accounts,
      asset_types: assetTypes,
      categories,
      sub_transaction_types: subTypes,
      transactions,
      merchant_rules: merchantRules,
      pending_captures: pending,
      fx_rates: [],
      budgets,
      settings,
    };
    if (journalFactory) {
      // Avoid ID collisions when importing the two demos into the same app.
      const ids = new Set([assetTypes, accounts, categories, subTypes, transactions, pending, merchantRules, budgets].flat().map((row) => row.id));
      for (const row of [assetTypes, accounts, categories, subTypes, transactions, pending, merchantRules, budgets].flat()) {
        for (const [key, value] of Object.entries(row)) {
          if (ids.has(value)) row[key] = "journal-" + value;
        }
      }
      exportBundle.app_version = "prototype-journal-1.0.0";
    }
    return exportBundle;
  }

  function loadState() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (parsed && parsed.bundle && parsed.bundle.format === "centli-export") {
          return parsed;
        }
      }
    } catch (err) {
      console.warn("load state failed", err);
    }
    return {
      bundle: seedBundle(),
      prefs: { hideAmounts: false, theme: "light" },
    };
  }

  function saveState() {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
  }

  let state = loadState();
  let bundle = state.bundle;
  let currentTab = "home";
  let viewMonth = new Date(nowYear, nowMonth, 1);
  let hideAmounts = !!state.prefs.hideAmounts;
  let theme = state.prefs.theme || "light";

  const ledger = () => bundle.ledger;
  const accounts = () =>
    bundle.accounts.filter((a) => a.ledgerId === ledger().id && a.archived !== 1);
  const categories = (kind) =>
    bundle.categories.filter(
      (c) =>
        c.ledgerId === ledger().id &&
        c.archived !== 1 &&
        (!kind || c.kind === kind)
    );
  const accountById = (id) => accounts().find((a) => a.id === id);
  const categoryById = (id) => categories().find((c) => c.id === id);
  const activeTxns = () =>
    bundle.transactions.filter(
      (t) => t.ledgerId === ledger().id && t.deletedAt === null && t.parentId === null
    );
  const pendingList = () =>
    bundle.pending_captures.filter(
      (p) => p.ledgerId === ledger().id && p.status === "pending"
    );

  function masked(text) {
    return hideAmounts ? "••••" : text;
  }

  function amountText(ccy, minor) {
    return hideAmounts ? "••••" : fmtMoney(ccy, minor);
  }

  function accountBalance(accountId) {
    const acc = accountById(accountId);
    if (!acc) return 0;
    let bal = acc.openingBalanceMinor || 0;
    for (const t of activeTxns()) {
      if (t.accountId === accountId) {
        if (t.type === "in") bal += t.amountMinor;
        else if (t.type === "out") bal -= t.amountMinor;
        else if (t.type === "transfer") bal -= t.amountMinor;
      }
      if (t.toAccountId === accountId && t.type === "transfer") {
        bal += t.toAmountMinor || t.amountMinor;
      }
    }
    return bal;
  }

  function netWorth() {
    return accounts().reduce((sum, a) => sum + accountBalance(a.id), 0);
  }

  function txnsInRange(start, end, includeTransfers) {
    return activeTxns().filter((t) => {
      if (t.happenAt < start || t.happenAt > end) return false;
      if (t.includeInStat !== 1) return false;
      if (!includeTransfers && t.type === "transfer") return false;
      return true;
    });
  }

  function sumByType(txns) {
    let income = 0;
    let expense = 0;
    for (const t of txns) {
      if (t.type === "in") income += t.amountMinor;
      else if (t.type === "out") expense += t.amountMinor;
    }
    return { income, expense };
  }

  function categoryTotals(txns, kind) {
    const map = new Map();
    for (const t of txns) {
      if (t.type !== kind) continue;
      if (!t.categoryId) continue;
      map.set(t.categoryId, (map.get(t.categoryId) || 0) + t.amountMinor);
    }
    return Array.from(map.entries())
      .map(([id, value]) => ({ id, value }))
      .sort((a, b) => b.value - a.value);
  }

  function budgetTotal(month = new Date(nowYear, nowMonth, 1)) {
    const yearMonth = isoDay(month).slice(0, 7);
    const row = bundle.budgets.find(
      (b) =>
        b.ledgerId === ledger().id &&
        b.yearMonth === yearMonth &&
        b.categoryId === ""
    );
    return row ? row.amountMinor : 0;
  }

  function monthExpense() {
    const [start, end] = monthRange(viewMonth);
    return sumByType(txnsInRange(start, end, false)).expense;
  }

  function streakDays() {
    const days = new Set();
    for (const t of activeTxns()) {
      days.add(isoDay(t.happenAt));
    }
    let streak = 0;
    const cursor = new Date(nowYear, nowMonth, nowDate);
    while (days.has(isoDay(cursor.getTime()))) {
      streak += 1;
      cursor.setDate(cursor.getDate() - 1);
    }
    return streak || 0;
  }

  const book = {
    open: false,
    type: "out",
    expr: "",
    categoryId: null,
    accountId: null,
    toAccountId: null,
    date: todayMidnight,
    note: "",
    editId: null,
    pendingId: null,
  };

  function openBook(init) {
    book.open = true;
    book.type = (init && init.type) || "out";
    book.expr = init && init.expr !== undefined ? init.expr : "";
    book.categoryId = (init && init.categoryId) || null;
    book.accountId = (init && init.accountId) || null;
    book.toAccountId = (init && init.toAccountId) || null;
    book.date = (init && init.date) || todayMidnight;
    book.note = (init && init.note) || "";
    book.editId = (init && init.editId) || null;
    book.pendingId = (init && init.pendingId) || null;
    openSheet("book-sheet");
    renderBookSheet();
    if (journalFactory) $("#book-sheet").scrollTop = 0;
  }

  function closeBook() {
    closeSheet("book-sheet");
    book.open = false;
  }

  function openSheet(id) {
    $("#backdrop").classList.add("is-open");
    $("#" + id).classList.add("is-open");
    $("#" + id).inert = false;
  }

  function closeSheet(id) {
    if (!id) {
      $("#backdrop").classList.remove("is-open");
      ["book-sheet", "detail-sheet"].forEach((s) => {
        $("#" + s).classList.remove("is-open");
        if (journalFactory) $("#" + s).inert = true;
      });
      book.open = false;
      return;
    }
    $("#" + id).classList.remove("is-open");
    if (journalFactory) $("#" + id).inert = true;
    const anyOpen = ["book-sheet", "detail-sheet"].some((s) => $("#" + s).classList.contains("is-open"));
    if (!anyOpen) $("#backdrop").classList.remove("is-open");
  }

  function showToast(msg) {
    const el = $("#toast");
    el.textContent = msg;
    el.classList.add("is-open");
    clearTimeout(showToast._t);
    showToast._t = setTimeout(() => el.classList.remove("is-open"), 1800);
  }

  function openModal(html) {
    $("#modal").innerHTML = html;
    $("#modal").classList.add("is-open");
    $("#modal").inert = false;
    $("#backdrop").classList.add("is-open");
  }

  function closeModal() {
    $("#modal").classList.remove("is-open");
    $("#modal").innerHTML = "";
    if (journalFactory) $("#modal").inert = true;
    if (!$("#book-sheet").classList.contains("is-open") && !$("#detail-sheet").classList.contains("is-open")) {
      $("#backdrop").classList.remove("is-open");
    }
  }

  function renderAll() {
    $("#phone").classList.toggle("dark", theme === "dark");
    if (journal) {
      journal.render(journalState());
      saveState();
      return;
    }
    renderTopbar();
    if (currentTab === "home") renderHome();
    else if (currentTab === "stats") renderStats();
    else if (currentTab === "assets") renderAssets();
    else renderMe();
    $$(".tabbar__item").forEach((b) => {
      b.classList.toggle("is-active", b.dataset.tab === currentTab);
    });
    saveState();
  }

  function renderTopbar() {
    $("#topbar").innerHTML = `
      <div class="topbar__brand">
        <span class="topbar__brand-logo">厘</span>
        <span>Centli</span>
      </div>
      <div class="topbar__actions">
        <button class="topbar__iconbtn" data-action="toggle-hide" title="隐藏金额">${hideAmounts ? "◉" : "◎"}</button>
        <button class="topbar__ledger" data-action="noop">${ledger().name} ▾</button>
      </div>`;
  }

  function renderHome() {
    const [start, end] = monthRange(viewMonth);
    const monthTxns = txnsInRange(start, end, false);
    const { income, expense } = sumByType(monthTxns);
    const total = budgetTotal();
    const spent = sumByType(txnsInRange(start, end, false).filter((t) => t.includeInBudget === 1)).expense;
    const budgetPct = total > 0 ? Math.min(1, spent / total) : 0;
    const pending = pendingList();
    const grouped = groupByDay(activeTxns().filter((t) => t.happenAt >= start && t.happenAt <= end));
    const streak = streakDays();

    $("#main").innerHTML = `
      <section class="hero">
        <div class="hero__head">
          <div class="hero__month">
            <button data-action="month-prev">‹</button>
            <span>${monthLabel(viewMonth)}</span>
            <button data-action="month-next">›</button>
          </div>
          <div class="hero__delta">${streak > 0 ? "🔥 连续 " + streak + " 天" : "🌱 今天开始记一笔"}</div>
        </div>
        <div class="hero__balance">
          <div class="hero__balance-label">当前结余</div>
          <div class="hero__balance-value">${amountText("CNY", netWorth())}</div>
        </div>
        <div class="hero__stats">
          <div class="hero__stat">
            <div class="hero__stat-label">本月支出</div>
            <div class="hero__stat-value">${amountText("CNY", -expense)}</div>
          </div>
          <div class="hero__stat">
            <div class="hero__stat-label">本月收入</div>
            <div class="hero__stat-value">${amountText("CNY", income)}</div>
          </div>
        </div>
        <div class="hero__budget">
          <div class="budget-ring">${donutSVG([{ value: budgetPct }, { value: Math.max(0, 1 - budgetPct) }], 46, ["#fff", "rgba(255,255,255,0.22)"])}</div>
          <div class="hero__budget-text">
            本月预算 <b>${amountText("CNY", total)}</b><br />
            ${total > 0 ? "已用 " + Math.round(budgetPct * 100) + "%" : "点这里设置预算"}
          </div>
        </div>
      </section>

      <section class="section">
        <div class="quick-actions">
          <button class="quick-action" data-action="quick-add" data-type="out">
            <span class="quick-action__icon is-expense">−</span>记支出
          </button>
          <button class="quick-action" data-action="quick-add" data-type="in">
            <span class="quick-action__icon is-income">＋</span>记收入
          </button>
          <button class="quick-action" data-action="quick-add" data-type="transfer">
            <span class="quick-action__icon is-transfer">⇄</span>转账
          </button>
          <button class="quick-action" data-action="open-pending">
            <span class="quick-action__icon is-pending">⏳</span>待确认
          </button>
        </div>
      </section>

      ${
        pending.length
          ? `<section class="section">
              <div class="section__head">
                <div class="section__title">待确认 · ${pending.length}</div>
                <button class="section__more" data-action="open-pending">查看全部 ›</button>
              </div>
              <div class="pending">
                ${pending.map((p) => pendingCardHTML(p)).join("")}
              </div>
            </section>`
          : ""
      }

      <section class="section">
        <div class="section__head">
          <div class="section__title">本月流水</div>
          <button class="section__more" data-action="open-search">搜索 ›</button>
        </div>
        ${
          grouped.length
            ? grouped.map((g) => dayGroupHTML(g)).join("")
            : `<div class="empty"><span class="empty__icon">🧾</span>这个月还没有流水，点中间「记一笔」开始。</div>`
        }
      </section>`;
  }

  function groupByDay(txns) {
    const sorted = txns.slice().sort((a, b) => b.happenAt - a.happenAt);
    const map = new Map();
    for (const t of sorted) {
      const day = isoDay(t.happenAt);
      if (!map.has(day)) map.set(day, []);
      map.get(day).push(t);
    }
    return Array.from(map.entries()).map(([day, list]) => ({ day, list }));
  }

  function pendingCardHTML(p) {
    const cat = categoryById(p.suggestedCategoryId);
    const acc = accountById(p.suggestedAccountId);
    return `
      <article class="pending-card">
        <div class="pending-card__head">
          <span class="pending-card__source">
            <span class="pending-card__source-dot"></span>${p.sourcePkg.includes("mm") ? "微信" : "支付宝"} · ${timeLabel(p.happenAt)}
          </span>
          <span>${p.parseOk ? "已解析" : "需补全"}</span>
        </div>
        <div class="pending-card__amount ${p.direction === "in" ? "is-income" : ""}">${p.direction === "in" ? "+" : "−"}${amountText(p.currency || "CNY", p.amountMinor)}</div>
        <div class="pending-card__note">${esc(p.note || "未命名账单")}</div>
        <div class="pending-card__meta">
          <span class="pending-card__chip">${cat ? categoryIcon(cat) + " " + cat.name : "选分类"}</span>
          <span class="pending-card__chip">${acc ? acc.name : "选账户"}</span>
        </div>
        <div class="pending-card__actions">
          <button class="btn-ghost" data-action="pending-ignore" data-id="${p.id}">忽略</button>
          <button class="btn-primary" data-action="pending-confirm" data-id="${p.id}">入账</button>
        </div>
      </article>`;
  }

  function dayGroupHTML(g) {
    const ts = activeTxns().find((t) => isoDay(t.happenAt) === g.day).happenAt;
    let inSum = 0;
    let outSum = 0;
    for (const t of g.list) {
      if (t.type === "in") inSum += t.amountMinor;
      else if (t.type === "out") outSum -= t.amountMinor;
    }
    const totalLabel =
      inSum > 0 && outSum < 0
        ? `${CNY(inSum)} · 支 ${CNY(-outSum)}`
        : outSum < 0
          ? `支 ${CNY(-outSum)}`
          : `收 ${CNY(inSum)}`;
    return `
      <div class="daily-group">
        <div class="daily-group__head">
          <div class="daily-group__date">${dayHeader(ts)}</div>
          <div class="daily-group__total">${hideAmounts ? "••••" : totalLabel}</div>
        </div>
        <div class="txn-list">
          ${g.list.map((t) => txnRowHTML(t)).join("")}
        </div>
      </div>`;
  }

  function txnRowHTML(t) {
    let icon;
    let iconBg;
    let iconColor;
    let title;
    if (t.type === "transfer") {
      icon = "⇄";
      iconBg = "#e6f0ff";
      iconColor = "#2878d6";
      title = (accountById(t.accountId) ? accountById(t.accountId).name : "账户") + " → " + (accountById(t.toAccountId) ? accountById(t.toAccountId).name : "账户");
    } else {
      const cat = categoryById(t.categoryId);
      const vis = categoryVisual(cat);
      icon = vis[0];
      iconBg = vis[1];
      iconColor = vis[2];
      title = (t.note || (cat ? cat.name : "未分类"));
    }
    const sign = t.type === "in" ? "+" : t.type === "transfer" ? "" : "−";
    const cls = t.type === "in" ? "is-in" : t.type === "transfer" ? "is-transfer" : "is-out";
    return `
      <button class="txn-row" data-action="open-txn" data-id="${t.id}">
        <span class="txn-row__icon" style="background:${iconBg};color:${iconColor}">${icon}</span>
        <span class="txn-row__main">
          <span class="txn-row__title">${esc(title)}</span>
          <span class="txn-row__sub">${t.type === "transfer" ? esc(t.note || "转账") : categoryById(t.categoryId) ? categoryById(t.categoryId).name : "未分类"} · ${accountById(t.accountId) ? accountById(t.accountId).name : ""} · ${timeLabel(t.happenAt)}</span>
        </span>
        <span class="txn-row__amount ${cls}">${sign}${amountText(t.currency, t.amountMinor)}</span>
      </button>`;
  }

  function renderStats() {
    const mode = statsMode;
    let start;
    let end;
    let label;
    if (mode === "year") {
      const r = yearRange(viewMonth);
      start = r[0];
      end = r[1];
      label = viewMonth.getFullYear() + "年";
    } else if (mode === "month") {
      const r = monthRange(viewMonth);
      start = r[0];
      end = r[1];
      label = monthLabel(viewMonth);
    } else {
      start = statsCustomStart;
      end = statsCustomEnd;
      label = isoDay(start) + " → " + isoDay(end);
    }
    const txns = txnsInRange(start, end, false);
    const { income, expense } = sumByType(txns);
    const totals = categoryTotals(txns, statsKind);
    const totalVal = totals.reduce((s, x) => s + x.value, 0);
    const palette = ["#159d98", "#6d55d9", "#e5533d", "#f5a524", "#2f6fd8", "#3d9950", "#d84c8a", "#c9821f", "#2878d6", "#8a93a2"];
    const donut = totals.map((x, i) => ({
      value: x.value,
      color: palette[i % palette.length],
      label: (categoryById(x.id) || { name: "未分类" }).name,
    }));

    const isMonth = mode === "month" || (mode === "custom" && end - start <= 32 * 86400000);
    const trendData = buildTrend(start, end, isMonth);

    $("#main").innerHTML = `
      <section class="stats-hero">
        <div class="stats-hero__row">
          <div class="section__title">${label}</div>
          <div class="seg">
            <button data-action="stats-mode" data-mode="month" class="${mode === "month" ? "is-active" : ""}">月</button>
            <button data-action="stats-mode" data-mode="year" class="${mode === "year" ? "is-active" : ""}">年</button>
            <button data-action="stats-mode" data-mode="custom" class="${mode === "custom" ? "is-active" : ""}">自定义</button>
          </div>
        </div>
        <div class="stats-hero__totals">
          <div class="stats-hero__total">
            <div class="stats-hero__total-label">支出</div>
            <div class="stats-hero__total-value is-out">${amountText("CNY", -expense)}</div>
          </div>
          <div class="stats-hero__total">
            <div class="stats-hero__total-label">收入</div>
            <div class="stats-hero__total-value is-in">${amountText("CNY", income)}</div>
          </div>
        </div>
      </section>

      <section class="panel">
        <div class="panel__title" style="display:flex;justify-content:space-between;align-items:center">
          <span>${statsKind === "out" ? "支出分类占比" : "收入分类占比"}</span>
          <div class="seg">
            <button data-action="stats-kind" data-kind="out" class="${statsKind === "out" ? "is-active" : ""}">支出</button>
            <button data-action="stats-kind" data-kind="in" class="${statsKind === "in" ? "is-active" : ""}">收入</button>
          </div>
        </div>
        ${
          totalVal > 0
            ? `<div class="donut-wrap">
                <div class="donut">${donutSVG(donut, 148)}</div>
                <div class="legend">
                  ${donut.slice(0, 6).map((d, i) => legendRowHTML(d, i, totalVal)).join("")}
                </div>
              </div>
              <div class="rank mt-12">
                ${donut.slice(0, 5).map((d) => rankRowHTML(d, totalVal)).join("")}
              </div>`
            : `<div class="empty"><span class="empty__icon">📊</span>暂无${statsKind === "out" ? "支出" : "收入"}数据</div>`
        }
      </section>

      <section class="panel">
        <div class="panel__title">${isMonth ? "每日" : "每月"}${statsKind === "out" ? "支出" : "收入"}走势</div>
        <div class="trend">${trendData.map((b) => trendBarHTML(b, trendData)).join("")}</div>
      </section>`;
  }

  function legendRowHTML(d, i, totalVal) {
    const pct = totalVal ? Math.round((d.value / totalVal) * 100) : 0;
    return `
      <div class="legend-row">
        <span class="legend-row__dot" style="background:${d.color}"></span>
        <span class="legend-row__name">${esc(d.label)}</span>
        <span class="legend-row__value">${amountText("CNY", d.value)}</span>
        <span class="legend-row__pct">${pct}%</span>
      </div>`;
  }

  function rankRowHTML(d, totalVal) {
    const cat = categoryById(d.label ? null : null);
    const found = categories().find((c) => c.name === d.label);
    const vis = categoryVisual(found || { name: d.label });
    const pct = totalVal ? d.value / totalVal : 0;
    return `
      <div class="rank-row">
        <span class="rank-row__icon" style="background:${vis[1]};color:${vis[2]}">${vis[0]}</span>
        <span class="rank-row__name">${esc(d.label)}</span>
        <span class="rank-row__track"><i style="width:${Math.max(4, pct * 100)}%"></i></span>
        <span class="rank-row__value">${amountText("CNY", d.value)}</span>
      </div>`;
  }

  function buildTrend(start, end, isMonth) {
    const txns = txnsInRange(start, end, false).filter((t) => t.type === statsKind);
    if (isMonth) {
      const days = [];
      const cursor = new Date(start);
      while (cursor.getTime() <= end) {
        days.push(cursor.getTime());
        cursor.setDate(cursor.getDate() + 1);
      }
      return days.map((ts) => {
        const day = isoDay(ts);
        const val = txns.filter((t) => isoDay(t.happenAt) === day).reduce((s, t) => s + t.amountMinor, 0);
        return { label: new Date(ts).getDate() + "日", value: val, color: statsKind === "in" ? "#159d98" : "#e5533d" };
      });
    }
    const map = new Map();
    for (const t of txns) {
      const key = new Date(t.happenAt).getFullYear() + "-" + String(new Date(t.happenAt).getMonth() + 1).padStart(2, "0");
      map.set(key, (map.get(key) || 0) + t.amountMinor);
    }
    const keys = Array.from(map.keys()).sort();
    return keys.map((k) => {
      const parts = k.split("-");
      return { label: Number(parts[1]) + "月", value: map.get(k), color: statsKind === "in" ? "#159d98" : "#6d55d9" };
    });
  }

  function trendBarHTML(b, all) {
    const max = Math.max(1, ...all.map((x) => x.value));
    const h = Math.max(3, Math.round((b.value / max) * 110));
    return `
      <div class="trend__bar-wrap" title="${esc(b.label)} ${amountText("CNY", b.value)}">
        <div class="trend__bar ${b.value === 0 ? "is-in" : ""}" style="height:${h}px;background:${b.value === 0 ? "rgba(120,130,140,0.25)" : b.color}"></div>
        <div class="trend__label">${b.label}</div>
      </div>`;
  }

  function renderAssets() {
    const byType = new Map();
    for (const a of accounts()) {
      const type = bundle.asset_types.find((t) => t.id === a.type) || { name: "其他" };
      if (!byType.has(type.name)) byType.set(type.name, []);
      byType.get(type.name).push(a);
    }
    $("#main").innerHTML = `
      <section class="assets-total">
        <div class="assets-total__label">总资产 · 本位币 ${ledger().baseCurrency}</div>
        <div class="assets-total__value">${amountText("CNY", netWorth())}</div>
        <div class="assets-total__sub">${accounts().length} 个账户 · 点击账户查看明细</div>
      </section>
      <div class="section">
        <div class="section__head">
          <div class="section__title">账户</div>
          <button class="section__more" data-action="add-account">＋ 添加账户</button>
        </div>
        ${Array.from(byType.entries()).map(([typeName, list]) => `
          <div class="asset-group">
            <div class="asset-group__title">${esc(typeName)}</div>
            <div class="txn-list">
              ${list.map((a) => accountRowHTML(a)).join("")}
            </div>
          </div>`).join("")}
      </div>`;
  }

  function accountRowHTML(a) {
    const vis = accountVisual(a);
    return `
      <button class="account-row" data-action="open-account" data-id="${a.id}">
        <span class="account-row__icon" style="background:${vis[1]};color:${vis[2]}">${vis[0]}</span>
        <span style="flex:1;text-align:left">
          <div class="account-row__name">${esc(a.name)}</div>
          <div class="account-row__type">${esc((bundle.asset_types.find((t) => t.id === a.type) || { name: "其他" }).name)}</div>
        </span>
        <span class="account-row__balance">${amountText(a.currency, accountBalance(a.id))}</span>
      </button>`;
  }

  function renderMe() {
    const count = activeTxns().length;
    const streak = streakDays();
    $("#main").innerHTML = `
      <section class="me-card">
        <div class="me-card__avatar">厘</div>
        <div>
          <div class="me-card__title">${esc(ledger().name)}账本</div>
          <div class="me-card__sub">已记 ${count} 笔 · 🔥 连续 ${streak} 天</div>
        </div>
      </section>

      <section class="setting-list">
        <button class="setting-row" data-action="toggle-theme">
          <span class="setting-row__icon">🌙</span>
          <span class="setting-row__label">深色模式</span>
          <span class="switch ${theme === "dark" ? "is-on" : ""}"></span>
        </button>
        <button class="setting-row" data-action="toggle-hide">
          <span class="setting-row__icon">🙈</span>
          <span class="setting-row__label">隐藏金额</span>
          <span class="switch ${hideAmounts ? "is-on" : ""}"></span>
        </button>
        <button class="setting-row" data-action="open-budget">
          <span class="setting-row__icon">🎯</span>
          <span class="setting-row__label">月度预算</span>
          <span class="setting-row__value">${amountText("CNY", budgetTotal())}</span>
        </button>
        <button class="setting-row" data-action="open-categories">
          <span class="setting-row__icon">🗂️</span>
          <span class="setting-row__label">分类管理</span>
          <span class="setting-row__value">›</span>
        </button>
      </section>

      <section class="setting-list">
        <button class="setting-row" data-action="export-json">
          <span class="setting-row__icon">⬇️</span>
          <span class="setting-row__label">导出 Centli JSON</span>
          <span class="setting-row__value">centli-export</span>
        </button>
        ${journalFactory ? "" : `<button class="setting-row" data-action="import-json">
          <span class="setting-row__icon">⬆️</span>
          <span class="setting-row__label">导入 JSON</span>
          <span class="setting-row__value">›</span>
        </button>`}
        <button class="setting-row" data-action="preview-json">
          <span class="setting-row__icon">🩻</span>
          <span class="setting-row__label">查看数据格式</span>
          <span class="setting-row__value">›</span>
        </button>
        <button class="setting-row" data-action="reset-data">
          <span class="setting-row__icon">♻️</span>
          <span class="setting-row__label">重置演示数据</span>
          <span class="setting-row__value">›</span>
        </button>
      </section>

      <p class="note mt-12" style="text-align:center">
        Centli 厘记 · ${journalFactory ? "生活账簿" : "交互原型 v2.0"}
        ${journalFactory ? "" : "<br />数据完全本地，导出格式与 App 一致。"}
      </p>`;
  }

  function renderBookSheet() {
    const typeCats = categories(book.type);
    const d = new Date(book.date);
    const dateStr = isoDay(book.date);
    const timeStr = timeLabel(book.date);
    const fromAcc = accountById(book.accountId);
    const toAcc = accountById(book.toAccountId);
    const cat = categoryById(book.categoryId);
    const val = evalAmount(book.expr);
    const amountCls = book.type === "in" ? "is-in" : book.type === "transfer" ? "is-transfer" : "is-out";
    $("#book-sheet").innerHTML = `
      <div class="sheet__grip"></div>
      <div class="book">
        <div class="book__head">
          <div class="book__title">${book.pendingId ? "核对入账" : book.editId ? "编辑账单" : "记一笔"}</div>
          <button class="book__close" aria-label="关闭记账" data-action="close-book">✕</button>
        </div>
        <div class="book__type-tabs">
          <button class="book__type-tab ${book.type === "out" ? "is-active" : ""}" data-action="book-type" data-type="out">支出</button>
          <button class="book__type-tab ${book.type === "in" ? "is-active" : ""}" data-action="book-type" data-type="in">收入</button>
          <button class="book__type-tab ${book.type === "transfer" ? "is-active" : ""}" data-action="book-type" data-type="transfer">转账</button>
        </div>
        <div class="book__amount">
          <div class="book__amount-value ${amountCls}">${book.expr || "0"}</div>
          <div class="book__amount-hint">${val !== null && book.expr ? "= " + CNY(Math.round(val * 100)) : "金额（元）"}</div>
        </div>
        <div class="book__chips">
          <button class="book__chip" data-action="book-clear">清空</button>
          <button class="book__chip" data-action="book-quick" data-amount="10">+10</button>
          <button class="book__chip" data-action="book-quick" data-amount="20">+20</button>
          <button class="book__chip" data-action="book-quick" data-amount="50">+50</button>
        </div>
        ${
          book.type === "transfer"
            ? `<div class="book__fields">
                <button class="book__field" data-action="pick-account" data-role="from">转出 <b>${fromAcc ? esc(fromAcc.name) : "选择账户"}</b></button>
                <button class="book__field" data-action="pick-account" data-role="to">转入 <b>${toAcc ? esc(toAcc.name) : "选择账户"}</b></button>
                ${journalFactory ? `<button class="book__field" data-action="pick-date">时间 <b>${dateStr} ${timeStr}</b></button>` : ""}
              </div>`
            : `<div class="book__category-grid">
                ${typeCats.map((c) => categoryChipHTML(c)).join("")}
              </div>
              <div class="book__fields">
                <button class="book__field" data-action="pick-account" data-role="from">账户 <b>${fromAcc ? esc(fromAcc.name) : "选择账户"}</b></button>
                <button class="book__field" data-action="pick-date">时间 <b>${dateStr} ${timeStr}</b></button>
              </div>`
        }
        <input class="book__note" id="book-note" placeholder="备注，例如：和朋友的晚餐" value="${escAttr(book.note)}" />
        <div class="book__keypad">
          <button class="key" data-action="key" data-key="1">1</button>
          <button class="key" data-action="key" data-key="2">2</button>
          <button class="key" data-action="key" data-key="3">3</button>
          <button class="key key--clear" data-action="key" data-key="back">⌫</button>
          <button class="key" data-action="key" data-key="4">4</button>
          <button class="key" data-action="key" data-key="5">5</button>
          <button class="key" data-action="key" data-key="6">6</button>
          <button class="key key--op" data-action="key" data-key="+">＋</button>
          <button class="key" data-action="key" data-key="7">7</button>
          <button class="key" data-action="key" data-key="8">8</button>
          <button class="key" data-action="key" data-key="9">9</button>
          <button class="key key--op" data-action="key" data-key="-">−</button>
          <button class="key" data-action="key" data-key=".">.</button>
          <button class="key" data-action="key" data-key="0">0</button>
          <button class="key" data-action="key" data-key="00">00</button>
          <button class="key key--save" data-action="save-txn">保存</button>
        </div>
        <div class="book__save-row">
          ${book.pendingId ? "" : '<button class="btn-soft" data-action="save-txn-continue">保存并继续</button>'}
          ${
            book.editId
              ? `<button class="btn-danger" data-action="delete-txn" data-id="${book.editId}">删除</button>`
              : `<button class="btn-soft" data-action="close-book">取消</button>`
          }
        </div>
      </div>`;
    const note = $("#book-note");
    if (note) {
      note.addEventListener("input", () => {
        book.note = note.value;
      });
    }
  }

  function categoryChipHTML(c) {
    const vis = categoryVisual(c);
    const active = book.categoryId === c.id;
    return `
      <button class="book__category ${active ? "is-active" : ""}" data-action="pick-category" data-id="${c.id}">
        <span class="book__category-icon" style="background:${vis[1]};color:${vis[2]}">${vis[0]}</span>
        <span class="book__category-name">${esc(c.name)}</span>
      </button>`;
  }

  function categoryIcon(c) {
    return categoryVisual(c)[0];
  }

  function evalAmount(expr) {
    if (!expr || !/^[0-9.+\-]+$/.test(expr)) return null;
    let total = 0;
    let current = "";
    let sign = 1;
    for (let i = 0; i < expr.length; i++) {
      const ch = expr[i];
      if (ch === "+" || ch === "-") {
        if (current !== "") {
          total += sign * Number(current);
          current = "";
        }
        sign = ch === "-" ? -1 : 1;
      } else {
        current += ch;
      }
    }
    if (current !== "") total += sign * Number(current);
    if (!isFinite(total)) return null;
    return Math.round(total * 100) / 100;
  }

  function handleKey(key) {
    if (key === "back") {
      book.expr = book.expr.slice(0, -1);
    } else if (key === ".") {
      const parts = book.expr.split(/[+\-]/);
      if (!parts[parts.length - 1].includes(".")) book.expr += ".";
    } else if (key === "+" || key === "-") {
      if (book.expr && !/[+\-]$/.test(book.expr)) book.expr += key;
      else if (key === "-" && book.expr === "") book.expr = "-";
    } else {
      if (book.expr.length < 14) book.expr += key;
    }
    renderBookSheet();
  }

  function saveTransaction(continueAfter) {
    const val = evalAmount(book.expr);
    if (val === null || val <= 0) {
      showToast("请输入大于 0 的金额");
      return false;
    }
    if (!accountById(book.accountId)) {
      showToast("请选择账户");
      return false;
    }
    if (book.type === "transfer" && !accountById(book.toAccountId)) {
      showToast("请选择转入账户");
      return false;
    }
    if (book.type === "transfer" && book.accountId === book.toAccountId) {
      showToast("转出和转入账户不能相同");
      return false;
    }
    if (book.type !== "transfer" && categoryById(book.categoryId)?.kind !== book.type) {
      showToast("请选择分类");
      return false;
    }

    const amountMinor = Math.round(val * 100);
    if (!Number.isSafeInteger(amountMinor)) {
      showToast("金额超出范围");
      return false;
    }
    const now = Date.now();
    const pending = book.pendingId && pendingList().find((p) => p.id === book.pendingId);
    if (book.pendingId && !pending) return false;
    if (book.editId) {
      const t = activeTxns().find((x) => x.id === book.editId);
      if (t) {
        t.type = book.type;
        t.amountMinor = amountMinor;
        t.accountId = book.accountId;
        t.toAccountId = book.type === "transfer" ? book.toAccountId : null;
        t.categoryId = book.type === "transfer" ? null : book.categoryId;
        t.note = book.note || null;
        t.happenAt = book.date;
        t.updatedAt = now;
      }
    } else {
      bundle.transactions.push({
        id: uid("txn"),
        ledgerId: ledger().id,
        type: book.type,
        amountMinor,
        currency: "CNY",
        accountId: book.accountId,
        toAccountId: book.type === "transfer" ? book.toAccountId : null,
        categoryId: book.type === "transfer" ? null : book.categoryId,
        note: book.note || null,
        tags: null,
        happenAt: book.date,
        includeInStat: 1,
        includeInBudget: 1,
        transferGroupId: null,
        fxRate: null,
        toAmountMinor: null,
        source: pending ? "notification" : "manual",
        pendingId: pending ? pending.id : null,
        occurrenceKey: null,
        parentId: null,
        subTypeId: null,
        createdAt: now,
        updatedAt: now,
        deletedAt: null,
      });
    }
    if (pending) {
      pending.status = "confirmed";
      pending.updatedAt = now;
      showToast("已入账");
    }
    saveState();
    if (continueAfter) {
      book.expr = "";
      book.note = "";
      book.editId = null;
      renderBookSheet();
      showToast("已保存，继续记下一笔");
    } else {
      closeBook();
    }
    renderAll();
    return true;
  }

  function openTxnDetail(id) {
    const t = activeTxns().find((x) => x.id === id);
    if (!t) return;
    const cat = categoryById(t.categoryId);
    const from = accountById(t.accountId);
    const to = accountById(t.toAccountId);
    const cls = t.type === "in" ? "is-in" : t.type === "transfer" ? "is-transfer" : "is-out";
    const sign = t.type === "in" ? "+" : t.type === "transfer" ? "" : "−";
    $("#detail-sheet").innerHTML = `
      <div class="sheet__grip"></div>
      <div class="detail">
        <div class="detail__hero">
          <div class="detail__amount ${cls}">${sign}${amountText(t.currency, t.amountMinor)}</div>
          <div class="detail__title">${esc(t.note || (cat ? cat.name : "未分类"))}</div>
        </div>
        <div class="detail__fields">
          <div class="detail__field"><span>类型</span><span>${t.type === "in" ? "收入" : t.type === "transfer" ? "转账" : "支出"}</span></div>
          <div class="detail__field"><span>${t.type === "transfer" ? "转出账户" : "账户"}</span><span>${from ? from.name : "-"}</span></div>
          ${
            t.type === "transfer"
              ? `<div class="detail__field"><span>转入账户</span><span>${to ? to.name : "-"}</span></div>`
              : `<div class="detail__field"><span>分类</span><span>${cat ? categoryIcon(cat) + " " + cat.name : "-"}</span></div>`
          }
          <div class="detail__field"><span>时间</span><span>${dayHeader(t.happenAt)} ${timeLabel(t.happenAt)}</span></div>
          <div class="detail__field"><span>来源</span><span>${t.source === "notification" ? "通知自动" : "手工记账"}</span></div>
          <div class="detail__field"><span>标签</span><span>${t.tags ? esc(t.tags) : "-"}</span></div>
          <div class="detail__field"><span>计入统计</span><span>${t.includeInStat === 1 ? "是" : "否"}</span></div>
          <div class="detail__field"><span>计入预算</span><span>${t.includeInBudget === 1 ? "是" : "否"}</span></div>
        </div>
        <div class="detail__actions">
          <button class="btn-soft" data-action="edit-txn" data-id="${t.id}">编辑</button>
          <button class="btn-strong" data-action="copy-txn" data-id="${t.id}">再记一笔</button>
          <button class="btn-danger" data-action="delete-txn" data-id="${t.id}">删除</button>
        </div>
      </div>`;
    openSheet("detail-sheet");
  }

  function openAccountDetail(id) {
    const a = accountById(id);
    if (!a) return;
    const txns = activeTxns()
      .filter((t) => t.accountId === id || t.toAccountId === id)
      .sort((x, y) => y.happenAt - x.happenAt)
      .slice(0, 30);
    const vis = accountVisual(a);
    $("#detail-sheet").innerHTML = `
      <div class="sheet__grip"></div>
      <div class="detail">
        <div class="detail__hero">
          <div style="font-size:38px">${vis[0]}</div>
          <div style="font-size:22px;font-weight:800;margin-top:4px">${amountText(a.currency, accountBalance(a.id))}</div>
          <div class="detail__title">${esc(a.name)} · ${esc((bundle.asset_types.find((t) => t.id === a.type) || { name: "其他" }).name)}</div>
        </div>
        <div class="detail__fields">
          <div class="detail__field"><span>币种</span><span>${a.currency}</span></div>
          <div class="detail__field"><span>期初余额</span><span>${amountText(a.currency, a.openingBalanceMinor)}</span></div>
          <div class="detail__field"><span>当前余额</span><span>${amountText(a.currency, accountBalance(a.id))}</span></div>
        </div>
        <div class="panel__title mt-12">最近流水</div>
        <div class="txn-list">
          ${
            txns.length
              ? txns.map((t) => txnRowHTML(t)).join("")
              : `<div class="empty">暂无流水</div>`
          }
        </div>
        <div class="detail__actions">
          <button class="btn-soft" data-action="adjust-opening" data-id="${a.id}">调整期初余额</button>
          <button class="btn-soft" data-action="archive-account" data-id="${a.id}">${a.archived === 1 ? "取消归档" : "归档账户"}</button>
        </div>
      </div>`;
    openSheet("detail-sheet");
  }

  function openAccountPicker(role) {
    openModal(`
      <div class="section__title" style="margin-bottom:10px">${role === "from" ? "选择转出账户" : "选择转入账户"}</div>
      <div class="field-picker">
        ${accounts().map((a) => `
          <button data-action="choose-account" data-role="${role}" data-id="${a.id}" class="${(role === "from" ? book.accountId : book.toAccountId) === a.id ? "is-active" : ""}">
            ${accountVisual(a)[0]} ${esc(a.name)} · ${amountText(a.currency, accountBalance(a.id))}
          </button>`).join("")}
      </div>`);
  }

  function openDatePicker() {
    const d = new Date(book.date);
    openModal(`
      <div class="section__title" style="margin-bottom:10px">选择时间</div>
      <input type="date" id="modal-date" value="${isoDay(book.date)}" style="width:100%;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      <input type="time" id="modal-time" value="${timeLabel(book.date)}" style="width:100%;margin-top:8px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      <button class="btn-strong" data-action="confirm-date" style="width:100%;margin-top:12px;padding:12px;border-radius:13px;font-weight:700">确定</button>`);
  }

  function openBudgetModal() {
    const yearMonth = journalFactory ? isoDay(viewMonth).slice(0, 7) : isoDay(today).slice(0, 7);
    const total = journalFactory ? budgetTotal(viewMonth) : budgetTotal();
    const foodId = foodBudgetCategory();
    const food = bundle.budgets.find((b) => b.yearMonth === yearMonth && b.categoryId === foodId);
    openModal(`
      <div class="section__title" style="margin-bottom:10px">${yearMonth} 预算</div>
      <label class="muted" style="font-size:12px">月度总预算（元）</label>
      <input id="budget-total-input" type="number" step="0.01" min="0" value="${(total / 100).toFixed(2)}" style="width:100%;margin:6px 0 12px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      ${foodId ? `<label class="muted" style="font-size:12px">餐饮分类预算（元）</label>
      <input id="budget-food-input" type="number" step="0.01" min="0" value="${food ? (food.amountMinor / 100).toFixed(2) : ""}" style="width:100%;margin:6px 0 12px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />` : ""}
      <button class="btn-strong" data-action="save-budget" style="width:100%;padding:12px;border-radius:13px;font-weight:700">保存预算</button>`);
  }

  function foodBudgetCategory() {
    return categories("out").find((c) => c.name === "餐饮")?.id;
  }

  function openCategoriesModal() {
    const rows = categories()
      .sort((a, b) => (a.kind === b.kind ? a.sortOrder - b.sortOrder : a.kind === "out" ? -1 : 1))
      .map((c) => {
        const vis = categoryVisual(c);
        return `
          <div class="rank-row">
            <span class="rank-row__icon" style="background:${vis[1]};color:${vis[2]}">${vis[0]}</span>
            <span class="rank-row__name">${esc(c.name)} <span class="muted">· ${c.kind === "out" ? "支出" : c.kind === "in" ? "收入" : "转账"}</span></span>
            <button class="btn-soft" data-action="delete-category" data-id="${c.id}" style="padding:6px 10px;border-radius:9px;font-size:11px">删除</button>
          </div>`;
      })
      .join("");
    openModal(`
      <div class="section__title" style="margin-bottom:10px">分类管理</div>
      <div style="max-height:320px;overflow-y:auto">${rows}</div>
      <div style="display:flex;gap:8px;margin-top:12px">
        <input id="new-cat-name" placeholder="新分类名称" style="flex:1;padding:10px;border-radius:12px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
        <button class="btn-strong" data-action="add-category" data-kind="out" style="padding:10px 12px;border-radius:12px;font-weight:700">＋支出</button>
        <button class="btn-strong" data-action="add-category" data-kind="in" style="padding:10px 12px;border-radius:12px;font-weight:700">＋收入</button>
      </div>`);
  }

  function openAddAccountModal() {
    openModal(`
      <div class="section__title" style="margin-bottom:10px">添加账户</div>
      <label class="muted" style="font-size:12px">账户名称</label>
      <input id="new-account-name" placeholder="例如：建设银行" style="width:100%;margin:6px 0 10px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      <label class="muted" style="font-size:12px">账户类型</label>
      <select id="new-account-type" style="width:100%;margin:6px 0 10px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit">
        ${bundle.asset_types.filter((t) => t.archived !== 1).map((t) => `<option value="${t.id}">${esc(t.name)}</option>`).join("")}
      </select>
      <label class="muted" style="font-size:12px">期初余额（元）</label>
      <input id="new-account-opening" type="number" value="0" style="width:100%;margin:6px 0 12px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      <button class="btn-strong" data-action="create-account" style="width:100%;padding:12px;border-radius:13px;font-weight:700">创建账户</button>`);
  }

  function openAdjustOpening(id) {
    const a = accountById(id);
    openModal(`
      <div class="section__title" style="margin-bottom:10px">调整期初余额</div>
      <div class="muted">${esc(a.name)} · 当前期初 ${amountText(a.currency, a.openingBalanceMinor)}</div>
      <input id="opening-input" type="number" step="0.01" value="${(a.openingBalanceMinor / 100).toFixed(2)}" style="width:100%;margin:10px 0 12px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      <button class="btn-strong" data-action="save-opening" data-id="${a.id}" style="width:100%;padding:12px;border-radius:13px;font-weight:700">保存</button>`);
  }

  function openSearch() {
    openModal(`
      <div class="section__title" style="margin-bottom:10px">搜索流水</div>
      <input id="search-input" placeholder="输入备注 / 分类 / 账户" style="width:100%;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      <div id="search-results" class="mt-12" style="max-height:300px;overflow-y:auto"></div>`);
    const input = $("#search-input");
    const results = $("#search-results");
    input.addEventListener("input", () => {
      const q = input.value.trim().toLowerCase();
      const found = activeTxns()
        .filter((t) => {
          if (!q) return false;
          const cat = categoryById(t.categoryId);
          const acc = accountById(t.accountId);
          const hay = [t.note, cat && cat.name, acc && acc.name, t.type].filter(Boolean).join(" ").toLowerCase();
          return hay.includes(q);
        })
        .sort((a, b) => b.happenAt - a.happenAt)
        .slice(0, 20);
      results.innerHTML = found.length
        ? `<div class="txn-list">${found.map((t) => txnRowHTML(t)).join("")}</div>`
        : `<div class="empty">没有找到匹配的流水</div>`;
    });
    input.focus();
  }

  function exportJSON() {
    bundle.exported_at = new Date().toISOString();
    bundle.settings.hide_amount = hideAmounts ? "true" : "false";
    saveState();
    const data = JSON.stringify(bundle, null, 2);
    const blob = new Blob([data], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    const stamp = new Date().toISOString().replace(/[-:]/g, "").slice(0, 15);
    a.download = (journalFactory ? "centli_journal_" : "centli_个人_") + stamp + ".json";
    a.click();
    URL.revokeObjectURL(url);
    showToast("已导出 Centli JSON");
  }

  function importJSON() {
    const input = document.createElement("input");
    input.type = "file";
    input.accept = "application/json,.json";
    input.onchange = () => {
      const file = input.files && input.files[0];
      if (!file) return;
      const reader = new FileReader();
      reader.onload = () => {
        try {
          const parsed = JSON.parse(reader.result);
          if (parsed.format !== "centli-export") {
            showToast("不是 centli-export 格式");
            return;
          }
          bundle = parsed;
          state.bundle = parsed;
          saveState();
          renderAll();
          showToast("导入成功");
        } catch (err) {
          showToast("JSON 解析失败");
        }
      };
      reader.readAsText(file);
    };
    input.click();
  }

  function previewJSON() {
    bundle.exported_at = new Date().toISOString();
    bundle.settings.hide_amount = hideAmounts ? "true" : "false";
    openModal(`
      <div class="section__title" style="margin-bottom:10px">Centli JSON 格式预览</div>
      <pre style="max-height:360px;overflow:auto;font-size:10.5px;line-height:1.5;color:var(--ink-2);margin:0">${esc(JSON.stringify(bundle, null, 2).slice(0, 3000))}…</pre>`);
  }

  function resetData() {
    openModal(`
      <div class="section__title" style="margin-bottom:10px">重置演示数据？</div>
      <div class="muted">会清除当前所有改动，恢复到初始演示账本。</div>
      <div style="display:flex;gap:8px;margin-top:14px">
        <button class="btn-soft" data-action="cancel-reset" style="flex:1;padding:11px;border-radius:13px;font-weight:700">取消</button>
        <button class="btn-danger" data-action="confirm-reset" style="flex:1;padding:11px;border-radius:13px;font-weight:700">重置</button>
      </div>`);
  }

  function pendingConfirm(id) {
    const p = pendingList().find((x) => x.id === id);
    if (!p) return;
    const now = Date.now();
    bundle.transactions.push({
      id: uid("txn"),
      ledgerId: ledger().id,
      type: p.direction === "in" ? "in" : "out",
      amountMinor: p.amountMinor || 0,
      currency: p.currency || "CNY",
      accountId: p.suggestedAccountId || accounts()[0].id,
      toAccountId: null,
      categoryId: p.suggestedCategoryId || null,
      note: p.note || null,
      tags: null,
      happenAt: p.happenAt || now,
      includeInStat: 1,
      includeInBudget: 1,
      transferGroupId: null,
      fxRate: null,
      toAmountMinor: null,
      source: "notification",
      pendingId: p.id,
      occurrenceKey: null,
      parentId: null,
      subTypeId: null,
      createdAt: now,
      updatedAt: now,
      deletedAt: null,
    });
    p.status = "confirmed";
    p.updatedAt = now;
    saveState();
    renderAll();
    showToast("已入账");
  }

  function pendingIgnore(id) {
    const p = pendingList().find((x) => x.id === id);
    if (!p) return;
    p.status = "ignored";
    p.updatedAt = Date.now();
    saveState();
    renderAll();
    showToast("已忽略");
  }

  function scrollPendingTo() {
    const el = $(".pending");
    if (el) el.scrollIntoView({ behavior: "smooth", block: "center" });
  }

  function esc(str) {
    return String(str == null ? "" : str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function escAttr(str) {
    return esc(str);
  }

  function donutSVG(data, size, colors) {
    const stroke = 10;
    const r = (size - stroke) / 2;
    const c = size / 2;
    const total = data.reduce((s, d) => s + d.value, 0) || 1;
    let offset = 0;
    let acc = 0;
    const circles = data
      .map((d, i) => {
        const frac = d.value / total;
        const dash = Math.max(0, frac * 2 * Math.PI * r - 1.5);
        const color = (colors && colors[i]) || d.color || "rgba(255,255,255,0.5)";
        const circle = `<circle cx="${c}" cy="${c}" r="${r}" fill="none" stroke="${color}" stroke-width="${stroke}" stroke-linecap="butt" stroke-dasharray="${dash} ${2 * Math.PI * r}" stroke-dashoffset="${-offset}" transform="rotate(-90 ${c} ${c})"></circle>`;
        offset += frac * 2 * Math.PI * r;
        acc += d.value;
        return circle;
      })
      .join("");
    return `<svg viewBox="0 0 ${size} ${size}" width="${size}" height="${size}">${circles}<circle cx="${c}" cy="${c}" r="${r - stroke / 2 - 1}" fill="none" stroke="rgba(0,0,0,0.04)" stroke-width="1"></circle></svg>`;
  }

  let statsMode = "month";
  let statsKind = "out";
  let statsCustomStart = todayMidnight - 30 * 86400000;
  let statsCustomEnd = todayMidnight;

  function chooseCustomRange() {
    openModal(`
      <div class="section__title" style="margin-bottom:10px">自定义区间</div>
      <label class="muted" style="font-size:12px">开始日期</label>
      <input id="custom-start" type="date" value="${isoDay(statsCustomStart)}" style="width:100%;margin:6px 0 10px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      <label class="muted" style="font-size:12px">结束日期</label>
      <input id="custom-end" type="date" value="${isoDay(statsCustomEnd)}" style="width:100%;margin:6px 0 12px;padding:11px;border-radius:13px;border:1px solid var(--line);background:var(--paper-2);color:var(--ink);font-family:inherit" />
      <button class="btn-strong" data-action="confirm-custom" style="width:100%;padding:12px;border-radius:13px;font-weight:700">查看区间</button>`);
  }

  function handleAction(action, el) {
    const id = el.dataset.id;
    const type = el.dataset.type;
    if (journal?.action(action, el)) return;
    switch (action) {
      case "tab":
        currentTab = el.dataset.tab;
        renderAll();
        break;
      case "month-prev":
        viewMonth = new Date(viewMonth.getFullYear(), viewMonth.getMonth() - 1, 1);
        renderAll();
        break;
      case "month-next":
        viewMonth = new Date(viewMonth.getFullYear(), viewMonth.getMonth() + 1, 1);
        renderAll();
        break;
      case "toggle-hide":
        hideAmounts = !hideAmounts;
        state.prefs.hideAmounts = hideAmounts;
        renderAll();
        break;
      case "toggle-theme":
        theme = theme === "dark" ? "light" : "dark";
        state.prefs.theme = theme;
        renderAll();
        break;
      case "open-pending":
        scrollPendingTo();
        break;
      case "pending-confirm":
        pendingConfirm(id);
        break;
      case "pending-ignore":
        pendingIgnore(id);
        break;
      case "quick-add":
        openBook(journal ? journal.draft(type) : { type });
        break;
      case "open-txn":
        if (journal) closeModal();
        openTxnDetail(id);
        break;
      case "open-account":
        openAccountDetail(id);
        break;
      case "open-search":
        openSearch();
        break;
      case "add-account":
        openAddAccountModal();
        break;
      case "open-budget":
        openBudgetModal();
        break;
      case "open-categories":
        openCategoriesModal();
        break;
      case "export-json":
        exportJSON();
        break;
      case "import-json":
        importJSON();
        break;
      case "preview-json":
        previewJSON();
        break;
      case "reset-data":
        resetData();
        break;
      case "cancel-reset":
        closeModal();
        break;
      case "confirm-reset":
        state = { bundle: seedBundle(), prefs: { hideAmounts: false, theme: "light" } };
        bundle = state.bundle;
        hideAmounts = false;
        theme = "light";
        viewMonth = new Date(nowYear, nowMonth, 1);
        closeModal();
        renderAll();
        showToast("已重置演示数据");
        break;
      case "close-book":
        closeBook();
        break;
      case "book-type":
        book.type = type;
        book.categoryId = null;
        renderBookSheet();
        break;
      case "book-clear":
        book.expr = "";
        renderBookSheet();
        break;
      case "book-quick":
        book.expr = book.expr ? book.expr + "+" + el.dataset.amount : el.dataset.amount;
        renderBookSheet();
        break;
      case "pick-category":
        book.categoryId = id;
        renderBookSheet();
        break;
      case "pick-account":
        openAccountPicker(el.dataset.role);
        break;
      case "choose-account": {
        const role = el.dataset.role;
        if (role === "from") book.accountId = id;
        else book.toAccountId = id;
        closeModal();
        renderBookSheet();
        break;
      }
      case "pick-date":
        openDatePicker();
        break;
      case "confirm-date": {
        const d = $("#modal-date").value;
        const t = $("#modal-time").value || "12:00";
        const dt = new Date(d + "T" + t + ":00");
        if (!isNaN(dt.getTime())) book.date = dt.getTime();
        closeModal();
        renderBookSheet();
        break;
      }
      case "key":
        handleKey(el.dataset.key);
        break;
      case "save-txn":
        saveTransaction(false);
        break;
      case "save-txn-continue":
        saveTransaction(true);
        break;
      case "edit-txn": {
        const t = activeTxns().find((x) => x.id === id);
        if (!t) break;
        closeSheet("detail-sheet");
        openBook({
          editId: t.id,
          type: t.type,
          expr: (t.amountMinor / 100).toString(),
          categoryId: t.categoryId,
          accountId: t.accountId,
          toAccountId: t.toAccountId,
          date: t.happenAt,
          note: t.note || "",
        });
        break;
      }
      case "copy-txn": {
        const t = activeTxns().find((x) => x.id === id);
        if (!t) break;
        closeSheet("detail-sheet");
        openBook({
          type: t.type,
          categoryId: t.categoryId,
          accountId: t.accountId,
          toAccountId: t.toAccountId,
          note: t.note || "",
        });
        break;
      }
      case "delete-txn": {
        const t = activeTxns().find((x) => x.id === id);
        if (!t) break;
        t.deletedAt = Date.now();
        saveState();
        closeSheet();
        renderAll();
        showToast(journal ? "已删除这笔账单" : "已删除（可在回收站找回）");
        break;
      }
      case "adjust-opening":
        openAdjustOpening(id);
        break;
      case "save-opening": {
        const a = accountById(id);
        const v = Number($("#opening-input").value) || 0;
        a.openingBalanceMinor = Math.round(v * 100);
        a.updatedAt = Date.now();
        closeModal();
        renderAll();
        showToast("已更新期初余额");
        break;
      }
      case "archive-account": {
        const a = accountById(id);
        a.archived = a.archived === 1 ? 0 : 1;
        a.updatedAt = Date.now();
        closeSheet();
        renderAll();
        showToast(a.archived === 1 ? "账户已归档" : "已取消归档");
        break;
      }
      case "save-budget": {
        const yearMonth = isoDay(journalFactory ? viewMonth : today).slice(0, 7);
        const foodId = foodBudgetCategory();
        const totalVal = Math.round((Number($("#budget-total-input").value) || 0) * 100);
        const foodVal = Math.round((Number($("#budget-food-input")?.value) || 0) * 100);
        if (![totalVal, foodVal].every((v) => Number.isSafeInteger(v) && v >= 0)) {
          showToast("请输入有效的预算金额");
          break;
        }
        let total = bundle.budgets.find((b) => b.yearMonth === yearMonth && b.categoryId === "");
        if (total) Object.assign(total, { amountMinor: totalVal, updatedAt: Date.now() });
        else bundle.budgets.push({ id: uid("budget"), ledgerId: ledger().id, yearMonth, categoryId: "", amountMinor: totalVal, createdAt: Date.now(), updatedAt: Date.now() });
        const food = bundle.budgets.find((b) => b.yearMonth === yearMonth && b.categoryId === foodId);
        if (food) Object.assign(food, { amountMinor: foodVal, updatedAt: Date.now() });
        else if (foodId && foodVal > 0) bundle.budgets.push({ id: uid("budget"), ledgerId: ledger().id, yearMonth, categoryId: foodId, amountMinor: foodVal, createdAt: Date.now(), updatedAt: Date.now() });
        closeModal();
        renderAll();
        showToast("预算已保存");
        break;
      }
      case "add-category": {
        const name = ($("#new-cat-name").value || "").trim();
        if (!name) {
          showToast("请输入分类名称");
          break;
        }
        const kind = el.dataset.kind;
        bundle.categories.push({
          id: uid("cat"),
          ledgerId: ledger().id,
          name,
          parentId: null,
          kind,
          icon: null,
          sortOrder: categories(kind).length,
          archived: 0,
          createdAt: Date.now(),
        });
        closeModal();
        renderAll();
        showToast("分类已添加");
        break;
      }
      case "delete-category": {
        const c = bundle.categories.find((x) => x.id === id);
        if (c) c.archived = 1;
        closeModal();
        renderAll();
        showToast("分类已归档");
        break;
      }
      case "create-account": {
        const name = ($("#new-account-name").value || "").trim();
        if (!name) {
          showToast("请输入账户名称");
          break;
        }
        const opening = Math.round((Number($("#new-account-opening").value) || 0) * 100);
        const atype = $("#new-account-type").value;
        const ts = Date.now();
        bundle.accounts.push({
          id: uid("acct"),
          ledgerId: ledger().id,
          name,
          currency: "CNY",
          type: atype,
          icon: null,
          openingBalanceMinor: opening,
          sortOrder: accounts().length,
          archived: 0,
          createdAt: ts,
          updatedAt: ts,
        });
        closeModal();
        renderAll();
        showToast("账户已创建");
        break;
      }
      case "stats-mode":
        statsMode = el.dataset.mode;
        if (statsMode === "custom") chooseCustomRange();
        else renderAll();
        break;
      case "confirm-custom": {
        const start = new Date($("#custom-start").value + "T00:00:00").getTime();
        const end = new Date($("#custom-end").value + "T23:59:59").getTime();
        if (isNaN(start) || isNaN(end) || start > end) {
          showToast("区间无效");
          break;
        }
        statsCustomStart = start;
        statsCustomEnd = end;
        closeModal();
        renderAll();
        break;
      }
      case "stats-kind":
        statsKind = el.dataset.kind;
        renderAll();
        break;
      case "noop":
        showToast("演示原型暂只保留一个账本");
        break;
      default:
        break;
    }
  }

  document.addEventListener("click", (e) => {
    const actionEl = e.target.closest("[data-action]");
    if (actionEl) {
      handleAction(actionEl.dataset.action, actionEl);
    }
  });

  function journalState() {
    return { bundle, currentTab, viewMonth, hideAmounts };
  }
  const journal = journalFactory?.({
    $, esc, isoDay, dayHeader, timeLabel, monthRange, amountText, groupByDay,
    activeTxns, categoryById, accountById, sumByType, pendingList, budgetTotal,
    openModal, closeModal, openBook, pendingIgnore, state: journalState,
    refresh: renderAll,
    setMonth(date) { viewMonth = new Date(date.getFullYear(), date.getMonth(), 1); renderAll(); },
    renderTab(tab) { ({ stats: renderStats, assets: renderAssets, me: renderMe })[tab](); },
  });

  if (!journal) $("#tab-add").addEventListener("click", () => openBook());
  $("#backdrop").addEventListener("click", () => {
    if (journal && $("#modal").classList.contains("is-open")) { closeModal(); return; }
    closeSheet();
    closeModal();
  });

  if (journal) document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && $("#backdrop").classList.contains("is-open")) {
      $("#backdrop").click();
    } else if (book.open && !$("#modal").classList.contains("is-open") &&
      !event.ctrlKey && !event.metaKey && !event.altKey &&
      !event.target.closest("input, textarea, select, [contenteditable]")) {
      const key = event.key === "Backspace" ? "back" : event.key;
      if (/^[0-9.+-]$/.test(key) || key === "back") {
        event.preventDefault();
        handleKey(key);
      }
    }
  });

  const clock = $("#statusbar-clock");
  function tickClock() {
    const d = new Date();
    clock.textContent = String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0");
  }
  if (clock) {
    tickClock();
    setInterval(tickClock, 30000);
  }

  renderAll();
})();
