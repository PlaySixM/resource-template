-- test.lua: offline tests, no game, account or database needed.
--   sixm-server --test-resource resources/acme.core
--   lua5.4 .sdk/lua/sixm_test.lua resources/acme.core

-- A fake economy and character data: what the server provides, as the tests need it.
local function world(s)
  local w = {cash = {}, bank = {}, data = {}, grants = {}, keys = {}, allowed = {}}
  s:player({session = "s1", name = "Ada", character_id = "c1"})
  s:player({session = "s2", name = "Bo", character_id = "c2"})
  s:stub("characters.data.get", function(q) return w.data[q.character_id .. "/" .. q.key] end, "characters.data")
  s:stub("characters.data.set", function(q) w.data[q.character_id .. "/" .. q.key] = q.value; return true end, "characters.data")
  s:stub("economy.balance", function(q) return {balance = w[q.kind][q.character_id] or 0} end, "economy.read")
  s:stub("economy.grant", function(g)
    if w.keys[g.request_key] then return {replayed = true} end      -- the economy applies a request key once
    w.keys[g.request_key] = true
    w.grants[#w.grants + 1] = g
    w[g.kind][g.character_id] = (w[g.kind][g.character_id] or 0) + g.amount
    return {}
  end, "economy.admin")
  s:stub("economy.take", function(g)
    if (w[g.kind][g.character_id] or 0) < g.amount then error("insufficient-funds: not enough", 0) end
    w[g.kind][g.character_id] = w[g.kind][g.character_id] - g.amount
    return {}
  end, "economy.admin")
  s:stub("players.allowed", function(q) return w.allowed[q.session .. "/" .. q.permission] == true end, "sixm.players.permissions")
  return w
end

-- The events this resource emitted, by name.
local function emitted(s, name)
  local out = {}
  for _, e in ipairs(s.emitted) do if e.name == name then out[#out + 1] = e.payload end end
  return out
end

local function join(s, session, character_id, name)
  s:emit("session.character_activated", {session = session, account_id = "a-" .. session, character_id = character_id,
                                         name = name, resumed = false})
end

test("a new character gets the default job and its starting money, once", function(s)
  local w = world(s)
  join(s, "s1", "c1", "Ada Lovelace")
  test.eq(w.cash.c1, test.config.starting_cash)
  test.eq(w.bank.c1, test.config.starting_bank)
  test.eq(w.data["c1/player"].job, "unemployed")
  s:emit("session.character_deactivated", {session = "s1", character_id = "c1", reason = "left"})
  join(s, "s1", "c1", "Ada Lovelace")
  test.eq(#w.grants, 2, "the second login gets nothing")
end)

test("a lost save never pays twice: the same request keys are replayed", function(s)
  local w = world(s)
  join(s, "s1", "c1", "Ada Lovelace")
  w.data["c1/player"] = nil                                     -- as if the save had failed
  join(s, "s1", "c1", "Ada Lovelace")
  test.eq(w.cash.c1, test.config.starting_cash)
end)

test("other resources get a copy of the player and the events", function(s)
  world(s)
  join(s, "s1", "c1", "Ada Lovelace")
  local p = s:export("get_player", "s1")
  test.eq(p.name, "Ada Lovelace")
  test.eq(p.job.label, "Unemployed")
  p.job.label = "Changed"
  test.eq(s:export("get_player", "s1").job.label, "Unemployed", "a copy, not the framework's table")
  test.eq(s:export("get_player_by_character", "c1").session, "s1")
  test.eq(#s:export("get_players"), 1)
  test.eq(emitted(s, "acme.core.player_loaded")[1].character_id, "c1")
  s:emit("session.character_deactivated", {session = "s1", character_id = "c1", reason = "left"})
  test.eq(s:export("get_player", "s1"), nil)
  test.eq(#emitted(s, "acme.core.player_dropped"), 1)
end)

test("add_money and remove_money check the request and go through the economy", function(s)
  local w = world(s)
  join(s, "s1", "c1", "Ada Lovelace")
  test.eq(s:export("add_money", {character_id = "c1", kind = "bank", amount = 4500, reason = "salary", request_key = "pay:c1:1"}), true)
  test.eq(w.bank.c1, test.config.starting_bank + 4500)
  s:export("add_money", {character_id = "c1", kind = "bank", amount = 4500, request_key = "pay:c1:1"})
  test.eq(w.bank.c1, test.config.starting_bank + 4500, "a retry with the same key pays once")
  test.eq(w.grants[#w.grants].request_key, "acme.core:pay:c1:1")
  test.fails(function() s:export("add_money", {character_id = "c1", kind = "bank", amount = 1.5, request_key = "x"}) end, "whole cents")
  test.fails(function() s:export("add_money", {character_id = "c1", kind = "gold", amount = 1, request_key = "x"}) end, "cash or bank")
  test.fails(function() s:export("add_money", {character_id = "c1", kind = "cash", amount = 1}) end, "request_key")
  test.fails(function() s:export("remove_money", {character_id = "c1", kind = "cash", amount = 1000000000, request_key = "fine:1"}) end,
             "insufficient-funds")
end)

test("set_job saves the job, sends job_changed and refuses unknown jobs and grades", function(s)
  local w = world(s)
  join(s, "s1", "c1", "Ada Lovelace")
  local p = s:export("set_job", "c1", "police", 1)
  test.eq(p.job.grade_label, "Sergeant")
  test.eq(p.job.salary, 55000)
  test.eq(w.data["c1/player"].job, "police")
  test.eq(emitted(s, "acme.core.job_changed")[1].job.name, "police")
  test.fails(function() s:export("set_job", "c1", "pilot", 0) end, "no job pilot")
  test.fails(function() s:export("set_job", "c1", "police", 7) end, "grades 0 to 2")
  test.fails(function() s:export("set_job", "c9", "police", 0) end, "not playing")
end)

test("/whoami shows your own character only", function(s)
  world(s)
  join(s, "s1", "c1", "Ada Lovelace")
  test.eq(s:command("whoami", {"s1"}), "Ada Lovelace, Unemployed (Unemployed). Cash $500.00, bank $2,500.00")
  test.eq(s:command("whoami", {"s2"}), "Choose a character first.")
end)

test("/setjob: staff with the permission, a boss within their own job, nobody else", function(s)
  local w = world(s)
  join(s, "s1", "c1", "Ada Lovelace")
  join(s, "s2", "c2", "Bo Diddley")
  test.eq(s:command("setjob", {"s2", "s1", "police", "2"}), "You can't set that job")
  w.allowed["s1/acme.core.setjob"] = true
  test.eq(s:command("setjob", {"s1", "s2", "police", "2"}), "Bo Diddley is now Police (Chief)")
  test.eq(s:messages({kind = "notify", to = "s2"})[1].text, "You are now Police (Chief)")
  w.allowed["s1/acme.core.setjob"] = nil
  test.eq(s:command("setjob", {"s2", "s1", "police", "0"}), "Ada Lovelace is now Police (Officer)", "the chief hires an officer")
  test.eq(s:command("setjob", {"s2", "s1", "police", "2"}), "You can't set that job", "but not another chief")
  test.eq(s:command("setjob", {"s1", "s2", "police", "0"}), "You can't set that job", "an officer is not a boss")
end)

test("without economy.admin the money exports fail with the permission error", function(s)
  local w = world(s)
  s:deny("economy.admin")
  w.data["c1/player"] = {created = true, job = "unemployed", grade = 0}    -- a character from before: no starting money
  join(s, "s1", "c1", "Ada Lovelace")
  test.fails(function() s:export("add_money", {character_id = "c1", kind = "cash", amount = 1, request_key = "x"}) end, "economy.admin")
end)
