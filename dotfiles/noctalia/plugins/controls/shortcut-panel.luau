--!nonstrict
-- Control Center quick tile to open the floating System Controls panel.

local function render()
  shortcut.setLabel("Controls")
  shortcut.setIcon("adjustments-horizontal")
  shortcut.setActive(false)
  shortcut.setEnabled(true)
end

render()

function onClick()
  noctalia.togglePanel("aurora/controls:panel")
end

function onRightClick()
  noctalia.runAsync({ "noctalia", "msg", "settings-open" })
end
