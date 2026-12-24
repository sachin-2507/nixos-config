--!nonstrict
-- Control Center quick-toggle tile for Apple Silicon True Tone.
-- Left-click toggles True Tone; right-click opens the full System Controls panel.

local STATE_DIR = "~/.local/state/aurora-controls"
local TT_FILE = STATE_DIR .. "/true_tone"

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

local enabled = readFlag(TT_FILE, true)

local function render()
  shortcut.setLabel(if enabled then "True Tone" else "True Tone Off")
  shortcut.setIcon("sun", "sun-off")
  shortcut.setActive(enabled)
  shortcut.setEnabled(true)
end

noctalia.state.set("true_tone", enabled)
noctalia.state.watch("true_tone", function(val)
  if type(val) == "boolean" and val ~= enabled then
    enabled = val
    render()
  end
end)

render()

function onClick()
  enabled = not enabled
  noctalia.mkdirAll(STATE_DIR)
  noctalia.writeFile(TT_FILE, if enabled then "1\n" else "0\n")
  noctalia.state.set("true_tone", enabled)
  if not enabled then
    noctalia.runAsync({ "noctalia", "msg", "nightlight-temperature-clear" })
  end
  noctalia.osd.show(if enabled then "sun" else "sun-off", if enabled then "True Tone On" else "True Tone Off", {
    inactive = not enabled,
  })
  render()
end

function onRightClick()
  noctalia.togglePanel("aurora/controls:panel")
end
