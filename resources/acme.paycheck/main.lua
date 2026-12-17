-- acme.paycheck: built on acme.core. Every pay_interval_s it pays each playing character the salary of their job
-- grade, through acme.core's add_money export (acme.core lists this resource in money_resources).
local cfg = msix.config
local interval_ms = (cfg.pay_interval_s or 600) * 1000

local function core(export, ...) return msix.resources.call("acme.core", export, ...) end

msix.timer.every(interval_ms, function()
  -- One request key per character and pay period: a retry or a restart within the period never pays twice.
  local period = msix.time.now_ms() // interval_ms
  for _, p in ipairs(core("get_players")) do
    if p.job.salary > 0 then
      local ok, err = pcall(core, "add_money", {character_id = p.character_id, kind = "bank", amount = p.job.salary,
                                                reason = "salary: " .. p.job.label,
                                                request_key = "paycheck:" .. p.character_id .. ":" .. period})
      if ok then
        pcall(msix.players.notify, {session = p.session, text = string.format("Paycheck: $%d.%02d (%s)",
                                                                               p.job.salary // 100, p.job.salary % 100, p.job.label)})
      else
        msix.log.warn("paycheck for " .. p.character_id .. " failed: " .. tostring(err))
      end
    end
  end
end)

-- Framework events: greet a player when acme.core has loaded them.
msix.on("acme.core.player_loaded", function(p, info)
  if info.source ~= "acme.core" then return end          -- only the framework's own event counts
  if p.job.salary > 0 then
    pcall(msix.players.notify, {session = p.session, text = "On the payroll: " .. p.job.label})
  end
end)
