plugin = {
  id          = "static-stocks",
  name        = "Static Stocks",
  version     = "3.5.9",
  description = "Stock board for Static: portfolio, prices and trends, market wire, advice, ticker and an inspector pane. Optional: /sstocks on explicitly enables it; /sstocks off stops it.",
}

-- Plugin enablement is NOT player consent: package upgrades may re-enable it.
-- Only this separate, explicitly written preference can start the Stocks UI.
local stocksEnabled = false
local stockTimers, stockEpoch = {}, 0
local activateStocks, stopStocks
local function stockKillTimer(id)
  if id then killTimer(id); stockTimers[id] = nil end
end
local function stockTimer(seconds, callback, repeating)
  if not stocksEnabled then return nil end
  local epoch, id = stockEpoch, false
  id = tempTimer(seconds, function()
    if not repeating then stockTimers[id] = nil end
    if stocksEnabled and epoch == stockEpoch then callback() end
  end, repeating)
  if id then stockTimers[id] = true end
  return id
end

local function stockWidgetEvent(id, event, callback)
  registerWidgetEvent(id, event, function(...)
    if stocksEnabled then return callback(...) end
  end)
end

-- Timing settings: sstocks set <name> <number>.  Display settings: the board's menu, or sstocks settings.
local CFG = { pollMin = 10, portfolioMin = 60, walkDelay = 15, lobbyDelay = 3, tradeGap = 1.5,
              cashBuffer = 5, feeRate = 0.007 }

local S = { quotes = {}, names = {}, sectors = {}, sectorOf = {}, holdings = {}, totals = {},
            news = {}, feed = {}, cash = nil, economy = nil, fuel = nil, lastUpdate = nil,
            breadth = {}, run = {}, upd = {}, events = {}, wire = { n = 0, at = nil } }
local cap, queue = nil, {}
local finish
-- True only once the in-game prompt (H:.../...) has been seen on this connection. Until then the
-- plugin sends nothing at all, so it can never type into the name or password prompt.
local loggedIn = false
local startPolling
local board, boardReady = nil, false
local PREFS = { pages = { market = true, holdings = true, advice = true, news = true, sectors = true, movers = true }, order = { "holdings", "advice", "news", "movers", "sectors", "market" }, pin = nil, lanes = 1, open = "movers", v = 3,
  speed = "normal", tickerOut = false, tickerSlim = false, inspMode = "popup", hideBlanks = false }
local plan, adviceLines = nil, {}
local pollTimer, portTimer

local function nowMs() return getCurrentTime() end
local function num(s) return tonumber((string.gsub(tostring(s or ""), ",", ""))) end
local function fee(cost) return math.max(1, math.ceil(cost * CFG.feeRate)) end
local function say(msg) utilprint("$x214[Stocks]$n " .. msg) end
local function save()
  saveTable("state", { quotes = S.quotes, names = S.names, sectors = S.sectors, sectorOf = S.sectorOf,
    news = S.news, feed = S.feed, economy = S.economy,
    fuel = S.fuel, lastUpdate = S.lastUpdate, every = S.every, breadth = S.breadth, run = S.run, upd = S.upd, events = S.events, wire = S.wire,
    research = S.research })
  saveTable("cfg", CFG)
  saveTable("prefs", PREFS)
end

---------------------------------------------------------------- price timing
-- How often prices move: the game says so at the foot of STOCKS ("Prices update every game
-- hour (20 real minutes)"), and that line is read on every check. The wire's breadth report
-- only appears every few updates, so it is used to line up the clock, not to measure the gap.
local function interval()
  local m = tonumber(S.every)
  if m and m >= 5 and m <= 240 then return m * 60000 end
  return 1200000
end
-- exact = announced on the wire (true time); otherwise noticed by a price check (late by up to one check).
local function markUpdate(ts, exact)
  S.upd = S.upd or {}
  local u = S.upd
  local last = u[#u]
  if last and ts - last[1] < 300000 then
    if exact and not last[2] then last[1], last[2] = ts, true; S.lastUpdate = ts end
    return
  end
  u[#u + 1] = { ts, exact and true or false }
  while #u > 12 do table.remove(u, 1) end
  S.lastUpdate = ts
end
local function nextUpdateAt()
  if not S.lastUpdate then return nil end
  local iv = interval()
  local t = S.lastUpdate + iv
  local now = nowMs()
  if t < now then t = t + math.ceil((now - t) / iv) * iv end
  return t
end
local function minsLeft()
  local t = nextUpdateAt(); if not t then return nil end
  return math.ceil((t - nowMs()) / 60000)
end

---------------------------------------------------------------- news mood
local BAD  = { "faces", "delay", "decline", "setback", "weaker", "disappointing", "dispute", "loss",
               "recall", "shortfall", "lawsuit", "downgrade", "cut" }
local GOOD = { "wins", "secures", "receives", "improved", "strong", "successful", "record",
               "clearance", "approval", "expands", "opens" }
local function mood(text)
  local words = {}
  for w in string.gmatch(string.lower(text or ""), "%a+") do words[w] = true end
  local function has(list)
    for _, w in ipairs(list) do
      if words[w] or words[w .. "s"] or words[w .. "d"] or words[w .. "ed"] then return true end
    end
    return false
  end
  if has(BAD) then return "bad" end
  if has(GOOD) then return "good" end
  return "unclear"
end

---------------------------------------------------------------- streaks
-- A streak is counted from our own price history, one step per price update. When the wire
-- states a run ("Run: 5 consecutive winning intervals") that number is the starting point and
-- later updates keep counting from it, so it no longer sticks at the last number the wire printed.
local function streakOf(t)
  local q = S.quotes[t]; if not q then return 0 end
  local h, base = q.h or {}, S.run and S.run[t]
  local cur, from = 0, 2
  if base then
    cur, from = base[1], #h + 1
    for i = 1, #h do if h[i][1] > base[2] + 300000 then from = i; break end end
  end
  for i = math.max(from, 2), #h do
    local d = h[i][2] - h[i - 1][2]
    if d > 0 then cur = (cur > 0) and (cur + 1) or 1
    elseif d < 0 then cur = (cur < 0) and (cur - 1) or -1 end
  end
  return cur
end

---------------------------------------------------------------- UI push
-- Title bar hidden while still movable = MudForge lays an invisible 20px drag strip over the top
-- edge, and the ⚙️ cog sits in the top-right corner. The board shifts its buttons clear of both.
local function chromeState()
  local chrome = { strip = false, cog = false }
  if board then
    local ok, ws = pcall(getWidgetSettings, board)
    local ap = ok and type(ws) == "table" and ws.appearance or {}
    if type(ap) ~= "table" then ap = {} end
    local noTitle = (ap.showTitleBar == false) or (PREFS.locked and true or false)
    local movable = ap.movable ~= false and not PREFS.locked
    chrome.strip = noTitle and movable
    chrome.cog = noTitle
  end
  return chrome
end

local function snapshot()
  local q, h, sec, nw, H = {}, {}, {}, {}, {}
  local keys = {}
  for t in pairs(S.quotes) do keys[#keys + 1] = t end
  table.sort(keys)
  for _, t in ipairs(keys) do
    local x = S.quotes[t]
    local own = S.holdings[t] and S.holdings[t].shares > 0
    q[#q + 1] = { t = t, p = x.price, ch = x.change or "", own = own, name = x.name, risk = x.risk,
                  sec = S.sectorOf[t], streak = streakOf(t) }
    H[t] = x.h or {}
  end
  for t, x in pairs(S.holdings) do
    local p = S.quotes[t] and S.quotes[t].price
    local val = p and x.shares * p or x.value
    local q = S.quotes[t] or {}
    local sec = S.sectorOf[t]
    h[#h + 1] = { t = t, shares = x.shares, cost = x.cost, value = val,
                  gain = (val / math.max(x.cost, 1) - 1) * 100,
                  name = q.name, price = p, risk = q.risk, ch = q.change,
                  policy = x.policy, rate = x.rate, capPer = x.capPer,
                  sec = sec, cond = sec and S.sectors[sec] and S.sectors[sec].cond or nil,
                  streak = streakOf(t) }
  end
  table.sort(h, function(a, b) return a.value > b.value end)
  for name, x in pairs(S.sectors) do
    local tk, own = {}, 0
    for t, sn in pairs(S.sectorOf) do
      if sn == name then tk[#tk + 1] = t; if S.holdings[t] and S.holdings[t].shares > 0 then own = own + 1 end end
    end
    table.sort(tk)
    sec[#sec + 1] = { name = name, cond = x.cond, tk = tk, own = own }
  end
  table.sort(sec, function(a, b) return a.name < b.name end)
  for i = #S.news, math.max(1, #S.news - 5), -1 do
    local n = S.news[i]
    nw[#nw + 1] = { t = n.t, mood = n.mood, text = n.text, mins = math.floor((nowMs() - n.at) / 60000) }
  end
  local mv = {}
  for _, x in ipairs(q) do mv[#mv + 1] = { t = x.t, ch = tonumber(x.ch) or 0, p = x.p } end
  table.sort(mv, function(a, b) return math.abs(a.ch) > math.abs(b.ch) end)
  local top = {}
  for i = 1, #mv do top[i] = mv[i] end
  local fd = {}
  for i = #S.feed, math.max(1, #S.feed - 11), -1 do fd[#fd + 1] = S.feed[i] end
  local adv, dec = 0, 0
  for _, x in ipairs(mv) do if x.ch > 0 then adv = adv + 1 elseif x.ch < 0 then dec = dec + 1 end end
  local notes = {}
  local strong, weak = {}, {}
  for _, x in ipairs(sec) do
    if x.cond == "Strong" or x.cond == "Strengthening" then strong[#strong + 1] = x.name end
    if x.cond == "Softening" or x.cond == "Weakening" or x.cond == "Weak" then weak[#weak + 1] = x.name end
  end
  if #strong > 0 then notes[#notes + 1] = { kind = "buy", text = "Looks good: " .. table.concat(strong, ", ") } end
  if #weak > 0 then notes[#notes + 1] = { kind = "sell", text = "Looks bad: " .. table.concat(weak, ", ") } end
  local ups, downs = {}, {}
  for _, x in ipairs(mv) do
    if x.ch > 0 and #ups < 3 then ups[#ups + 1] = x.t .. " +" .. x.ch .. "%" end
    if x.ch < 0 and #downs < 3 then downs[#downs + 1] = x.t .. " " .. x.ch .. "%" end
  end
  local upL, dnL = {}, {}
  for _, x in ipairs(mv) do
    if x.ch > 0 and #upL < 4 then upL[#upL + 1] = { t = x.t, ch = x.ch } end
    if x.ch < 0 and #dnL < 4 then dnL[#dnL + 1] = { t = x.t, ch = x.ch } end
  end
  local pend, pats = {}, {}
  if #ups > 0 then notes[#notes + 1] = { kind = "buy", text = "Rising: " .. table.concat(ups, ", ") } end
  if #downs > 0 then notes[#notes + 1] = { kind = "sell", text = "Falling: " .. table.concat(downs, ", ") } end
  for i = #S.news, 1, -1 do
    local n = S.news[i]
    if nowMs() - n.at < 1500000 then
      notes[#notes + 1] = { kind = n.mood == "bad" and "sell" or (n.mood == "good" and "buy" or "hold"),
                            text = "Pending news " .. n.t .. ": " .. n.text }
      pend[#pend + 1] = { t = n.t, mood = n.mood, text = n.text }
    end
  end
  local streaky = {}
  for _, x in ipairs(q) do if math.abs(x.streak) >= 4 then streaky[#streaky + 1] = { x.t, x.streak } end end
  table.sort(streaky, function(a, b) return math.abs(a[2]) > math.abs(b[2]) end)
  if #streaky > 0 then
    local parts = {}
    for i = 1, math.min(4, #streaky) do parts[i] = streaky[i][1] .. (streaky[i][2] > 0 and " +" or " ") .. streaky[i][2] end
    notes[#notes + 1] = { kind = "info", text = "Streaks (updates): " .. table.concat(parts, ", ") }
    for i = 1, math.min(4, #streaky) do
      pats[#pats + 1] = { kind = streaky[i][2] > 0 and "buy" or "sell", t = streaky[i][1],
        text = (streaky[i][2] > 0 and "up " or "down ") .. math.abs(streaky[i][2]) .. " updates in a row" }
    end
  end
  local B = S.breadth
  if #B >= 3 then
    local up = 0
    for i = #B - 2, #B do if B[i][2] > B[i][3] then up = up + 1 end end
    if up == 3 then notes[#notes + 1] = { kind = "buy", text = "Breadth positive 3 readings in a row" }; pats[#pats + 1] = notes[#notes]
    elseif up == 0 then notes[#notes + 1] = { kind = "sell", text = "Breadth negative 3 readings in a row" }; pats[#pats + 1] = notes[#notes] end
  end
  local leaders = {}
  for i = math.max(1, #B - 5), #B do
    local t = B[i][5]; if t ~= "" then leaders[t] = (leaders[t] or 0) + 1 end
    local d = B[i][7]; if d ~= "" then leaders[d] = (leaders[d] or 0) - 1 end
  end
  for t, n in pairs(leaders) do
    if n >= 2 then notes[#notes + 1] = { kind = "buy", text = t .. " led gains " .. n .. "x recently" }; pats[#pats + 1] = { kind = "buy", t = t, text = "led gains " .. n .. "x recently" }
    elseif n <= -2 then notes[#notes + 1] = { kind = "sell", text = t .. " led declines " .. (-n) .. "x recently" }; pats[#pats + 1] = { kind = "sell", t = t, text = "led declines " .. (-n) .. "x recently" } end
  end
  local moodTxt = (#mv == 0) and "" or (adv > dec * 1.5 and "broad rally" or (dec > adv * 1.5 and "broad selloff" or "mixed"))
  local font = board and getWidgetFont(board) or nil
  local lb = S.breadth[#S.breadth]
  local chrome = chromeState()
  return { chrome = chrome, market = { adv = #mv > 0 and adv or nil, dec = dec, mood = moodTxt, notes = notes,
                      good = strong, bad = weak, up = upL, down = dnL, pending = pend, patterns = pats,
                      wire = lb and { adv = lb[2], dec = lb[3], best = lb[5], bestp = lb[6], worst = lb[7], worstp = lb[8],
                                      mins = math.floor((nowMs() - lb[1]) / 60000) } or nil },
           font = font and { family = font.family, size = font.size } or nil,
           quotes = q, holdings = h, sectors = sec, news = nw, movers = top, feed = fd,
           cash = S.cash, economy = S.economy, fuel = S.fuel, next = nextUpdateAt(), now = nowMs(),
           every = math.floor(interval() / 60000 + 0.5), port = S.port or {},
           research = S.research or {}, awards = S.awards or {}, trades = S.trades or {},
           recent = (function()
             local r = {}
             for t, ev in pairs(S.events) do for _, e in ipairs(ev) do r[#r + 1] = { t = t, at = e[1], text = e[2] } end end
             table.sort(r, function(a, b) return a.at > b.at end)
             local out = {}
             for i = 1, math.min(12, #r) do out[i] = { t = r[i].t, text = r[i].text, mins = math.floor((nowMs() - r[i].at) / 60000) } end
             return out
           end)(),
           hist = H, breadth = S.breadth, events = S.events, wire = S.wire,
           advice = adviceLines, hasPlan = plan and (#plan.sells + #plan.buys > 0) or false, prefs = PREFS }
end

local pop, popReady, popShown = nil, false, false
local ticker, tickerReady, panel, panelReady, panelWant = nil, false, nil, false, nil
local function push()
  if not stocksEnabled then return end
  local snap = snapshot()
  if board and boardReady then sendWidgetMessage(board, snap) end
  if ticker and tickerReady and PREFS.tickerOut then sendWidgetMessage(ticker, snap) end
  if pop and popReady and popShown then sendWidgetMessage(pop, { snap = snap }) end
  if panel and panelReady and PREFS.inspMode == "panel" then sendWidgetMessage(panel, { snap = snap, panel = true }) end
end

---------------------------------------------------------------- parsing (runs on clean text)
-- Timestamped price history, one point per price update (kept ~3 days).
local function record(t, price)
  local q = S.quotes[t]; if not q or not price then return end
  q.h = q.h or {}
  local last = q.h[#q.h]
  if last and math.abs(last[2] - price) < 0.001 then return end
  if last and nowMs() - last[1] < 300000 then last[1], last[2] = nowMs(), price   -- same update, refine
  else q.h[#q.h + 1] = { nowMs(), price } end
  while #q.h > 216 do table.remove(q.h, 1) end
  q.hist = {}
  for i = math.max(1, #q.h - 11), #q.h do q.hist[#q.hist + 1] = q.h[i][2] end
end
local function onQuote(t, name, price, risk, change)
  local q = S.quotes[t] or { hist = {}, h = {} }
  if q.price and math.abs(q.price - price) > 0.001 then markUpdate(nowMs(), false) end
  q.price, q.name, q.risk, q.change = price, name, risk, change
  S.quotes[t], S.names[name] = q, t
  record(t, price)
end

local PARSE = {}
function PARSE.stocks(l)
  local t, name, p, risk, ch = string.match(l, "^(%u%u%u)%s+(.-)%s+%$([%d%.,]+)%s+(.-)%s+([%+%-][%d%.]+)%%%s*$")
  if t then onQuote(t, name, num(p), risk, ch) return true end
  local eco, fuel = string.match(l, "^Economy:%s*(%a+)%s*|%s*Fuel%-cost pressure:%s*(%a+)")
  if eco then S.economy, S.fuel = eco, fuel return true end
  local mins = string.match(l, "^Prices update.-%((%d+) real minutes?%)")
  if mins then S.every = tonumber(mins) return true end
  return string.find(l, "^Stock Exchange") or string.find(l, "^Ticker%s+Company") or
         string.find(l, "^Prices update") or string.find(l, "^STOCK RESEARCH") or string.find(l, "^STOCK SECTORS")
end
function PARSE.sectors(l)
  local sec, cond = string.match(l, "^(%a[%a ]-)%s+|%s+(%a+)%s*$")
  if sec then cap.cur = sec; S.sectors[sec] = { cond = cond } return true end
  if cap.cur and string.match(l, "^%s+%u%u%u[%u%s]*$") then
    for t in string.gmatch(l, "%u%u%u") do S.sectorOf[t] = cap.cur end
    return true
  end
  local eco = string.match(l, "^Economy:%s*(%a+)"); if eco then S.economy = eco return true end
  local fuel = string.match(l, "^Fuel%-cost pressure:%s*(%a+)"); if fuel then S.fuel = fuel return true end
  return string.find(l, "^Industry Report")
end
local PORT_LINES = { "^%s*[%+%-]?%$[%d,]+%s*%([%+%-]?[%d%.]+%%%)", "^Investment Portfolio", "^Realized gain", "^Dividend schedule", "^Next dividend",
  "^Lifetime dividend", "^Accumulated fractional", "^Your holdings", "^%s+Dividend policy",
  "^%s+[%+%-]%$", "^Holding gains", "^PORTFOLIO HISTORY", "^You have no", "^%s*%(carried" }
function PARSE.portfolio(l)
  local name, t = string.match(l, "^(.-) %((%u%u%u)%)%s*$")
  if t then cap.cur = t; cap.new[t] = { shares = 0, cost = 0, value = 0 } return true end
  local sh, cost = string.match(l, "^%s+(%d+) shares%s+|%s+Cost %$([%d,]+)")
  if sh and cap.cur then cap.new[cap.cur].shares, cap.new[cap.cur].cost = num(sh), num(cost) return true end
  local pol = string.match(l, "^%s+Dividend policy:%s*(.-)%s*$")
  if pol and cap.cur then
    local rate = string.match(pol, "up to ([%d%.]+)%%")
    cap.new[cap.cur].rate = tonumber(rate)                       -- nil = pays nothing
    cap.new[cap.cur].capPer = tonumber(string.match(pol, "capped at %$([%d%.]+) per share"))
    cap.new[cap.cur].policy = rate and ("up to " .. rate .. "% per payout") or "keeps earnings (no dividend)"
    return true
  end
  cap.port = cap.port or {}
  local sign, amt = string.match(l, "^Realized gain/loss:%s*([%+%-]?)%$([%d,%.]+)")
  if amt then cap.port.realized = (sign == "-" and -1 or 1) * num(amt) return true end
  local nd = string.match(l, "^Next dividend distribution:%s*(.-)%s*%(")
  if nd then
    local secs = (tonumber(string.match(nd, "(%d+)d")) or 0) * 86400 + (tonumber(string.match(nd, "(%d+)h")) or 0) * 3600 +
                 (tonumber(string.match(nd, "(%d+)m")) or 0) * 60 + (tonumber(string.match(nd, "(%d+)s")) or 0)
    cap.port.divAt = nowMs() + secs * 1000
    return true
  end
  local every = string.match(l, "^Dividend schedule:%s*(.-)%.?%s*$"); if every then cap.port.divEvery = every return true end
  local life = string.match(l, "^Lifetime dividend income credited:%s*%$([%d,%.]+)"); if life then cap.port.divLife = num(life) return true end
  local frac = string.match(l, "^Accumulated fractional dividends:%s*%$([%d,%.]+)"); if frac then cap.port.divFrac = num(frac) return true end
  local val = string.match(l, "^%s+Value %$([%d,]+)")
  if val and cap.cur then cap.new[cap.cur].value = num(val) return true end
  local tc = string.match(l, "^Total purchase cost:%s*%$([%d,]+)"); if tc then cap.port.cost = num(tc) return true end
  local cv = string.match(l, "^Current value:%s*%$([%d,]+)"); if cv then cap.port.value = num(cv) return true end
  if string.find(l, "^Unrealized gain/loss:") then return true end
  if string.find(l, "^You have no") then cap.none = true return true end
  for _, p in ipairs(PORT_LINES) do if string.find(l, p) then return true end end
  return false
end

-- STOCK RESEARCH <ticker>
function PARSE.research(l)
  local r = cap.r
  if string.find(l, "^Company Research") then cap.r = { perf = {}, reports = {} } return true end
  if not r then return false end
  local t = string.match(l, "^(%u%u%u)%s%s+%S")
  if t then cap.t = cap.t or t return true end
  if string.find(l, "^%s+Price:") or string.find(l, "^%s+Risk:") or string.find(l, "^%s+Change:") then return true end
  local ind = string.match(l, "^%s+Industry:%s*(.-)%s*$"); if ind then r.industry = ind return true end
  local ur = string.match(l, "^%s+Usual risk:%s*(.-)%s*$"); if ur then r.usual = ur; cap.stage = "desc" return true end
  local bc = string.match(l, "^Business conditions:%s*(.-)%s*$"); if bc then r.cond = bc; cap.stage = nil return true end
  if string.find(l, "^Economy:") or string.find(l, "^Dividend schedule:") or string.find(l, "^Next dividend distribution:") then return true end
  local pol = string.match(l, "^Dividend policy:%s*(.-)%s*$")
  if pol then
    local rate = string.match(pol, "up to ([%d%.]+)%%")
    r.policy = rate and ("up to " .. rate .. "% per payout") or "keeps earnings (no dividend)"
    return true
  end
  local ld = string.match(l, "^Last recorded dividend:%s*(.-)%.?%s*$"); if ld then r.lastDiv = ld return true end
  if string.find(l, "^Price performance") then cap.stage = "perf" return true end
  if string.find(l, "^Recent reports") then cap.stage = "reports" return true end
  if string.find(l, "^STOCK HISTORY") then cap.stage = nil return true end
  if cap.stage == "perf" then
    local span, ret = string.match(l, "^%s+(%d+) game%-day return:%s*(.-)%s*$")
    if span then
      r.perf[#r.perf + 1] = { days = tonumber(span), ret = tonumber((string.match(ret, "^([%+%-]?[%d%.]+)%%"))) }
      return true
    end
    local lo, hi = string.match(l, "^%s+Range:%s*%$([%d%.,]+) to %$([%d%.,]+)")
    if lo and r.perf[#r.perf] then r.perf[#r.perf].lo, r.perf[#r.perf].hi = num(lo), num(hi) return true end
  end
  if cap.stage == "reports" and string.find(l, "^%s+%S") then
    local txt = string.gsub(l, "^%s+", "")
    if not string.find(txt, "^No major reports") and #r.reports < 6 then r.reports[#r.reports + 1] = txt end
    return true
  end
  if cap.stage == "desc" and not r.desc and not string.find(l, "^%s") then r.desc = l return true end
  return false
end
-- STOCK HISTORY <ticker>: one line per game hour, which is one price update
function PARSE.history(l)
  if string.find(l, "^PRICE HISTORY") then cap.pts = {} return true end
  if not cap.pts then return false end
  if S.names[l] then cap.t = cap.t or S.names[l] return true end
  local day, hr, p = string.match(l, "^Day (%d+) (%d+):%d+%s+%$([%d%.,]+)")
  if day then cap.pts[#cap.pts + 1] = num(p) return true end
  return false
end
-- STOCK AWARDS
function PARSE.awards(l)
  if string.find(l, "^FINANCIAL ACHIEVEMENTS") then cap.aw = { profit = {}, loss = {} } return true end
  if not cap.aw then return false end
  if string.find(l, "^Realized profits") then cap.side = "profit" return true end
  if string.find(l, "^Realized losses") then cap.side = "loss" return true end
  local tier, amt, name, status = string.match(l, "^%s*(%d+)%s+%$([%d,]+)%s+(.-)%s+%[(.-)%]%s*$")
  if tier and cap.side then
    local list = cap.aw[cap.side]
    list[#list + 1] = { tier = tonumber(tier), amt = num(amt), name = name, status = status }
    return true
  end
  return string.find(l, "^STOCK AWARDS CLAIM") ~= nil
end
-- PORTFOLIO HISTORY [ticker]
function PARSE.trades(l)
  if string.find(l, "^Trade History") then cap.tr = {} return true end
  if not cap.tr then return false end
  if string.find(l, "^Lifetime realized gain/loss:") then cap.full = true return true end
  local side, name, t = string.match(l, "^(%a+) (.-) %((%u%u%u)%)%s*$")
  if t and (side == "Bought" or side == "Sold") then
    cap.tr[#cap.tr + 1] = { side = side, t = t }
    return true
  end
  if S.names[l] then return true end                       -- "PORTFOLIO HISTORY PBR" names the company first
  local cur = cap.tr[#cap.tr]
  if cur then
    local d = string.match(l, "^%s+(%d+ %a+ %d+, %d+:%d+) UTC"); if d then cur.date = d return true end
    local gt = string.match(l, "^%s+Game time (%d+:%d+)"); if gt then cur.game = gt return true end
    local sh, px = string.match(l, "^%s+(%d+) shares @ %$([%d%.,]+)"); if sh then cur.n, cur.px = num(sh), num(px) return true end
    local tot, fee = string.match(l, "^%s+%a+ %$([%d,]+)%s+|%s+Fee %$([%d,]+)"); if tot then cur.total, cur.fee = num(tot), num(fee) return true end
    local oc = string.match(l, "^%s+Original cost %$([%d,]+)"); if oc then cur.orig = num(oc) return true end
    local sg, res, pc = string.match(l, "^%s+([%+%-]?)%$([%d,]+) %(([%+%-]?[%d%.]+)%%%)")
    if res then cur.result = (sg == "-" and -1 or 1) * num(res); cur.pct = tonumber(pc) return true end
  end
  return string.find(l, "^Page %d+ of %d+") ~= nil or string.find(l, "^PORTFOLIO HISTORY") ~= nil
end

local function isPrompt(l) return string.find(l, "^H:%d+/%d+") ~= nil end

---------------------------------------------------------------- quiet polling
local autoAdvice = function() end
-- Commands YOU type (portfolio, stocks, stock sectors) are shown normally but still read,
-- so the board updates from them too. Only the plugin's own quiet checks are hidden.
local userPending = {}
local function startVisible(kind)
  if not stocksEnabled then return end
  cap = { kind = kind, n = 0, new = {}, id = nowMs(), show = true }
  local id = cap.id
  stockTimer(5, function() if cap and cap.id == id then finish() end end)
end
local function userKind(c)
  c = string.lower(string.gsub(tostring(c or ""), "^%s+", ""))
  if string.find(c, "^portfo[lio]*%s*$") then return "portfolio" end
  if string.find(c, "^stocks?%s*$") then return "stocks" end
  if string.find(c, "^stocks? sectors?%s*$") then return "sectors" end
  if string.find(c, "^stocks? research%s+%a+") then return "research" end
  if string.find(c, "^stocks? history%s+%a+") then return "history" end
  if string.find(c, "^stocks? awards%s*$") then return "awards" end
  if string.find(c, "^portfo[lio]*%s+history") then return "trades" end
  return nil
end
finish = function()
  if not cap then return end
  -- Only replace holdings when the listing really came through: at least one holding was read,
  -- or the game said there are none. A cut-off or unrecognised listing leaves them as they were.
  if cap.kind == "portfolio" and (next(cap.new) or cap.none) then
    S.holdings = cap.new
    S.port = cap.port or {}
    S.port.at = nowMs()
  end
  if cap.kind == "research" and cap.r and cap.t then
    cap.r.at = nowMs(); S.research[cap.t] = cap.r
  elseif cap.kind == "history" and cap.t and cap.pts and #cap.pts >= 2 and S.quotes[cap.t] then
    -- The game's own record replaces ours over the hours it covers: one point per update,
    -- the last one being the latest update.
    local q, iv, n = S.quotes[cap.t], interval(), #cap.pts
    local anchor = S.lastUpdate or nowMs()
    if nowMs() - anchor > iv then anchor = anchor + math.floor((nowMs() - anchor) / iv) * iv end
    local first = anchor - (n - 1) * iv
    local h = {}
    for _, e in ipairs(q.h or {}) do if e[1] < first - iv / 2 then h[#h + 1] = e end end
    for i = 1, n do h[#h + 1] = { first + (i - 1) * iv, cap.pts[i] } end
    for _, e in ipairs(q.h or {}) do if e[1] > anchor + iv / 2 then h[#h + 1] = e end end
    while #h > 216 do table.remove(h, 1) end
    q.h = h
    q.seeded = nowMs()
  elseif cap.kind == "awards" and cap.aw and (#cap.aw.profit + #cap.aw.loss) > 0 then
    S.awards = cap.aw
  elseif cap.kind == "trades" and cap.tr and cap.full then
    S.trades = cap.tr
  end
  cap = nil
  autoAdvice()
  save(); push()
  local u = table.remove(userPending, 1)
  if u then startVisible(u) return end
  local nxt = table.remove(queue, 1)
  if nxt then nxt() end
end

local function quiet(kind, cmd, t)
  if not stocksEnabled then return end
  if not loggedIn then return end
  local run = function()
    if not stocksEnabled or not loggedIn then return end
    cap = { kind = kind, n = 0, new = {}, id = nowMs(), t = t }
    local id = cap.id
    stockTimer(5, function() if cap and cap.id == id then finish() end end)
    send(cmd)
  end
  if cap then queue[#queue + 1] = run else run() end
end

local lastPoll, pollCount = 0, 0
local function pollQuotes()
  if not stocksEnabled then return end
  lastPoll = nowMs(); pollCount = pollCount + 1
  quiet("stocks", "stocks")
  if pollCount % 3 == 1 or not next(S.sectors) then quiet("sectors", "stock sectors") end
end
-- Poll once just after each expected price update (every 20 min), not on a fixed clock.
-- A safety check every 30 minutes covers a wrong guess about the timing.
local function pollIfDue()
  if not stocksEnabled then return end
  local nu, now = nextUpdateAt(), nowMs()
  if not nu then
    if now - lastPoll >= CFG.pollMin * 60000 then pollQuotes() end
    return
  end
  local justPassed = nu - interval() + 60000   -- one minute after the last expected update
  if lastPoll < justPassed and now >= justPassed then pollQuotes()
  elseif now - lastPoll >= 1800000 then pollQuotes() end
end
local function pollPortfolio(withAwards)
  if not stocksEnabled then return end
  quiet("portfolio", "portfolio")
  quiet("trades", "portfolio history")
  if withAwards or not S.awards then quiet("awards", "stock awards") end
end
-- Company research and the game's price record, fetched when a company page is opened
-- (at most once per price update per company).
local function ensureResearch(t)
  if not t or not S.quotes[t] then return end
  local r = S.research[t]
  if r and nowMs() - (r.at or 0) < interval() then return end
  S.research[t] = r or {}; S.research[t].at = nowMs()     -- mark now so repeat clicks do not re-ask
  quiet("research", "stock research " .. t, t)
  quiet("history", "stock history " .. t, t)
end
-- One-time top-up after install: a company with almost no tracked prices gets the game's
-- recent record, one request every few seconds.
local seedTimer
local function seedHistory()
  if not stocksEnabled then return end
  if seedTimer then return end
  local todo = {}
  for t, q in pairs(S.quotes) do if #(q.h or {}) < 8 and not q.seeded then todo[#todo + 1] = t end end
  table.sort(todo)
  if #todo == 0 then return end
  seedTimer = stockTimer(4, function()
    local t = table.remove(todo, 1)
    if not t then stockKillTimer(seedTimer); seedTimer = nil return end
    if not cap and #queue == 0 then quiet("history", "stock history " .. t, t) else table.insert(todo, 1, t) end
  end, true)
end

-- Every incoming line passes here first. Returning false hides it.
-- Only lines we recognise as our own poll output are hidden; anything else
-- (combat, tells) shows normally, colours and all.
local handleStock
function onLine(sessionId, raw, clean)
  if not stocksEnabled then return end
  local l = clean or ""
  if string.find(l, "[Stock]", 1, true) then handleStock(l) end
  local cash = string.match(l, "%$([%d,]+) >%s*$")
  if cash and isPrompt(l) then S.cash = num(cash) end
  if not loggedIn and isPrompt(l) then
    loggedIn = true; activateStocks()
  end
  if not cap then return end
  if isPrompt(l) then
    if cap.n > 0 then local shown = cap.show; finish(); if not shown then return false end; return end
    return
  end
  if PARSE[cap.kind](l) then
    cap.n = cap.n + 1
    if cap.kind == "portfolio" then cap.seen = true end
    if not cap.show then return false end
  end
end

---------------------------------------------------------------- live [Stock] channel
local seenAt = {}
local function addEvent(t, text)
  S.events[t] = S.events[t] or {}
  local ev = S.events[t]
  ev[#ev + 1] = { nowMs(), text }
  while #ev > 12 do table.remove(ev, 1) end
end
local function tickerIn(l)
  local best, bl
  for name, t in pairs(S.names) do
    local a = string.find(l, name, 1, true)
    if a and (not bl or #name > bl) then best, bl = t, #name end
  end
  return best
end
handleStock = function(line)
  if not stocksEnabled then return end
  local l = tostring(line or "")
  l = string.gsub(l, "\27%[[%d;]*m", "")
  l = string.gsub(l, "^%[%d+%-%d+%-%d+ [%d:]+ %a*%]%s*", "")
  local key = string.match(l, "%[Stock%].*$")
  if not key then return end
  local now = nowMs()
  local raw = key
  key = string.lower(string.gsub(key, "[^%w%.%%%+%-]", ""))
  if seenAt[key] and now - seenAt[key] < 600000 then return end
  seenAt[key] = now
  for k, at in pairs(seenAt) do if now - at > 600000 then seenAt[k] = nil end end
  S.wire.n = (S.wire.n or 0) + 1; S.wire.at = now
  if PREFS.debug then say("wire: " .. raw) end

  -- breadth: marks a price update
  local adv, dec, unc = string.match(l, "Breadth: (%d+) advancing / (%d+) declining / (%d+) unchanged")
  local summary
  local lastB = S.breadth[#S.breadth]
  if adv and lastB and now - lastB[1] < 300000 then adv = nil end   -- same report seen twice
  if adv then
    markUpdate(now, true)
    local lg, lgp = string.match(l, "%. ([^%.]-) leads gains: ([%+%-][%d%.]+)%%")
    local ld, ldp = string.match(l, "%. ([^%.]-) leads declines: ([%+%-][%d%.]+)%%")
    S.breadth[#S.breadth + 1] = { now, tonumber(adv), tonumber(dec), tonumber(unc),
      lg and (S.names[lg] or lg) or "", tonumber(lgp) or 0, ld and (S.names[ld] or ld) or "", tonumber(ldp) or 0 }
    while #S.breadth > 96 do table.remove(S.breadth, 1) end
    local b = S.breadth[#S.breadth]
    summary = "Breadth " .. adv .. "▲ " .. dec .. "▼" .. (b[5] ~= "" and (" · best " .. b[5] .. " +" .. string.gsub(tostring(b[6]), "^%+", "") .. "%") or "") ..
              (b[7] ~= "" and (" · worst " .. b[7] .. " " .. b[8] .. "%") or "")
    for _, x in ipairs({ { lg, lgp }, { ld, ldp } }) do
      local t = x[1] and S.names[x[1]]
      if t then addEvent(t, (tonumber(x[2]) >= 0 and "Led gains " or "Led declines ") .. x[2] .. "%") end
    end
  end
  -- "Company -0.61%; quote $27.55."
  local qch, qp = string.match(l, "([%+%-][%d%.]+)%%; quote %$([%d,]+%.?%d*)")
  if qch then
    markUpdate(now, true)
    local t = tickerIn(l)
    if t then
      S.quotes[t].price = num(qp); S.quotes[t].change = qch; record(t, num(qp))
      local n = tonumber(string.match(l, "Run: (%d+) consecutive winning")) 
      local nl = tonumber(string.match(l, "Run: (%d+) consecutive losing"))
      local pw = tonumber(string.match(l, "Previous winning run: (%d+)"))
      local pl = tonumber(string.match(l, "Previous losing run: (%d+)"))
      local note
      if n then S.run[t] = { n, now }; note = "win streak " .. n
      elseif nl then S.run[t] = { -nl, now }; note = "losing streak " .. nl
      elseif pw then S.run[t] = { -1, now }; note = "ended " .. pw .. "-update win streak"
      elseif pl then S.run[t] = { 1, now }; note = "ended " .. pl .. "-update losing streak" end
      addEvent(t, qch .. "% to $" .. num(qp) .. (note and (", " .. note) or ""))
      summary = t .. " " .. qch .. "% $" .. num(qp) .. (note and (" · " .. note) or "")
    end
  end
  local body = string.match(l, "%[Stock%]%s*(.*)$")
  if body then
    body = string.gsub(body, "^[^%w]*", "")
    body = string.gsub(body, "^[%u%s%-'%d:,%.]+[!%?]%s*", "")
    body = string.gsub(body, "^%s+", "")
  end
  local sec, cond = string.match(l, "([%a][%a ]-): (%a+) %(previously %a+%)")
  if sec then
    sec = string.gsub(sec, "^.*!%s*", "")
    sec = string.gsub(sec, "^.*%.%s+", "")
    summary = sec .. ": " .. cond .. " (was " .. (string.match(l, "%(previously (%a+)%)") or "?") .. ")"
    if S.sectors[sec] then S.sectors[sec].cond = cond end
    for t, x in pairs(S.sectorOf) do if x == sec then addEvent(t, "Sector " .. cond) end end
  end
  local eco = string.match(l, "Economic condition: (%a+)"); if eco then S.economy = eco end
  local wt, wch, wp = string.match(l, "(%u%u%u) ([%+%-][%d%.]+)%% to %$([%d%.]+)")
  if wt then
    markUpdate(now, true)
    local q = S.quotes[wt]
    if q then q.price = tonumber(wp); q.change = wch; record(wt, tonumber(wp)); addEvent(wt, wch .. "% to $" .. wp) end
  end
  if string.find(l, "Price response pending", 1, true) then
    for name, t in pairs(S.names) do
      local s, e = string.find(l, name, 1, true)
      if s then
        local what = string.match(string.sub(l, e + 2), "^(.-)%. Price response") or ""
        local m = mood(what)
        S.news[#S.news + 1] = { t = t, mood = m, text = what, at = nowMs() }
        addEvent(t, "News (" .. m .. "): " .. what)
        while #S.news > 30 do table.remove(S.news, 1) end
        local held = S.holdings[t] and S.holdings[t].shares > 0
        local col = m == "bad" and "$R" or (m == "good" and "$G" or "$Y")
        utilprint("$x214[Stocks]$n " .. col .. t .. " news (" .. m .. ")$n: " .. what ..
          (held and " $R— you hold this$n" or ""))
        if held or m == "good" then hyperlink("  $C[advise stocks]$n", "advise stocks") end
        break
      end
    end
  end
  local entry = summary or body
  if entry and entry ~= "" then
    S.feed[#S.feed + 1] = entry
    while #S.feed > 24 do table.remove(S.feed, 1) end
  end
  autoAdvice()
  save(); push()
end

---------------------------------------------------------------- advice
local GOOD_SEC = { Strong = true, Strengthening = true }
local WEAK_SEC = { Softening = true, Weakening = true, Weak = true }
local SAFE = { Low = true, Moderate = true }

local function onChannel(captures, line, w, raw) handleStock(raw or line) end

-- GMCP fallback: channel text that only arrives by GMCP (e.g. captured into a chat tab).
local lastG, lastGn = {}, 0
local function fromPacket(p)
  if not stocksEnabled then return end
  if type(p) ~= "table" then return false end
  local ch = p.channel or p.chan or p.name or p.channel_name or ""
  local txt = p.text or p.message or p.msg or p.line or ""
  if type(ch) ~= "string" or type(txt) ~= "string" or txt == "" then return false end
  local clean = string.gsub(txt, "\27%[[%d;]*m", "")
  if string.find(string.lower(ch), "stock", 1, true) or string.find(clean, "[Stock]", 1, true) then
    if not string.find(clean, "[Stock]", 1, true) then clean = "[Stock] " .. clean end
    if not lastG[clean] then
      lastGn = lastGn + 1
      if lastGn > 300 then lastG, lastGn = {}, 1 end
      lastG[clean] = true; handleStock(clean)
    end
    return true
  end
  return false
end
-- Stored GMCP keeps only the newest packet per package, so a listener is attached to every
-- package that looks like a chat channel (it has a channel and a text) as soon as one is seen.
local listening = {}
local currentCharacterId
local function onCharacterIdentity(packet)
  if not stocksEnabled then return end
  if type(packet) ~= "table" or packet.schema ~= 1
      or type(packet.id) ~= "string"
      or not string.match(packet.id, "^[1-9]%d*$") then return end
  if currentCharacterId and currentCharacterId ~= packet.id then
    stopStocks()
    loggedIn = false
    -- A different character can be chosen on the same socket. No cached
    -- portfolio or pending text capture may follow them into the new session.
    S.holdings, S.totals, S.cash, S.awards, S.trades, S.port = {}, {}, nil, nil, {}, {}
    cap, queue, userPending = nil, {}, {}
    plan, adviceLines = nil, {}
    autoAdvice(); push()
  end
  currentCharacterId = packet.id
end
local function listen(pkg)
  local key = string.lower(pkg)
  if listening[key] then return end
  listening[key] = true
  pcall(onGMCPUpdate, pkg, function(packet) fromPacket(packet) end)
end
local function scanGMCP()
  if not stocksEnabled then return end
  local ok, data = pcall(getAllGMCPData)
  if not ok or type(data) ~= "table" then return end
  local function walk(x, d, path)
    if d > 5 then return end
    if type(x.text or x.message or x.msg) == "string" and type(x.channel or x.chan or x.channel_name) == "string" then
      if path ~= "" then listen(path) end
      fromPacket(x)
      return
    end
    for k, v in pairs(x) do
      if type(v) == "string" then
        if string.find(v, "[Stock]", 1, true) and not lastG[v] then lastG[v] = true; handleStock(v) end
      elseif type(v) == "table" then walk(v, d + 1, path == "" and tostring(k) or (path .. "." .. tostring(k))) end
    end
  end
  walk(data, 0, "")
end

-- State.Market.V1 and State.Portfolio.V1 are optional, explicitly subscribed
-- server feeds. MudForge's documented Lua API reads GMCP but does not expose
-- Core.Supports.Add, so retain ordinary text polling on clients without them.
local function bridgeList(value)
  if type(value) ~= "table" then return {} end
  local result = {}
  local i = (value[0] ~= nil or value["0"] ~= nil) and 0 or 1
  while true do
    local item = value[i] or value[tostring(i)]
    if item == nil then break end
    result[#result + 1] = item
    i = i + 1
  end
  return result
end
local function safeMoney(value)
  if type(value) ~= "string" or not string.match(value, "^%d+$") then return nil end
  local n = tonumber(value)
  if n and n <= 9007199254740991 then return n end
end
local function marketGMCP(packet)
  if not stocksEnabled then return end
  if type(packet) ~= "table" or packet.schema ~= 1 then return end
  if packet.available == false then
    S.quotes, S.names, S.sectors, S.sectorOf = {}, {}, {}, {}
    S.economy, S.fuel = nil, nil
    autoAdvice(); push()
    return
  end
  if packet.available ~= true then return end
  local quotes, sectors = bridgeList(packet.quotes), bridgeList(packet.sectors)
  local newQuotes, names, sectorOf, newSectors = {}, {}, {}, {}
  for _, row in ipairs(quotes) do
    if type(row) == "table" and type(row.symbol) == "string"
        and string.match(row.symbol, "^[A-Z][A-Z][A-Z]$")
        and type(row.name) == "string" and type(row.price_cents) == "string" then
      local cents = safeMoney(row.price_cents)
      if cents then
        local old = S.quotes[row.symbol]
        local item = old or { h = {}, hist = {} }
        item.price, item.name, item.risk = cents / 100, row.name, row.risk
        item.change = type(row.change_bps) == "number" and
          string.format("%+.2f", row.change_bps / 100) or ""
        newQuotes[row.symbol], names[row.name] = item, row.symbol
        sectorOf[row.symbol] = row.sector
      end
    end
  end
  for _, row in ipairs(sectors) do
    if type(row) == "table" and type(row.name) == "string" then
      newSectors[row.name] = { cond = row.condition }
    end
  end
  S.quotes, S.names, S.sectorOf, S.sectors = newQuotes, names, sectorOf, newSectors
  for symbol, item in pairs(newQuotes) do record(symbol, item.price) end
  S.economy, S.fuel = packet.economy, packet.fuel_pressure
  autoAdvice(); push()
end
local function portfolioGMCP(packet)
  if not stocksEnabled then return end
  if type(packet) ~= "table" or packet.schema ~= 1
      or type(packet.owner_id) ~= "string"
      or packet.owner_id ~= currentCharacterId then return end
  local rows, holdings = bridgeList(packet.holdings), {}
  for _, row in ipairs(rows) do
    if type(row) == "table" and type(row.symbol) == "string"
        and type(row.shares) == "number" and row.shares >= 0 then
      local paid = safeMoney(row.paid_dollars)
      if paid then
        holdings[row.symbol] = { shares = row.shares, cost = paid,
          value = S.quotes[row.symbol] and row.shares * S.quotes[row.symbol].price or paid }
      end
    end
  end
  S.holdings, S.cash = holdings, safeMoney(packet.cash_dollars)
  S.port = { realized = tonumber(packet.realized_dollars),
    divLife = safeMoney(packet.dividend_income_dollars),
    divFrac = type(packet.dividend_remainder_cents) == "number"
      and packet.dividend_remainder_cents / 100 or nil,
    at = nowMs() }
  autoAdvice(); push()
end

local function rising(q)
  local h = q.hist or {}
  return #h >= 3 and h[#h] > h[#h - 1] and h[#h - 1] > h[#h - 2]
end

local function buildPlan()
  local p = { sells = {}, buys = {} }
  local fresh = {}
  for _, n in ipairs(S.news) do if nowMs() - n.at < 1500000 then fresh[n.t] = n end end
  local proceeds = 0
  for t, h in pairs(S.holdings) do
    local q = S.quotes[t]
    local sec = S.sectorOf[t]
    local cond = sec and S.sectors[sec] and S.sectors[sec].cond
    local why
    if fresh[t] and fresh[t].mood == "bad" then why = "bad news pending: " .. fresh[t].text
    elseif cond and WEAK_SEC[cond] then why = sec .. " is " .. cond end
    if why and q and h.shares > 0 then
      local gross = h.shares * q.price
      p.sells[#p.sells + 1] = { t = t, n = h.shares, why = why }
      proceeds = proceeds + math.floor(gross - fee(gross))
    end
  end
  local cands = {}
  for t, q in pairs(S.quotes) do
    local sec = S.sectorOf[t]
    local cond = sec and S.sectors[sec] and S.sectors[sec].cond
    local f = fresh[t]
    if f and f.mood == "good" and not (cond and WEAK_SEC[cond]) then
      cands[#cands + 1] = { t = t, score = 3, why = "good news pending: " .. f.text }
    elseif cond and GOOD_SEC[cond] and SAFE[q.risk] and rising(q) and not (f and f.mood == "bad") then
      cands[#cands + 1] = { t = t, score = 1, why = sec .. " " .. cond .. ", " .. q.risk .. " risk, up 3 updates" }
    end
  end
  table.sort(cands, function(a, b) return a.score > b.score end)
  local budget = (S.cash or 0) + proceeds - CFG.cashBuffer
  for i = 1, math.min(2, #cands) do
    local c, q = cands[i], S.quotes[cands[i].t]
    local share = (i == 1 and #cands > 1) and budget * 0.6 or budget
    local n = math.floor(share / (q.price * (1 + CFG.feeRate)))
    if n > 0 then
      local cost = math.ceil(n * q.price + fee(n * q.price))
      p.buys[#p.buys + 1] = { t = c.t, n = n, cost = cost, why = c.why }
      budget = budget - cost
    end
  end
  return p
end

-- Score every listing from what we've tracked: sector condition, streak, recent
-- momentum, pending news, risk, and how often it led the breadth report.
local function score(t)
  local q = S.quotes[t]; if not q then return nil end
  local sc, why = 0, {}
  local sec = S.sectorOf[t]
  local cond = sec and S.sectors[sec] and S.sectors[sec].cond
  if cond and GOOD_SEC[cond] then sc = sc + 2; why[#why + 1] = sec .. " " .. cond
  elseif cond and WEAK_SEC[cond] then sc = sc - 2; why[#why + 1] = sec .. " " .. cond end
  local st = streakOf(t)
  if st ~= 0 then sc = sc + math.max(-5, math.min(5, st)) * 0.4; if math.abs(st) >= 2 then why[#why + 1] = (st > 0 and "won " or "lost ") .. math.abs(st) .. " updates in a row" end end
  local h = q.h or {}
  if #h >= 4 then
    local m = (h[#h][2] / h[#h - 3][2] - 1) * 100
    sc = sc + math.max(-3, math.min(3, m))
    if math.abs(m) >= 1 then why[#why + 1] = string.format("%+.1f%% over last 3 updates", m) end
  end
  for i = #S.news, 1, -1 do
    local n = S.news[i]
    if n.t == t and nowMs() - n.at < 1500000 then
      if n.mood == "good" then sc = sc + 3 elseif n.mood == "bad" then sc = sc - 3 end
      why[#why + 1] = n.mood .. " news pending"; break
    end
  end
  for i = math.max(1, #S.breadth - 5), #S.breadth do
    local b = S.breadth[i]
    if b[5] == t then sc = sc + 0.5 elseif b[7] == t then sc = sc - 0.5 end
  end
  if q.risk == "Low" then sc = sc + 0.3 elseif q.risk == "High" or q.risk == "Very High" then sc = sc - 0.3 end
  return sc, why
end

-- Builds the advice list (no chat output). Called after every poll and price update.
local function buildAdvice()
  plan = buildPlan()
  local m = minsLeft()
  local when = m and (m .. " min") or "the next update"
  adviceLines = {}
  local function add(kind, text, x)
    x = x or {}; x.kind = kind; x.text = text
    adviceLines[#adviceLines + 1] = x
  end
  add("info", m and ("Next price update in ~" .. m .. " min") or "Next update unknown: waiting to see a price change", { g = "time", mins = m })
  for _, x in ipairs(plan.sells) do add("sell", "SELL " .. x.t .. " x" .. x.n .. " within " .. when .. " — " .. x.why,
    { g = "now", t = x.t, act = "SELL", n = x.n, why = { x.why } }) end
  for _, b in ipairs(plan.buys) do add("buy", "BUY " .. b.t .. " x" .. b.n .. " (~$" .. b.cost .. ") within " .. when .. " — " .. b.why,
    { g = "now", t = b.t, act = "BUY", n = b.n, cost = b.cost, why = { b.why } }) end
  local ranked = {}
  for t in pairs(S.quotes) do local sc, why = score(t); if sc then ranked[#ranked + 1] = { t = t, sc = sc, why = why } end end
  table.sort(ranked, function(a, b) return a.sc > b.sc end)
  if #plan.sells + #plan.buys == 0 then
    add("hold", "Nothing strong enough to act on. If you have an itch:", { g = "hold" })
  end
  local cash = (S.cash or 0) - CFG.cashBuffer
  local nb = 0
  for _, r in ipairs(ranked) do
    if nb >= 3 or r.sc <= 0.5 then break end
    local p = S.quotes[r.t].price
    local n = math.floor(math.max(0, cash) / (p * (1 + CFG.feeRate)))
    add("buy", string.format("Buy option %s $%.2f (score %+.1f)%s — %s", r.t, p, r.sc,
      n > 0 and (", you can afford " .. n) or ", not affordable with current cash",
      #r.why > 0 and table.concat(r.why, "; ") or "steady"),
      { g = "buyopt", t = r.t, p = p, sc = math.floor(r.sc * 10 + 0.5) / 10, afford = n, why = #r.why > 0 and r.why or { "steady" } })
    nb = nb + 1
  end
  if nb == 0 then add("info", "No buy candidates score well right now.", { g = "buyopt" }) end
  local held = {}
  for _, r in ipairs(ranked) do
    local hd = S.holdings[r.t]
    if hd and hd.shares > 0 then held[#held + 1] = r end
  end
  table.sort(held, function(a, b) return a.sc < b.sc end)
  local ns = 0
  for _, r in ipairs(held) do
    if ns >= 2 or r.sc >= 0 then break end
    add("sell", string.format("Sell option %s (score %+.1f) — %s", r.t, r.sc, #r.why > 0 and table.concat(r.why, "; ") or "weak"),
      { g = "sellopt", t = r.t, p = S.quotes[r.t].price, sc = math.floor(r.sc * 10 + 0.5) / 10, why = #r.why > 0 and r.why or { "weak" } })
    ns = ns + 1
  end
  if ns == 0 and #held > 0 then add("info", "None of your holdings look weak.", { g = "sellopt" }) end
end

autoAdvice = function() pcall(buildAdvice) end

local function advise()
  if not stocksEnabled then return end
  buildAdvice()
  local col = { info = "$C", sell = "$R", buy = "$G", hold = "$Y" }
  for _, a in ipairs(adviceLines) do utilprint("$x214[Stocks]$n " .. col[a.kind] .. a.text .. "$n") end
  for _, h in ipairs(snapshot().holdings) do
    utilprint(string.format("   %s x%d  $%.2f  %s%+.1f%%$n", h.t, h.shares, h.value, h.gain >= 0 and "$G" or "$R", h.gain))
  end
  if S.cash then utilprint("   Cash: $" .. S.cash) end
  if #plan.sells + #plan.buys > 0 then hyperlink("  $G[Show suggested trade commands]$n", "sstocks plan") end
  push()
end

local function showPlan()
  if not stocksEnabled then return end
  local p = plan or buildPlan()
  if #p.sells + #p.buys == 0 then say("No trades suggested.") return end
  say("Suggestions only. At the bank, choose any commands you want to enter:")
  for _, s in ipairs(p.sells) do
    say("stock sell " .. s.t .. " " .. s.n)
  end
  for _, b in ipairs(p.buys) do
    say("stock buy " .. b.t .. " " .. b.n)
  end
  say("The board has not bought, sold or moved you.")
end

---------------------------------------------------------------- widgets
local CSS = [[
<style>
  :root { --bg:#0e0e10; --card:#16161a; --line:#25252b; --ink:#ececee; --mut:#8b8b94;
          --brass:#c9a227; --up:#3fbf7f; --dn:#ef5a4c; --warn:#e8b339;
          --font:Consolas,"Cascadia Mono",Menlo,monospace; --fs:13px; --lh:1.25; }
  * { box-sizing:border-box; }
  html,body { margin:0; height:100%; overflow:hidden; background:var(--bg); color:var(--ink);
              font:var(--fs)/var(--lh) var(--font); }
  .ln { white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .ln.wrap { white-space:normal; padding-bottom:2px; }
  .grid { display:grid; gap:0 1.2ch; }
  .r { text-align:right; }
  .up { color:var(--up); } .dn { color:var(--dn); } .mut { color:var(--mut); } .own { color:var(--brass); }
  .sell { color:var(--dn); } .buy { color:var(--up); } .hold { color:var(--warn); } .info { color:var(--mut); }
  .btn { flex:none; cursor:pointer; color:var(--brass); border:1px solid var(--line); border-radius:4px; padding:0 7px; user-select:none; }
  .btn:hover { border-color:var(--brass); }
  .btn.go { background:var(--brass); color:#141008; border-color:var(--brass); }
  h4 { margin:0; font:inherit; color:var(--brass); font-weight:700; }
  .lane { position:relative; overflow:hidden; border-top:1px solid var(--line); height:calc(var(--fs) * var(--lh) + 4px); }
  .lane .trk { position:absolute; top:0; bottom:0; display:flex; align-items:center; white-space:nowrap;
               padding-left:100%; animation:mv var(--dur,60s) linear infinite; }
  .lane:hover .trk { animation-play-state:paused; }
  @keyframes mv { from { transform:translateX(0); } to { transform:translateX(-100%); } }
  .it2 { margin-right:3ch; } .lbl { color:var(--brass); font-weight:800; margin-right:1.5ch; }
  .blk { margin:2px 0 5px; }
  .blk .bt { color:var(--mut); font-size:.8em; letter-spacing:.08em; text-transform:uppercase; border-bottom:1px solid var(--line); margin-bottom:2px; }
  .chips { display:flex; flex-wrap:wrap; gap:3px; }
  .chip { display:inline-block; border:1px solid var(--line); border-radius:3px; padding:0 4px; white-space:nowrap; }
  .chip.up { border-color:rgba(63,191,127,.45); } .chip.dn { border-color:rgba(239,90,76,.45); }
  .pill { display:inline-block; padding:0 5px; border-radius:8px; background:var(--card); border:1px solid var(--line); font-size:.9em; }
  .pill.up { color:var(--up); } .pill.dn { color:var(--dn); }
  .bar { display:flex; height:5px; border-radius:3px; overflow:hidden; background:var(--line); margin:2px 0; }
  .bar span { display:block; height:100%; }
  .bar.alloc { height:7px; margin-top:3px; } .bar.alloc span { border-right:1px solid var(--bg); } .bar .up { background:var(--up); } .bar .dn { background:var(--dn); }
  .card { border-left:2px solid var(--line); padding:1px 0 1px 6px; margin:2px 0 4px; }
  .card.b { border-left-color:var(--up); } .card.s { border-left-color:var(--dn); }
  .card .ln { white-space:normal; }
  .card .why { color:var(--mut); font-size:.92em; white-space:normal; }
  .card .why::before { content:"· "; }
  .ln.hold { color:var(--warn); margin:2px 0; }
  .tk { cursor:pointer; } .tk:hover, .tk:hover b { color:var(--ink); text-decoration:underline; }
  .spk { vertical-align:middle; }
  .co .coh { display:flex; align-items:baseline; gap:8px; flex-wrap:wrap; }
  .co .coh .big { margin-left:auto; font-size:1.15em; font-weight:700; }
  .co svg { margin:6px 0; }
  .stats { display:grid; grid-template-columns:repeat(auto-fill,minmax(92px,1fr)); gap:4px; margin:4px 0 8px; }
  .stats.wide { grid-template-columns:repeat(auto-fill,minmax(132px,1fr)); }
  .stats span { background:var(--card); border:1px solid var(--line); border-radius:4px; padding:2px 6px; }
  .stats i { display:block; font-style:normal; color:var(--mut); font-size:.85em; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .hold { margin:0 0 8px; }
</style>
]]

-- Shared page renderer: used by the board and the pop-out.
local RENDER_JS = [[
<script>
  var E = mudforge.escapeHTML;
  function arr(x){ return Array.isArray(x) ? x : []; }
  var NAMES = { market:"Market", holdings:"Portfolio", advice:"Advice", news:"News", movers:"Prices & trends", sectors:"Sectors" };
  function m2(v){ return v == null ? "?" : "$" + Number(v).toFixed(2); }
  function m0(v){ return v == null ? "?" : "$" + Math.round(v); }
  function pct(v){ return (v >= 0 ? "+" : "") + Number(v).toFixed(1) + "%"; }
  function cls(v){ return v >= 0 ? "up" : "dn"; }
  var WRAP = false;
  var ALLOC = ["#c9a227", "#5b8def", "#b07cd8", "#4fc3c7", "#e08a4f", "#9aa0ad", "#d86fa0", "#7d8cf0"];
  function lines(a, rows){ return a.slice(0, rows).map(function(x){ return "<div class='ln" + (WRAP ? " wrap" : "") + "'>" + x + "</div>"; }).join(""); }
  var SPEED = { slow:4.6, normal:3.2, fast:2.0 };
  function speedOf(p){ var v = p && p.speed; return typeof v === "number" ? v : (SPEED[v] || SPEED.normal); }
  function laneItemsOf(D, kind){
    if (kind === "prices") return arr(D.quotes).map(function(q){
      var up = String(q.ch).charAt(0) != "-";
      return "<span class='it2 tk' data-co='" + E(q.t) + "'><b class='" + (q.own ? "own" : "") + "'>" + (q.own ? "★" : "") + E(q.t) + "</b> $" +
        Number(q.p).toFixed(2) + " <span class='" + (up ? "up'>▲" : "dn'>▼") + E(String(q.ch).replace(/^[+-]/, "")) + "%</span></span>"; });
    if (kind === "wire") return arr(D.feed).map(function(f){ return "<span class='it2'>" + E(f) + "</span>"; });
    if (kind === "movers") {
      var Q = {}; arr(D.quotes).forEach(function(q){ Q[q.t] = q; });
      return arr(D.movers).slice(0, 12).map(function(x){
        var st = (Q[x.t] || {}).streak || 0;
        return "<span class='it2 tk' data-co='" + E(x.t) + "'><b class='" + ((Q[x.t] || {}).own ? "own" : "") + "'>" + E(x.t) + "</b> <span class='" + cls(x.ch) + "'>" + (x.ch >= 0 ? "▲" : "▼") + Math.abs(x.ch).toFixed(2) + "%</span>" +
          (Math.abs(st) >= 2 ? " <span class='" + (st > 0 ? "up" : "dn") + "'>" + (st > 0 ? "↑" : "↓") + Math.abs(st) + " in a row</span>" : "") + "</span>"; });
    }
    if (kind === "advice") return arr(D.advice).filter(function(a){ return a.g !== "time" && a.t; }).map(function(a){
      var lead = a.g === "now" ? a.act : a.g === "buyopt" ? "buy option" : "sell option";
      return "<span class='it2 tk' data-co='" + E(a.t) + "'><span class='" + E(a.kind) + "'>" + lead + "</span> <b>" + E(a.t) + "</b>" +
        (a.n && a.g === "now" ? " x" + a.n : "") + " <span class='mut'>" + E(arr(a.why).join("; ")) + "</span></span>"; });
    return arr(D.holdings).map(function(h){
      return "<span class='it2 tk' data-co='" + E(h.t) + "'><b class='own'>" + E(h.t) + "</b> " + m0(h.value) + " <span class='" + cls(h.gain) + "'>" + pct(h.gain) + "</span></span>"; });
  }
  var LANE_LBL = { prices:"PRICES", wire:"WIRE", yours:"MINE", movers:"MOVERS", advice:"ADVICE" };
  var LANE_SETS = [ null,
    [ ["prices", "wire", "yours"] ],
    [ ["prices"], ["wire", "yours"] ],
    [ ["prices"], ["wire"], ["yours"] ],
    [ ["prices"], ["yours"], ["wire"], ["advice"] ],
    [ ["prices"], ["yours"], ["movers"], ["wire"], ["advice"] ] ];
  function lanesHTML(D, n, perItem){
    n = Math.max(1, Math.min(5, n || 1));
    var groups = LANE_SETS[n], html = "";
    groups.forEach(function(g){
      var items = [];
      g.forEach(function(kind){
        var li = laneItemsOf(D, kind);
        if (li.length) items.push("<span class='lbl'>" + LANE_LBL[kind] + "</span>" + li.join(""));
      });
      var count = items.join("").split("it2").length;
      html += "<div class='lane'><div class='trk' style='--dur:" + Math.max(12, count * perItem).toFixed(1) + "s'>" + (items.join("") || "<span class='lbl'>" + LANE_LBL[ g[0] ] + "</span><span class='mut'>nothing yet</span>") + "</div></div>";
    });
    return html;
  }
  // Replace a ticker's contents only when they changed, and carry each line's scroll position
  // over, so a data refresh never makes the ticker jump back to the start.
  function setLanes(el, html){
    if (el._html === html) return false;
    var now = Date.now(), fr = [];
    Array.prototype.forEach.call(el.querySelectorAll(".trk"), function(t, i){
      var d = parseFloat(t.style.getPropertyValue("--dur")) || 60, t0 = (el._t0 && el._t0[i]) || now;
      fr[i] = (((now - t0) / 1000) % d) / d;
    });
    el.innerHTML = html; el._html = html; el._t0 = [];
    Array.prototype.forEach.call(el.querySelectorAll(".trk"), function(t, i){
      var d = parseFloat(t.style.getPropertyValue("--dur")) || 60, f = fr[i];
      if (f == null) f = t.scrollWidth ? Math.min(0.9, el.clientWidth / t.scrollWidth * 0.85) : 0;
      t.style.animationDelay = (-f * d).toFixed(2) + "s";
      el._t0[i] = now - f * d * 1000;
    });
    return true;
  }
  // Swap a scrolling box's contents without losing where the reader had scrolled to.
  function setKeepScroll(el, html){
    if (el._html === html) return false;
    var y = el.scrollTop; el.innerHTML = html; el._html = html; el.scrollTop = y; return true;
  }
  var lastEv = null;
  document.addEventListener("pointerdown", function(e){ lastEv = e; }, true);
  function myRect(){
    try { if (window.frameElement) { var b = window.frameElement.getBoundingClientRect(); return { x:b.left, y:b.top, w:b.width, h:b.height, src:"frame" }; } } catch (_) {}
    var e = lastEv;
    if (e && e.screenX != null) return { sx:e.screenX - e.clientX - window.screenX, sy:e.screenY - e.clientY - window.screenY,
      ow:window.outerWidth, oh:window.outerHeight, w:window.innerWidth, h:window.innerHeight, src:"screen" };
    return { w:window.innerWidth, h:window.innerHeight, src:"none" };
  }
  function series(D, t){ return arr((D.hist || {})[t]).filter(function(x){ return x && x.length >= 2; }); }
  function spark(pts, w, h){
    if (pts.length < 2) return "<svg width='" + w + "' height='" + h + "'></svg>";
    var ps = pts.map(function(x){ return x[1]; }), lo = Math.min.apply(null, ps), hi = Math.max.apply(null, ps), r = (hi - lo) || 1;
    var d = ps.map(function(p, i){ return (i / (ps.length - 1) * (w - 2) + 1).toFixed(1) + "," + (h - 1 - (p - lo) / r * (h - 2)).toFixed(1); }).join(" ");
    var c = ps[ps.length - 1] >= ps[0] ? "var(--up)" : "var(--dn)";
    return "<svg class='spk' width='" + w + "' height='" + h + "' viewBox='0 0 " + w + " " + h + "'><polyline fill='none' stroke='" + c + "' stroke-width='1.3' points='" + d + "'/></svg>";
  }
  function ago(ms, now){ var m = Math.round((now - ms) / 60000); return m < 60 ? m + "m" : m < 1440 ? Math.round(m / 60) + "h" : Math.round(m / 1440) + "d"; }
  function chart(pts, W, H, cost, now){
    if (pts.length < 2) return "<div class='mut'>Not enough history yet — builds up with each price update.</div>";
    var ps = pts.map(function(x){ return x[1]; }), lo = Math.min.apply(null, ps), hi = Math.max.apply(null, ps);
    if (cost) { lo = Math.min(lo, cost); hi = Math.max(hi, cost); }
    var pad = (hi - lo) * 0.08 || 1; lo -= pad; hi += pad;
    var t0 = pts[0][0], t1 = pts[pts.length - 1][0], L = 44, R = 6, T = 6, B = 16, w = W - L - R, h = H - T - B;
    function X(t){ return L + (t1 > t0 ? (t - t0) / (t1 - t0) : 1) * w; } function Y(p){ return T + (1 - (p - lo) / (hi - lo)) * h; }
    var line = pts.map(function(x){ return X(x[0]).toFixed(1) + "," + Y(x[1]).toFixed(1); }).join(" ");
    var up = ps[ps.length - 1] >= ps[0], c = up ? "var(--up)" : "var(--dn)";
    var g = "<svg width='" + W + "' height='" + H + "' style='display:block'>";
    [hi - pad, (hi + lo) / 2, lo + pad].forEach(function(v){
      g += "<line x1='" + L + "' x2='" + (W - R) + "' y1='" + Y(v) + "' y2='" + Y(v) + "' stroke='var(--line)'/>" +
           "<text x='" + (L - 4) + "' y='" + (Y(v) + 4) + "' text-anchor='end' fill='var(--mut)' font-size='10'>$" + v.toFixed(2) + "</text>"; });
    if (cost) g += "<line x1='" + L + "' x2='" + (W - R) + "' y1='" + Y(cost) + "' y2='" + Y(cost) + "' stroke='var(--brass)' stroke-dasharray='4 3'/>" +
      "<text x='" + (W - R) + "' y='" + (Y(cost) - 3) + "' text-anchor='end' fill='var(--brass)' font-size='10'>your avg $" + cost.toFixed(2) + "</text>";
    g += "<polygon points='" + L + "," + (T + h) + " " + line + " " + (W - R) + "," + (T + h) + "' fill='" + c + "' opacity='.12'/>";
    g += "<polyline fill='none' stroke='" + c + "' stroke-width='1.6' points='" + line + "'/>";
    var lx = X(t1), ly = Y(ps[ps.length - 1]);
    g += "<circle cx='" + lx + "' cy='" + ly + "' r='3' fill='" + c + "'/>";
    g += "<text x='" + L + "' y='" + (H - 3) + "' fill='var(--mut)' font-size='10'>" + ago(t0, now) + " ago</text>" +
         "<text x='" + (W - R) + "' y='" + (H - 3) + "' text-anchor='end' fill='var(--mut)' font-size='10'>now</text></svg>";
    return g;
  }
  function chg(pts, n){ if (pts.length < 2) return null; var a = pts[Math.max(0, pts.length - 1 - n)][1], b = pts[pts.length - 1][1]; return (b / a - 1) * 100; }
  function vol(pts){
    if (pts.length < 3) return null; var r = [];
    for (var i = 1; i < pts.length; i++) r.push(pts[i][1] / pts[i - 1][1] - 1);
    var m = r.reduce(function(a, b){ return a + b; }, 0) / r.length;
    return Math.sqrt(r.reduce(function(a, b){ return a + (b - m) * (b - m); }, 0) / r.length) * 100;
  }
  function tradeRow(x){
    var sold = x.side === "Sold";
    return "<div class='card " + (sold ? "s" : "b") + "'><div class='ln'><b class='" + (sold ? "dn" : "up") + "'>" + (sold ? "SOLD" : "BOUGHT") + "</b> " + chip(x.t) +
      " " + (x.n || "?") + " @ " + (x.px != null ? m2(x.px) : "?") + (x.total != null ? " = <b>$" + x.total + "</b>" : "") + "</div>" +
      "<div class='why'>" + E(x.date || "") + (x.fee != null ? " · fee $" + x.fee : "") +
      (x.result != null ? " · result <span class='" + cls(x.result) + "'>" + (x.result < 0 ? "−" : "+") + "$" + Math.abs(x.result) + " (" + pct(x.pct || 0) + ")</span>" : "") + "</div></div>";
  }
  function companyHTML(D, t, w){
    var q = arr(D.quotes).filter(function(x){ return x.t === t; })[0];
    if (!q) return "<div class='mut'>No data for " + E(t || "") + " yet.</div>";
    var pts = series(D, t), hold = arr(D.holdings).filter(function(x){ return x.t === t; })[0];
    var sc = arr(D.sectors).filter(function(x){ return x.name === q.sec; })[0];
    var cost = hold && hold.shares ? hold.cost / hold.shares : null;
    var o = "<div class='co'><div class='coh'><b class='" + (q.own ? "own" : "") + "'>" + E(t) + "</b> " + E(q.name || "") +
            "<span class='big'>$" + Number(q.p).toFixed(2) + " <span class='" + (String(q.ch).charAt(0) == "-" ? "dn" : "up") + "'>" + E(q.ch) + "%</span></span></div>";
    o += "<div class='mut'>" + E(q.sec || "sector ?") + (sc ? " · <span class='" + (/Strong|Strengthening/.test(sc.cond) ? "up" : /Soft|Weak/.test(sc.cond) ? "dn" : "") + "'>" + E(sc.cond) + "</span>" : "") +
         " · risk " + E(q.risk || "?") + "</div>";
    o += chart(pts, Math.max(200, w), 150, cost, D.now);
    var cells = [ ["last update", chg(pts, 1)], ["3 updates", chg(pts, 3)], ["10 updates", chg(pts, 10)], ["30 updates", chg(pts, 30)], ["all tracked", chg(pts, 9999)] ];
    o += "<div class='stats'>" + cells.map(function(c){ return "<span><i>" + c[0] + "</i>" + (c[1] == null ? "<b class='mut'>—</b>" : "<b class='" + cls(c[1]) + "'>" + pct(c[1]) + "</b>") + "</span>"; }).join("");
    var ps = pts.map(function(x){ return x[1]; }), v = vol(pts);
    o += "<span><i>high</i><b>" + (ps.length ? m2(Math.max.apply(null, ps)) : "—") + "</b></span><span><i>low</i><b>" + (ps.length ? m2(Math.min.apply(null, ps)) : "—") + "</b></span>";
    o += "<span><i>swing/upd</i><b>" + (v == null ? "—" : v.toFixed(2) + "%") + "</b></span>";
    o += "<span><i>streak</i><b class='" + (q.streak > 0 ? "up" : q.streak < 0 ? "dn" : "mut") + "'>" + (q.streak ? (q.streak > 0 ? "+" : "") + q.streak : "—") + "</b></span></div>";
    if (hold && hold.shares) o += "<div class='hold'>You hold <b>" + hold.shares + "</b> · cost $" + hold.cost + " · value " + m2(hold.value) + " <b class='" + cls(hold.gain) + "'>" + pct(hold.gain) + "</b></div>";
    var R = (D.research || {})[t] || {};
    if (R.desc || R.cond || arr(R.perf).length) {
      var rb = "";
      if (R.desc) rb += "<div class='ln wrap'>" + E(R.desc) + "</div>";
      var bits = [];
      if (R.cond) bits.push("business <b class='" + (/Strong|Strengthening/.test(R.cond) ? "up" : /Soft|Weak/.test(R.cond) ? "dn" : "") + "'>" + E(R.cond) + "</b>");
      if (R.usual) bits.push("usual risk " + E(R.usual));
      if (bits.length) rb += "<div class='ln wrap mut'>" + bits.join(" · ") + "</div>";
      if (R.policy) rb += "<div class='ln wrap mut'>dividend: " + E(R.policy) + (R.lastDiv ? " · last " + E(R.lastDiv) : "") + "</div>";
      o += blk("Research", rb);
      if (arr(R.perf).length) o += blk("Game's record", "<div class='stats wide'>" + arr(R.perf).map(function(p){
        return "<span><i>" + p.days + " game-day" + (p.days > 1 ? "s" : "") + "</i>" + (p.ret == null ? "<b class='mut'>too new</b>" : "<b class='" + cls(p.ret) + "'>" + pct(p.ret) + "</b>") +
          (p.lo != null ? "<i>" + m2(p.lo) + " – " + m2(p.hi) + "</i>" : "") + "</span>"; }).join("") + "</div>");
      o += blk("Company reports", arr(R.reports).length ? arr(R.reports).map(function(x){ return "<div class='ln wrap'>" + E(x) + "</div>"; }).join("") : "<div class='mut'>No major reports lately</div>");
    }
    var mine = arr(D.trades).filter(function(x){ return x.t === t; });
    if (mine.length) o += blk("Your trades", mine.map(tradeRow).join(""));
    var ev = arr((D.events || {})[t]).slice().reverse();
    o += blk("Wire events", ev.length ? ev.map(function(e){ return "<div class='ln wrap'><span class='mut'>" + ago(e[0], D.now) + "</span> " + E(e[1]) + "</div>"; }).join("") : "<div class='mut'>None yet</div>");
    return o + "</div>";
  }
  function breadthHTML(D, w){
    var B = arr(D.breadth).slice(-24); if (!B.length) return "";
    var bw = Math.max(4, Math.min(14, Math.floor((w - 10) / B.length) - 2)), H = 50, o = "<svg width='" + (B.length * (bw + 2)) + "' height='" + (H + 2) + "'>";
    B.forEach(function(b, i){
      var tot = (b[1] + b[2] + b[3]) || 1, a = b[1] / tot * H / 2, d = b[2] / tot * H / 2, x = i * (bw + 2);
      o += "<rect x='" + x + "' y='" + (H / 2 - a) + "' width='" + bw + "' height='" + a + "' fill='var(--up)'><title>" + b[1] + " up / " + b[2] + " down</title></rect>" +
           "<rect x='" + x + "' y='" + (H / 2 + 1) + "' width='" + bw + "' height='" + d + "' fill='var(--dn)'/>"; });
    return blk("Breadth history", o + "</svg>");
  }
  function blk(title, inner){ return "<div class='blk'><div class='bt'>" + title + "</div>" + inner + "</div>"; }
  function chip(t, extra, c){ return "<span class='chip tk " + (c || "") + "' data-co='" + E(t) + "'><b>" + E(t) + "</b>" + (extra ? " " + E(extra) : "") + "</span>"; }
  function pageHTML(D, k, w, rows){
    var narrow = w < 260; WRAP = w < 300;
    if (k === "market" && (D.market || {}).good) {
      var M = D.market, o = "";
      if (M.adv != null) {
        var tot = (M.adv + M.dec) || 1;
        o += blk("Breadth", "<div class='bar'><span class='up' style='width:" + (M.adv / tot * 100) + "%'></span><span class='dn' style='width:" + (M.dec / tot * 100) + "%'></span></div>" +
          "<div class='ln'><span class='up'>▲" + M.adv + "</span> <span class='dn'>▼" + M.dec + "</span> <span class='mut'>" + E(M.mood || "") + "</span></div>" +
          (M.wire ? "<div class='ln wrap mut'>wire " + (M.wire.mins < 60 ? M.wire.mins + "m" : Math.round(M.wire.mins / 60) + "h") + " ago: ▲" + M.wire.adv + " ▼" + M.wire.dec +
            (M.wire.best ? " · best " + chip(M.wire.best) + " <span class='up'>+" + String(M.wire.bestp).replace(/^\+/, "") + "%</span>" : "") +
            (M.wire.worst ? " · worst " + chip(M.wire.worst) + " <span class='dn'>" + M.wire.worstp + "%</span>" : "") + "</div>" : ""));
      }
      if (D.economy) o += blk("Economy", "<span class='pill'>" + E(D.economy) + "</span>" + (D.fuel ? " <span class='mut'>fuel</span> <span class='pill'>" + E(D.fuel) + "</span>" : ""));
      if (arr(M.good).length || arr(M.bad).length)
        o += blk("Sectors", arr(M.good).map(function(x){ return "<div class='ln wrap'><span class='up'>●</span> " + E(x) + "</div>"; }).join("") +
                            arr(M.bad).map(function(x){ return "<div class='ln wrap'><span class='dn'>●</span> " + E(x) + "</div>"; }).join(""));
      if (arr(M.up).length || arr(M.down).length)
        o += blk("Movers", "<div class='chips'>" + arr(M.up).map(function(x){ return chip(x.t, pct(x.ch), "up"); }).join("") +
                                                    arr(M.down).map(function(x){ return chip(x.t, pct(x.ch), "dn"); }).join("") + "</div>");
      if (arr(M.patterns).length)
        o += blk("Patterns", arr(M.patterns).map(function(x){ return "<div class='ln wrap'><span class='" + E(x.kind) + "'>" + (x.kind === "sell" ? "▼" : "▲") + "</span> " + (x.t ? chip(x.t) + " " : "") + E(x.text) + "</div>"; }).join(""));
      if (arr(M.pending).length)
        o += blk("Pending news", arr(M.pending).map(function(x){ return "<div class='ln wrap'>" + chip(x.t, null, x.mood === "bad" ? "dn" : x.mood === "good" ? "up" : "") + " " + E(x.text) + "</div>"; }).join(""));
      if (rows > 20) o += breadthHTML(D, w);
      return o || "<span class='mut'>Waiting for quotes…</span>";
    }
    if (k === "market") {
      var m = D.market || {}, out = [];
      if (m.adv != null) out.push("<span class='up'>▲" + m.adv + "</span> <span class='dn'>▼" + m.dec + "</span> <span class='mut'>" + E(m.mood || "") + "</span>");
      if (D.economy) out.push("<span class='mut'>economy</span> " + E(D.economy) + (D.fuel ? " <span class='mut'>fuel</span> " + E(D.fuel) : ""));
      arr(m.notes).forEach(function(n){ out.push("<span class='" + E(n.kind) + "'>" + E(n.text) + "</span>"); });
      return lines(out.length ? out : ["<span class='mut'>Waiting for quotes…</span>"], rows) + (rows > 20 ? breadthHTML(D, w) : "");
    }
    if (k === "holdings") {
      var hs = arr(D.holdings).filter(function(x){ return x.shares > 0; });
      if (!hs.length) return "<span class='mut'>No holdings yet — type portfolio once and it fills in</span>";
      var tv = 0, tc = 0; hs.forEach(function(x){ tv += x.value; tc += x.cost; });
      var g$ = tv - tc, gp = tc ? (tv / tc - 1) * 100 : 0, cash = D.cash || 0;
      var big = w > 300, P = D.port || {};
      // most the next payout can be: each holding's rate on its value, capped per share
      var maxDiv = 0, payers = 0;
      hs.forEach(function(x){ if (x.rate) { payers++; maxDiv += Math.min(x.value * x.rate / 100, (x.capPer || 1) * x.shares); } });
      function until(ms){ var s = Math.max(0, Math.round((ms - D.now) / 1000)), d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60);
        return s <= 0 ? "due at the next update" : (d ? d + "d " : "") + (h ? h + "h " : "") + m + "m"; }
      function money(v){ return (v < 0 ? "−" : v > 0 ? "+" : "") + "$" + Math.abs(v).toFixed(Math.abs(v) % 1 ? 2 : 0); }
      var o = blk("Totals",
        "<div class='ln'>value <b>" + m2(tv) + "</b> <span class='" + cls(gp) + "'>" + (g$ >= 0 ? "+" : "−") + m2(Math.abs(g$)) + " " + pct(gp) + "</span></div>" +
        "<div class='ln mut'>cost $" + Math.round(tc) + " · cash $" + cash + " · net <b style='color:var(--ink)'>" + m0(tv + cash) + "</b></div>" +
        "<div class='bar alloc'>" + hs.map(function(x, i){ return "<span title='" + E(x.t) + " " + (x.value / tv * 100).toFixed(1) + "%' style='width:" + (x.value / tv * 100) + "%;background:" + ALLOC[i % ALLOC.length] + "'></span>"; }).join("") + "</div>");
      if (P.realized != null)
        o += "<div class='ln'><span class='mut'>realized so far</span> <b class='" + (P.realized < 0 ? "dn" : P.realized > 0 ? "up" : "") + "'>" + money(P.realized) + "</b></div>";
      if (P.divAt || P.divLife != null) {
        var dv = "";
        if (P.divAt) dv += "<div class='ln" + (big ? "" : " wrap") + "'><span class='mut'>next payout</span> <b>" + until(P.divAt) + "</b>" +
          (payers ? " <span class='mut'>· at most</span> " + m2(maxDiv) + " <span class='mut'>from " + payers + " of " + hs.length + "</span>" : " <span class='mut'>· none of your holdings pay</span>") + "</div>";
        dv += "<div class='ln mut" + (big ? "" : " wrap") + "'>" + (P.divLife != null ? "paid so far " + m2(P.divLife) : "") +
          (P.divFrac != null ? " · carried " + m2(P.divFrac) : "") + "</div>";
        if (big && P.divEvery) dv += "<div class='ln mut wrap'>" + E(P.divEvery) + "</div>";
        o += blk("Dividends", dv);
      }
      if (!big) {
        o += "<div class='grid' style='grid-template-columns:4ch 1fr auto'>" + hs.slice(0, rows).map(function(x){
          return "<span class='own tk' data-co='" + E(x.t) + "'>" + E(x.t) + "</span><span class='r'>" + m0(x.value) + "</span><span class='r " + cls(x.gain) + "'>" + pct(x.gain) + "</span>"; }).join("") + "</div>";
        return o;
      }
      o += blk("Holdings", hs.map(function(x, i){
        var avg = x.shares ? x.cost / x.shares : 0, share = tv ? x.value / tv * 100 : 0;
        var cc = /Strong|Strengthening/.test(x.cond || "") ? "up" : /Soft|Weak/.test(x.cond || "") ? "dn" : "mut";
        return "<div class='card " + (x.gain >= 0 ? "b" : "s") + "'>" +
          "<div class='ln'><span class='chip tk' data-co='" + E(x.t) + "'><b class='own'>" + E(x.t) + "</b></span> " + E(x.name || "") +
            " <span class='mut'>" + share.toFixed(0) + "%</span></div>" +
          "<div class='ln'>" + x.shares + " × " + (x.price != null ? m2(x.price) : "?") + " = <b>" + m2(x.value) + "</b> " +
            spark(series(D, x.t).slice(-24), 56, 12) + " <span class='" + cls(x.gain) + "'>" + pct(x.gain) + "</span></div>" +
          "<div class='why'>avg cost " + m2(avg) + " · paid $" + x.cost + (x.ch ? " · last upd " + E(x.ch) + "%" : "") +
            (x.streak ? " · streak " + (x.streak > 0 ? "+" : "") + x.streak : "") + "</div>" +
          (x.sec || x.risk ? "<div class='why'>" + [x.sec ? E(x.sec) + " <span class='" + cc + "'>" + E(x.cond || "") + "</span>" : "", x.risk ? "risk " + E(x.risk) : ""].filter(Boolean).join(" · ") + "</div>" : "") +
          (x.policy ? "<div class='why'>dividend: " + E(x.policy) + (x.rate ? " <span class='mut'>(at most " + m2(Math.min(x.value * x.rate / 100, (x.capPer || 1) * x.shares)) + ")</span>" : "") + "</div>" : "") +
          "</div>"; }).join(""));
      var A = D.awards || {}, ms = "";
      [ ["profit", "profits"], ["loss", "losses"] ].forEach(function(s2){
        var list = arr(A[ s2[0] ]); if (!list.length) return;
        var open = list.filter(function(a){ return !/locked/i.test(a.status); });
        var next = list.filter(function(a){ return /locked/i.test(a.status); })[0];
        ms += "<div class='ln wrap'><span class='mut'>realized " + s2[1] + ":</span> " + open.length + " of " + list.length + " reached" +
          (next ? " · next <b>$" + next.amt + "</b> " + E(next.name) : "") + "</div>";
        open.filter(function(a){ return !/claimed/i.test(a.status); }).forEach(function(a){
          ms += "<div class='ln wrap hold'>" + E(a.name) + " ($" + a.amt + "): " + E(a.status) + "</div>"; });
      });
      if (ms) o += blk("Milestones", ms + (P.realized != null ? "<div class='ln mut'>your realized total " + money(P.realized) + "</div>" : ""));
      var tr = arr(D.trades);
      if (tr.length) o += blk("Recent trades", tr.slice(0, 8).map(tradeRow).join(""));
      return o;
    }
    if (k === "advice") {
      var A = arr(D.advice); if (!A.length) return "<span class='mut'>Advice appears after the first price check</span>";
      var by = function(g){ return A.filter(function(x){ return x.g === g; }); }, o2 = "";
      var tm = by("time")[0]; if (tm) o2 += "<div class='ln mut'>⏱ " + E(tm.text) + "</div>";
      var now = by("now");
      if (now.length) o2 += blk("Do now", now.map(function(x){
        return "<div class='card " + (x.act === "SELL" ? "s" : "b") + "'><div class='ln'><b class='" + (x.act === "SELL" ? "dn" : "up") + "'>" + x.act + "</b> " + chip(x.t) + " x" + x.n +
          (x.cost ? " <span class='mut'>~$" + x.cost + "</span>" : "") + "</div>" + arr(x.why).map(function(y){ return "<div class='why'>" + E(y) + "</div>"; }).join("") + "</div>"; }).join(""));
      var hold = by("hold")[0]; if (hold) o2 += "<div class='ln wrap hold'>" + E(hold.text) + "</div>";
      function opts(g, title, c){
        var xs = by(g); if (!xs.length) return "";
        return blk(title, xs.map(function(x){
          if (!x.t) return "<div class='ln wrap mut'>" + E(x.text) + "</div>";
          return "<div class='card " + (c === "up" ? "b" : "s") + "'><div class='ln'>" + chip(x.t) + " <span>$" + Number(x.p).toFixed(2) + "</span> <span class='pill " + c + "'>" + (x.sc > 0 ? "+" : "") + x.sc + "</span>" +
            (g === "buyopt" ? " <span class='mut'>" + (x.afford > 0 ? "afford " + x.afford : "can't afford") + "</span>" : "") + "</div>" +
            arr(x.why).map(function(y){ return "<div class='why'>" + E(y) + "</div>"; }).join("") + "</div>"; }).join(""));
      }
      o2 += opts("buyopt", "Buy options", "up") + opts("sellopt", "Sell options", "dn");
      A.filter(function(x){ return !x.g; }).forEach(function(x){ o2 += "<div class='ln wrap " + E(x.kind) + "'>" + E(x.text) + "</div>"; });
      return o2;
    }
    if (k === "news") {
      var n = arr(D.news).map(function(x){
        return "<b class='" + (x.mood == "bad" ? "dn" : x.mood == "good" ? "up" : "hold") + "'>" + E(x.t) + "</b> " + E(x.text) + " <span class='mut'>" + x.mins + "m</span>"; });
      if (!n.length) n.push("<span class='mut'>No company news waiting on a price move</span>");
      arr(D.recent).forEach(function(x){
        n.push("<b class='tk' data-co='" + E(x.t) + "'>" + E(x.t) + "</b> " + E(x.text) + " <span class='mut'>" + (x.mins < 60 ? x.mins + "m" : Math.round(x.mins / 60) + "h") + "</span>"); });
      return lines(n, rows);
    }
    if (k === "movers") {
      var c = Math.max(1, Math.floor(w / 240)), sw = narrow ? 48 : 64;
      var Q = {}; arr(D.quotes).forEach(function(q){ Q[q.t] = q; });
      return "<div class='grid' style='grid-template-columns:repeat(" + c + ",minmax(0,1fr))'>" +
        arr(D.movers).slice(0, rows * c).map(function(x){
          var st = (Q[x.t] || {}).streak || 0;
          return "<span class='ln mv tk' data-co='" + E(x.t) + "'><b class='" + ((Q[x.t] || {}).own ? "own" : "") + "'>" + E(x.t) + "</b> " +
            spark(series(D, x.t).slice(-24), sw, 12) + " <span class='" + cls(x.ch) + "'>" + pct(x.ch) + "</span>" +
            (narrow ? "" : " <span class='mut'>$" + Number(x.p).toFixed(2) + "</span>") +
            (Math.abs(st) >= 3 ? " <span class='" + (st > 0 ? "up" : "dn") + "' title='streak'>" + (st > 0 ? "↑" : "↓") + Math.abs(st) + "</span>" : "") + "</span>"; }).join("") + "</div>";
    }
    if (k === "sectors" && arr(D.sectors).length && arr(D.sectors)[0].tk) {
      var RANK = { Strong:0, Strengthening:1, Steady:2, Softening:3, Weakening:4, Weak:5 }, groups = {}, ordr = [];
      arr(D.sectors).forEach(function(s){ if (!groups[s.cond]) { groups[s.cond] = []; ordr.push(s.cond); } groups[s.cond].push(s); });
      ordr.sort(function(a, b){ return (RANK[a] == null ? 9 : RANK[a]) - (RANK[b] == null ? 9 : RANK[b]); });
      return ordr.map(function(c){
        var cl = /Strong|Strengthening/.test(c) ? "up" : /Soft|Weak/.test(c) ? "dn" : "mut";
        return blk("<span class='" + cl + "'>" + E(c) + "</span>", groups[c].map(function(s){
          return "<div class='ln wrap'>" + E(s.name) + (s.own ? " <span class='own'>★" + s.own + "</span>" : "") +
            (w > 260 && arr(s.tk).length ? " <span class='mut'>" + arr(s.tk).map(function(t){ return "<span class='tk' data-co='" + E(t) + "'>" + E(t) + "</span>"; }).join(" ") + "</span>" : "") + "</div>"; }).join(""));
      }).join("");
    }
    if (k === "sectors") {
      var c2 = Math.max(1, Math.floor(w / 240));
      return "<div class='grid' style='grid-template-columns:repeat(" + c2 + ",minmax(0,1fr))'>" +
        arr(D.sectors).slice(0, rows * c2).map(function(s){
          var good = /Strong|Strengthening/.test(s.cond), bad = /Soft|Weak/.test(s.cond);
          return "<span class='ln'><b class='" + (good ? "up" : bad ? "dn" : "mut") + "'>" + E(s.cond) + "</b> " + E(s.name) + "</span>"; }).join("") + "</div>";
    }
    return "";
  }
  function applyFont(d){
    if (!d.font) return;
    var r = document.documentElement.style;
    if (d.font.family) {
      var f = String(d.font.family).trim();
      if (!/[,'"]/.test(f)) f = "\"" + f + "\"";
      r.setProperty("--font", f + ", Consolas, \"Cascadia Mono\", Menlo, monospace");
    }
    if (d.font.size) r.setProperty("--fs", d.font.size + "px");
  }
</script>
]]

local BOARD_HTML = CSS .. [[
<style>
  .board { display:flex; flex-direction:column; height:100%; position:relative; }
  .board.strip .head { margin-top:20px; }          /* below MudForge's invisible drag strip */
  .board.cog .head { padding-right:30px; }          /* clear of the ⚙️ cog */
  .head { flex:none; display:flex; align-items:center; gap:10px; padding:3px 8px; white-space:nowrap; overflow:hidden;
          background:var(--card); border-bottom:1px solid var(--line); position:relative; z-index:5; }
  .head .k { color:var(--mut); }
  .head > span { flex:0 1 auto; min-width:0; overflow:hidden; text-overflow:ellipsis; }
  .head > .burger, .head > .btn, .head > .cashv, .head > .nextv { flex:none; overflow:visible; }
  .btn .n { display:none; } .narrow .btn .w { display:none; } .narrow .btn .n { display:inline; }
  .narrow .head .btn { padding:0 5px; }
  .burger { flex:none; cursor:pointer; color:var(--brass); font-size:1.15em; padding:0 2px; user-select:none; }
  .sp { flex:1; min-width:0; }
  .narrow .k, .narrow .advise { display:none; }
  .narrow .head { gap:7px; padding-left:6px; padding-right:6px; }
  .tiny .nextv { display:none; }
  .micro .gainv { display:none; }
  .drawer { position:absolute; left:0; right:0; top:var(--headH,24px); z-index:4; background:var(--card);
            border-bottom:1px solid var(--brass); transform:translateY(-110%); visibility:hidden;
            transition:transform .22s ease, visibility 0s linear .22s; max-height:calc(100% - var(--headH,24px)); overflow:auto; }
  .drawer.open { transform:translateY(0); visibility:visible; transition:transform .22s ease; }
  .drawer .it { padding:4px 10px; cursor:pointer; border-top:1px solid var(--line); display:flex; gap:8px; align-items:center; }
  .drawer .it:hover { background:#1d1d22; color:var(--brass); }
  .drawer .it .mut { margin-left:auto; }
  .drawer .it.dh { cursor:default; color:var(--mut); font-size:.8em; letter-spacing:.08em; text-transform:uppercase; padding-top:6px; }
  .drawer .it.dh:hover { background:none; color:var(--mut); }
  .narrow .drawer .it .mut { display:none; }
  .drawer .seg { display:flex; flex-wrap:wrap; justify-content:flex-end; gap:3px; margin-left:auto; }
  .drawer .seg span { padding:0 6px; border:1px solid var(--line); border-radius:3px; }
  .drawer .seg span.on { background:var(--brass); color:#141008; border-color:var(--brass); }
  .body { flex:1; min-height:0; display:grid; gap:1px; background:var(--line); overflow:hidden; }
  .pane { background:var(--bg); padding:1px 6px; overflow-y:auto; overflow-x:hidden; min-width:0; cursor:pointer; }
  .pane:hover h4::after { content:" ⤢"; color:var(--mut); }
  .acc { flex:1; min-height:0; display:flex; flex-direction:column; background:var(--bg); overflow:hidden; width:100%; }
  .acc .sw { flex:none; display:flex; align-items:center; gap:4px; padding:1px 4px; background:var(--card); color:var(--brass); font-weight:700; user-select:none; }
  .acc .sw .ar { cursor:pointer; padding:0 6px; color:var(--mut); } .acc .sw .ar:hover { color:var(--brass); }
  .acc .sw .nm { flex:1; text-align:center; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; cursor:pointer; }
  .acc .hd { flex:none; display:flex; align-items:center; gap:6px; padding:1px 6px; cursor:pointer; user-select:none;
             color:var(--brass); font-weight:700; border-top:1px solid var(--line); background:var(--card); white-space:nowrap; }
  .acc .hd:hover { color:var(--ink); }
  .acc .hd .ch { color:var(--mut); transition:transform .2s ease; display:inline-block; width:1ch; }
  .acc .hd.on .ch { transform:rotate(90deg); color:var(--brass); }
  .acc .hd .sum { margin-left:auto; color:var(--mut); font-weight:400; overflow:hidden; text-overflow:ellipsis; }
  .acc .hd .pop { color:var(--mut); font-weight:400; padding:0 2px; }
  .acc .hd .pop:hover { color:var(--brass); }
  .acc .bd { flex:none; min-height:0; overflow-y:auto; overflow-x:hidden; padding:1px 6px 2px 14px; }
  .acc .bd::-webkit-scrollbar, .pane::-webkit-scrollbar, .content::-webkit-scrollbar { width:6px; }
  .acc .bd::-webkit-scrollbar-thumb, .pane::-webkit-scrollbar-thumb, .content::-webkit-scrollbar-thumb { background:#33333b; border-radius:3px; }
  .fade { animation:fi .35s ease; } @keyframes fi { from { opacity:0; } to { opacity:1; } }
  .lanes { flex:none; }
  @media (prefers-reduced-motion:reduce) { .lane .trk { animation:none; padding-left:8px; } .fade, .drawer { animation:none; transition:none; } }
</style>
<div class="board" id="board">
  <div class="head" id="head">
    <span class="burger" id="burger" title="Menu">☰</span>
    <span class="cashv"><span class="k">cash </span><b id="cash">?</b></span>
    <span class="gainv"><span class="k">value </span><b id="pv">?</b> <b id="pg"></b></span>
    <span class="nextv" id="nextv" title="time to the next price update"><span class="k">next </span><b id="cd">?</b></span>
    <span class="sp"></span>
    <span class="btn advise" data-mud-action="advise">advise</span>
    <span class="btn go" id="go" data-mud-action="plan" title="Show suggested commands; no trade or movement is sent" style="display:none"><span class="w">plan</span><span class="n">plan</span></span>
  </div>
  <div class="drawer" id="drawer"></div>
  <div class="body" id="body"></div>
  <div class="lanes" id="lanes"></div>
</div>
]] .. RENDER_JS .. [[
<script>
  var D = null, prefs = null, nextAt = null, skew = 0, cur = 0, hover = false, panes = 1, rows = 0, ncols = 1;
  var SHORT = { holdings:"Port", advice:"Adv", news:"News", movers:"Px", sectors:"Sec", market:"Mkt" };
  function active(){ return prefs.order.filter(function(k){ return prefs.pages[k]; }); }
  function buildLanes(){
    setLanes(document.getElementById("lanes"), prefs.tickerOut ? "" : lanesHTML(D, prefs.lanes || 1, speedOf(prefs)));
  }
  function drawerHTML(){
    var h = ["holdings", "movers", "market", "news", "advice", "sectors"].map(function(k){
      return "<div class='it' data-open='" + k + "'>" + NAMES[k] + "<span class='mut'>open ⤢</span></div>"; }).join("");
    h += "<div class='it'>Show<span class='seg'>" + prefs.order.map(function(k){
      return "<span data-tog='" + k + "' title='" + NAMES[k] + "' class='" + (prefs.pages[k] ? "on" : "") + "'>" + SHORT[k] + "</span>"; }).join("") + "</span></div>";
    function seg(label, key, opts){
      return "<div class='it'>" + label + "<span class='seg'>" + opts.map(function(o){
        return "<span data-set='" + key + ":" + o[0] + "' class='" + (String(prefs[key]) === String(o[0]) ? "on" : "") + "'>" + o[1] + "</span>"; }).join("") + "</span></div>";
    }
    h += "<div class='it dh'>Settings</div>";
    h += seg("Speed", "speed", [ ["slow", "Slow"], ["normal", "Normal"], ["fast", "Fast"] ]);
    h += "<div class='it'>Lines<span class='seg'>" + [1, 2, 3].map(function(n){
      return "<span data-lanes='" + n + "' class='" + ((prefs.lanes || 1) === n ? "on" : "") + "'>" + n + "</span>"; }).join("") + "</span></div>";
    h += seg("Ticker", "tickerOut", [ ["false", "In board"], ["true", "Own widget"] ]);
    if (prefs.tickerOut) h += seg("Ticker bar", "tickerSlim", [ ["false", "Title"], ["true", "Slim"] ]);
    h += seg("Inspector", "inspMode", [ ["popup", "Pop-up"], ["panel", "Panel"] ]);
    h += seg("Blank lines", "hideBlanks", [ ["true", "Hide"], ["false", "Show"] ]);
    h += "<div class='it' data-act='reset'>Reset settings</div>";
    h += "<div class='it' data-act='lock'>" + (prefs.locked ? "Show title bar" : "Lock in place (hide title bar)") + "</div>";
    h += "<div class='it' data-act='advise'>Advise now</div>";
    h += "<div class='it' data-act='refresh'>Refresh now</div>";
    return h;
  }
  var ACC = false, BW = 0;
  function summary(k){
    if (k === "holdings") { var tv = 0, tc = 0; arr(D.holdings).forEach(function(h){ tv += h.value; tc += h.cost; }); return tc ? "$" + Math.round(tv) + " " + pct((tv / tc - 1) * 100) : ""; }
    if (k === "advice") { var a = arr(D.advice).filter(function(x){ return x.g === "now"; }).length; return a ? a + " to do" : (arr(D.advice).length ? "hold" : ""); }
    if (k === "news") { var c = arr(D.news).length; return c ? c + " pending" : ""; }
    if (k === "movers") { var m = D.market || {}; return m.adv != null ? "▲" + m.adv + " ▼" + m.dec : ""; }
    if (k === "sectors") { var s = arr(D.sectors).filter(function(x){ return /Strong|Strengthening/.test(x.cond); }).length; return s ? s + " strong" : ""; }
    if (k === "market") { return (D.market || {}).mood || ""; }
    return "";
  }
  // Everything stays open while it fits; only when space runs out do sections fold,
  // biggest first, never the one you picked (that one scrolls if it must).
  // Too short even for the headers: one row with ◂ name ▸ and the picked section below it.
  function renderAcc(){
    var keys = active(), sel = prefs.open, closed = prefs.closed || {};
    if (keys.indexOf(sel) < 0) sel = keys[0];
    var body = document.getElementById("body"), W = (BW || window.innerWidth) - 20;
    var scroll = {};
    Array.prototype.forEach.call(body.querySelectorAll(".bd"), function(b){ scroll[b.dataset.bd || "_"] = b.scrollTop; });
    var html = "<div class='acc' id='acc'>";
    keys.forEach(function(k){
      html += "<div class='hd on' data-acc='" + k + "'><span class='ch'>›</span>" + NAMES[k] +
              "<span class='sum'>" + E(summary(k)) + "</span><span class='pop' data-open='" + k + "' title='Inspect'>⤢</span></div>" +
              "<div class='bd' data-bd='" + k + "'>" + pageHTML(D, k, W, 999) + "</div>";
    });
    // nothing changed since the last draw: leave it alone (no flicker, scroll stays put)
    var key = html + "|" + body.clientHeight + "|" + W + "|" + sel + "|" + JSON.stringify(closed);
    if (body._key === key) return;
    body._key = key;
    body.innerHTML = html + "</div>";
    var avail = body.clientHeight, hds = 0, sizes = {}, total = 0, hdH = 0;
    body.querySelectorAll(".hd").forEach(function(h){ hds += h.offsetHeight; hdH = h.offsetHeight; });
    if (hds + 2 * hdH > avail) {   // compact switcher
      var i = keys.indexOf(sel);
      body.innerHTML = "<div class='acc'><div class='sw'><span class='ar' data-step='-1'>◂</span><span class='nm' data-open='" + sel + "'>" + NAMES[sel] +
        " <span class='mut' style='font-weight:400'>" + E(summary(sel)) + "</span></span><span class='ar' data-step='1'>▸</span></div>" +
        "<div class='bd' data-bd='" + sel + "' style='flex:1 1 0;overflow-y:auto'>" + pageHTML(D, sel, W, 999) + "</div></div>";
      var one = body.querySelector(".bd"); if (one && scroll[sel]) one.scrollTop = scroll[sel];
      return;
    }
    body.querySelectorAll(".bd").forEach(function(b){ sizes[b.dataset.bd] = b.scrollHeight; });
    var open = {};
    keys.forEach(function(k){ open[k] = !closed[k] || k === sel; if (open[k]) total += sizes[k]; });
    var order = keys.filter(function(k){ return k !== sel && open[k]; }).sort(function(a, b){ return sizes[b] - sizes[a]; });
    // Each open section may shrink to ~4 lines (then scrolls); fold only when even that won't fit.
    var minH = 4 * (hdH || 16);
    function need(){ var n = 0; keys.forEach(function(k){ if (open[k]) n += Math.min(sizes[k], k === sel ? minH * 1.5 : minH); }); return n; }
    while (hds + need() > avail && order.length) { var k = order.shift(); open[k] = false; }
    var room = avail - hds, natural = 0;
    keys.forEach(function(k){ if (open[k]) natural += sizes[k]; });
    keys.forEach(function(k){
      var h = body.querySelector(".hd[data-acc='" + k + "']"), b = body.querySelector(".bd[data-bd='" + k + "']");
      h.classList.toggle("on", open[k]);
      if (!open[k]) { b.style.display = "none"; return; }
      b.style.overflowY = "auto";
      if (natural <= room) {   // everything fits: the picked one takes the spare space
        b.style.flex = k === sel ? "1 0 auto" : "none";
      } else {                 // share the space; each scrolls
        b.style.flex = "0 1 " + sizes[k] + "px";
        b.style.minHeight = Math.min(sizes[k], k === sel ? minH * 1.5 : minH) + "px";
        if (k === sel) b.style.flexGrow = "1";
      }
    });
    Array.prototype.forEach.call(body.querySelectorAll(".bd"), function(b){ if (scroll[b.dataset.bd]) b.scrollTop = scroll[b.dataset.bd]; });
  }
  function layout(){
    if (!D) return;
    var fs = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--fs")) || 13;
    var b = document.getElementById("board"), lh = fs * 1.25;
    var H = b.clientHeight || window.innerHeight, W = b.clientWidth || window.innerWidth; BW = W;
    b.classList.toggle("narrow", W < 480); b.classList.toggle("tiny", W < 260); b.classList.toggle("micro", W < 150);
    var head = document.getElementById("head"), body = document.getElementById("body");
    var headBottom = head.offsetTop + head.offsetHeight;
    document.documentElement.style.setProperty("--headH", headBottom + "px");
    var lanesH = document.getElementById("lanes").offsetHeight;
    var free = H - headBottom - lanesH - 4;
    rows = Math.floor(free / lh) - 1;
    var cols = Math.max(1, Math.min(active().length, Math.floor(W / 300))); ncols = cols;
    ACC = cols === 1;
    body.style.display = (rows >= 1) ? (ACC ? "flex" : "") : "none";
    if (ACC) { body.style.gridTemplateColumns = ""; body.style.gridTemplateRows = ""; body._pk = null; renderAcc(); return; }
    body._key = null;
    var stack = Math.max(1, Math.min(Math.floor((rows + 1) / 7), Math.ceil(active().length / cols)));
    panes = Math.max(1, Math.min(active().length, cols * stack));
    if (stack > 1) rows = Math.floor((rows + 1) / stack) - 1;
    body.style.gridTemplateColumns = "repeat(" + cols + ",minmax(0,1fr))";
    body.style.gridTemplateRows = "repeat(" + stack + ",minmax(0,1fr))";
    render();
  }
  function render(rotated){
    if (!D || rows < 1) return;
    if (ACC) { renderAcc(); return; }
    var keys = active(); if (!keys.length) return;
    if (prefs.pin && keys.indexOf(prefs.pin) >= 0) cur = keys.indexOf(prefs.pin);
    cur = cur % keys.length;
    var w = (BW || window.innerWidth) / ncols, html = "";
    for (var p = 0; p < panes; p++) {
      var k = keys[(cur + p) % keys.length];
      html += "<div class='pane" + (rotated ? " fade" : "") + "' data-open='" + k + "'><h4>" + NAMES[k] + "</h4>" + pageHTML(D, k, w, rows) + "</div>";
    }
    var bodyEl = document.getElementById("body"), pk = html.replace(/ fade'/g, "'") + "|" + panes;
    if (bodyEl._pk === pk) return;
    var sc = Array.prototype.map.call(bodyEl.querySelectorAll(".pane"), function(p){ return p.scrollTop; });
    bodyEl._pk = pk; bodyEl.innerHTML = html;
    if (!rotated) Array.prototype.forEach.call(bodyEl.querySelectorAll(".pane"), function(p, i){ if (sc[i]) p.scrollTop = sc[i]; });
  }
  setInterval(function(){
    if (!D || hover || prefs.pin || ACC) return;
    var n = active().length; if (n > panes) { cur = (cur + 1) % n; render(true); }
  }, 8000);
  function tick(){
    var el = document.getElementById("cd");
    if (!nextAt) { el.textContent = "?"; return; }
    var s = Math.max(0, Math.round((nextAt - (Date.now() + skew)) / 1000));
    el.textContent = Math.floor(s / 60) + ":" + ("0" + (s % 60)).slice(-2);
  }
  setInterval(tick, 1000);
  window.addEventListener("resize", layout);
  var rq = 0;
  if (window.ResizeObserver) new ResizeObserver(function(){ cancelAnimationFrame(rq); rq = requestAnimationFrame(layout); }).observe(document.getElementById("board"));
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(function(){ layout(); });
  // ---------------- inspector (a separate pane; Lua places it beside this board)
  function inspect(k, t){
    if (k === "co" && !t) return;
    document.getElementById("drawer").classList.remove("open");
    mudforge.send("open", { k:k, t:t || null, rect:myRect() });
  }
  // A click on the board that is not on something inspectable closes the pane.
  document.addEventListener("click", function(e){
    if (e.target.closest("[data-co],[data-open]")) return;
    mudforge.send("inspclose", {});
  }, true);

  var dr = document.getElementById("drawer");
  document.getElementById("burger").addEventListener("click", function(){ dr.innerHTML = drawerHTML(); dr.classList.toggle("open"); });
  dr.addEventListener("click", function(e){
    var t = e.target.closest("[data-open],[data-lanes],[data-act],[data-tog],[data-set]"); if (!t) return;
    if (t.dataset.set) { var kv = t.dataset.set.split(":"); mudforge.send("set", { key:kv[0], value:kv[1] }); return; }
    if (t.dataset.tog) { var k2 = t.dataset.tog; prefs.pages[k2] = !prefs.pages[k2]; if (!active().length) prefs.pages[k2] = true;
      mudforge.send("prefs", prefs); layout(); dr.innerHTML = drawerHTML(); return; }
    if (t.dataset.lanes) { prefs.lanes = Number(t.dataset.lanes); mudforge.send("prefs", prefs); buildLanes(); layout(); dr.innerHTML = drawerHTML(); return; }
    if (t.dataset.act === "lock") { prefs.locked = !prefs.locked; mudforge.send("prefs", prefs); }
    else if (t.dataset.act) { mudforge.send("act", { act:t.dataset.act }); }
    if (t.dataset.open) { inspect(t.dataset.open); }
    dr.classList.remove("open");
  });
  var body = document.getElementById("body");
  body.addEventListener("mouseenter", function(){ hover = true; });
  body.addEventListener("mouseleave", function(){ hover = false; });
  document.getElementById("lanes").addEventListener("click", function(e){
    var c = e.target.closest("[data-co]"); if (c) inspect("co", c.dataset.co);
  });
  body.addEventListener("click", function(e){
    var c = e.target.closest("[data-co]");
    if (c) { inspect("co", c.dataset.co); return; }
    var p = e.target.closest("[data-open]");
    if (p && (!ACC || p.classList.contains("pop") || p.classList.contains("nm"))) { inspect(p.dataset.open); return; }
    var st = e.target.closest("[data-step]");
    if (st) { var ks = active(), i = ks.indexOf(prefs.open); if (i < 0) i = 0;
      prefs.open = ks[(i + Number(st.dataset.step) + ks.length) % ks.length]; mudforge.send("prefs", prefs); renderAcc(); return; }
    var h = e.target.closest("[data-acc]");
    if (h) {
      var k = h.dataset.acc; prefs.closed = prefs.closed || {};
      if (h.classList.contains("on")) { prefs.closed[k] = true; if (prefs.open === k) prefs.open = null; }
      else { prefs.closed[k] = false; prefs.open = k; }
      if (!prefs.open) { var ks2 = active().filter(function(x){ return !prefs.closed[x]; }); prefs.open = ks2[0] || k; }
      mudforge.send("prefs", prefs); renderAcc();
    }
  });
  document.addEventListener("contextmenu", function(e){
    e.preventDefault();
    var items = [{ type:"label", text:"Pages in the board" }];
    prefs.order.forEach(function(k){ items.push({ type:"item", id:"t:" + k, text:NAMES[k], checked:!!prefs.pages[k] }); });
    items.push({ type:"separator" });
    items.push({ type:"item", id:"up", text:"Move first page later" });
    items.push({ type:"item", id:"unpin", text:"Resume rotating", disabled:!prefs.pin });
    items.push({ type:"item", id:"lock", text:prefs.locked ? "Show title bar" : "Hide title bar" });
    mudforge.showMenu(items, e);
  });
  mudforge.onMessage(function(d){
    if (d.menu) {
      var o = prefs.order, k = active()[cur], i = o.indexOf(k);
      if (d.menu.indexOf("t:") === 0) { var t = d.menu.slice(2); prefs.pages[t] = !prefs.pages[t]; if (!active().length) prefs.pages[t] = true; }
      else if (d.menu === "up" && i >= 0 && i < o.length - 1) { o.splice(i, 1); o.splice(i + 1, 0, k); }
      else if (d.menu === "unpin") prefs.pin = null;
      else if (d.menu === "lock") prefs.locked = !prefs.locked;
      mudforge.send("prefs", prefs); layout(); return;
    }
    D = d; prefs = prefs || d.prefs; if (!prefs.lanes) prefs.lanes = 1;
    if (d.prefs) ["speed", "tickerOut", "tickerSlim", "inspMode", "hideBlanks", "lanes", "locked"].forEach(function(k){ prefs[k] = d.prefs[k]; });
    if (dr.classList.contains("open")) dr.innerHTML = drawerHTML();
    if (!prefs.closed || Array.isArray(prefs.closed)) prefs.closed = {};
    if (!prefs.pages || Array.isArray(prefs.pages)) prefs.pages = { market:true, holdings:true, advice:true, news:true, sectors:true, movers:true };
    applyFont(d);
    var bd = document.getElementById("board"), ch = d.chrome || {};
    if (bd.classList.contains("strip") !== !!ch.strip || bd.classList.contains("cog") !== !!ch.cog) {
      bd.classList.toggle("strip", !!ch.strip); bd.classList.toggle("cog", !!ch.cog); setTimeout(layout, 0);
    }
    nextAt = d.next; skew = d.now - Date.now(); tick();
    document.getElementById("nextv").title = "time to the next price update (about every " + (d.every || 20) + " min)";
    document.getElementById("cash").textContent = d.cash != null ? "$" + d.cash : "?";
    var tv = 0, tc = 0;
    arr(d.holdings).forEach(function(h){ tv += h.value; tc += h.cost; });
    document.getElementById("pv").textContent = tc ? "$" + tv.toFixed(0) : "?";
    var pg = document.getElementById("pg"), g = tc ? (tv / tc - 1) * 100 : null;
    pg.textContent = g == null ? "" : pct(g); pg.className = g == null ? "" : cls(g);
    document.getElementById("go").style.display = d.hasPlan ? "" : "none";
    buildLanes(); layout();
  }, { arrays: true });
  mudforge.send("ready", {});
</script>
]]

local TICKER_HTML = CSS .. [[
<style>
  html, body { background:var(--bg); }
  #lanes { height:100%; display:flex; flex-direction:column; overflow:hidden; }
  #lanes .lane { flex:1 1 0; height:auto; min-height:0; border-top:1px solid var(--line); }
  #lanes .lane:first-child { border-top:none; }
</style>
<div id="lanes"></div>
]] .. RENDER_JS .. [[
<script>
  var D = null, P = {};
  function LH(){ var fs = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--fs")) || 13; return fs * 1.25 + 5; }
  function draw(){
    if (!D) return;
    // as many lines as the widget's height has room for (a docked widget is several lines tall)
    var fit = Math.max(1, Math.min(5, Math.floor(window.innerHeight / LH())));
    setLanes(document.getElementById("lanes"), lanesHTML(D, fit, speedOf(P)));
  }
  window.addEventListener("resize", draw);
  document.addEventListener("click", function(e){
    var c = e.target.closest("[data-co]"); if (c) mudforge.send("open", { k:"co", t:c.dataset.co, rect:myRect() });
  });
  document.addEventListener("contextmenu", function(e){
    e.preventDefault();
    mudforge.showMenu([
      { type:"label", text:"Ticker speed" },
      { type:"item", id:"speed:slow", text:"Slow", checked:P.speed === "slow" },
      { type:"item", id:"speed:normal", text:"Normal", checked:!P.speed || P.speed === "normal" },
      { type:"item", id:"speed:fast", text:"Fast", checked:P.speed === "fast" },
      { type:"separator" },
      { type:"label", text:"Lines" },
      { type:"item", id:"lanes:1", text:"1 line", checked:(P.lanes || 1) === 1 },
      { type:"item", id:"lanes:2", text:"2 lines", checked:P.lanes === 2 },
      { type:"item", id:"lanes:3", text:"3 lines", checked:P.lanes === 3 },
      { type:"separator" },
      { type:"item", id:"tickerSlim:" + (P.tickerSlim ? "false" : "true"), text:P.tickerSlim ? "Show title bar (to move or re-dock)" : "Slim: hide title bar" },
      { type:"item", id:"tickerOut:false", text:"Put ticker back in the board" }
    ], e);
  });
  mudforge.onMessage(function(d){ D = d; P = d.prefs || {}; applyFont(d); draw(); }, { arrays: true });
  mudforge.send("ready", {});
</script>
]]

local POP_HTML = CSS .. [[
<style>
  .pop { display:flex; flex-direction:column; height:100%; }
  .tabs { flex:none; display:flex; gap:4px; flex-wrap:wrap; padding:4px 8px; background:var(--card); border-bottom:1px solid var(--line); }
  .tab { cursor:pointer; color:var(--mut); padding:0 6px; border-radius:3px; user-select:none; }
  .tab.on { background:var(--brass); color:#141008; }
  .pop { border:1px solid var(--brass); border-radius:4px; overflow:hidden; animation:pin .18s ease; }
  .pop.panel { border:none; border-radius:0; animation:none; }
  @keyframes pin { from { opacity:0; transform:translateX(-8px); } to { opacity:1; transform:none; } }
  .ttl { flex:none; display:flex; align-items:center; gap:6px; padding:3px 8px; background:var(--card); color:var(--brass); font-weight:700; }
  .ttl #ttl { flex:1; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .ttl { padding-right:22px !important; }   /* keep ✕ clear of the corner resize grip */
  .ttl .x { cursor:pointer; color:var(--mut); padding:0 6px; border:1px solid var(--line); border-radius:3px; line-height:1.2; }
  .ttl .x:hover { color:var(--brass); border-color:var(--brass); }
  .content { flex:1; min-height:0; overflow:auto; padding:6px 10px; }
  .content::-webkit-scrollbar { width:6px; } .content::-webkit-scrollbar-thumb { background:#33333b; border-radius:3px; }
  .content .ln { white-space:normal; overflow:visible; padding:1px 0; }
  .content .ln.mv { white-space:nowrap; overflow:hidden; }
  select { background:var(--card); color:var(--ink); border:1px solid var(--line); border-radius:4px; font:inherit; margin-bottom:4px; max-width:100%; }
  .foot { flex:none; display:flex; gap:6px; padding:4px 8px; border-top:1px solid var(--line); }
</style>
<div class="pop" id="popRoot">
  <div class="ttl"><span id="ttl">Inspector</span><span class="x" id="x" title="Close (Esc)">✕</span></div>
  <div class="tabs" id="tabs"></div>
  <div class="content" id="content"></div>
  <div class="foot"><span class="btn" data-mud-action="advise">advise</span><span class="btn go" id="go" data-mud-action="plan" style="display:none">plan</span></div>
</div>
]] .. RENDER_JS .. [[
<script>
  var D = null, k = "holdings", co = null, asked = null;
  NAMES.co = "Company";
  function draw(refresh){
    if (!D) return;
    // a background data refresh must not close the company picker while it is open
    if (refresh && document.activeElement && document.activeElement.id === "pick") return;
    var tabs = ["holdings", "movers", "market", "news", "advice", "sectors", "co"];
    var q0 = k === "co" ? arr(D.quotes).filter(function(x){ return x.t === co; })[0] : null;
    document.getElementById("ttl").textContent = k === "co" ? (co + (q0 && q0.name ? " · " + q0.name : "")) : NAMES[k];
    var hs0 = arr(D.holdings), qs0 = arr(D.quotes);
    if (k === "co" && !co && qs0.length) co = (hs0[0] && hs0[0].t) || qs0[0].t;
    setKeepScroll(document.getElementById("tabs"), tabs.map(function(x){
      return "<span class='tab" + (x === k ? " on" : "") + "' data-k='" + x + "'>" + (x === "co" && co ? E(co) : NAMES[x]) + "</span>"; }).join(""));
    var box = document.getElementById("content"), view = k + ":" + (co || "");
    if (box._view !== view) { box._view = view; box._html = null; box.scrollTop = 0; }
    if (k === "co") {
      var pick = "<select id='pick'>" + qs0.map(function(q){ return "<option value='" + E(q.t) + "'" + (q.t === co ? " selected" : "") + ">" + E(q.t) + " — " + E(q.name || "") + "</option>"; }).join("") + "</select>";
      if (setKeepScroll(box, pick + companyHTML(D, co, window.innerWidth - 24)))
        document.getElementById("pick").addEventListener("change", function(e){ co = e.target.value; draw(); });
      if (asked !== co) { asked = co; mudforge.send("want", { t:co }); }
    } else setKeepScroll(box, pageHTML(D, k, window.innerWidth - 20, 99));
    document.getElementById("go").style.display = D.hasPlan ? "" : "none";
  }
  document.getElementById("tabs").addEventListener("click", function(e){ var x = e.target.getAttribute("data-k"); if (x) { k = x; draw(); } });
  document.getElementById("content").addEventListener("click", function(e){ var c = e.target.closest("[data-co]"); if (c) { co = c.dataset.co; k = "co"; draw(); } });
  window.addEventListener("resize", function(){ document.getElementById("content")._html = null; draw(); });
  var PANEL = false;
  function bye(){ if (!PANEL) mudforge.send("inspclose", {}); }
  document.getElementById("x").addEventListener("click", bye);
  document.addEventListener("keydown", function(e){ if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); bye(); } }, true);
  // Close when focus moves to anything outside the pane (terminal, board, other widgets).
  // A click inside the pane can briefly hand the keyboard back to the command line,
  // so a blur right after an inside click is ignored.
  var insideAt = 0;
  document.addEventListener("pointerdown", function(){ insideAt = Date.now(); }, true);
  window.addEventListener("blur", function(){
    if (PANEL) return;
    var since = Date.now() - insideAt;
    setTimeout(function(){
      if (document.hasFocus()) return;
      if (since < 400 || Date.now() - insideAt < 400) return;
      bye();
    }, 150);
  });
  mudforge.onMessage(function(d){
    if (d.panel != null) { PANEL = !!d.panel; document.getElementById("x").style.display = PANEL ? "none" : "";
      document.getElementById("popRoot").classList.toggle("panel", PANEL); }
    // the keyboard is left on the command line, so you can keep typing ssi / ssx
    if (d.show) k = d.show;
    if (d.co) { co = d.co; asked = d.co; }
    if (d.snap) { D = d.snap; applyFont(D); }
    draw(!d.show && !d.co);
  }, { arrays: true });
  mudforge.send("ready", {});
</script>
]]

local popWant, popCo = nil, nil
local lastRect, boardPos = nil, nil
-- Turn the board's reported rectangle into app-window coordinates.
local function boardRect(r, win)
  if type(r) ~= "table" then return nil end
  if r.src == "frame" and r.x then return { x = r.x, y = r.y, w = r.w, h = r.h } end
  if r.src == "screen" and r.sx then
    local chromeX = math.max(0, ((r.ow or win.width) - win.width) / 2)
    local chromeY = math.max(0, (r.oh or win.height) - win.height - chromeX)
    return { x = r.sx - chromeX, y = r.sy - chromeY, w = r.w, h = r.h }
  end
  return nil
end
-- Pick the side with the most room and put the pane right against the board's edge.
local SAFE_TOP, SAFE_BOTTOM = 64, 56   -- MudForge's own header and quick-action bar
local function placeFor(b, win)
  local pw, ph = PREFS.popW or 460, math.min(PREFS.popH or 600, win.height - SAFE_TOP - SAFE_BOTTOM)
  if not b then return math.floor(win.width / 2 - pw / 2), SAFE_TOP, pw, ph end
  local right, left = win.width - (b.x + b.w), b.x
  local below, above = win.height - (b.y + b.h), b.y
  local gap, x, y = 4, nil, nil
  local best = math.max(right, left, below, above)
  if best == right or best == left then
    pw = math.max(260, math.min(pw, best - gap - 8))
    x = (best == right) and (b.x + b.w + gap) or (b.x - pw - gap)
    y = math.max(8, math.min(b.y, win.height - ph - 8))
  else
    ph = math.max(220, math.min(ph, best - gap - 8))
    y = (best == below) and (b.y + b.h + gap) or (b.y - ph - gap)
    x = math.max(8, math.min(b.x, win.width - pw - 8))
  end
  ph = math.min(ph, win.height - SAFE_TOP - SAFE_BOTTOM)
  y = math.max(SAFE_TOP, math.min(y, win.height - SAFE_BOTTOM - ph))
  x = math.max(4, math.min(x, win.width - pw - 4))
  return math.floor(x), math.floor(y), math.floor(pw), math.floor(ph)
end
local function placeWidget(id, x, y, w, h)
  moveWidget(id, x, y)
  resizeWidget(id, w, h)
end
local openedAt = 0
-- Click-away catcher: MudForge has no "clicked outside" event, so while the pop-up is open a
-- transparent full-window widget sits just under it. Any click or scroll on it closes the pane.
-- Our own board and ticker are lifted above it so their tickers still switch what the pane shows.
local DISMISS_HTML = [==[
<style>html,body{margin:0;height:100%;background:transparent;cursor:default}</style>
<div id="c" style="position:fixed;inset:0;background:rgba(0,0,0,0.001)"></div>
<script>
  var c = document.getElementById("c");
  ["pointerdown", "wheel", "contextmenu"].forEach(function(ev){
    c.addEventListener(ev, function(e){ e.preventDefault(); mudforge.send("dismiss", {}); }, { passive:false });
  });
</script>
]==]
local catcher, savedZ = nil, {}
local closePop
local function raise(id)
  if not id then return end
  if savedZ[id] == nil then local ok, z = pcall(widgetInfo, id, 9); savedZ[id] = (ok and tonumber(z)) or false end
  pcall(setWidgetZOrder, id, 49)
end
local function lower()
  for id, z in pairs(savedZ) do if z then pcall(setWidgetZOrder, id, z) end end
  savedZ = {}
end
local function showCatcher()
  local win = getWindowSize() or { width = 1280, height = 800 }
  if not catcher then
    catcher = createWidget({ type = "html", name = "static-stocks-clickaway", title = "Stocks click-away",
      position = { x = 0, y = 0 }, size = { width = win.width, height = win.height }, zIndex = 48, transparent = true,
      visible = false,
      appearance = { showTitleBar = false, autoHideSettingsCog = true, movable = false, resizable = false,
                     borderStyle = "none", backgroundOpacity = 0 } })
    setWidgetProperty(catcher, "content", DISMISS_HTML)
    stockWidgetEvent(catcher, "luamsg", function(m) if m.event == "dismiss" then closePop(true) end end)
  end
  moveWidget(catcher, 0, 0); resizeWidget(catcher, win.width, win.height)
  pcall(setWidgetZOrder, catcher, 48)
  showWidget(catcher, true)
  raise(board); raise(ticker)
  if pop then pcall(setWidgetZOrder, pop, 49) end
end
closePop = function(force)
  -- a click on another ticker can arrive just before it re-opens the pane; don't let that close win
  if not force and nowMs() - openedAt < 600 then return end
  if pop and popShown then hideWidget(pop); popShown = false end
  if catcher then hideWidget(catcher) end
  lower()
end

local applySettings
local function openPanel(k, t)
  if not stocksEnabled then return end
  if not panel then
    local win = getWindowSize() or { width = 1280, height = 800 }
    panel = createWidget({ type = "html", name = "static-stocks-inspector-panel", title = "Stocks Inspector",
      position = { x = math.max(0, win.width - 520), y = 120 }, size = { width = 440, height = 420 }, resizeEvents = true })
    setWidgetProperty(panel, "content", POP_HTML)
    stockWidgetEvent(panel, "luamsg", function(m)
      if not stocksEnabled then return end
      if m.event == "ready" then panelReady = true
        sendWidgetMessage(panel, { panel = true, show = panelWant or "advice", co = popCo, snap = snapshot() })
      elseif m.event == "want" and type(m.data) == "table" then popCo = m.data.t; ensureResearch(m.data.t) end
    end)
    stockWidgetEvent(panel, "action", function(e)
      if e.action == "advise" then advise() elseif e.action == "plan" then showPlan() end
      focusPrompt()
    end)
  end
  if k then panelWant = k end
  if t then popCo = t end
  showWidget(panel, true)
  if panelReady then sendWidgetMessage(panel, { panel = true, show = k, co = t, snap = snapshot() }) end
end

local function openPop(k, t, rect)
  if not stocksEnabled then return end
  if k == "co" then ensureResearch(t) end
  if PREFS.inspMode == "panel" then openPanel(k, t) return end
  local win = getWindowSize() or { width = 1280, height = 800 }
  local b = boardRect(rect, win) or lastRect
  if not b and boardPos then
    b = { x = boardPos.x, y = boardPos.y, w = tonumber(widgetInfo(board, 3)) or 300, h = tonumber(widgetInfo(board, 4)) or 400 }
  end
  if not b and type(PREFS.rect) == "table" and PREFS.rect.w then b = PREFS.rect end
  if b then
    lastRect = b
    local r = PREFS.rect
    if type(r) ~= "table" or r.x ~= b.x or r.y ~= b.y or r.w ~= b.w or r.h ~= b.h then
      PREFS.rect = { x = b.x, y = b.y, w = b.w, h = b.h }; saveTable("prefs", PREFS)
    end
  end
  local x, y, pw, ph = placeFor(b, win)
  if not pop then
    pop = createWidget({ type = "html", name = "static-stocks-inspector", title = "Static Stocks Inspector",
      position = { x = x, y = y }, size = { width = pw, height = ph }, zIndex = 49, resizeEvents = true,
      appearance = { showTitleBar = false, autoHideSettingsCog = true, movable = false } })
    pcall(setWidgetAppearance, pop, { showTitleBar = false, autoHideSettingsCog = true, movable = false })
    setWidgetProperty(pop, "content", POP_HTML)
    stockWidgetEvent(pop, "luamsg", function(m)
      if m.event == "ready" then popReady = true; sendWidgetMessage(pop, { show = popWant, co = popCo, snap = snapshot() })
      elseif m.event == "inspclose" then closePop()
      elseif m.event == "want" and type(m.data) == "table" then popCo = m.data.t; ensureResearch(m.data.t) end
    end)
    stockWidgetEvent(pop, "close", function() popShown = false end)
    stockWidgetEvent(pop, "resize", function(e)
      if e and e.source == "html-player-resize" and tonumber(e.width) and tonumber(e.height) then
        PREFS.popW, PREFS.popH = math.floor(e.width), math.floor(e.height); save()
      end
    end)
    stockWidgetEvent(pop, "action", function(e)
      if e.action == "advise" then advise() elseif e.action == "plan" then showPlan() end
      focusPrompt()
    end)
  else
    placeWidget(pop, x, y, pw, ph)
  end
  openedAt = nowMs()
  popWant, popCo = k, t
  showWidget(pop, true); popShown = true
  showCatcher()
  if popReady then sendWidgetMessage(pop, { show = k, co = t, snap = snapshot() }) end
end

-- Slim = no title bar and no drag strip (the strip would swallow clicks on a one-line ticker),
-- so the widget can be as short as one line of text. Un-slim it to drag or re-dock it.
local function tickerChrome()
  if not ticker then return end
  local slim = PREFS.tickerSlim and true or false
  setWidgetAppearance(ticker, { showTitleBar = not slim, autoHideSettingsCog = slim, movable = not slim })
  if slim then
    local f = getWidgetFont(ticker)
    local line = math.floor(((f and tonumber(f.size)) or 13) * 1.25 + 6)
    local lanes = math.max(1, math.min(3, PREFS.lanes or 1))
    -- only takes effect while floating; a docked ticker is sized with its splitter
    resizeWidget(ticker, tonumber(widgetInfo(ticker, 3)) or 600, line * lanes + 2)
  end
end
local function makeTicker()
  if ticker then return end
  local win = getWindowSize() or { width = 1280, height = 800 }
  ticker = createWidget({ type = "html", name = "static-stocks-ticker", title = "Stocks Ticker",
    position = { x = math.max(0, math.floor(win.width / 2 - 300)), y = 40 }, size = { width = 600, height = 60 }, resizeEvents = true })
  setWidgetProperty(ticker, "content", TICKER_HTML)
  stockWidgetEvent(ticker, "luamsg", function(m)
    if not stocksEnabled then return end
    if m.event == "ready" then tickerReady = true; push()
    elseif m.event == "open" and type(m.data) == "table" then openPop(m.data.k, m.data.t, m.data.rect) end
  end)
  tickerChrome()
  stockWidgetEvent(ticker, "menuselect", function(d)
    local key, val = string.match(tostring(d.id or ""), "^(%w+):(%w+)$")
    if key then applySettings(key, val) end
  end)
end

-- One place that changes a setting, applies it, saves it and redraws everything.
local DEFAULTS = { speed = "normal", lanes = 1, tickerOut = false, tickerSlim = false, inspMode = "popup", hideBlanks = false }
applySettings = function(key, val)
  if not stocksEnabled then return end
  if key == "reset" then
    for k, v in pairs(DEFAULTS) do PREFS[k] = v end
  elseif key == "speed" then
    PREFS.speed = tonumber(val) or ((val == "slow" or val == "fast") and val or "normal")
  elseif key == "lanes" then
    PREFS.lanes = math.max(1, math.min(3, tonumber(val) or 1))
  elseif key == "tickerOut" or key == "hideBlanks" or key == "tickerSlim" then
    PREFS[key] = (val == true or val == "true" or val == "on")
  elseif key == "inspMode" then
    PREFS.inspMode = (val == "panel") and "panel" or "popup"
  else return false end
  if key == "tickerOut" or key == "reset" then
    if PREFS.tickerOut then makeTicker(); showWidget(ticker, true) elseif ticker then hideWidget(ticker) end
  end
  if key == "tickerSlim" or key == "reset" or key == "lanes" then tickerChrome() end
  if key == "inspMode" or key == "reset" then
    if PREFS.inspMode == "panel" then
      if pop and popShown then hideWidget(pop); popShown = false end
      openPanel(nil, nil)
    elseif panel then hideWidget(panel) end
  end
  pcall(EnableTrigger, "static-stocks-blanks", PREFS.hideBlanks ~= false)
  save(); push()
  return true
end

local function makeWidgets()
  local win = getWindowSize() or { width = 1280, height = 800 }
  -- Floating by default so it never disturbs an existing layout; dock it yourself if you like.
  local w, h = 300, math.min(460, math.floor(win.height * 0.6))
  board = createWidget({ type = "html", name = "static-stocks-board", title = "Static Stocks",
    position = { x = math.max(0, win.width - w - 60), y = 80 }, size = { width = w, height = h }, resizeEvents = true })
  setWidgetAppearance(board, { showTitleBar = not PREFS.locked, autoHideSettingsCog = PREFS.locked and true or false, movable = not PREFS.locked })
  setWidgetProperty(board, "content", BOARD_HTML)
  stockWidgetEvent(board, "luamsg", function(m)
    if not stocksEnabled then return end
    if m.event == "ready" then boardReady = true; push()
    elseif m.event == "open" and type(m.data) == "table" then openPop(m.data.k, m.data.t, m.data.rect)
    elseif m.event == "inspclose" then closePop()
    elseif m.event == "act" and type(m.data) == "table" and m.data.act == "refresh" then pollQuotes(); pollPortfolio(true)
    elseif m.event == "act" and type(m.data) == "table" and m.data.act == "advise" then advise(); focusPrompt()
    elseif m.event == "act" and type(m.data) == "table" and m.data.act == "reset" then applySettings("reset")
    elseif m.event == "set" and type(m.data) == "table" then applySettings(m.data.key, m.data.value)
    elseif m.event == "prefs" and type(m.data) == "table" then
      PREFS.pages = m.data.pages or PREFS.pages
      PREFS.order = m.data.order or PREFS.order
      PREFS.pin = m.data.pin
      PREFS.lanes = tonumber(m.data.lanes) or PREFS.lanes
      PREFS.open = m.data.open or PREFS.open
      PREFS.closed = type(m.data.closed) == "table" and m.data.closed or PREFS.closed
      local lk = m.data.locked and true or false
      if lk ~= (PREFS.locked and true or false) then
        PREFS.locked = lk
        setWidgetAppearance(board, { showTitleBar = not lk, autoHideSettingsCog = lk, movable = not lk })
      end
      PREFS.v = 3
      saveTable("prefs", PREFS)
      if ticker and tickerReady and PREFS.tickerOut then sendWidgetMessage(ticker, snapshot()) end
    end
  end)
  stockWidgetEvent(board, "menuselect", function(d) sendWidgetMessage(board, { menu = d.id }) end)
  stockWidgetEvent(board, "resize", function() push() end)
  -- No position getter exists; a floating board reports where it was dragged.
  stockWidgetEvent(board, "move", function(e) if e and e.x then boardPos = { x = e.x, y = e.y }; lastRect = nil; PREFS.rect = nil end end)
  stockWidgetEvent(board, "action", function(e)
    if e.action == "advise" then advise()
    elseif e.action == "plan" then showPlan() end
    focusPrompt()
  end)
end

---------------------------------------------------------------- commands
local function command(arg)
  if type(arg) == "table" then arg = table.concat(bridgeList(arg), " ") end
  local a, b, c = string.match(arg or "", "^%s*(%S*)%s*(%S*)%s*(%S*)")
  a = string.lower(a or "")
  if a == "on" then
    local okay, saved = pcall(saveTable, "stocks-opt-in-v1", { version = 1, enabled = true })
    if not okay or saved ~= true then say("Could not save your choice. Stocks remains unchanged."); return end
    stocksEnabled = true
    activateStocks()
    say("enabled by your saved choice. /sstocks off stops the board and polling.")
    return
  elseif a == "off" then
    local okay, saved = pcall(saveTable, "stocks-opt-in-v1", { version = 1, enabled = false })
    stocksEnabled = false; stopStocks()
    say(okay and saved == true and "disabled. Your other settings are kept."
      or "stopped for this session, but your choice could not be saved; check before reloading.")
    return
  elseif a == "status" then
    say(stocksEnabled and "enabled by explicit saved choice." or "disabled. /sstocks on explicitly enables the optional board and polling.")
    return
  elseif not stocksEnabled then
    say("disabled. /sstocks on explicitly enables the optional board and polling; /sstocks off keeps it disabled.")
    return
  end
  if a == "" or a == "advise" then advise()
  elseif a == "plan" or a == "confirm" then showPlan()
  elseif a == "refresh" then pollQuotes(); pollPortfolio(true); say("Refreshing quietly…")
  elseif a == "gmcp" then
    local all = getAllGMCPData() or {}
    local found = {}
    for k in pairs(all) do found[#found + 1] = k end
    table.sort(found)
    say("GMCP packages seen: " .. (#found > 0 and table.concat(found, ", ") or "none"))
    for _, k in ipairs(found) do
      local l = string.lower(k)
      if string.find(l, "stock") or string.find(l, "market") or string.find(l, "exchange") then
        say("$GStock data is in GMCP: " .. k .. "$n")
      end
    end
  elseif a == "wire" then
    local ago = S.wire.at and math.floor((nowMs() - S.wire.at) / 60000) or nil
    say("wire lines captured: " .. (S.wire.n or 0) .. (ago and (", last " .. ago .. " min ago") or ", none yet") ..
        " | price points: " .. (function() local n = 0; for _, q in pairs(S.quotes) do n = n + #(q.h or {}) end; return n end)())
  elseif a == "unlock" or a == "lock" then
    PREFS.locked = (a == "lock"); save()
    setWidgetAppearance(board, { showTitleBar = not PREFS.locked, autoHideSettingsCog = PREFS.locked, movable = not PREFS.locked })
    say("title bar " .. (PREFS.locked and "hidden" or "shown"))
  elseif a == "x" or a == "close" then
    closePop(true)
  elseif a == "inspect" or a == "i" then
    local raw = string.match(arg or "", "^%s*%S+%s+(.-)%s*$") or ""
    if raw == "" then   -- bare: toggle (close if open, else reopen the last thing)
      if pop and popShown then closePop(true) else openPop(popWant or "advice", popCo, nil); focusPrompt() end
      return
    end
    local w = string.lower(raw)
    local map = { portfolio = "holdings", port = "holdings", mystocks = "holdings", ["my stocks"] = "holdings", mine = "holdings", holdings = "holdings", stocks = "holdings",
      advice = "advice", adv = "advice", news = "news", prices = "movers", trends = "movers", movers = "movers", px = "movers",
      ["prices & trends"] = "movers", sectors = "sectors", sector = "sectors", sec = "sectors", market = "market", mkt = "market", close = "close" }
    local k, t = map[w], nil
    if not k and raw ~= "" then
      local up = string.upper(raw)
      if S.quotes[up] then k, t = "co", up
      else
        for name, tk in pairs(S.names) do
          if string.find(string.lower(name), w, 1, true) then k, t = "co", tk; break end
        end
      end
    end
    if not k then say("ssi <TICKER | company name | portfolio | advice | news | prices | sectors | market | close>") return end
    if k == "close" then closePop(true) else openPop(k, t, nil); focusPrompt() end
  elseif a == "blanks" then
    applySettings("hideBlanks", PREFS.hideBlanks == false and "true" or "false")
    say("blank-line hiding " .. (PREFS.hideBlanks and "on" or "off"))
  elseif a == "ticker" and (string.lower(b or "") == "slim" or string.lower(b or "") == "full") then
    applySettings("tickerSlim", string.lower(b) == "slim" and "true" or "false")
    say(PREFS.tickerSlim and "ticker slim: title bar hidden. Drag the splitter above or below it to one line. sstocks ticker full brings the bar back." or "ticker title bar shown")
  elseif a == "ticker" then
    local v = string.lower(b or "")
    applySettings("tickerOut", v == "" and tostring(not PREFS.tickerOut) or ((v == "on" or v == "out") and "true" or "false"))
    say("ticker " .. (PREFS.tickerOut and "in its own widget (dock it anywhere)" or "back in the board"))
  elseif a == "speed" then
    applySettings("speed", b); say("ticker speed " .. tostring(PREFS.speed))
  elseif a == "lanes" then
    applySettings("lanes", b); say("ticker lines " .. PREFS.lanes)
  elseif a == "panel" or a == "popup" then
    applySettings("inspMode", a); say("inspector: " .. (a == "panel" and "permanent panel (dock it anywhere)" or "pop-up beside the board"))
  elseif a == "reset" then
    applySettings("reset"); say("settings reset")
  elseif a == "settings" then
    say(string.format("speed=%s lanes=%d ticker=%s inspector=%s blanks=%s pollMin=%s portfolioMin=%s",
      tostring(PREFS.speed or "normal"), PREFS.lanes or 1, PREFS.tickerOut and "own widget" or "in board",
      PREFS.inspMode or "popup", PREFS.hideBlanks == false and "shown" or "hidden", CFG.pollMin, CFG.portfolioMin))
  elseif a == "debug" then
    PREFS.debug = not PREFS.debug; save(); say("wire debug " .. (PREFS.debug and "on" or "off"))
  elseif a == "set" and CFG[b] ~= nil and tonumber(c) then
    CFG[b] = tonumber(c); save(); say(b .. " = " .. c)
  else
    say("typed stock commands (stocks, portfolio, stock research X, stock history X, stock awards, portfolio history) show normally and update the board. sstocks [on | off | status | advise | plan | refresh | inspect <TICKER|portfolio|advice|news|prices|sectors|market|close> | x | settings | speed <slow|normal|fast|secs> | lanes <1-3> | ticker [on|off|slim|full] | panel | popup | reset | wire | debug | blanks | lock | unlock | gmcp | set <pollMin|walkDelay|lobbyDelay|cashBuffer> <n>]")
  end
end

---------------------------------------------------------------- lifecycle
startPolling = function()
  if not stocksEnabled then return end
  if pollTimer or not loggedIn then return end
  pollTimer = stockTimer(60, pollIfDue, true)
  portTimer = stockTimer(CFG.portfolioMin * 60, pollPortfolio, true)
  stockTimer(2, function() pollQuotes(); pollPortfolio(true) end)
  stockTimer(20, seedHistory)
end

function init()
  local st = loadTable("state")
  if st then for k, v in pairs(st) do S[k] = v end end
  -- Older versions persisted private holdings. Never display another character's
  -- cached portfolio while waiting for this connection's own PORTFOLIO reply.
  S.holdings, S.totals, S.cash, S.awards, S.trades, S.port = {}, {}, nil, nil, {}, {}
  S.breadth, S.run, S.upd, S.events = S.breadth or {}, S.run or {}, S.upd or {}, S.events or {}
  S.streak = nil
  S.research, S.trades = S.research or {}, S.trades or {}
  S.wire = S.wire or { n = 0 }
  for _, q in pairs(S.quotes) do q.h = q.h or {} end
  local pf = loadTable("prefs")
  if pf and pf.pages and pf.v == 3 then for k, v in pairs(pf) do PREFS[k] = v end end
  local cf = loadTable("cfg")
  if cf and cf.v == 3 then for k, v in pairs(cf) do CFG[k] = v end end
  CFG.v = 3

  local okay, choice = pcall(loadTable, "stocks-opt-in-v1")
  stocksEnabled = okay and type(choice) == "table" and choice.version == 1 and choice.enabled == true
  registerCommand("sstocks", command, "Optional Stocks: on, off, status, advise, plan, refresh, settings")
  registerCommand("ssi", function(rest)
    if type(rest) == "table" then rest = table.concat(bridgeList(rest), " ") end
    command("inspect " .. (rest or ""))
  end, "Optional Stocks inspector; /sstocks on first")
  registerCommand("ssx", function() closePop(true) end, "Close the optional Stocks inspector")
  if stocksEnabled then activateStocks() end
end

local stocksInitialized = false
local uiTimersStarted = false
activateStocks = function()
  if not stocksEnabled then return end
  if not stocksInitialized then
    makeWidgets()
    addTrigger("[Stock]", onChannel, { name = "static-stocks-news" })
    for _, pkg in ipairs({ "Comm.Channel.Text", "Comm.Channel" }) do listen(pkg) end
    pcall(onGMCPUpdate, "State.Character.V1", onCharacterIdentity)
    pcall(onGMCPUpdate, "State.Market.V1", marketGMCP)
    pcall(onGMCPUpdate, "State.Portfolio.V1", portfolioGMCP)
    pcall(on, "windowResize", function(e)
      if catcher and pop and popShown then moveWidget(catcher, 0, 0); resizeWidget(catcher, e.width, e.height) end
    end)
    -- Hide blank lines (all of them, game-wide). Toggle with: sstocks blanks
    addTrigger("^\\s*$", nil, { type = "regex", name = "static-stocks-blanks", omitFromOutput = true, priority = 100,
      enabled = PREFS.hideBlanks ~= false })
    addAlias("^advi[cs]e stocks?$", "", function() command("advise") end)
    addAlias("^advi[cs]e stocks? confirm$", "", function() command("plan") end)
    addAlias("^advi[cs]e comply$", "", function() command("plan") end)
    stocksInitialized = true
  end
  if board then showWidget(board, true) end
  if PREFS.tickerOut then makeTicker(); showWidget(ticker, true) end
  if PREFS.inspMode == "panel" then openPanel(nil, nil) end
  pcall(EnableTrigger, "static-stocks-blanks", PREFS.hideBlanks ~= false)
  local identityOk, identity = pcall(getGMCPData, "State.Character.V1")
  if identityOk then onCharacterIdentity(identity) end
  local marketOk, marketData = pcall(getGMCPData, "State.Market.V1")
  if marketOk then marketGMCP(marketData) end
  local portfolioOk, portfolioData = pcall(getGMCPData, "State.Portfolio.V1")
  if portfolioOk then portfolioGMCP(portfolioData) end
  if not uiTimersStarted then
    uiTimersStarted = true
    stockTimer(15, scanGMCP, true)
    -- notice when the player hides/shows the board's title bar in its ⚙️ settings
    local lastChrome = ""
    stockTimer(2, function()
      local c = chromeState(); local key = tostring(c.strip) .. tostring(c.cog)
      if key ~= lastChrome then lastChrome = key; push() end
    end, true)
  end
  autoAdvice(); push()
  startPolling()
end
stopStocks = function()
  stockEpoch = stockEpoch + 1
  for id in pairs(stockTimers) do stockKillTimer(id) end
  stockTimers = {}; pollTimer, portTimer, seedTimer = nil, nil, nil
  uiTimersStarted = false
  cap, queue, userPending = nil, {}, {}
  plan, adviceLines = nil, {}
  closePop(true)
  if board then hideWidget(board) end
  if ticker then hideWidget(ticker) end
  if panel then hideWidget(panel) end
  if stocksInitialized then pcall(EnableTrigger, "static-stocks-blanks", false) end
end

-- A new connection starts at the login screen: wait for the game prompt before doing anything.
function onConnect()
  stopStocks()
  loggedIn = false
  currentCharacterId = nil
  cap, queue = nil, {}
  S.holdings, S.totals, S.cash, S.awards, S.trades, S.port = {}, {}, nil, nil, {}, {}
  autoAdvice(); push()
end

-- Any command you type closes the inspector (onCommand only sees typed commands;
-- the plugin's own quiet polls go through onSend and must not close it).
function onCommand(sessionId, command)
  if not stocksEnabled then return end
  local c = tostring(command or "")
  local uk = userKind(c)
  if uk then
    if cap then userPending[#userPending + 1] = uk else startVisible(uk) end
  end
  local first = string.lower(string.match(c, "^%s*(%S*)") or "")
  if first == "sstocks" or first == "ssi" or first == "ssx" or string.find(first, "^advi[cs]e$") then return end
  closePop(true)
end

function onDisconnect()
  stopStocks()
  loggedIn = false
  currentCharacterId = nil
  cap, queue = nil, {}
  S.holdings, S.totals, S.cash, S.awards, S.trades, S.port = {}, {}, nil, nil, {}, {}
  autoAdvice(); push()
  if pollTimer then stockKillTimer(pollTimer) end
  if portTimer then stockKillTimer(portTimer) end
  pollTimer, portTimer = nil, nil
end

function cleanup()
  stocksEnabled = false
  stopStocks()
end
