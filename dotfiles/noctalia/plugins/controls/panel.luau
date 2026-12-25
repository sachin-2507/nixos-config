--!nonstrict
-- System & Connect Hub: native Obsidian 2-tab panel for Apple Silicon telemetry,
-- shell layout, power/lid controls, and cross-device Continuity & Passkey tools.
-- Auto-adapts to Apple Silicon Macs, Linux laptops, and Linux desktops at runtime.

local STATE_DIR = "~/.local/state/aurora-controls"
local TT_FILE = STATE_DIR .. "/true_tone"
local LID_MODE_FILE = STATE_DIR .. "/lid_mode"
local LEGACY_LID_FILE = STATE_DIR .. "/caffeine_lid"

-- Hardware capabilities
local alsDir: string? = nil
local blDir = "/sys/class/backlight/apple-panel-bl"
local hasAls = false
local hasDisplayLight = false
local hasTrueTone = false
local hasPrivacyControl = false
local hasDisplayRefresh = false
local hasBattery = false
local hasAuroraBless = false

-- Continuity & Passkey capabilities (auto-detected)
local hasTailscale = false
local hasAppleAirdrop = false
local hasSyncthing = false
local hasAirplay = false
local hasLanMouse = false
local hasLocalSend = false
local localSendBin = "localsend_app"
local hasValent = false
local hasAndroidMirror = false
local hasBitwarden = false
local hasAuroraFido = false
local hasIosUsb = false
local hasConnect = false

-- Active UI tab ("system" | "connect")
local activeTab = "system"

-- System tab state
local autoBrightness = true
local trueTone = true
local privacyDot = true
local refreshSupported = false
local refreshMaxHz = 120
local refreshVrrSupported = false
local refreshHas60 = false
local refreshModeKey = "max" -- "max" | "vrr" | "60"
local refreshOptions: { string } = {}
local refreshOptionKeys: { string } = {}
local refreshIndex = 0
local barModeIndex = 0 -- 0 = Smart Auto-Hide, 1 = Always Visible, 2 = Hidden
local dockModeIndex = 0 -- 0 = Smart Auto-Hide, 1 = Always Visible, 2 = Hidden
local lidModeIndex = 0 -- 0 = Caffeine Guard, 1 = Always Suspend, 2 = Stay Awake
local idleSleepIndex = 0 -- 0 = 15 min, 1 = 30 min, 2 = 1 hour, 3 = Never
local systemServicePolling = false

local luxText = "--"
local ctText = "--"
local blText = "--"
local closeButton = true

-- Connect tab live service state
local tailscaleIp = ""
local tailscaleState = "Off" -- "Running" | "Stopped" | "NeedsLogin" | "Off"
local appleAirdropOn = false
local appleAirdropRem = 0
local appleAirdropBusy = false
local syncthingOn = false
local airplayOn = false
local lanMouseOn = false
local sshAgentActive = false
local auroraFidoActive = false
local connectPolling = false
local connectRefreshSeq = 0

local VISIBILITY_MODES = { "Smart Auto-Hide", "Always Visible", "Hidden" }
local LID_MODES = { "Caffeine Guard", "Always Suspend", "Stay Awake" }
local LID_MODE_KEYS = { "caffeine", "suspend", "ignore" }
local LID_SUBTITLES = {
  "Suspend unless Caffeine is active",
  "Always suspend when closing the lid",
  "Stay awake on lid close (clamshell)",
}
local IDLE_SLEEP_MODES = { "15 min", "30 min", "1 hour", "Never" }

-- Run multiple `noctalia msg config-set` updates in ONE detached shell process so that
-- Noctalia hot-reloading this Lua plugin after the first changed setting never interrupts
-- the remaining updates (e.g. toggling smart_auto_hide + reserve_space atomically).
local function applyConfigSets(entries: { { string } })
  local parts: { string } = {}
  for _, kv in entries do
    table.insert(parts, "noctalia msg config-set " .. kv[1] .. " " .. kv[2])
  end
  noctalia.runAsync({ "sh", "-c", table.concat(parts, "; ") })
end

local function notifyBarRefresh()
  connectRefreshSeq += 1
  noctalia.state.set("connect_refresh", connectRefreshSeq)
end

local function detectCapabilities()
  hasAuroraBless = noctalia.commandExists("aurora-bless")
  hasDisplayLight = noctalia.commandExists("aurora-display-light")
  hasTrueTone = noctalia.commandExists("aurora-ambient")
  hasPrivacyControl = noctalia.commandExists("aurora-control")
  hasDisplayRefresh = noctalia.commandExists("display-refresh")

  -- Detect Apple Silicon ambient light + color temperature sensor & backlight
  local iioEntries = noctalia.listDir("/sys/bus/iio/devices")
  if iioEntries ~= nil then
    for _, name in iioEntries do
      if string.sub(name, 1, 10) == "iio:device" then
        local devPath = "/sys/bus/iio/devices/" .. name
        local devName = noctalia.readFile(devPath .. "/name")
        if devName ~= nil and noctalia.string.trim(devName) == "aop-sensors-als" then
          alsDir = devPath
          hasAls = noctalia.fileExists(blDir .. "/max_brightness")
          break
        end
      end
    end
  end

  -- Detect laptop form factor cross-platform (Apple Silicon macsmc-battery or ACPI BAT*)
  local psyEntries = noctalia.listDir("/sys/class/power_supply")
  if psyEntries ~= nil then
    for _, name in psyEntries do
      local psyType = noctalia.readFile("/sys/class/power_supply/" .. name .. "/type")
      if psyType ~= nil and noctalia.string.trim(psyType) == "Battery" then
        hasBattery = true
        break
      end
    end
  end

  -- Detect installed Continuity & Passkey tools
  hasTailscale = noctalia.commandExists("tailscale")
  hasAppleAirdrop = noctalia.commandExists("omdrop-discoverable")
  hasSyncthing = noctalia.commandExists("syncthing")
  hasAirplay = noctalia.commandExists("uxplay")
  hasLanMouse = noctalia.commandExists("lan-mouse")
  if noctalia.commandExists("localsend_app") then
    hasLocalSend = true
    localSendBin = "localsend_app"
  elseif noctalia.commandExists("localsend") then
    hasLocalSend = true
    localSendBin = "localsend"
  end
  hasValent = noctalia.commandExists("valent")
  hasAndroidMirror = noctalia.commandExists("android-mirror")
  hasBitwarden = noctalia.commandExists("bitwarden")
  hasAuroraFido = noctalia.commandExists("aurora-fido")
  hasIosUsb = noctalia.commandExists("ifuse")

  hasConnect = hasTailscale
    or hasAppleAirdrop
    or hasSyncthing
    or hasAirplay
    or hasLanMouse
    or hasLocalSend
    or hasValent
    or hasAndroidMirror
    or hasBitwarden
end

local function readFlag(path: string, defaultVal: boolean): boolean
  local raw = noctalia.readFile(path)
  if raw == nil then
    return defaultVal
  end
  local trimmed = noctalia.string.trim(raw)
  if trimmed == "0" or trimmed == "false" then
    return false
  end
  if trimmed == "1" or trimmed == "true" then
    return true
  end
  return defaultVal
end

local function writeFlag(path: string, val: boolean)
  noctalia.mkdirAll(STATE_DIR)
  noctalia.writeFile(path, if val then "1\n" else "0\n")
end

local function readLidModeIndex(): number
  local raw = noctalia.readFile(LID_MODE_FILE)
  if raw ~= nil then
    local trimmed = noctalia.string.trim(raw)
    if trimmed == "suspend" then
      return 1
    elseif trimmed == "ignore" then
      return 2
    elseif trimmed == "caffeine" then
      return 0
    end
  end
  if not readFlag(LEGACY_LID_FILE, true) then
    return 1
  end
  return 0
end

local render: () -> ()

local function rebuildRefreshOptions()
  refreshOptions = {}
  refreshOptionKeys = {}
  if not refreshSupported then
    refreshIndex = 0
    return
  end
  table.insert(refreshOptions, string.format("%d Hz", refreshMaxHz))
  table.insert(refreshOptionKeys, "max")
  if refreshVrrSupported then
    table.insert(refreshOptions, if hasAls then "ProMotion" else "Adaptive VRR")
    table.insert(refreshOptionKeys, "vrr")
  end
  if refreshHas60 then
    table.insert(refreshOptions, "60 Hz")
    table.insert(refreshOptionKeys, "60")
  end
  refreshIndex = 0
  for i, key in refreshOptionKeys do
    if key == refreshModeKey then
      refreshIndex = i - 1
      break
    end
  end
end

local function refreshSubtitle(): string
  if refreshModeKey == "vrr" then
    return if hasAls
      then "Adaptive ProMotion VRR · scales down at idle"
      else "Adaptive VRR · scales refresh rate when idle"
  elseif refreshModeKey == "60" then
    return "Capped at 60 Hz · max battery endurance"
  end
  if refreshVrrSupported then
    return string.format("Locked %d Hz · VRR engages for video & games", refreshMaxHz)
  end
  return string.format("Full %d Hz refresh rate", refreshMaxHz)
end

local function pollSystemServices()
  if (not hasDisplayLight and not hasPrivacyControl and not hasDisplayRefresh) or systemServicePolling then
    return
  end
  systemServicePolling = true
  local cmd = {
    "sh",
    "-c",
    table.concat({
      if hasDisplayLight then 'ab=$(systemctl --user is-active aurora-display-light.service 2>/dev/null || true)' else 'ab=""',
      if hasPrivacyControl then 'pv=$(aurora-control privacy status 2>/dev/null | head -n1 || true)' else 'pv=""',
      if hasDisplayRefresh then 'dr=$(display-refresh status 2>/dev/null | head -n1 || true)' else 'dr=""',
      'printf "%s\\n%s\\n%s\\n" "$ab" "$pv" "$dr"',
    }, "; "),
  }
  noctalia.runAsync(cmd, function(res)
    systemServicePolling = false
    if res.exitCode == 0 and res.stdout ~= nil then
      local lines = {}
      for line in string.gmatch(res.stdout .. "\n", "([^\n]*)\n") do
        table.insert(lines, noctalia.string.trim(line))
      end
      if hasDisplayLight then
        autoBrightness = (lines[1] == "active")
      end
      if hasPrivacyControl then
        privacyDot = (string.find(lines[2] or "", ": on", 1, true) ~= nil)
      end
      if hasDisplayRefresh and (lines[3] or "") ~= "" then
        local fields = {}
        for part in string.gmatch(lines[3] .. "\t", "([^\t]*)\t") do
          table.insert(fields, part)
        end
        refreshSupported = (fields[1] == "1")
        refreshMaxHz = tonumber(fields[3] or "120") or 120
        refreshVrrSupported = (fields[4] == "1")
        refreshHas60 = (fields[5] == "1")
        refreshModeKey = if (fields[6] or "") ~= "" then fields[6] else "max"
        rebuildRefreshOptions()
      end
    end
    render()
  end)
end

local function refreshSystemState()
  trueTone = readFlag(TT_FILE, true)
  lidModeIndex = readLidModeIndex()

  local barEnabled = noctalia.getSetting("bar.default.enabled")
  local barSmart = noctalia.getSetting("bar.default.smart_auto_hide")
  local barAuto = noctalia.getSetting("bar.default.auto_hide")
  if barEnabled == false then
    barModeIndex = 2
  elseif barSmart == false and barAuto ~= true then
    barModeIndex = 1
  else
    barModeIndex = 0
  end

  local dockEnabled = noctalia.getSetting("dock.enabled")
  local dockSmart = noctalia.getSetting("dock.smart_auto_hide")
  local dockAuto = noctalia.getSetting("dock.auto_hide")
  if dockEnabled == false then
    dockModeIndex = 2
  elseif dockSmart == false and dockAuto ~= true then
    dockModeIndex = 1
  else
    dockModeIndex = 0
  end

  local idleEnabled = noctalia.getSetting("idle.behavior.lock-and-suspend.enabled")
  local idleTimeout = tonumber(noctalia.getSetting("idle.behavior.lock-and-suspend.timeout") or 900) or 900
  if idleEnabled == false then
    idleSleepIndex = 3
  elseif idleTimeout >= 3000 then
    idleSleepIndex = 2
  elseif idleTimeout >= 1500 then
    idleSleepIndex = 1
  else
    idleSleepIndex = 0
  end

  if hasAls and alsDir ~= nil then
    local rawLux = noctalia.readFile(alsDir .. "/in_illuminance_input")
    local rawCt = noctalia.readFile(alsDir .. "/in_colortemp_input")
    local rawBl = noctalia.readFile(blDir .. "/actual_brightness")
    local rawMax = noctalia.readFile(blDir .. "/max_brightness")

    local luxNum = tonumber(rawLux or "")
    local ctNum = tonumber(rawCt or "")
    local blNum = tonumber(rawBl or "")
    local maxNum = tonumber(rawMax or "")

    luxText = if luxNum ~= nil then string.format("%d lux", math.floor(luxNum + 0.5)) else "--"
    ctText = if ctNum ~= nil then string.format("%d K", math.floor(ctNum / 50 + 0.5) * 50) else "--"
    if blNum ~= nil and maxNum ~= nil and maxNum > 0 then
      blText = string.format("%d%%", math.floor((blNum / maxNum) * 100 + 0.5))
    else
      blText = "--"
    end
  end
end

local function pollConnectState()
  if not hasConnect or connectPolling then
    return
  end
  connectPolling = true

  local cmd = {
    "sh",
    "-c",
    table.concat({
      if hasTailscale
        then 'ts_ip=$(tailscale ip -4 2>/dev/null | head -n1 || true); ts_st=$(tailscale status --json 2>/dev/null | sed -n \'s/.*"BackendState":[[:space:]]*"\\([^"]*\\)".*/\\1/p\' | head -n1 || true)'
        else 'ts_ip=""; ts_st=""',
      if hasAppleAirdrop
        then 'ad_j=$(omdrop-discoverable status --json 2>/dev/null || true); ad_v=$(printf "%s" "$ad_j" | sed -n \'s/.*"visible":[[:space:]]*\\([a-z]*\\).*/\\1/p\' | head -n1 || true); ad_r=$(printf "%s" "$ad_j" | sed -n \'s/.*"remaining":[[:space:]]*\\([0-9]*\\).*/\\1/p\' | head -n1 || true)'
        else 'ad_v=""; ad_r=""',
      if hasSyncthing then 'st=$(systemctl --user is-active syncthing.service 2>/dev/null || true)' else 'st=""',
      if hasAirplay then 'ap=$(systemctl --user is-active uxplay-airplay.service 2>/dev/null || true)' else 'ap=""',
      if hasLanMouse then 'lm=$(systemctl --user is-active lan-mouse.service 2>/dev/null || true)' else 'lm=""',
      if hasBitwarden then 'sa=$([ -S "$HOME/.bitwarden-ssh-agent.sock" ] && echo active || echo off)' else 'sa=""',
      if hasAuroraFido then 'fi=$(systemctl is-active aurora-fido.service 2>/dev/null || true)' else 'fi=""',
      'printf "%s\\n%s\\n%s\\n%s\\n%s\\n%s\\n%s\\n%s\\n%s\\n" "$ts_ip" "$ts_st" "$ad_v" "$ad_r" "$st" "$ap" "$lm" "$sa" "$fi"',
    }, "; "),
  }

  noctalia.runAsync(cmd, function(res)
    connectPolling = false
    if res.exitCode == 0 and res.stdout ~= nil then
      local lines = {}
      for line in string.gmatch(res.stdout .. "\n", "([^\n]*)\n") do
        table.insert(lines, noctalia.string.trim(line))
      end
      tailscaleIp = lines[1] or ""
      tailscaleState = if (lines[2] or "") ~= "" then lines[2] else "Off"
      appleAirdropOn = (lines[3] == "true")
      appleAirdropRem = tonumber(lines[4] or "0") or 0
      syncthingOn = (lines[5] == "active")
      airplayOn = (lines[6] == "active")
      lanMouseOn = (lines[7] == "active")
      sshAgentActive = (lines[8] == "active")
      auroraFidoActive = (lines[9] == "active")
    end
    render()
  end)
end

local function statChip(label: string, value: string, glyphName: string)
  return ui.column({
    flexGrow = 1,
    gap = 4,
    paddingH = 10,
    paddingV = 8,
    fill = "surface_container",
    radius = 10,
    border = "outline_variant",
    borderWidth = 1,
  }, {
    ui.row({ align = "center", gap = 6 }, {
      ui.glyph({ name = glyphName, size = 14, color = "primary" }),
      ui.label({ text = label, fontSize = 11, color = "on_surface_variant" }),
    }),
    ui.label({ text = value, fontSize = 14, fontWeight = "semibold", color = "on_surface" }),
  })
end

local function card(title: string, rows: { UiNode })
  local children: { UiNode } = {
    ui.label({ text = title, fontSize = 12, fontWeight = "semibold", color = "on_surface_variant" }),
  }
  local body = ui.column({
    gap = 12,
    padding = 12,
    fill = "surface_container",
    radius = 12,
    border = "outline_variant",
    borderWidth = 1,
  }, rows)
  table.insert(children, body)
  return ui.column({ gap = 6 }, children)
end

local function toggleRow(
  glyphName: string,
  title: string,
  subtitle: string,
  checked: boolean,
  onChangeName: string,
  extraNode: UiNode?
)
  local rightChildren: { UiNode } = {}
  if extraNode ~= nil then
    table.insert(rightChildren, extraNode)
  end
  table.insert(rightChildren, ui.toggle({ checked = checked, onChange = onChangeName }))

  return ui.row({ align = "center", gap = 10 }, {
    ui.glyph({
      name = glyphName,
      size = 18,
      color = if checked then "primary" else "on_surface_variant",
    }),
    ui.column({ flexGrow = 1, gap = 2 }, {
      ui.label({ text = title, fontSize = 13, fontWeight = "medium", color = "on_surface" }),
      ui.label({ text = subtitle, fontSize = 11, color = "on_surface_variant" }),
    }),
    ui.row({ align = "center", gap = 8 }, rightChildren),
  })
end

local function selectRow(
  glyphName: string,
  active: boolean,
  title: string,
  subtitle: string,
  options: { string },
  selectedIndex: number,
  onChangeName: string
)
  return ui.row({ align = "center", gap = 10 }, {
    ui.glyph({
      name = glyphName,
      size = 18,
      color = if active then "primary" else "on_surface_variant",
    }),
    ui.column({ flexGrow = 1, gap = 2 }, {
      ui.label({ text = title, fontSize = 13, fontWeight = "medium", color = "on_surface" }),
      ui.label({ text = subtitle, fontSize = 11, color = "on_surface_variant" }),
    }),
    ui.select({
      width = 148,
      controlSize = "sm",
      options = options,
      selectedIndex = selectedIndex,
      onChange = onChangeName,
    }),
  })
end

local function activeConnectCount(): number
  local n = 0
  if tailscaleState == "Running" or tailscaleIp ~= "" then
    n += 1
  end
  if appleAirdropOn then
    n += 1
  end
  if airplayOn then
    n += 1
  end
  if syncthingOn then
    n += 1
  end
  if lanMouseOn then
    n += 1
  end
  return n
end

local function buildSystemSections(): { UiNode }
  local sections: { UiNode } = {}

  if hasAls then
    table.insert(sections, ui.row({ gap = 8 }, {
      statChip("Ambient", luxText, "brightness"),
      statChip("Room Light", ctText, "sun"),
      statChip("Display", blText, "device-laptop"),
    }))
  end

  local displayRows: { UiNode } = {}
  if hasAls and hasDisplayLight then
    local resetBtn = ui.button({
      text = "Reset",
      variant = "ghost",
      controlSize = "sm",
      tooltip = "Clear Aurora learned brightness curve and reset to default",
      onClick = "onResetBrightness",
    })
    table.insert(displayRows, toggleRow(
      "brightness-auto",
      "Auto-Brightness",
      "Aurora native sensor curve with learning",
      autoBrightness,
      "onToggleAutoBrightness",
      resetBtn
    ))
  end
  if hasAls and hasTrueTone then
    if #displayRows > 0 then
      table.insert(displayRows, ui.separator({ thickness = 1, color = "outline_variant" }))
    end
    table.insert(displayRows, toggleRow(
      if trueTone then "sun" else "sun-off",
      "True Tone",
      "Subtle ambient white point (yields to Night Light)",
      trueTone,
      "onToggleTrueTone",
      nil
    ))
  end
  if hasDisplayRefresh and refreshSupported and #refreshOptions > 1 then
    if #displayRows > 0 then
      table.insert(displayRows, ui.separator({ thickness = 1, color = "outline_variant" }))
    end
    table.insert(displayRows, selectRow(
      "refresh",
      refreshModeKey ~= "60",
      "Refresh Rate",
      refreshSubtitle(),
      refreshOptions,
      refreshIndex,
      "onRefreshModeChange"
    ))
  end
  if hasPrivacyControl then
    if #displayRows > 0 then
      table.insert(displayRows, ui.separator({ thickness = 1, color = "outline_variant" }))
    end
    table.insert(displayRows, toggleRow(
      "eye",
      "Privacy Indicator",
      "Hardware camera & mic dot beside notch",
      privacyDot,
      "onTogglePrivacyDot",
      nil
    ))
  end
  if #displayRows > 0 then
    table.insert(sections, card(if hasAls then "Display & Ambient" else "Display", displayRows))
  end

  table.insert(sections, card("Shell & Layout", {
    selectRow(
      "layout-navbar",
      barModeIndex ~= 2,
      "Top Bar",
      "Top bar visibility mode",
      VISIBILITY_MODES,
      barModeIndex,
      "onBarModeChange"
    ),
    ui.separator({ thickness = 1, color = "outline_variant" }),
    selectRow(
      "layout-bottombar",
      dockModeIndex ~= 2,
      "Bottom Dock",
      "Bottom dock visibility mode",
      VISIBILITY_MODES,
      dockModeIndex,
      "onDockModeChange"
    ),
  }))

  local powerRows: { UiNode } = {}
  if hasBattery then
    local lidGlyph = if lidModeIndex == 1 then "moon" else "coffee"
    table.insert(powerRows, selectRow(
      lidGlyph,
      lidModeIndex ~= 1,
      "Lid Close",
      LID_SUBTITLES[lidModeIndex + 1] or LID_SUBTITLES[1],
      LID_MODES,
      lidModeIndex,
      "onLidModeChange"
    ))
    table.insert(powerRows, ui.separator({ thickness = 1, color = "outline_variant" }))
  end

  table.insert(powerRows, selectRow(
    "moon",
    idleSleepIndex ~= 3,
    "Idle Sleep",
    if idleSleepIndex == 3 then "System stays awake while idle" else "Suspend automatically after inactivity",
    IDLE_SLEEP_MODES,
    idleSleepIndex,
    "onIdleSleepChange"
  ))

  table.insert(sections, card(if hasBattery then "Power & Lid" else "Power & Sleep", powerRows))
  return sections
end

local function buildConnectSections(): { UiNode }
  local sections: { UiNode } = {}

  -- Card 1: Live toggleable background services
  local serviceRows: { UiNode } = {}
  local function pushServiceRow(node: UiNode)
    if #serviceRows > 0 then
      table.insert(serviceRows, ui.separator({ thickness = 1, color = "outline_variant" }))
    end
    table.insert(serviceRows, node)
  end

  if hasTailscale then
    local tsActive = (tailscaleState == "Running" or tailscaleIp ~= "")
    local tsSub = if tsActive and tailscaleIp ~= ""
      then "Connected · " .. tailscaleIp
      elseif tailscaleState == "NeedsLogin" then "Sign in to join your private mesh"
      else "Disconnected (private WireGuard mesh)"
    local loginBtn = if tailscaleState == "NeedsLogin"
      then ui.button({
        text = "Login",
        variant = "ghost",
        controlSize = "sm",
        onClick = "onTailscaleLogin",
      })
      else nil
    pushServiceRow(toggleRow(
      "shield-lock",
      "Tailscale Mesh",
      tsSub,
      tsActive,
      "onToggleTailscale",
      loginBtn
    ))
  end

  if hasAppleAirdrop then
    local remMin = math.max(1, math.floor((appleAirdropRem + 59) / 60))
    local adSub = if appleAirdropBusy
      then "Starting native AWDL radio window…"
      elseif appleAirdropOn then string.format("Discoverable (~%d min left) · saves to ~/Downloads", remMin)
      else "Off (10-min native Apple AWDL window)"
    pushServiceRow(toggleRow(
      "broadcast",
      "Apple AirDrop",
      adSub,
      appleAirdropOn,
      "onToggleAppleAirdrop",
      nil
    ))
  end

  if hasAirplay then
    pushServiceRow(toggleRow(
      "cast",
      "AirPlay Receiver",
      if airplayOn then "Ready for iPhone / iPad screen & audio" else "Off (0% RAM until toggled on)",
      airplayOn,
      "onToggleAirplay",
      nil
    ))
  end

  if hasSyncthing then
    local uiBtn = if syncthingOn
      then ui.button({
        text = "Web UI",
        variant = "ghost",
        controlSize = "sm",
        onClick = "onOpenSyncthing",
      })
      else nil
    pushServiceRow(toggleRow(
      "refresh",
      "Syncthing Sync",
      if syncthingOn then "Running · E2E folder sync active" else "Stopped (on-demand folder sync)",
      syncthingOn,
      "onToggleSyncthing",
      uiBtn
    ))
  end

  if hasLanMouse then
    local cfgBtn = ui.button({
      text = "Setup",
      variant = "ghost",
      controlSize = "sm",
      tooltip = "Open lan-mouse GUI to configure Mac / Linux PC edges",
      onClick = "onOpenLanMouse",
    })
    pushServiceRow(toggleRow(
      "arrows-transfer-up-down",
      "Universal Control",
      if lanMouseOn then "Sharing cursor & keyboard across screens" else "Off (lan-mouse Wayland KVM)",
      lanMouseOn,
      "onToggleLanMouse",
      cfgBtn
    ))
  end

  if #serviceRows > 0 then
    table.insert(sections, card("Live Services", serviceRows))
  end

  -- Card 2: 1-Click Quick Launchers (2-column grid so every tool is visible & 1 click away)
  local quickItems: { UiNode } = {}
  if hasLocalSend then
    table.insert(quickItems, ui.button({
      text = "LocalSend (LAN Drop)",
      glyph = "send",
      variant = "secondary",
      controlSize = "sm",
      flexGrow = 1,
      tooltip = "Send files & text across Mac, Linux, iOS, and Android",
      onClick = "onLaunchLocalSend",
    }))
  end
  if hasValent then
    table.insert(quickItems, ui.button({
      text = "Valent (Phone Sync)",
      glyph = "device-mobile",
      variant = "secondary",
      controlSize = "sm",
      flexGrow = 1,
      tooltip = "Android & iOS clipboard, SMS, and notifications",
      onClick = "onLaunchValent",
    }))
  end
  if hasAndroidMirror then
    table.insert(quickItems, ui.button({
      text = "Mirror Android",
      glyph = "device-mobile-share",
      variant = "secondary",
      controlSize = "sm",
      flexGrow = 1,
      tooltip = "Launch scrcpy over USB or Wi-Fi ADB",
      onClick = "onLaunchAndroidMirror",
    }))
  end
  if hasBitwarden then
    table.insert(quickItems, ui.button({
      text = "Bitwarden Vault",
      glyph = "key",
      variant = "secondary",
      controlSize = "sm",
      flexGrow = 1,
      tooltip = "Passkeys, passwords, Touch ID unlock & SSH agent",
      onClick = "onLaunchBitwarden",
    }))
  end

  if #quickItems > 0 then
    local gridRows: { UiNode } = {}
    local i = 1
    while i <= #quickItems do
      if i + 1 <= #quickItems then
        table.insert(gridRows, ui.row({ gap = 8 }, { quickItems[i], quickItems[i + 1] }))
      else
        table.insert(gridRows, ui.row({ gap = 8 }, { quickItems[i] }))
      end
      i += 2
    end
    table.insert(sections, card("Devices & Passkeys", gridRows))
  end

  -- Subtle discovery hint for automatic zero-UI hardware & OS integrations
  local hints: { string } = {}
  if auroraFidoActive then
    table.insert(hints, "Secure Enclave Touch ID FIDO2 active")
  end
  if sshAgentActive then
    table.insert(hints, "Bitwarden SSH Agent active")
  elseif hasBitwarden and not auroraFidoActive then
    table.insert(hints, "Bitwarden passkeys pre-installed in Firefox & Chrome")
  end
  if hasIosUsb then
    table.insert(hints, "USB-C iPhone/iPad mounts in COSMIC Files")
  end
  if #hints > 0 then
    table.insert(sections, ui.row({
      gap = 8,
      paddingH = 10,
      paddingV = 8,
      fill = "surface_container",
      radius = 10,
      border = "outline_variant",
      borderWidth = 1,
      align = "center",
    }, {
      ui.glyph({ name = "info-circle", size = 15, color = "primary" }),
      ui.label({
        text = table.concat(hints, " · "),
        fontSize = 11,
        color = "on_surface_variant",
        flexGrow = 1,
      }),
    }))
  end

  return sections
end

render = function()
  local headerTitle = if activeTab == "connect" then "Connect & Sync" else "System Controls"
  local headerGlyph = if activeTab == "connect" then "devices" else "adjustments-horizontal"

  local headerItems: { UiNode } = {
    ui.row({ align = "center", gap = 8, flexGrow = 1 }, {
      ui.button({
        glyph = "arrow-left",
        variant = "ghost",
        controlSize = "sm",
        tooltip = "Back to Control Center",
        onClick = "onBackToHome",
      }),
      ui.glyph({ name = headerGlyph, size = 18, color = "primary" }),
      ui.label({ text = headerTitle, fontSize = 16, fontWeight = "semibold", color = "on_surface" }),
    }),
  }
  if closeButton then
    table.insert(headerItems, ui.button({ glyph = "x", variant = "ghost", controlSize = "sm", onClick = "onCloseClick" }))
  end

  local rootChildren: { UiNode } = {
    ui.row({ align = "center", justify = "space_between", gap = 8 }, headerItems),
  }

  if hasConnect then
    local liveCount = activeConnectCount()
    local connectLabel = if liveCount > 0 then ("Connect (" .. tostring(liveCount) .. ")") else "Connect"
    table.insert(rootChildren, ui.row({
      gap = 4,
      padding = 3,
      fill = "surface_container",
      radius = 10,
      border = "outline_variant",
      borderWidth = 1,
    }, {
      ui.button({
        text = "System",
        glyph = "adjustments-horizontal",
        variant = if activeTab == "system" then "primary" else "ghost",
        controlSize = "sm",
        flexGrow = 1,
        onClick = "onTabSystem",
      }),
      ui.button({
        text = connectLabel,
        glyph = "devices",
        variant = if activeTab == "connect" then "primary" else "ghost",
        controlSize = "sm",
        flexGrow = 1,
        onClick = "onTabConnect",
      }),
    }))
  end

  local sections = if activeTab == "connect" and hasConnect then buildConnectSections() else buildSystemSections()
  table.insert(rootChildren, ui.scroll({ flexGrow = 1, gap = 12 }, sections))

  local footerButtons: { UiNode } = {
    ui.button({
      text = "Noctalia Settings",
      glyph = "settings",
      variant = "secondary",
      controlSize = "sm",
      flexGrow = 1,
      onClick = "onOpenSettings",
    }),
  }
  if hasAuroraBless then
    table.insert(footerButtons, ui.button({
      text = "Boot macOS Next",
      glyph = "device-laptop",
      variant = "outline",
      controlSize = "sm",
      flexGrow = 1,
      tooltip = "Set macOS as one-time boot target for next reboot",
      onClick = "onBootMacOS",
    }))
  end
  table.insert(rootChildren, ui.row({ gap = 8 }, footerButtons))

  panel.render(ui.column({ flexGrow = 1, gap = 12 }, rootChildren))
end

detectCapabilities()

noctalia.state.watch("true_tone", function(val)
  if type(val) == "boolean" and val ~= trueTone then
    trueTone = val
    render()
  end
end)

function onOpen(context)
  closeButton = noctalia.getSetting("shell.show_close_buttons") ~= false
  if context == "connect" and hasConnect then
    activeTab = "connect"
  elseif context == "system" then
    activeTab = "system"
  end
  refreshSystemState()
  pollSystemServices()
  if hasConnect then
    pollConnectState()
  end
  panel.setWantsSecondTicks(hasAls)
  render()
end

function onClose()
  panel.setWantsSecondTicks(false)
end

function onCloseClick()
  panel.close()
end

function onBackToHome()
  noctalia.runAsync({ "noctalia", "msg", "panel-open", "control-center", "home" })
end

function update()
  if activeTab == "system" then
    refreshSystemState()
    render()
  end
end

function onTabSystem()
  activeTab = "system"
  refreshSystemState()
  pollSystemServices()
  render()
end

function onTabConnect()
  activeTab = "connect"
  render()
  pollConnectState()
end

-- System tab handlers
function onToggleAutoBrightness(value)
  local wantOn = (value == "true")
  autoBrightness = wantOn
  render()
  local script = if wantOn
    then "systemctl --user unmask aurora-display-light.service >/dev/null 2>&1 || true; systemctl --user start aurora-display-light.service"
    else "systemctl --user stop aurora-display-light.service; systemctl --user mask aurora-display-light.service >/dev/null 2>&1 || true"
  noctalia.runAsync({ "sh", "-c", script }, function()
    noctalia.osd.show("brightness-auto", if wantOn then "Auto-Brightness On" else "Auto-Brightness Off", {
      inactive = not wantOn,
    })
    pollSystemServices()
  end)
end

function onResetBrightness()
  local script = 'rm -f "${XDG_STATE_HOME:-$HOME/.local/state}/aurora-display-light/learned"; '
    .. 'if systemctl --user is-active --quiet aurora-display-light.service; then '
    .. 'systemctl --user restart aurora-display-light.service; fi'
  noctalia.runAsync({ "sh", "-c", script }, function()
    noctalia.osd.show("brightness-auto", "Brightness Curve Reset")
  end)
end

function onToggleTrueTone(value)
  trueTone = (value == "true")
  writeFlag(TT_FILE, trueTone)
  noctalia.state.set("true_tone", trueTone)
  if not trueTone then
    noctalia.runAsync({ "noctalia", "msg", "nightlight-temperature-clear" })
  end
  -- Wake zero-fork aurora-ambient daemon immediately so True Tone applies with 0ms delay.
  noctalia.runAsync({
    "sh",
    "-c",
    'f="${XDG_RUNTIME_DIR:-/tmp}/aurora-ambient.wake"; [ -p "$f" ] && printf "\\n" | timeout 0.2 tee "$f" >/dev/null 2>&1 || true',
  })
  noctalia.osd.show(if trueTone then "sun" else "sun-off", if trueTone then "True Tone On" else "True Tone Off", {
    inactive = not trueTone,
  })
  render()
end

function onRefreshModeChange(indexStr, _text)
  local idx = tonumber(indexStr) or 0
  local key = refreshOptionKeys[idx + 1] or "max"
  local label = refreshOptions[idx + 1] or "120 Hz"
  refreshIndex = idx
  refreshModeKey = key
  render()
  noctalia.runAsync({ "display-refresh", "set", key }, function(res)
    if res.exitCode == 0 then
      noctalia.osd.show("device-laptop", "Display: " .. label, {
        inactive = (key == "60"),
      })
    else
      noctalia.notifyError("Display Refresh", "Could not switch display refresh mode.")
    end
    pollSystemServices()
  end)
end

function onTogglePrivacyDot(value)
  local wantOn = (value == "true")
  privacyDot = wantOn
  render()
  local arg = if wantOn then "on" else "off"
  noctalia.runAsync({ "aurora-control", "privacy", arg }, function(res)
    if res.exitCode == 0 then
      if wantOn then
        noctalia.osd.show("eye", "Privacy Indicator On")
      else
        noctalia.notify("Privacy Indicator", "Disabled — takes effect after next restart.")
      end
    end
    pollSystemServices()
  end)
end

function onBarModeChange(indexStr, _text)
  local idx = tonumber(indexStr) or 0
  barModeIndex = idx
  -- Notched MacBooks already reserve the 37px strip via Niri eDP-1 struts;
  -- non-notched displays (thickness != 37) reserve space directly in Always Visible mode.
  local isNotched = (tonumber(noctalia.getSetting("bar.default.thickness") or 0) == 37)
  if idx == 0 then
    applyConfigSets({
      { "bar.default.enabled", "true" },
      { "bar.default.auto_hide", "false" },
      { "bar.default.smart_auto_hide", "true" },
      { "bar.default.reserve_space", "false" },
    })
  elseif idx == 1 then
    applyConfigSets({
      { "bar.default.enabled", "true" },
      { "bar.default.auto_hide", "false" },
      { "bar.default.smart_auto_hide", "false" },
      { "bar.default.reserve_space", if isNotched then "false" else "true" },
    })
  else
    applyConfigSets({
      { "bar.default.enabled", "false" },
      { "bar.default.reserve_space", "false" },
    })
  end
  render()
end

function onDockModeChange(indexStr, _text)
  local idx = tonumber(indexStr) or 0
  dockModeIndex = idx
  if idx == 0 then
    applyConfigSets({
      { "dock.enabled", "true" },
      { "dock.auto_hide", "false" },
      { "dock.smart_auto_hide", "true" },
      { "dock.reserve_space", "false" },
    })
  elseif idx == 1 then
    applyConfigSets({
      { "dock.enabled", "true" },
      { "dock.auto_hide", "false" },
      { "dock.smart_auto_hide", "false" },
      { "dock.reserve_space", "true" },
    })
  else
    applyConfigSets({
      { "dock.enabled", "false" },
      { "dock.reserve_space", "false" },
    })
  end
  render()
end

function onLidModeChange(indexStr, _text)
  local idx = tonumber(indexStr) or 0
  lidModeIndex = idx
  local key = LID_MODE_KEYS[idx + 1] or "caffeine"
  noctalia.mkdirAll(STATE_DIR)
  noctalia.writeFile(LID_MODE_FILE, key .. "\n")
  noctalia.runAsync({ "systemctl", "--user", "kill", "-s", "SIGUSR1", "noctalia-caffeine-lid.service" })
  local label = LID_MODES[idx + 1] or "Caffeine Guard"
  noctalia.osd.show(if idx == 1 then "moon" else "coffee", "Lid Close: " .. label, {
    inactive = (idx == 1),
  })
  render()
end

function onIdleSleepChange(indexStr, _text)
  local idx = tonumber(indexStr) or 0
  idleSleepIndex = idx
  if idx == 3 then
    applyConfigSets({
      { "idle.behavior.lock-and-suspend.enabled", "false" },
    })
    noctalia.osd.show("moon", "Idle Sleep: Never", { inactive = true })
  else
    local secs = if idx == 1 then "1800.0" elseif idx == 2 then "3600.0" else "900.0"
    local label = IDLE_SLEEP_MODES[idx + 1] or "15 min"
    applyConfigSets({
      { "idle.behavior.lock-and-suspend.enabled", "true" },
      { "idle.behavior.lock-and-suspend.timeout", secs },
    })
    noctalia.osd.show("moon", "Idle Sleep: " .. label)
  end
  render()
end

-- Connect tab handlers
function onToggleTailscale(value)
  local wantOn = (value == "true")
  if wantOn then
    if tailscaleState == "NeedsLogin" then
      onTailscaleLogin()
      return
    end
    noctalia.runAsync({ "tailscale", "up" }, function(res)
      if res.exitCode ~= 0 then
        noctalia.notify("Tailscale", "Sign in required — opening Tailscale login in terminal.")
        noctalia.runAsync({ "cosmic-term", "-e", "tailscale", "up" })
      else
        noctalia.osd.show("shield-lock", "Tailscale Connected")
      end
      pollConnectState()
      notifyBarRefresh()
    end)
  else
    noctalia.runAsync({ "tailscale", "down" }, function()
      noctalia.osd.show("shield-lock", "Tailscale Disconnected", { inactive = true })
      pollConnectState()
      notifyBarRefresh()
    end)
  end
end

function onTailscaleLogin()
  panel.close()
  noctalia.runAsync({ "cosmic-term", "-e", "sh", "-c", "tailscale up; echo; read -p 'Press Enter to close...' _" })
end

function onToggleAppleAirdrop(value)
  local wantOn = (value == "true")
  appleAirdropBusy = true
  appleAirdropOn = wantOn
  render()
  local script = if wantOn
    then 'bin=$(readlink -f "$(command -v omdrop-discoverable)"); pkexec "$bin" start 600; rc=$?; '
      .. 'if [ "$rc" -eq 0 ] || [ "$rc" -eq 5 ]; then systemctl --user start airdrop-receiver.service; else exit "$rc"; fi'
    else 'bin=$(readlink -f "$(command -v omdrop-discoverable)"); systemctl --user stop airdrop-receiver.service >/dev/null 2>&1 || true; pkexec "$bin" stop'
  noctalia.runAsync({ "sh", "-c", script }, function(res)
    appleAirdropBusy = false
    if res.exitCode == 0 then
      noctalia.osd.show("broadcast", if wantOn then "Apple AirDrop On (10 min)" else "Apple AirDrop Off", {
        inactive = not wantOn,
      })
    elseif res.exitCode ~= 126 then
      local msg = noctalia.string.trim(if (res.stderr or "") ~= "" then res.stderr else (res.stdout or ""))
      if msg == "" then
        msg = "Could not toggle Apple AirDrop radio window."
      end
      noctalia.notifyError("Apple AirDrop", msg)
    end
    pollConnectState()
    notifyBarRefresh()
  end)
end

function onToggleAirplay(value)
  local wantOn = (value == "true")
  airplayOn = wantOn
  render()
  local action = if wantOn then "start" else "stop"
  noctalia.runAsync({ "systemctl", "--user", action, "uxplay-airplay.service" }, function()
    noctalia.osd.show("cast", if wantOn then "AirPlay Receiver On" else "AirPlay Receiver Off", {
      inactive = not wantOn,
    })
    pollConnectState()
    notifyBarRefresh()
  end)
end

function onToggleSyncthing(value)
  local wantOn = (value == "true")
  syncthingOn = wantOn
  render()
  local action = if wantOn then "start" else "stop"
  noctalia.runAsync({ "systemctl", "--user", action, "syncthing.service" }, function()
    noctalia.osd.show("refresh", if wantOn then "Syncthing Started" else "Syncthing Stopped", {
      inactive = not wantOn,
    })
    pollConnectState()
    notifyBarRefresh()
  end)
end

function onOpenSyncthing()
  panel.close()
  noctalia.runAsync({ "xdg-open", "http://127.0.0.1:8384" })
end

function onToggleLanMouse(value)
  local wantOn = (value == "true")
  lanMouseOn = wantOn
  render()
  local action = if wantOn then "start" else "stop"
  noctalia.runAsync({ "systemctl", "--user", action, "lan-mouse.service" }, function()
    noctalia.osd.show("arrows-transfer-up-down", if wantOn then "Universal Control On" else "Universal Control Off", {
      inactive = not wantOn,
    })
    pollConnectState()
    notifyBarRefresh()
  end)
end

function onOpenLanMouse()
  panel.close()
  noctalia.runAsync({ "lan-mouse" })
end

function onLaunchLocalSend()
  panel.close()
  noctalia.runAsync({ localSendBin })
end

function onLaunchValent()
  panel.close()
  noctalia.runAsync({ "valent" })
end

function onLaunchAndroidMirror()
  panel.close()
  noctalia.runAsync({ "android-mirror" })
end

function onLaunchBitwarden()
  panel.close()
  noctalia.runAsync({ "bitwarden" })
end

function onOpenSettings()
  panel.close()
  noctalia.runAsync({ "noctalia", "msg", "settings-open" })
end

function onBootMacOS()
  noctalia.runAsync({ "pkexec", "aurora-bless", "--set-boot-macos", "--next", "--yes" }, function(res)
    if res.exitCode == 0 then
      noctalia.notify("Boot Target Updated", "Next reboot will start macOS once.")
    elseif res.exitCode ~= 126 then
      local msg = noctalia.string.trim(if (res.stderr or "") ~= "" then res.stderr else (res.stdout or ""))
      if msg == "" then
        msg = "Failed to set macOS as next boot target."
      end
      noctalia.notifyError("Boot macOS Failed", msg)
    end
  end)
end
