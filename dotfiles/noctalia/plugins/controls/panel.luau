--!nonstrict
-- System Controls Panel: native Obsidian hub for runtime toggles & Apple Silicon telemetry.

local STATE_DIR = "~/.local/state/aurora-controls"
local AB_FILE = STATE_DIR .. "/auto_brightness"
local TT_FILE = STATE_DIR .. "/true_tone"
local LID_FILE = STATE_DIR .. "/caffeine_lid"
local RESET_FILE = STATE_DIR .. "/reset_offset"

local alsDir: string? = nil
local blDir = "/sys/class/backlight/apple-panel-bl"
local hasAls = false
local hasAuroraBless = false

local autoBrightness = true
local trueTone = true
local caffeineLid = true
local barModeIndex = 0 -- 0 = Smart Auto-Hide, 1 = Always Visible, 2 = Hidden
local dockModeIndex = 0 -- 0 = Smart Auto-Hide, 1 = Always Visible, 2 = Hidden

local luxText = "--"
local ctText = "--"
local blText = "--"
local closeButton = true

local VISIBILITY_MODES = { "Smart Auto-Hide", "Always Visible", "Hidden" }

local function applyCommands(cmds: { { string } }, idx: number)
  if idx > #cmds then
    return
  end
  noctalia.runAsync(cmds[idx], function()
    applyCommands(cmds, idx + 1)
  end)
end

local function detectHardware()
  hasAuroraBless = noctalia.commandExists("aurora-bless")
  local entries = noctalia.listDir("/sys/bus/iio/devices")
  if entries ~= nil then
    for _, name in entries do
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

local function refreshLiveState()
  autoBrightness = readFlag(AB_FILE, true)
  trueTone = readFlag(TT_FILE, true)
  caffeineLid = readFlag(LID_FILE, true)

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

local function render()
  local headerItems: { UiNode } = {
    ui.row({ align = "center", gap = 8, flexGrow = 1 }, {
      ui.glyph({ name = "adjustments-horizontal", size = 18, color = "primary" }),
      ui.label({ text = "System Controls", fontSize = 16, fontWeight = "semibold", color = "on_surface" }),
    }),
  }
  if closeButton then
    table.insert(headerItems, ui.button({ glyph = "x", variant = "ghost", controlSize = "sm", onClick = "onClose" }))
  end

  local sections: { UiNode } = {}

  if hasAls then
    table.insert(sections, ui.row({ gap = 8 }, {
      statChip("Ambient", luxText, "brightness"),
      statChip("Room Light", ctText, "sun"),
      statChip("Display", blText, "device-laptop"),
    }))

    local resetBtn = ui.button({
      text = "Reset",
      variant = "ghost",
      controlSize = "sm",
      tooltip = "Clear manual F1/F2 offset and match room light now",
      onClick = "onResetBrightness",
    })

    table.insert(sections, card("Display & Ambient", {
      toggleRow(
        "brightness-auto",
        "Auto-Brightness",
        "Adaptive curve with F1/F2 offset memory",
        autoBrightness,
        "onToggleAutoBrightness",
        resetBtn
      ),
      ui.separator({ thickness = 1, color = "outline_variant" }),
      toggleRow(
        if trueTone then "sun" else "sun-off",
        "True Tone",
        "Subtle ambient white point (yields to Night Light)",
        trueTone,
        "onToggleTrueTone",
        nil
      ),
    }))
  end

  table.insert(sections, card("Shell & Layout", {
    ui.row({ align = "center", gap = 10 }, {
      ui.glyph({ name = "layout-navbar", size = 18, color = if barModeIndex == 2 then "on_surface_variant" else "primary" }),
      ui.column({ flexGrow = 1, gap = 2 }, {
        ui.label({ text = "Top Bar", fontSize = 13, fontWeight = "medium", color = "on_surface" }),
        ui.label({ text = "Top bar visibility mode", fontSize = 11, color = "on_surface_variant" }),
      }),
      ui.select({
        width = 148,
        controlSize = "sm",
        options = VISIBILITY_MODES,
        selectedIndex = barModeIndex,
        onChange = "onBarModeChange",
      }),
    }),
    ui.separator({ thickness = 1, color = "outline_variant" }),
    ui.row({ align = "center", gap = 10 }, {
      ui.glyph({ name = "layout-bottombar", size = 18, color = if dockModeIndex == 2 then "on_surface_variant" else "primary" }),
      ui.column({ flexGrow = 1, gap = 2 }, {
        ui.label({ text = "Bottom Dock", fontSize = 13, fontWeight = "medium", color = "on_surface" }),
        ui.label({ text = "Bottom dock visibility mode", fontSize = 11, color = "on_surface_variant" }),
      }),
      ui.select({
        width = 148,
        controlSize = "sm",
        options = VISIBILITY_MODES,
        selectedIndex = dockModeIndex,
        onChange = "onDockModeChange",
      }),
    }),
  }))

  table.insert(sections, card("Power & Lid", {
    toggleRow(
      "coffee",
      "Caffeine Lid-Guard",
      "Stay awake on lid close while Caffeine is active",
      caffeineLid,
      "onToggleCaffeineLid",
      nil
    ),
  }))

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

  panel.render(ui.column({ flexGrow = 1, gap = 14 }, {
    ui.row({ align = "center", justify = "space_between", gap = 8 }, headerItems),
    ui.scroll({ flexGrow = 1, gap = 12 }, sections),
    ui.row({ gap = 8 }, footerButtons),
  }))
end

detectHardware()

noctalia.state.watch("true_tone", function(val)
  if type(val) == "boolean" and val ~= trueTone then
    trueTone = val
    render()
  end
end)

function onOpen(_context)
  closeButton = noctalia.getSetting("shell.show_close_buttons") ~= false
  refreshLiveState()
  panel.setWantsSecondTicks(true)
  render()
end

function onClose()
  panel.setWantsSecondTicks(false)
end

function update()
  refreshLiveState()
  render()
end

function onToggleAutoBrightness(value)
  autoBrightness = (value == "true")
  writeFlag(AB_FILE, autoBrightness)
  noctalia.osd.show("brightness-auto", if autoBrightness then "Auto-Brightness On" else "Auto-Brightness Off", {
    inactive = not autoBrightness,
  })
  render()
end

function onResetBrightness()
  noctalia.mkdirAll(STATE_DIR)
  noctalia.writeFile(RESET_FILE, "1\n")
  noctalia.osd.show("brightness-auto", "Brightness Curve Reset")
end

function onToggleTrueTone(value)
  trueTone = (value == "true")
  writeFlag(TT_FILE, trueTone)
  noctalia.state.set("true_tone", trueTone)
  if not trueTone then
    noctalia.runAsync({ "noctalia", "msg", "nightlight-temperature-clear" })
  end
  noctalia.osd.show(if trueTone then "sun" else "sun-off", if trueTone then "True Tone On" else "True Tone Off", {
    inactive = not trueTone,
  })
  render()
end

function onBarModeChange(indexStr, _text)
  local idx = tonumber(indexStr) or 0
  barModeIndex = idx
  if idx == 0 then
    applyCommands({
      { "noctalia", "msg", "config-set", "bar.default.enabled", "true" },
      { "noctalia", "msg", "config-set", "bar.default.auto_hide", "false" },
      { "noctalia", "msg", "config-set", "bar.default.smart_auto_hide", "true" },
    }, 1)
  elseif idx == 1 then
    applyCommands({
      { "noctalia", "msg", "config-set", "bar.default.enabled", "true" },
      { "noctalia", "msg", "config-set", "bar.default.auto_hide", "false" },
      { "noctalia", "msg", "config-set", "bar.default.smart_auto_hide", "false" },
    }, 1)
  else
    applyCommands({
      { "noctalia", "msg", "config-set", "bar.default.enabled", "false" },
    }, 1)
  end
  render()
end

function onDockModeChange(indexStr, _text)
  local idx = tonumber(indexStr) or 0
  dockModeIndex = idx
  if idx == 0 then
    applyCommands({
      { "noctalia", "msg", "config-set", "dock.enabled", "true" },
      { "noctalia", "msg", "config-set", "dock.auto_hide", "false" },
      { "noctalia", "msg", "config-set", "dock.smart_auto_hide", "true" },
    }, 1)
  elseif idx == 1 then
    applyCommands({
      { "noctalia", "msg", "config-set", "dock.enabled", "true" },
      { "noctalia", "msg", "config-set", "dock.auto_hide", "false" },
      { "noctalia", "msg", "config-set", "dock.smart_auto_hide", "false" },
    }, 1)
  else
    applyCommands({
      { "noctalia", "msg", "config-set", "dock.enabled", "false" },
    }, 1)
  end
  render()
end

function onToggleCaffeineLid(value)
  caffeineLid = (value == "true")
  writeFlag(LID_FILE, caffeineLid)
  noctalia.runAsync({ "systemctl", "--user", "kill", "-s", "SIGUSR1", "noctalia-caffeine-lid.service" })
  noctalia.osd.show("coffee", if caffeineLid then "Caffeine Lid-Guard On" else "Caffeine Lid-Guard Off", {
    inactive = not caffeineLid,
  })
  render()
end

function onOpenSettings()
  panel.close()
  noctalia.runAsync({ "noctalia", "msg", "settings-open" })
end

function onBootMacOS()
  noctalia.runAsync({ "pkexec", "aurora-bless", "--set-boot-macos", "--next" }, function(res)
    if res.exitCode == 0 then
      noctalia.notify("Boot Target Updated", "Next reboot will start macOS once.")
    end
  end)
end
