--!nonstrict
-- dismiss.luau — невидимая полноэкранная ловушка кликов.
--
-- Показывается только пока остров раскрыт. Любой клик мимо острова попадает сюда
-- и превращается в запрос «свернись»; сам остров лежит слоем overlay, поэтому
-- остаётся выше ловушки и кнопки в нём работают как обычно.

local function closeNow()
  noctalia.state.set("island_close", noctalia.nowMs())
end

local function render()
  -- Корень тянется по ширине (column растягивает детей), spacer — по высоте,
  -- так что область клика совпадает с целой поверхностью, а не с нулевым прямоугольником.
  layer.render(ui.column({
    flexGrow = 1,
    onClick = closeNow,
  }, {
    ui.spacer({ flexGrow = 1 }),
  }))
end

render()

function update()
  render()
end
