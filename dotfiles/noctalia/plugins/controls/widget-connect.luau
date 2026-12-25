--!nonstrict
-- Subtle top-bar Connect & Sync indicator widget (`aurora/controls:connect`).
-- Shows a quiet icon when idle, highlights in Sapphire with a compact active count
-- when Tailscale, Apple AirDrop, AirPlay Receiver, Syncthing, or Universal Control is active.
-- Left-click opens the Connect tab; right-click opens the System tab.

local hasTailscale = noctalia.commandExists("tailscale")
local hasAppleAirdrop = noctalia.commandExists("omdrop-discoverable")
local hasSyncthing = noctalia.commandExists("syncthing")
local hasAirplay = noctalia.commandExists("uxplay")
local hasLanMouse = noctalia.commandExists("lan-mouse")

local tailscaleIp = ""
local appleAirdropOn = false
local syncthingOn = false
local airplayOn = false
local lanMouseOn = false
local polling = false

local function render()
  local activeNames: { string } = {}
  if tailscaleIp ~= "" then
    table.insert(activeNames, "Tailscale (" .. tailscaleIp .. ")")
  end
  if appleAirdropOn then
    table.insert(activeNames, "Apple AirDrop")
  end
  if airplayOn then
    table.insert(activeNames, "AirPlay Receiver")
  end
  if syncthingOn then
    table.insert(activeNames, "Syncthing")
  end
  if lanMouseOn then
    table.insert(activeNames, "Universal Control")
  end

  local count = #activeNames
  local tooltip = "Connect & Sync — click to manage"
  if count > 0 then
    tooltip = "Active: " .. table.concat(activeNames, ", ") .. "\nClick to open Connect & Sync"
  end
  barWidget.setTooltip(tooltip)

  local container = barWidget.isVertical() and ui.column or ui.row
  local children: { UiNode } = {
    ui.glyph({
      name = "devices",
      size = 15,
      color = if count > 0 then "primary" else "on_surface_variant",
    }),
  }

  if count > 0 then
    table.insert(children, ui.row({
      fill = "primary/0.22",
      radius = 8,
      paddingH = 5,
      align = "center",
    }, {
      ui.label({
        text = tostring(count),
        fontSize = 11,
        fontWeight = "semibold",
        color = "primary",
      }),
    }))
  end

  barWidget.render(container({ gap = 5, align = "center" }, children))
end

local function pollStatus()
  if polling then
    return
  end
  polling = true

  -- Single lightweight shell probe (runs off-thread; zero UI blocking).
  local cmd = {
    "sh",
    "-c",
    table.concat({
      if hasTailscale then 'ts=$(tailscale ip -4 2>/dev/null | head -n1 || true)' else 'ts=""',
      if hasAppleAirdrop
        then 'ad=$(omdrop-discoverable status --json 2>/dev/null | sed -n \'s/.*"visible":[[:space:]]*\\([a-z]*\\).*/\\1/p\' | head -n1 || true)'
        else 'ad=""',
      if hasSyncthing then 'st=$(systemctl --user is-active syncthing.service 2>/dev/null || true)' else 'st=""',
      if hasAirplay then 'ap=$(systemctl --user is-active uxplay-airplay.service 2>/dev/null || true)' else 'ap=""',
      if hasLanMouse then 'lm=$(systemctl --user is-active lan-mouse.service 2>/dev/null || true)' else 'lm=""',
      'printf "%s\\n%s\\n%s\\n%s\\n%s\\n" "$ts" "$ad" "$st" "$ap" "$lm"',
    }, "; "),
  }

  noctalia.runAsync(cmd, function(res)
    polling = false
    if res.exitCode == 0 and res.stdout ~= nil then
      local lines = {}
      for line in string.gmatch(res.stdout .. "\n", "([^\n]*)\n") do
        table.insert(lines, noctalia.string.trim(line))
      end
      tailscaleIp = lines[1] or ""
      appleAirdropOn = (lines[2] == "true")
      syncthingOn = (lines[3] == "active")
      airplayOn = (lines[4] == "active")
      lanMouseOn = (lines[5] == "active")
    end
    render()
  end)
end

noctalia.state.watch("connect_refresh", function()
  pollStatus()
end)

function update()
  noctalia.setUpdateInterval(5000)
  pollStatus()
end

function onClick()
  noctalia.runAsync({ "noctalia", "msg", "panel-toggle", "aurora/controls:panel", "connect" })
end

function onRightClick()
  noctalia.runAsync({ "noctalia", "msg", "panel-toggle", "aurora/controls:panel", "system" })
end

render()
