if not app.isUIAvailable then
    return
end

DEBUG = false

-- Shorthands
local pc = app.pixelColor
---@class Color
---@field text Color
---@field background Color
---@field editor_sprite_border Color
local tc = app.theme.color

do -- math / misc helpers
    ---@return number
    ---@param x number
    ---@param y number
    ---@param a number
    function math.lerp(x, y, a)
        return x * (1 - a) + y * a;
    end
    ---@return number
    ---@param val number
    ---@param min number
    ---@param max number
    function math.clamp(val, min, max)
        return math.max(min, math.min(val, max))
    end
    ---@param x Color
    ---@param y Color
    function LerpCol(x, y, a)
        return (not x and y) or (not y and x) or Color {
            r = math.lerp(x.red, y.red, a),
            g = math.lerp(x.green, y.green, a),
            b = math.lerp(x.blue, y.blue, a),
        }
    end
    ---@return Color
    ---@param p pixelColor
    function GetCol(p)
        return Color{ r = pc.rgbaR(p), g = pc.rgbaG(p), b = pc.rgbaB(p), a = pc.rgbaA(p)}
    end
end

do-- Type definitions
    ---@enum InitType
    InitType = {
        STRING = 0,
        INTEGER = 1,
        INTEGERARRAY = 2,
        STRINGARRRAY = 3
    }
    ---@class InitKey
    ---@field key string
    ---@field separators string[]
    ---@field alt string|nil
    ---@field initType InitType
    InitKey = {}
    ---@param t InitKey
    function InitKey:init(t)
        t = t or {}
        setmetatable(t, InitKey)
        InitKey.__index = InitKey
        return t
    end
    ---@return string
    ---@param v string
    function InitKey:attribute(v)
        return self.key .. self.separators[1] .. v .. self.separators[2]
    end
    ---@return string
    function InitKey:useAlt()
        return self.key .. self.alt
    end
    ---@return boolean, string
    ---@param s string
    function InitKey:find(s)
        local t, f = s:find(self.key)
        if f then
            if self.alt then
                local sa = s:sub(f + 1)
                local _, fa = sa:find(("%" .. self.separators[1]) or ",")
                local _, fb = sa:find(self.alt)
                if fa and fb and  fb < fa then -- compare if 0 if less in position than [ for example
                    return false, s
                end
            end
            local sL = self.separators[1]:len()
            s = s:sub(f + 1 + sL)
            t, f = s:find(sL == 1 and self.separators[2] or ",")
            if f then
                s = s:sub(1, f - 1)
                return true, s
            end
        end
        return false, s
    end
    ---@return any
    ---@param s string
    function InitKey:tryGetValue(s)
        local f, r = self:find(s)
        if f then
            if self.initType == InitType.STRING then
                return r
            elseif self.initType == InitType.INTEGER then
                local n = math.ceil(tonumber(r) or 1)
                return type(n) == "number" and n or nil
            elseif self.initType == InitType.INTEGERARRAY then
                local m = {}
                for p in r:gmatch("%d+") do
                    table.insert(m, math.ceil(tonumber(p) or 1))
                end
                return (type(m) == "table" and #m > 0) and m or nil
            elseif self.initType == InitType.STRINGARRRAY then
                local m = {}
                local st, e = r:find("[%a%s]+")
                while st do
                    local n = r:sub(st, e)
                    if n:len() > 0 and n:find("%a") then
                        table.insert(m, n)
                    end
                    r = r:sub(e + 1)
                    st, e = r:find("[%a%s]+")
                end
                return (type(m) == "table" and #m > 0) and m or nil
            end
        end
        return nil
    end
end

do -- Aseprite per-sprite data
---@class SpriteData
---@field sprite Sprite
---@field size Size
---@field buffer integer
---@field repeatL integer[]
---@field layers integer
---@field random integer
---@field effectColors boolean
---@field previewRandom integer
---@field specs integer[]
---@field specs2 integer[] | nil
---@field tags table<boolean>
---@field initLine string
---@field lastPixels any[]
SpriteData = {}
SpriteDict = {}
    ---@param sprite Sprite
    ---@return SpriteData | nil
    function SpriteData:init(sprite)
        if sprite then
            if DEBUG then
                SpriteDict[sprite.filename] = {
                    sprite = sprite,
                    size = Size(1, 1),
                    buffer = 1,
                    repeatL = { 2,3,2,3,2,3,2 },
                    layers = 7,
                    random = 1,
                    effectColors = false,
                    previewRandom = 1,
                    specs = {},
                    specs2 = nil,
                    tags = {},
                    initLine = "",
                    lastPixels = {}
                }
            else
                SpriteDict[sprite.filename] = {
                    sprite = sprite,
                    size = Size(1, 1),
                    buffer = 0,
                    repeatL = { 1 },
                    layers = 1,
                    random = 1,
                    effectColors = false,
                    previewRandom = 1,
                    specs = {},
                    specs2 = nil,
                    tags = {},
                    initLine = "",
                    lastPixels = {}
                }
            end
            setmetatable(SpriteDict[sprite.filename], SpriteData)
            SpriteData.__index = SpriteData
            return SpriteDict[sprite.filename]
        end
        return nil
    end
    ---@param sprite Sprite
    ---@return SpriteData | nil
    function SpriteData.GetOrCreate(sprite)
        return sprite and SpriteDict[sprite.filename] or SpriteData:init(sprite)
    end
    ---@return Size
    ---@param scaled boolean
    function SpriteData:getImageSize(scaled)
        if self then
            local size = Size((self.size.w * Tile.Size) + ((self.buffer * 2) * Tile.Size), (self.size.h * Tile.Size) + ((self.buffer * 2) * Tile.Size))
            if scaled then
                size.w = size.w * UI.PreviewScale
                size.h = size.h * UI.PreviewScale
            end
            return size
        end
        return Size()
    end
    ---@return integer, integer[]
    function SpriteData:getSubLayers()
        local totalSubLayers, subTable = 0, {}
        if self then
            for l = 1, self.layers, 1 do
                totalSubLayers = math.min(totalSubLayers + (self.repeatL[l] or 1), 30)
                subTable[l] = totalSubLayers
            end
        end
        return totalSubLayers, subTable
    end

    local cyan, magenta = Color{ r = 0, g = 255, b = 255, a = 255 }.rgbaPixel, Color{ r = 255, g = 0, b = 255, a = 255 }.rgbaPixel
    -- Creates the image that the preview relies on
    function SpriteData:createCopyImage()
        local start = os.clock()
        local spr = self and self.sprite
        if spr then
            -- get sublayers first
            local totalSubLayers, subTable = self:getSubLayers()
            local uSize = self:getImageSize(false)
            local width, height = spr.width, spr.height
            self.effectColors = false
            -- flatten all layers first
            ---@type Image
            local flat = Image(width, height)
            for _, image in ipairs(spr.layers) do
                local cel = image:cel(1)
                if cel then
                    flat:drawImage(cel.image:clone())
                end
            end
            -- create preview image of the small (16 * w) x (16 * h) section
            UI.PreviewImage = Image(Tile.PreviewSize * self.size.w, Tile.PreviewSize * self.size.h)
            UI.PreviewImage.context:drawImage(flat, Rectangle(0, 1 + (uSize.h * (UI.Data.layers)), UI.PreviewImage.width, UI.PreviewImage.height), UI.PreviewImage.bounds)

            -- determine what pixels need to be edited
            local effB, effA = false, false
            local modified = {}
            local last = {}
            local dataLast = UI.Data.lastPixels
            for it in flat:pixels() do
                local p = it()
                local t = { pCol = p, x = it.x, y = it.y }
                last[#last+1] = t

                -- determine is effect colors are still present
                if not effA and p == magenta then
                    effA = true
                end
                if not effB and p == cyan then
                    effB = true
                end
                if not dataLast[#last] or dataLast[#last].pCol ~= p then
                    modified[#modified+1] = t
                end
            end
            UI.Data.lastPixels = last
            self.effectColors = effA or effB
            self.tags["effectColorB"] = effB
            self.tags["effectColorA"] = effA
            
            -- draw image or pixels
            local copyWidth, copyHeight = uSize.w * self.random, uSize.h * totalSubLayers
            local redraw = not UI.CopyImage
                or (UI.CopyImage.width ~= copyWidth
                or UI.CopyImage.height ~= copyHeight)
            if redraw then
                UI.CopyImage = Image(copyWidth, copyHeight)
            end
            local y
            local effOffset = uSize.w * self.random
            local bounds = Rectangle(0, 1, uSize.w * self.random, uSize.h * self.layers)
            for _, v in ipairs(redraw and last or modified) do
                -- recalculate effect color pixels if their mask is edited
                if self.effectColors and v.x > effOffset then
                    v.x = v.x - effOffset
                    v.pCol = flat:getPixel(v.x, v.y)
                end

                local pos = Rectangle(v.x, v.y, 1, 1)
                if bounds:contains(pos) then
                    local col = GetCol(v.pCol)
                    local layer = math.ceil(v.y / uSize.h)

                    -- determine pixel logic
                    local r, g, b = col.red, col.green, col.blue
                    if r > 0 and g > 0 and b > 0 then -- white
                        y = -1
                        col.alpha = 0
                    elseif self.effectColors and
                        ((b > 0 and g > 0 and r == 0)
                        or (r > 0 and b > 0 and g == 0)) then -- effect colors
                        y = -1
                        col.alpha = 255 - pc.rgbaR(flat:getPixel(v.x + effOffset, v.y))
                    elseif r == 0 and b > 0 then
                        y = 2
                    elseif g > 0 and b == 0 then
                        y = 3
                    elseif r > 0 and b == 0 then
                        y = 4
                    end

                    local normalizedY = v.y - 1 - (layer * uSize.h)
                    for i = 1, self.repeatL[layer] or 1, 1 do
                        local subLayer = (subTable[layer - 1] or 0) + i
                        local offsetY = subLayer * uSize.h
                        UI.CopyImage:drawPixel(v.x, normalizedY + offsetY, y == -1 and col or UI.GetPaletteCol(layer, y))
                    end
                end
            end

            if DEBUG then
                Dlgs.Debug:redraw()
                print(string.format("%.2f\n", os.clock() - start)) -- Debug
            end
        end
    end

    function SpriteData:updateInitLine()
        if self and self.sprite then
            -- create init line
            local tags = {}
            for tag, v in pairs(self.tags) do
                if v then
                    tags[#tags+1] = "\"" .. tag .. "\""
                end
            end
            local t = {
                InitKeys.Name:attribute(Dlgs.Set.dlg and Dlgs.Set.dlg.data.tileName or app.fs.fileTitle(self.sprite.filename)),
                InitKeys.Size:attribute(tostring(self.size.w) .. "," .. tostring(self.size.h)),
                InitKeys.Specs:attribute(table.concat(self.specs, ",")),
                self.specs2 and InitKeys.Specs2:attribute(table.concat(self.specs2, ",")) or InitKeys.Specs2:useAlt(),
                InitKeys.Type:attribute("voxelStruct"),
                InitKeys.RepeatLayers:attribute(table.concat(self.repeatL, ",")),
                InitKeys.BufferTiles:attribute(tostring(self.buffer)),
                InitKeys.Variations:attribute(tostring(self.random)),
                "#ptPos:0",
                InitKeys.Tags:attribute(table.concat(tags, ", "))
            }
            self.initLine = "[" .. table.concat(t, ", ") .. "]"
        end
    end
    ---@param ev MouseEvent
    function SpriteData:updateSpecs(ev, tileScale, editingLayer, geo)
        if self then
            local x = math.clamp(math.ceil((ev.x - 30) / tileScale), 1, self.size.w)
            local y = math.clamp(math.ceil(ev.y / tileScale), 1, self.size.h)
            local index = x + ((y - 1) * self.size.w)
            if #self.specs >= index then
                ((self.specs2 ~= nil and editingLayer == 2) and self.specs2 or self.specs)[index] = geo
                self:updateInitLine()
            end
        end
    end
end

do -- constants
    -- constant init values
    InitKeys = {
        Name = InitKey:init{ key = "#nm:", separators = {"\"", "\""}, initType = InitType.STRING };
        Size = InitKey:init{ key = "#sz:point", separators = {"(", ")"}, initType = InitType.INTEGERARRAY },
        Specs = InitKey:init{ key = "#specs:", separators = {"[", "]"}, initType = InitType.INTEGERARRAY },
        Specs2 = InitKey:init{ key = "#specs2:", separators = {"[", "]"}, alt = "0", initType = InitType.INTEGERARRAY },
        Type = InitKey:init{ key = "#tp:", separators = {"\"", "\""}, initType = InitType.STRING},
        RepeatLayers = InitKey:init{ key = "#repeatL:", separators = {"[", "]"}, initType = InitType.INTEGERARRAY },
        BufferTiles = InitKey:init{ key = "#bfTiles:", separators = {"", ""}, initType = InitType.INTEGER },
        Variations = InitKey:init{ key = "#rnd:", separators = {"", ""}, initType = InitType.INTEGER },
        Tags = InitKey:init{ key = "#tags:", separators = {"[", "]"}, initType = InitType.STRINGARRRAY },
    }

    -- Constant tile variables
    Tile = {
        Size = 20,
        PreviewSize = 16,
        -- Tile tags
        Tags = {
            "notTrashProp",
            "notProp",
            "nonSolid",
            "drawLast",
            "Big Sign",
            "Small Asian Sign",
            "small asian sign on wall",
            "Big Western Sign",
            "Big Western Sign Tilted",
            "Larger Sign",
            "Big Wheel",
            "fanBlade",
            "harvester",
            "randomCords",
            -- comms exclusive
            "Big Sign B",
            "Big Western Sign B",
            "Big Western Sign Tilted B",
            "Small Asian Sign B",
            "small asian sign on wall B",
            "Small Asian Sign Station",
            "Small Asian Sign On Wall Station",
            "Small Asian Sign Station B",
            "Small Asian Sign On Wall Station B",
            "Larger Sign B",
            "Station Larger Sign",
            "Station Larger Sign B",
            "Station Lamp",
            "LumiaireH",
            "notMegaTrashProp",
            "notTile"
        }
    }

    -- Cosntant geo variables
    Geo = {

    }

    -- Constant UI variables
    UI = {
        Margin = 20,
        DialogSize = 120,
        DragOffsetX = 0,
        DragOffsetY = 0,
        LastX = 0,
        LastY = 0,
        MaxDragOffset = 20,
        PreviewScale = 2 / 1.5,
        StartLayer = 1,
        IgnoreChanges = false,
        ---@type SpriteData
        Data = nil,
        Palette = {
            ---@type Color[][]
            Colors = {},
            ---@type Image|nil
            Image = nil,
            UpdatePaletteColors = function()
                local image = UI.Palette.Image
                for x = 0, 30, 1 do
                    local lerp = (x / 30) * 0.5
                    UI.Palette.Colors[x] = {}
                    UI.Palette.Colors[x][2] = image and GetCol(image:getPixel(x, 2)) or LerpCol(UI.Highlight, UI.Background, lerp)
                    UI.Palette.Colors[x][3] = image and GetCol(image:getPixel(x, 3)) or LerpCol(UI.Unshaded, UI.Background, lerp)
                    UI.Palette.Colors[x][4] = image and GetCol(image:getPixel(x, 4)) or LerpCol(UI.Shaded, UI.Background, lerp)
                end
                UI.Palette.Colors[1][0] = image and GetCol(image:getPixel(1, 0)) or UI.Background
                if UI.Data then
                    UI.Data:createCopyImage()
                    Dlgs.Prv:repaint()
                end
            end
        },
        ---@return Color
        ---@param x integer
        ---@param y integer
        GetPaletteCol = function(x, y)
            return UI.Palette.Colors[math.clamp(x, 0, 30)][y]
        end,
        ---@type Image
        CopyImage = nil,
        ---@type Image
        PreviewImage = nil,
        -- default preview colors
        Highlight = Color { r = 200, g = 200, b = 200 },
        Unshaded = Color { r = 128, g = 128, b = 128 },
        Shaded = Color { r = 50, g = 50, b = 50 },
        Background = Color { r = 255, g = 255, b = 255 },
        LastMouseX = 0,
        LastMouseY = 0,
        SelectingColor = false,
        Moving = false,
    }
end
UI.Palette.UpdatePaletteColors()

-- init editor values
GeoTypes = {
    Empty = -1,
    Air = 0,
    Solid = 1,
    NESlope = 2,
    NWSlope = 3,
    SESlope = 4,
    SWSlope = 5,
    Platform = 6,
    Glass = 9
}
GeoKeys = {
    "Empty",
    "Air",
    "Solid",
    "NESlope",
    "NWSlope",
    "SESlope",
    "SWSlope",
    "Platform",
    "Glass"
}
Geos = #GeoKeys
---@type integer | nil
local hoveredGeo = nil
local selectedGeo = GeoTypes.Empty

local bgCol = tc.background
---@return Color
---@param sel boolean | nil
local function bdCol(sel)
    return not sel and tc.editor_sprite_border or tc.text
end
local geoCol = tc.text

---@param self GraphicsContext
---@param rect Rectangle
---@param type integer
---@param col Color
---@param isSelected boolean | nil
---@param opacity number | nil
function DrawGeoSquare(self, rect, type, col, isSelected, opacity)
    if self then
        local x, y, w, h = rect.x + 1, rect.y + 1, rect.w - 2, rect.h - 2
        local smallRect = Rectangle(x, y, w, h)
        self:save()
        self.color = bgCol
        if opacity then
            self.opacity = opacity * 255
        end
        self:fillRect(rect)
        self.opacity = 255

        self.color = col
        if type == GeoTypes.Empty then
            self:beginPath()
            self:moveTo(x, y)
            self:lineTo(x + w, y + h)
            self:moveTo(x + w, y)
            self:lineTo(x, y + h)
            self:stroke()
        elseif type == GeoTypes.Air then
            self:strokeRect(smallRect)
        elseif type == GeoTypes.Solid then
            self:fillRect(smallRect)
        elseif type == GeoTypes.NESlope then
            self:beginPath()
            self:moveTo(x, y)
            self:lineTo(x + w, y + h)
            self:lineTo(x, y + h)
            self:fill()
        elseif type == GeoTypes.NWSlope then
            self:beginPath()
            self:moveTo(x + w, y)
            self:lineTo(x + w, y + h)
            self:lineTo(x, y + h)
            self:fill()
        elseif type == GeoTypes.SESlope then
            self:beginPath()
            self:moveTo(x, y)
            self:lineTo(x + w, y)
            self:lineTo(x, y + h)
            self:fill()
        elseif type == GeoTypes.SWSlope then
            self:beginPath()
            self:moveTo(x, y)
            self:lineTo(x + w, y + h)
            self:lineTo(x + w, y)
            self:fill()
        elseif type == GeoTypes.Platform then
            self:beginPath()
            local wid = (h / 8)
            self:moveTo(x, y + (h / 2) - wid)
            self:lineTo(x + w, y + (h / 2) - wid)
            self:lineTo(x + w, y + (h / 2) + wid)
            self:lineTo(x, y + (h / 2) + wid)
            self:fill()
            self:beginPath()
            self:moveTo(x, y + (h / 2) + wid * 2)
            self:lineTo(x, y + (h / 2) + wid)
            self:moveTo(x + w - 1, y + (h / 2) + wid * 2)
            self:lineTo(x + w - 1, y + (h / 2) + wid)
            self:stroke()
        elseif type == GeoTypes.Glass then
            self:strokeRect(smallRect)
            self:beginPath()
            self:moveTo(x + (w / 1.5), y)
            self:lineTo(x, y + (h / 1.5))
            self:moveTo(x, y + h)
            self:lineTo(x + w, y)
            self:stroke()
        end
        self.color = bdCol(isSelected)
        self:strokeRect(rect)
        self:restore()
    end
end

do -- Dialog variables
    ---@class DialogData
    ---@field dlg Dialog|nil
    ---@field lastTab string|nil
    ---@field bounds Rectangle|nil
    ---@field draw fun(self:DialogData)
    ---@field noDrawOnNil boolean|nil
    DialogData = {}
        ---@param t DialogData
        function DialogData:init(t)
            t = t or {}
            setmetatable(t, DialogData)
            DialogData.__index = DialogData
            return t
        end
        function DialogData:endTabs()
            if self and self.dlg then
                self.dlg:endtabs{ id = "tabs", selected = self.lastTab }
            end
        end
        ---@param nillify boolean
        function DialogData:close(nillify)
            if self and self.dlg then
                local b = self.dlg.bounds
                self.w = b.w
                self.h = b.h
                self.x = b.x
                self.y = b.y
                self.lastTab = self.dlg.data.tabs
                self.dlg:close()
                self.dlg = nillify and nil or self.dlg
            end
        end
        ---@param draw boolean|nil prevents duplicate Dialogs
        function DialogData:redraw(draw)
            self:close(false)
            if not self.noDrawOnNil or self.dlg or draw then
                self:draw()
            end
        end
        function DialogData:repaint()
            if self.dlg then
                self.dlg:repaint()
            end
        end
        function DialogData:onClose()
            self.dlg = nil
        end

    Dlgs = {
        ---@type DialogData
        Set = DialogData:init{
            w = UI.DialogSize * 1.5,
            h = UI.DialogSize * 2,
            x = app.window.width - UI.Margin - (UI.DialogSize * 1.5),
            y = UI.Margin,
            ---@param self DialogData
            draw = function(self)
                -- Show grid
                local prefs = app.preferences.document(app.sprite)
                prefs.grid.bounds = Rectangle {
                    x = 0,
                    y = 1,
                    width = Tile.Size,
                    height = Tile.Size
                }
                if app.sprite and app.sprite.colorMode ~= ColorMode.RGB then
                    app.transaction("Change Sprite Settings", function ()
                        app.sprite.gridBounds = prefs.grid.bounds
                        app.command.ChangePixelFormat{ ui=false, format="rgb" }
                        if UI.Data then
                            UI.Data.sprite = app.sprite
                        end
                    end)
                end

                -- if attachedImage then
                --     layers = math.floor((attachedImage.height - 1) / height)
                -- end
                self.dlg = Dialog {
                        title = "RW Tile Previewer",
                        autofit = Align.TOP,
                        resizeable = false
                    }
                do -- Tile settings
                self.dlg:canvas {
                        width = Tile.PreviewSize * math.ceil((UI.Data and UI.Data.size.w or 1) * UI.PreviewScale),
                        height = Tile.PreviewSize * math.ceil((UI.Data and UI.Data.size.h or 1) * UI.PreviewScale),
                        hexpand = true,
                        vexpand = false,
                        autoscaling = false,
                        onpaint = function (ev)
                            ---@type GraphicsContext
                            local gc = ev.context
                            if UI.PreviewImage then
                                local size = Size(Tile.PreviewSize * (UI.Data and UI.Data.size.w or 1), Tile.PreviewSize * (UI.Data and UI.Data.size.h or 1))
                                gc:drawImage(UI.PreviewImage, Rectangle(0, 0, size.w, size.h), Rectangle((gc.width / 2) - size.w, 0, gc.height, gc.height))
                            end
                        end
                    }
                    :tab { id = "settings", text = "Tile Settings" }
                    :newrow()
                    :label { text = "VoxelStruct Setting"}
                    :newrow { }
                    :entry {
                        id = "tileName",
                        label = "Name",
                        text = app.sprite and app.fs.fileTitle(app.sprite.filename) or "",
                        onchange = function ()
                            if UI.Data then
                                UI.Data.sprite.filename = self.dlg.data.tileName
                                UI.Data:updateInitLine()
                            end
                        end
                    }
                    :number {
                        id = "sizeX",
                        label = "Size",
                        text = tostring(UI.Data and UI.Data.size.w or 1),
                        decimal = 0,
                        onchange = function ()
                            if UI.Data then
                                UI.Data.size.w = self.dlg.data.sizeX
                                UI.Data:createCopyImage()
                                self:redraw()
                                if Dlgs.Init.dlg then
                                    Dlgs.Init:redraw(true)
                                end
                            end
                        end
                    }
                    :number {
                        id = "sizeY",
                        text = tostring(UI.Data and UI.Data.size.h or 1),
                        decimal = 0,
                        onchange = function ()
                            if UI.Data then
                                UI.Data.size.h = self.dlg.data.sizeY
                                UI.Data:createCopyImage()
                                self:redraw()
                                if Dlgs.Init.dlg then
                                    Dlgs.Init:redraw(true)
                                end
                            end
                        end
                    }
                    :number {
                        id = "layers",
                        label = "Layers",
                        text = tostring(UI.Data and UI.Data.layers or 1),
                        decimal = 0,
                        onchange = function ()
                            if UI.Data then
                                UI.Data.layers = self.dlg.data.layers
                                local newRepeatL = {}
                                for i = 1, UI.Data.layers, 1 do
                                    newRepeatL[i] = UI.Data.repeatL[i] or 1
                                end
                                UI.Data.repeatL = newRepeatL
                                UI.Data:createCopyImage()
                                self:redraw()
                                Dlgs.Lyrs:redraw()
                                UI.Data:updateInitLine()
                            end
                        end
                    }
                    :button {
                        text = "Repeat Layers",
                        onclick = function ()
                            Dlgs.Lyrs:redraw(true)
                        end
                    }
                    :number {
                        id = "buffer",
                        label = "Buffer",
                        text = tostring(UI.Data and UI.Data.buffer or 0),
                        decimal = 0,
                        onchange = function ()
                            if UI.Data then
                                UI.Data.buffer = self.dlg.data.buffer
                                UI.Data:createCopyImage()
                                self:redraw()
                            end
                        end
                    }
                    :number {
                        id = "random",
                        label = "Variations",
                        text = tostring(UI.Data and UI.Data.random or 1),
                        decimal = 0,
                        onchange = function ()
                            if UI.Data then
                                UI.Data.random = self.dlg.data.random
                                UI.Data.previewRandom = math.clamp(UI.Data.previewRandom, 1, UI.Data.random)
                                self:redraw()
                            end
                        end
                    }

                -- Checks for image dimensions
                local l = UI.Data and UI.Data.layers or 1
                local size = UI.Data and UI.Data.size or Size(1, 1)
                local effCol = (UI.Data and UI.Data.effectColors) and 2 or 1
                local rnd = UI.Data and UI.Data.random or 1
                local buffer = UI.Data and UI.Data.buffer or 0
                local pixelSize = Size{
                    w = ((size.w + (buffer * 2)) * Tile.Size) * effCol * rnd,
                    h = ((size.h + (buffer * 2)) * Tile.Size * l) + (size.h * Tile.PreviewSize) + 1
                }
                self.dlg:label {
                    label = "Dimensions",
                    text = tostring(pixelSize.w)
                    .." x "
                    ..tostring(pixelSize.h)
                }
                if UI.Data and UI.Data.sprite then
                    local sprite = UI.Data.sprite
                    self.dlg:button {
                        text = "Correct Size",
                        enabled = sprite.width ~= pixelSize.w or sprite.height ~= pixelSize.h,
                        onclick = function ()
                            local bCol = app.bgColor
                            app.bgColor = Color{ r = 255, g = 255, b = 255 }
                            app.command.CanvasSize{
                                ui = false,
                                right = pixelSize.w - sprite.width,
                                bottom = pixelSize.h - sprite.height
                            }
                            app.bgColor = bCol
                        end
                    }
                end
                self.dlg:newrow()
                    :button {
                        text = "Init Editor",
                        onclick = function ()
                            Dlgs.Init:redraw(true)
                        end
                    }
                    :newrow {}
                end
            self.dlg:tab { id = "tools", text = "Tools" }
                :button {
                    text = "Open Panel",
                    onclick = function ()
                        Dlgs.Tools:redraw(true)
                    end
                }
                do -- Optional things
                self.dlg:tab { id = "options", text = "Options" }
                :check {
                    label = "Show Grid",
                    onclick = function ()
                        app.command.ShowGrid()
                    end,
                    selected = prefs.show.grid
                }
                :slider {
                    id = "previewScale",
                    label = "Preview Scale",
                    value = UI.PreviewScale * 1.5,
                    min = 1,
                    max = 6,
                    onchange = function ()
                        UI.PreviewScale = math.max((self.dlg.data.previewScale) / 1.5, 1)
                        Dlgs.Set:redraw()
                    end
                }
                :button {
                    text = "Reset View Angle",
                    onclick = function ()
                        UI.DragOffsetX = 0
                        UI.DragOffsetY = 0
                        Dlgs.Prv:repaint()
                    end
                }
                :separator {
                    label = "Preview Colors"
                }
                :color {
                    id = "colHighlight",
                    label = "Highlight",
                    color = UI.Highlight,
                    onchange = function ()
                        UI.Highlight = self.dlg.data.colHighlight
                        UI.Palette.UpdatePaletteColors()
                    end
                }
                :color {
                    id = "colMidground",
                    label = "Unshaded",
                    color = UI.Unshaded,
                    onchange = function ()
                        UI.Unshaded = self.dlg.data.colMidground
                        UI.Palette.UpdatePaletteColors()
                    end
                }
                :color {
                    id = "colShadow",
                    label = "Shaded",
                    color = UI.Shaded,
                    onchange = function ()
                        UI.Shaded = self.dlg.data.colShadow
                        UI.Palette.UpdatePaletteColors()
                    end
                }
                if not UI.PaletteImage then
                    self.dlg:file {
                        id = "palFile",
                        label = "Palette Image",
                        open = true,
                        onchange = function ()
                            UI.Palette.Image = Image{ fromFile = self.dlg.data.palFile }
                            UI.Palette.UpdatePaletteColors()
                        end
                    }
                else
                    self.dlg:button {
                        text = "Remove Palette",
                        onclick = function ()
                            UI.Palette.Image = nil
                            UI.Palette.UpdatePaletteColors()
                        end
                    }
                end
            self.dlg:slider {
                    id = "startLayer",
                    label = "Offset Layer View",
                    value = StartLayer,
                    min = 1,
                    max = 29,
                    onchange = function ()
                        StartLayer = self.dlg.data.startLayer
                        UI.Data:createCopyImage()
                        Dlgs.Prv:repaint()
                    end
                }
                self:endTabs()
                self.dlg:show {
                    wait = false,
                    bounds = Rectangle(self.x, self.y, self.w, self.h),
                    autoscrollbars = true,
                }
                end
                Dlgs.Prv:redraw()
            end
        },
        
        ---@type DialogData
        Prv = DialogData:init{
            ---@param self DialogData
            draw = function(self)
            local size = UI.Data:getImageSize(true)

            local diaSize = size
            diaSize.w = size.w + (((UI.Margin * 2) + (2 / UI.PreviewScale))  * UI.PreviewScale)
            diaSize.h = size.h + (((UI.Margin * 2) + (18 / UI.PreviewScale)) * UI.PreviewScale)

            self.dlg = Dialog {
                    title = "Tile Preview",
                    resizeable = false
                }
                :canvas {
                    id = "preview",
                    onpaint = function (ev)
                        local data = UI.Data
                        if data then
                            ---@type GraphicsContext
                            local gc = ev.context
                            local size = data:getImageSize(true)
                            local pos = Point{
                                x = ((UI.Margin * 2) * UI.PreviewScale) / 3,
                                y = ((UI.Margin * 2) * UI.PreviewScale) / 2.5,
                            }
                            local background = UI.GetPaletteCol(1, 0)
                        
                            -- Set background
                            gc:beginPath()
                            gc:rect(Rectangle(pos.x - 2, pos.y, size.w, size.h))
                            gc.color = background
                            gc:fill()
                            gc.color = tc.editor_sprite_border
                            gc:stroke()
                        
                            -- Then shenanijans
                            if data.sprite then
                                local uSize = data:getImageSize(false)
                                if UI.CopyImage then
                                    -- draw image
                                    gc.color = background
                                    local totalSubLayers = data:getSubLayers()
                                    local subLayer = totalSubLayers
                                    for l = data.layers, 1, -1 do
                                        local rep = data.repeatL[l] or 1 -- Layer repeats
                                        for re = rep, 1, -1 do
                                            if subLayer + UI.StartLayer > 30 then
                                                subLayer = subLayer - 1
                                                goto continue
                                            end
                                            local lerp = subLayer / totalSubLayers
                                            local sourceRect = Rectangle(uSize.w * (data.previewRandom - 1), uSize.h * (subLayer - 1), uSize.w, uSize.h)
                                            gc:drawImage(UI.CopyImage, sourceRect, Rectangle(math.lerp(pos.x - UI.DragOffsetX, pos.x + UI.DragOffsetX, lerp) - UI.PreviewScale, math.lerp(pos.y - UI.DragOffsetY, pos.y + UI.DragOffsetY, lerp), size.w, size.h))
                                            subLayer = subLayer - 1
                                            ::continue::
                                        end
                                    end
                                end
                            end
                        end
                    end,
                    width = size.w,
                    height = size.h,
                    autoscaling = false,
                    vexpand=false,
                    hexpand=false,
                    ---@param ev MouseEvent
                    onmousedown = function (ev)
                        UI.LastMouseX, UI.LastMouseY = ev.x, ev.y
                        UI.LastX, UI.LastY = UI.DragOffsetX, UI.DragOffsetY
                        UI.Moving = true
                    end,
                    ---@param ev MouseEvent
                    onmousemove = function (ev)
                        if UI.LastMouseX and UI.LastMouseY and UI.Moving then
                            UI.DragOffsetX = math.clamp(UI.LastX + ((UI.LastMouseX - ev.x) / 2), UI.MaxDragOffset * -1, UI.MaxDragOffset)
                            UI.DragOffsetY = math.clamp(UI.LastY + (UI.LastMouseY - ev.y) / 2, UI.MaxDragOffset * -1, UI.MaxDragOffset)
                            self:repaint()
                        end
                    end,
                    onmouseup = function (ev)
                        UI.Moving = false
                    end,
                    onkeydown = function (ev)
                        if DEBUG and ev.code == "KeyP" then
                            UI.IgnoreChanges = true
                            app.command.NewFile{
                                ui = false,
                                width = UI.CopyImage.width,
                                height = UI.CopyImage.height,
                            }
                            app.image:drawImage(UI.CopyImage)
                        end
                    end
                }
                if UI.Data and UI.Data.random > 1 then
                    self.dlg:newrow {}
                            :slider {
                                id = "randomSlider",
                                min = 1,
                                max = UI.Data.random,
                                value = UI.Data.previewRandom,
                                onchange = function ()
                                    UI.Data.previewRandom = self.dlg.data.randomSlider
                                    self:repaint()
                                    if DEBUG then
                                        Dlgs.Debug:repaint()
                                    end
                                end
                            }
                end
                self.dlg:show {
                    wait = false,
                    bounds = Rectangle(Dlgs.Set.x - diaSize.w, Dlgs.Set.y, diaSize.w, diaSize.h + (( UI.Data and UI.Data.random > 1) and 40 or 0))
                }
                :repaint()
            end
        },

        Tools = DialogData:init{
            noDrawOnNil = true,
            draw = function (self)
                self.dlg = Dialog { title = "Tools" }
                do -- colors
                    self.dlg:tab { id = "colors", text = "Colors" }
                    :label { text = "VoxelStruct Colors" }
                        :newrow()
                        :label { text = "Highlight" }
                        :label { text = "Unshaded" }
                        :label { text = "Shadow" }
                        :newrow()
                        :shades {
                            mode = "pick",
                            colors = {
                                Color { r = 0, g = 0, b = 255 },
                                Color { r = 0, g = 255, b = 0 },
                                Color { r = 255, g = 0, b = 0 },
                            },
                            onclick = function (ev)
                                app.fgColor = ev.color
                            end
                        }
                        :separator()
                        :label { text = "Effect Colors A / B" }
                        :newrow()
                        :shades {
                            colors = {
                                Color { r = 255, g = 0, b = 255 },
                                Color { r = 0, g = 255, b = 255 }
                            },
                            onclick = function (ev)
                                app.fgColor = ev.color
                            end
                        }
                        :newrow()
                        :label { text = "Effect Color Alpha" }
                        :newrow()
                        :canvas {
                            id = "effColAlpha",
                            width = UI.DialogSize,
                            height = 23,
                            onpaint = function (ev)
                                -- draw selector box
                                ---@type GraphicsContext
                                local gc = ev.context
                                for i = 1, gc.width, 1 do
                                    local c = math.clamp(i * (255 / gc.width), 0, 255)
                                    gc.color = Color { r = c, g = c, b = c }
                                    gc:fillRect(Rectangle(i, 10, 1, 13))
                                end
                                gc.color = tc.text
                                gc:fillText("100%", 0, 0)
                                local m = "50%"
                                gc:fillText(m, (gc.width / 2) - (gc:measureText(m).w / 2), 0)
                                local t = "0%"
                                gc:fillText(t, gc.width - gc:measureText(t).w, 0)
                                gc.color = tc.editor_sprite_border
                                gc:strokeRect(Rectangle(0, 10, 255, 13))
                                gc:strokeRect(Rectangle(gc.width / 2, 10, 1, 13))
                            end,
                            onmousedown = function (ev)
                                UI.SelectingColor = true
                                local c = math.clamp((ev.x / (self.w - UI.Margin)) * 255, 0, 255)
                                app.fgColor = Color { r = c, g = c, b = c }
                            end,
                            onmousemove = function (ev)
                                if UI.SelectingColor then
                                    local c = math.clamp((ev.x / (self.w - UI.Margin)) * 255, 0, 255);
                                    app.fgColor = Color { r = c, g = c, b = c }
                                end
                            end,
                            onmouseup = function ()
                                UI.SelectingColor = false
                            end,
                            resizeable = true
                        }
                        self.dlg:modify { id = "effColAlpha", mousecursor = MouseCursor.POINTER }
                        :newrow()
                end
                do -- selections
                    self.dlg:tab { id = "selection", text = "Selection"}
                        :label{ text = "Selection Tools" }
                        :newrow()
                    local selection = UI.Data.sprite and not UI.Data.sprite.selection.isEmpty
                    ---@param label string
                    ---@param fun fun(dir: string, sel:Selection)
                    local createSelectionButtons = function (label, fun)
                        self.dlg:label { text = label }
                        :button {
                            text = "Left",
                            enabled = selection,
                            onclick = function ()
                                local sel = UI.Data.sprite and UI.Data.sprite.selection
                                if sel and not sel.isEmpty then
                                    fun("left", sel)
                                end
                            end
                        }
                        :button {
                            text = "Up",
                            enabled = selection,
                            onclick = function ()
                                local sel = UI.Data.sprite and UI.Data.sprite.selection
                                if sel and not sel.isEmpty then
                                    fun("up", sel)
                                end
                            end
                        }
                        :button {
                            text = "Down",
                            enabled = selection,
                            onclick = function ()
                                local sel = UI.Data.sprite and UI.Data.sprite.selection
                                if sel and not sel.isEmpty then
                                    fun("down", sel)
                                end
                            end
                        }
                        :button {
                            text = "Right",
                            enabled = selection,
                            onclick = function ()
                                local sel = UI.Data.sprite and UI.Data.sprite.selection
                                if sel and not sel.isEmpty then
                                    fun("right", sel)
                                end
                            end
                        }
                        :newrow()
                    end
                    createSelectionButtons("Move", function (dir, sel)
                        app.transaction("Move Selection", function ()
                            local bCol = app.bgColor
                            app.bgColor = Color{ r = 255, g = 255, b = 255 }
                            app.command.MoveMask{
                                target = "content",
                                direction = dir,
                                units = "pixel",
                                quantity = ((UI.Data.buffer * 2) + ((dir == "up" or dir == "down") and UI.Data.size.h or UI.Data.size.w)) * Tile.Size
                            }
                            app.bgColor = bCol
                        end)
                    end)
                    createSelectionButtons("Copy", function (dir, sel)
                        app.transaction("Copy Selection", function ()
                            app.command.Copy()
                            local quanity = ((UI.Data.buffer * 2) + ((dir == "up" or dir == "down") and UI.Data.size.h or UI.Data.size.w)) * Tile.Size
                            if dir == "left" or dir == "up" then
                                quanity = quanity * -1
                            end
                            local x = (dir == "left" or dir == "right") and sel.bounds.x + quanity or sel.bounds.x
                            local y = (dir == "up" or dir == "down") and sel.bounds.y + quanity or sel.bounds.y
                            app.command.Paste{ x = x, y = y }
                            app.command.DeselectMask()
                        end)
                    end)
                end
                do -- layers
                    self.dlg:tab {
                        text = "Layer"
                        }
                        :label { text = "Layer tools" }
                        :newrow()
    
    
                    ---@param text string
                    ---@param transaction string
                    ---@param fun fun(sel: Selection)
                    local function createLayerButtons(text, transaction, fun)
                        if UI.Data and app.sprite then
                            local size = UI.Data:getImageSize(false)
                            self.dlg:button {
                                text = text,
                                onclick = function ()
                                    app.transaction(transaction, function ()
                                        for x = 0, (UI.Data.random * (UI.Data.effectColors and 2 or 1)) - 1, 1 do
                                            for y = 0, UI.Data.layers - 1, 1 do
                                                app.sprite.selection = Selection(Rectangle(size.w * x, 1 + (size.h * y), size.w, size.h))
                                                fun(app.sprite.selection)
                                            end
                                        end
                                        app.command.DeselectMask()
                                    end)
                                end
                            }
                        end
                    end
                    self.dlg:label{ text = "Flip" }
                        :newrow()
                    createLayerButtons("Vertical", "Flip Layers Vertically", function (sel)
                        app.command.Flip{ target = "mask", orientation = "vertical" }
                        app.command.DeselectMask()
                    end)
                    createLayerButtons("Horizontal", "Flip Layers Horizontally", function (sel)
                        app.command.Flip{ target = "mask", orientation = "horizontal" }
                        app.command.DeselectMask()
                    end)
                    self.dlg:newrow()
                        :label{ text = "Rotate" }
                        :newrow()
                    createLayerButtons("90° C", "Rotate Layers 90° C", function (sel)
                        app.command.Rotate{ ui = false, target = "mask", angle = "90" }
                        app.command.DeselectMask()
                    end)
                    createLayerButtons("90° CC", "Rotate Layers 90° CC", function (sel)
                        app.command.Rotate{ ui = false, target = "mask", angle = "-90" }
                        app.command.DeselectMask()
                    end)
                end
                self.dlg:newrow()
                self:endTabs()
                self.dlg:show {
                    wait = false,
                    bounds = Rectangle(self.x, self.y, self.w, self.h)
                }
            end
        },
        
        ---@type DialogData
        Lyrs = DialogData:init{
            noDrawOnNil = true,
            x = app.window.width / 2,
            y = app.window.height / 2,
            ---@param self DialogData
            draw = function (self)
                self.dlg = Dialog {
                    title = "Repeat Layers Settings",
                    resizeable = false,
                    onclose = function ()
                        self.dlg = nil
                    end
                }
                :canvas {
                    width = 150,
                    height = 20,
                    autoscaling = true,
                    onpaint = function (ev)
                        ---@type GraphicsContext
                        local gc = ev.context
                        local w, h = gc.width - 1, gc.height - 1
                        gc.color = Color { r = 100, g = 100, b = 255 }
                        gc:rect(Rectangle(0, 0, w, h))
                        gc:fill()
                        gc.color = tc.editor_sprite_border
                        gc:stroke()
                        
                        -- layers
                        gc.color = Color { r = 100, g = 255, b = 100 }
                        gc:fillRect(Rectangle(50, 1, 50, 18))
                        gc.color = Color { r = 255, g = 100, b = 100 }
                        gc:fillRect(Rectangle(100, 1, 49, 18))
            
                        -- repeat layers
                        if UI.Data then
                            local x = 0
                            for i = 1, UI.Data.layers, 1 do
                                local wL = UI.Data.repeatL[i] * 5
                                local rect = Rectangle(x, 0, wL + 1, 20)
                                local s = tostring(i)
                                gc.color = tc.background
                                gc.opacity = 128
                                gc:fillRect(rect)
                                gc.opacity = 255
                                gc.color = tc.editor_sprite_border
                                gc:strokeRect(rect)
                                gc:fillText(s, math.lerp(x, x + wL + 1, 0.5) - (gc:measureText(s).w / 2), 7)
                                x = x + wL
                            end
                        end
                    end
                }
                if UI.Data then
                    for i = 1, UI.Data.layers, 1 do
                    local iString = tostring(i)
                        self.dlg:number {
                            id = iString,
                            label = "Layer " .. iString,
                            text = tostring(UI.Data.repeatL[i]),
                            decimals = 0,
                            onchange = function ()
                                UI.Data.repeatL[i] = tonumber(Dlgs.Lyrs.dlg.data[iString])
                                UI.Data:createCopyImage()
                                Dlgs.Prv:repaint()
                                Dlgs.Lyrs:repaint()
                                UI.Data:updateInitLine()
                            end
                        }
                    end
                end
                self.dlg:show {
                    wait = false,
                    bounds = Rectangle(self.x, self.y, UI.DialogSize, 0)
                }
            end
        },
        
        ---@type DialogData
        Init = DialogData:init{
            noDrawOnNil = true,
            x = (app.window.width / 2) - (UI.DialogSize * .85),
            y = (app.window.height / 2) - (UI.DialogSize * .85),
            ---@param self DialogData
            draw = function (self)
            if UI.Data then
                local tileScale = Tile.Size
                local smallTileScale = tileScale / 1.5
                local newSpecs, newSpecs2 = {}, {}
                for l = 1, UI.Data.size.w * UI.Data.size.h, 1 do
                    newSpecs[l] = UI.Data.specs[l] or -1
                    if UI.Data.specs2 then
                        newSpecs2[l] = UI.Data.specs2[l] or -1
                    end
                end
                UI.Data.specs = newSpecs
                if UI.Data.specs2 then
                    UI.Data.specs2 = newSpecs2
                end

                local editingLayer = 1

                self.dlg = Dialog{
                    title = "Init Editor",
                    resizeable = false,
                    vexpand = false,
                    onclose = function ()
                        self.dlg = nil
                    end
                }
                :button {
                    text = "Import Init Line",
                    onclick = function ()
                        local import = Dialog {
                            wait = true,
                            title = "Init",
                            parent = Dlgs.Init.dlg
                        }
                        :entry{ id = "init" }
                        import:button {
                            text = "Import",
                            onclick = function ()
                                local s = import.data.init
                                if s and UI.Data then
                                    -- name
                                    local test = InitKeys.Name:tryGetValue(s)
                                    if test then
                                        UI.Data.sprite.filename = test
                                    end
                                    -- size
                                    test = InitKeys.Size:tryGetValue(s)
                                    if test and #test == 2 then
                                        UI.Data.size = Size(test[1], test[2])
                                    end
                                    -- specs
                                    test = InitKeys.Specs:tryGetValue(s)
                                    if test then
                                        UI.Data.specs = test
                                    end
                                    -- specs2
                                    test = InitKeys.Specs2:tryGetValue(s)
                                    if test then
                                        UI.Data.specs2 = test
                                    else
                                        UI.Data.specs2 = nil
                                    end
                                    -- repeatL
                                    test = InitKeys.RepeatLayers:tryGetValue(s)
                                    if test then
                                        UI.Data.layers = #test
                                        UI.Data.repeatL = test
                                    end
                                    -- bfTiles
                                    test = InitKeys.BufferTiles:tryGetValue(s)
                                    if test then
                                        UI.Data.buffer = test
                                    end
                                    -- rnd
                                    test = InitKeys.Variations:tryGetValue(s)
                                    if test then
                                        UI.Data.random = test
                                        UI.Data.previewRandom = 1
                                    end
                                    -- tags
                                    test = InitKeys.Tags:tryGetValue(s)
                                    if test then
                                        UI.Data.tags = {}
                                        for _, v in ipairs(test) do
                                            for _, t in ipairs(Tile.Tags) do
                                                if t == v then
                                                    UI.Data.tags[t] = true
                                                    break
                                                end
                                            end
                                        end
                                    end
                                    UI.Data.initLine = s
                                    
                                    import:close()
                                    UI.Data:createCopyImage()
                                    Dlgs.Set:redraw()
                                    Dlgs.Init:redraw()
                                    Dlgs.Lyrs:redraw()
                                end
                            end
                        }
                        :show{}
                    end
                }
                :button {
                    text = "Copy Init Line",
                    onclick = function ()
                        if UI.Data then
                            app.clipboard.text = UI.Data.initLine
                            app.alert("Copied text!")
                        end
                    end
                }
                :newrow()
                :tab {
                    text = "Specs Editor"
                }
                :check {
                    text = "Use Layer 2",
                    selected = (UI.Data and UI.Data.specs2 ~= nil or false),
                    onclick = function ()
                        if UI.Data then
                            UI.Data.specs2 = UI.Data.specs2 == nil and {} or nil
                            if UI.Data.specs2 then
                                for i = 1, #UI.Data.specs do
                                    UI.Data.specs2[i] = -1
                                end
                            end
                            Dlgs.Init:redraw()
                        end
                    end
                }
                :button {
                    text = "Switch Layer",
                    enabled = UI.Data and UI.Data.specs2 ~= nil,
                    onclick = function ()
                        editingLayer = editingLayer == 1 and 2 or 1
                        Dlgs.Init:repaint()
                    end
                }
                local w, h = (UI.Data.size.w * tileScale) + 1, (UI.Data.size.h * tileScale) + 1
                self.dlg:canvas {
                    id = "specsCanvas",
                    width = w + 30,
                    height = h,
                    vexpand = false,
                    hexpand = false,
                    autoscaling = false,
                    onpaint = function (ev)
                        ---@type GraphicsContext
                        local gc = ev.context

                        -- Draw tiles
                        if UI.Data then
                            local t = "Lyr " .. tostring(editingLayer)
                            gc.color = tc.text
                            gc:fillText(t, 0, 0)
                            -- Draw base grid
                            for x = 1, UI.Data.size.w, 1 do
                                for y = 1, UI.Data.size.h, 1 do
                                    local area = Rectangle(30 + (tileScale * (x - 1)), tileScale * (y - 1), tileScale + 1, tileScale + 1)
                                    local index = x + ((y - 1) * UI.Data.size.w)
                                    local specs2 = UI.Data.specs2 ~= nil and editingLayer == 2
                                    DrawGeoSquare(gc, area, (not specs2 and UI.Data.specs2 or UI.Data.specs)[index], geoCol)
                                    DrawGeoSquare(gc, area, (specs2 and UI.Data.specs2 or UI.Data.specs)[index], geoCol, false, 0.7)
                                end
                            end
                        end
                    end,
                    onmousemove = function (ev)
                        hoveredGeo = nil
                        Dlgs.Init:repaint()

                        if ev.button ~= 0 then
                            UI.Data:updateSpecs(ev, tileScale, editingLayer, selectedGeo)
                        end
                    end,
                    onmousedown = function (ev)
                        UI.Data:updateSpecs(ev, tileScale, editingLayer, selectedGeo)
                    end
                }
                self.dlg:modify{ id = "specsCanvas", mousecursor = MouseCursor.POINTER }
                :canvas {
                    id = "specsSelector",
                    width = smallTileScale + 50,
                    height = smallTileScale * Geos,
                    hexpand = false,
                    vexpand=false,
                    autoscaling = false,
                    onpaint = function (ev)
                        ---@type GraphicsContext
                        local gc = ev.context
                        
                        gc.color = bdCol(false)
                        gc:fillRect(Rectangle(0, 0, gc.width, gc.height))

                        for i, g in ipairs(GeoKeys) do
                            local isSelected = hoveredGeo and GeoTypes[g] == hoveredGeo or GeoTypes[g] == selectedGeo
                            local rect = Rectangle(0, smallTileScale * (i - 1), smallTileScale, smallTileScale)
                            DrawGeoSquare(gc, rect, GeoTypes[g], geoCol, isSelected)
                            
                            -- draw info off to right
                            if isSelected then
                                gc.color = bdCol(isSelected)
                                gc:fillRect(Rectangle(smallTileScale, (i - 1) * smallTileScale, 50, smallTileScale))
                            end
                            gc.color = bdCol(not isSelected)
                            gc:fillText(g, smallTileScale + 1, (smallTileScale * (i - 1)) + (gc:measureText(g).h / 2))
                        end
                    end,
                    onmousemove = function (ev)
                        hoveredGeo = math.clamp(math.ceil((ev.y - smallTileScale) / smallTileScale), 0, Geos) + 1
                        if hoveredGeo > 0 and hoveredGeo <= Geos then
                            hoveredGeo = GeoTypes[GeoKeys[hoveredGeo]]
                        else
                            hoveredGeo = nil
                        end
                        Dlgs.Init:repaint()
                    end,
                    onmousedown = function (ev)
                        if hoveredGeo then
                            selectedGeo = hoveredGeo
                            Dlgs.Init:repaint()
                        end
                    end
                }
                self.dlg:modify{ id = "specsSelector", mousecursor = MouseCursor.POINTER }
                :newrow()
                :tab {
                    text = "Tags"
                }
                :button {
                    text = "Open Reference Page",
                    onclick = function ()
                        app.command.Launch{ path = "https://rainworldmodding.miraheze.org/wiki/Creating_Custom_Tiles_and_Props#Possible_tile_tags" }
                    end
                }
                for i, t in ipairs(Tile.Tags) do
                    self.dlg:check {
                        text = t,
                        selected = UI.Data.tags[t],
                        onclick = function ()
                            if UI.Data then
                                UI.Data.tags[t] = not UI.Data.tags[t]
                                UI.Data:updateInitLine()
                            end
                        end
                    }
                    self.dlg:newrow()
                end
                self:endTabs()
                self.dlg:show {
                    wait = false,
                    bounds = Rectangle(self.x, self.y, UI.DialogSize * 1.7, UI.DialogSize * 1.7),
                    autoscrollbars = true,
                }
                UI.Data:updateInitLine()
            end
        end
        }
}

    if DEBUG then
        Dlgs.Debug = DialogData:init{
            draw = function (self)
                if UI.Data then
                    local size = UI.Data:getImageSize(false)
                    self.dlg = Dialog {
                        title = "DEBUG",
                        focus = true,
                        resizeable = false
                    }
                        :canvas {
                            width = size.w * UI.Data.random,
                            height = size.h * UI.Data:getSubLayers(),
                            onpaint = function (ev)
                                ---@type GraphicsContext
                                local gc = ev.context
                                if UI.CopyImage then
                                    gc.color = tc.background
                                    gc:fillRect(Rectangle(0, 0, gc.width, gc.height))
                                    gc:drawImage(UI.CopyImage, 0, 0)
                                end
                            end
                        }
                    self.dlg:show {
                        wait = false,
                        bounds = Rectangle(0, 0, self.dlg.bounds.w, self.dlg.bounds.h)
                    }
                    self.dlg:repaint()
                end
            end
        }
    end

end

function Change()
    UI.Data:createCopyImage()
    Dlgs.Set:redraw(true)
    Dlgs.Tools:redraw()
end
function SpriteChange(ev)
    if not ev.fromUndo then
        Change()
    end
end
function AppChange(ev)
    if ev.name == "Undo" then
        Change()
    end
end

-- repaints the active preview when the active sprite changes
function AttachSprite()
    if (UI.Data and UI.Data.sprite and UI.Data.sprite == app.sprite)
    or (Dlgs.Set.dlg and Dlgs.Set.dlg.data.palFile and app.sprite and app.sprite.filename == Dlgs.Set.dlg.data.palFile)
    or UI.IgnoreChanges then
        UI.IgnoreChanges = false
        return
    end
    if UI.Data and UI.Data.sprite then
        UI.Data.sprite.events:off(SpriteChange)
    end
    UI.Data = SpriteData.GetOrCreate(app.sprite)
    if UI.Data and UI.Data.sprite then
        UI.Data.sprite.events:on("change", SpriteChange)
        Change()
    end
end

function KillScript(ev)
    if ev.name == "RunScript" then
        for _, v in pairs(Dlgs) do
            v:close(true)
        end
        app.events:off(KillScript)
        app.events:off(AttachSprite)
        app.events:off(AppChange)
        if UI.Data and UI.Data.sprite then
            UI.Data.sprite.events:off(SpriteChange)
        end
    end
end
app.events:on('sitechange', AttachSprite)
app.events:on('beforecommand', KillScript)
app.events:on('aftercommand', AppChange)
AttachSprite()