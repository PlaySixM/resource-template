-- acme.core: a framework skeleton in the style of ESX or QBCore, built on what the SixM server already provides.
--
--   players      a player object per session (character id, name, job, grade, metadata), loaded when a character
--                starts playing and kept per character with msix.characters.data (no SQL to set up)
--   money        cash and bank are SixM economy accounts (msix.economy.*): amounts in cents, every change with a
--                request key, so a retry never pays twice. Balances are never kept in this resource
--   jobs         jobs and grades from config.toml, kept per character
--   groups       server roles (server.toml [[roles]], operators), checked with msix.players.allowed
--   the API      exports for the resources built on it, events they listen to
--
-- Exports (msix.resources.call("acme.core", "<name>", ...) from a resource that lists acme.core in [dependencies]):
--   get_player(session), get_player_by_character(character_id), get_players(), get_money(character_id, kind),
--   add_money{character_id, kind, amount, reason, request_key}, remove_money{...} (money_resources only),
--   set_job(character_id, job, grade), set_metadata(character_id, key, value), has_permission(session, permission)
-- Events: acme.core.player_loaded, acme.core.player_dropped, acme.core.job_changed (each with the player object).
-- Player commands: whoami; setjob <player id> <job> [grade] (players holding acme.core.setjob, and a job's bosses).

local cfg = msix.config
local currency = cfg.currency or "USD"
local DATA = "player"            -- the characters.data key of this framework
local players = {}               -- session -> player object
local by_character = {}          -- character id -> session

-- ---- helpers ------------------------------------------------------------------------------------------------------
local function dollars(cents)
  local whole = tostring(cents // 100):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return string.format("$%s.%02d", whole, cents % 100)
end

local function job_def(name)
  for _, j in ipairs(cfg.jobs or {}) do
    if j.name == name then return j end
  end
end

-- The public view of a job: what other resources and pages see.
local function job_view(name, grade)
  local j = job_def(name) or job_def(cfg.default_job)
  local g = j.grades[(grade or 0) + 1] or j.grades[1]
  return {name = j.name, label = j.label, grade = grade or 0, grade_label = g.label, salary = g.salary or 0,
          boss = g.boss == true, menu_role = g.menu_role}
end

-- A copy for other resources: they never hold this resource's own tables.
local function public(p)
  return {session = p.session, character_id = p.character_id, name = p.name, job = job_view(p.job, p.grade),
          metadata = p.metadata}
end

local function save(p)
  msix.characters.data.set({character_id = p.character_id, key = DATA,
                            value = {created = true, job = p.job, grade = p.grade, metadata = p.metadata}})
end

-- SixM 0.2.43: a job grade's menu_role is held for the server's [menu] rules (needs sixm.menu.manage).
local function apply_menu_role(p)
  if not msix.has_permission("sixm.menu.manage") then return end
  local role = job_view(p.job, p.grade).menu_role
  pcall(msix.menu.set_policy, p.session, role and {roles = {role}} or nil)
end

local function money(character_id, kind)
  return msix.economy.balance({character_id = character_id, currency = currency, kind = kind}).balance
end

-- ---- players --------------------------------------------------------------------------------------------------------
msix.on("session.character_activated", function(e)
  local ok, data = pcall(msix.characters.data.get, {character_id = e.character_id, key = DATA})
  data = ok and type(data) == "table" and data or {}
  local p = {session = e.session, character_id = e.character_id, name = e.name, job = data.job or cfg.default_job,
             grade = math.tointeger(data.grade) or 0, metadata = type(data.metadata) == "table" and data.metadata or {}}
  if not job_def(p.job) then p.job, p.grade = cfg.default_job, 0 end    -- a job removed from config.toml
  if not data.created then
    -- Starting money, once. The request keys make a retry safe: if the save below fails, the next login grants with
    -- the same keys and the economy applies them once.
    for kind, amount in pairs({cash = cfg.starting_cash or 0, bank = cfg.starting_bank or 0}) do
      if amount > 0 then
        msix.economy.grant({character_id = p.character_id, currency = currency, kind = kind, amount = amount,
                            reason = "starting money", request_key = "acme.core:start:" .. p.character_id .. ":" .. kind})
      end
    end
    save(p)
  end
  players[e.session], by_character[e.character_id] = p, e.session
  apply_menu_role(p)
  msix.emit("acme.core.player_loaded", public(p))
end)

msix.on("session.character_deactivated", function(e)
  local p = players[e.session]
  if not p then return end
  players[e.session], by_character[p.character_id] = nil, nil
  msix.emit("acme.core.player_dropped", public(p))
end)

-- ---- exports --------------------------------------------------------------------------------------------------------
msix.exports.define("get_player", function(session)
  local p = players[session]
  return p and public(p) or nil
end)

msix.exports.define("get_player_by_character", function(character_id)
  local s = by_character[character_id]
  return s and public(players[s]) or nil
end)

msix.exports.define("get_players", function()
  local out = {}
  for _, p in pairs(players) do out[#out + 1] = public(p) end
  table.sort(out, function(a, b) return a.session < b.session end)
  return out
end)

msix.exports.define("get_money", function(character_id, kind)
  if kind ~= "cash" and kind ~= "bank" then error("invalid: kind is cash or bank", 0) end
  return money(character_id, kind)
end)

-- Checks a money request from another resource: whole cents, a known kind, the caller's own request key.
local function money_request(r)
  if type(r) ~= "table" or type(r.character_id) ~= "string" then error("invalid: character_id is required", 0) end
  if r.kind ~= "cash" and r.kind ~= "bank" then error("invalid: kind is cash or bank", 0) end
  local amount = math.tointeger(r.amount)
  if not amount or amount <= 0 then error("invalid: amount is whole cents above 0", 0) end
  if type(r.request_key) ~= "string" or #r.request_key == 0 or #r.request_key > 100 then
    error("invalid: request_key is 1-100 bytes, unique for this operation", 0)
  end
  return {character_id = r.character_id, currency = currency, kind = r.kind, amount = amount,
          reason = type(r.reason) == "string" and r.reason:sub(1, 120) or nil, request_key = "acme.core:" .. r.request_key}
end

-- Only money_resources may call these: any resource that can call them can pay anyone.
msix.exports.define("add_money", function(r)
  msix.economy.grant(money_request(r))
  return true
end, {allow = cfg.money_resources or {}})

msix.exports.define("remove_money", function(r)
  msix.economy.take(money_request(r))       -- raises insufficient-funds: when the account has less
  return true
end, {allow = cfg.money_resources or {}})

local function set_job(character_id, job, grade)
  local j = job_def(job)
  grade = math.tointeger(grade) or 0
  if not j then error("not-found: no job " .. tostring(job), 0) end
  if grade < 0 or grade >= #j.grades then error("invalid: " .. j.label .. " has grades 0 to " .. (#j.grades - 1), 0) end
  local s = by_character[character_id]
  if not s then error("not-found: that character is not playing", 0) end
  local p = players[s]
  p.job, p.grade = j.name, grade
  save(p)
  apply_menu_role(p)
  msix.emit("acme.core.job_changed", public(p))
  return public(p)
end
msix.exports.define("set_job", set_job)

msix.exports.define("set_metadata", function(character_id, key, value)
  local s = by_character[character_id]
  if not s then error("not-found: that character is not playing", 0) end
  if type(key) ~= "string" or not key:match("^[%w_.]+$") or #key > 32 then error("invalid: key is 1-32 of a-z 0-9 _ .", 0) end
  players[s].metadata[key] = value
  save(players[s])                          -- characters.data refuses a value over 64 KiB as JSON
  return true
end)

msix.exports.define("has_permission", function(session, permission)
  return msix.players.allowed({session = session, permission = permission})
end)

-- ---- player commands ------------------------------------------------------------------------------------------------
-- The server puts the caller's own session first in args: a player can only ever ask about themselves.
msix.commands.register("whoami", "whoami: your character, job and money", function(args)
  local p = players[args[1]]
  if not p then return "Choose a character first." end
  local j = job_view(p.job, p.grade)
  return string.format("%s, %s (%s). Cash %s, bank %s", p.name, j.label, j.grade_label,
                       dollars(money(p.character_id, "cash")), dollars(money(p.character_id, "bank")))
end)

-- setjob <player id> <job> [grade]: staff with the acme.core.setjob permission, or a boss for their own job.
msix.commands.register("setjob", "setjob <player id> <job> [grade]", function(args)
  local me, target, job, grade = players[args[1]], args[2], args[3], tonumber(args[4] or "0")
  if not me then return "Choose a character first." end
  if not target or not job then return "Usage: /setjob <player id> <job> [grade]" end
  local staff = msix.players.allowed({session = me.session, permission = "acme.core.setjob"})
  local boss = job_view(me.job, me.grade)
  if not staff and not (boss.boss and boss.name == job and (grade or 0) < me.grade) then
    return "You can't set that job"
  end
  local t = players[target]
  if not t then return "No player with id " .. target end
  local ok, result = pcall(set_job, t.character_id, job, grade)
  if not ok then return (tostring(result):gsub("^[%w-]+: ", "")) end
  pcall(msix.players.notify, {session = t.session, text = "You are now " .. result.job.label .. " (" .. result.job.grade_label .. ")"})
  return t.name .. " is now " .. result.job.label .. " (" .. result.job.grade_label .. ")"
end)
