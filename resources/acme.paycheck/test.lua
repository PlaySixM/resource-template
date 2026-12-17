-- test.lua: offline tests, no game, account or database needed.
--   sixm-server --test-resource resources/acme.paycheck
-- acme.core is replaced by a fake with the same exports: the test checks what this resource asks of it.
local function framework(s)
  local f = {paid = {}, players = {
    {session = "s1", character_id = "c1", name = "Ada", job = {name = "police", label = "Police", salary = 45000}},
    {session = "s2", character_id = "c2", name = "Bo", job = {name = "unemployed", label = "Unemployed", salary = 0}},
  }}
  s:dependency("acme.core", {exports = {
    get_players = function() return f.players end,
    add_money = function(r)
      if f.paid[r.request_key] then return true end       -- acme.core's economy applies a key once
      f.paid[r.request_key] = r
      return true
    end,
  }})
  s:player({session = "s1", name = "Ada", character_id = "c1"})
  s:player({session = "s2", name = "Bo", character_id = "c2"})
  return f
end

local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

test("each pay period pays every salaried player once, to the bank", function(s)
  local f = framework(s)
  s:start()
  s:advance(test.config.pay_interval_s * 1000)
  test.eq(count(f.paid), 1, "the unemployed player has no salary")
  local _, r = next(f.paid)
  test.eq(r.character_id, "c1")
  test.eq(r.amount, 45000)
  test.eq(r.kind, "bank")
  test.eq(s:messages({kind = "notify", to = "s1"})[1].text, "Paycheck: $450.00 (Police)")
  s:advance(test.config.pay_interval_s * 1000)
  test.eq(count(f.paid), 2, "the next period pays again, with a new request key")
end)

test("only acme.core's own player_loaded event counts", function(s)
  framework(s)
  s:start()
  s:emit("acme.core.player_loaded", {session = "s1", character_id = "c1", job = {label = "Police", salary = 45000}})
  test.eq(#s:messages({kind = "notify", to = "s1"}), 0, "an event from the test (or another resource) is ignored")
end)
