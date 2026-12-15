-- main.lua
-- Greets a character when they start playing, counts their visits, and adds /visits.
local cfg = msix.config

msix.on("session.character_activated", function(e)
  if e.resumed then return end                       -- back after a short disconnection: no greeting
  local visits = msix.store.incr("visits:" .. e.character_id)
  local text = string.format(visits == 1 and cfg.welcome or cfg.welcome_back, e.name)
  pcall(msix.players.notify, {session = e.session, text = text})   -- the player may have left already
end)

-- A player command. The server puts the caller's own session first in args, so nobody can ask
-- for someone else's count.
msix.commands.register("visits", "visits: how many times you have played here", function(args)
  local ok, character_id = pcall(msix.session.character, {session = args[1]})
  if not ok then return "Choose a character first." end
  local visits = msix.store.get("visits:" .. character_id) or 0
  return string.format("You have played here %d time%s.", visits, visits == 1 and "" or "s")
end)
