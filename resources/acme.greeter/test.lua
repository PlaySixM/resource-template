-- test.lua: offline tests, no game, account or database needed.
--   sixm-server --test-resource resources/acme.greeter
--   lua5.4 .sdk/lua/sixm_test.lua resources/acme.greeter
local function join(s, resumed)
  s:emit("session.character_activated",
    {session = "s1", account_id = "a1", character_id = "c1", name = "Ada", resumed = resumed})
end

local function with_character(s)
  s:player({session = "s1", name = "Ada", character_id = "c1"})
  s:stub("session.character", function(q)
    if q.session == "s1" then return "c1" end
    error("no-character: choosing", 0)
  end, "sessions.read")
end

test("a welcome the first time, a welcome back after", function(s)
  join(s, false)
  join(s, false)
  local sent = s:messages({kind = "notify", to = "s1"})
  test.eq(sent[1].text, "Welcome to the city, Ada! Type /visits to see how often you have been here.")
  test.eq(sent[2].text, "Welcome back, Ada.")
end)

test("a resumed session is neither greeted nor counted", function(s)
  join(s, true)
  test.eq(#s:messages(), 0)
  test.eq(s:store_get("visits:c1"), nil)
end)

test("/visits counts this character's visits", function(s)
  with_character(s)
  join(s, false)
  join(s, false)
  test.eq(s:command("visits", {"s1"}), "You have played here 2 times.")
end)

test("/visits needs a character", function(s)
  with_character(s)
  test.eq(s:command("visits", {"s2"}), "Choose a character first.")
end)
