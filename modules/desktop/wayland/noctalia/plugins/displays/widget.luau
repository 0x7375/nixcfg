--!nonstrict
barWidget.setGlyph(noctalia.getConfig("glyph"))
barWidget.setTooltip("Displays")

function onClick()
  noctalia.togglePanel("me/displays:panel")
end

function onRightClick()
  noctalia.togglePanel("me/displays:arrange")
end
