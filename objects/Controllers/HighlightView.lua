local SID = require("objects.Controllers.LanguageController").lines

local HighlightView = _G.class("HighlightView")
function HighlightView:initialize()
    if self.lastStructure and self.lastStructure.hover and self.lastStructure.exitHover then
        pcall(self.lastStructure.exitHover, self.lastStructure)
    end
    self.lastStructure = nil
    self.lastScale = nil
    self.leftCornerX = nil
    self.points = {}
end

function HighlightView:clear()
    self:initialize()
end

function HighlightView:handleViewScroll()
    if self.points and next(self.points) then
        local newpoints = {}
        for i, v in ipairs(self.points) do
            if (i % 2 == 0) then
                newpoints[i] = v - _G.state.viewYview * _G.state.scaleX
            else
                newpoints[i] = v - _G.state.viewXview * _G.state.scaleX
            end
        end
        return newpoints
    end
end

function HighlightView:update()
    local buildingTooltip = require("states.ui.building_tooltip")
    local MX, MY = love.mouse.getPosition()
    local OX, OY = _G.getTerrainTileOnMouse(MX, MY)
    local Structure = require("objects.Structure")
    local structure = _G.objectFromSubclassAtGlobal(OX, OY, Structure)
    self.leftCornerX = nil
    if not structure or string.find(structure.class.name, "Rock") then
        buildingTooltip:HideTooltip()
        if self.lastStructure ~= nil then
            if self.lastStructure.hover and self.lastStructure.exitHover then
                self.lastStructure:exitHover()
            end
        end
        self.lastStructure = nil
        self.points = nil
        return
    end
    structure = structure.parent or structure
    if self.lastStructure and self.lastStructure.exitHover and self.lastStructure ~= structure and
        not _G.DestructionController.active then
        self.lastStructure:exitHover()
        buildingTooltip:HideTooltip()
    end
    if not structure.onClick and not _G.DestructionController.active then
        buildingTooltip:HideTooltip()
        return
    end
    if not structure or not structure.class then return end
    if not structure.class.WIDTH then
        self.lastStructure = nil
        self.points = nil
        buildingTooltip:HideTooltip()
        return
    end
    local LCX = structure.gx
    local LCY = structure.gy + structure.class.LENGTH - 1
    local CCX = structure.gx + structure.class.WIDTH - 1
    local CCY = structure.gy + structure.class.LENGTH - 1
    local OCX, OCY = CCX, CCY
    local RCX = structure.gx + structure.class.WIDTH - 1
    local RCY = structure.gy
    if self.lastStructure == structure and self.lastScale == _G.state.scaleX then return end
    if not structure.hover and structure.enterHover and not _G.DestructionController.active then
        structure:enterHover()
    end
    local buildingStringIndex = structure.class.NAMEINDEX
    if not buildingStringIndex then
        buildingStringIndex = (structure.class.name:gsub("^%u", string.lower))
    end
    local buildingName = SID.buildings[buildingStringIndex] and SID.buildings[buildingStringIndex].name or structure.class.name
    buildingTooltip:ShowTooltip(buildingName, structure.class.HOVERTEXT)
    self.lastScale = _G.state.scaleX
    self.lastStructure = structure
    self.points = {}
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(structure.gx, structure.gy)
    local elevationOffsetY = (_G.state.map.heightmap[cx][cy][x][y] or 0) * 2
    if structure.class.name == "SaxonHall" then
        CCX = CCX - 5
        CCY = CCY + 1
        self.points[#self.points + 1] = _G.IsoToScreenX(CCX, CCY) - ((_G.IsoToScreenX(CCX, CCY))) *
            (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenY(CCX, CCY) - ((_G.IsoToScreenY(CCX, CCY))) *
            (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - elevationOffsetY * _G.state.scaleX
        CCX = CCX + 3
        self.points[#self.points + 1] = _G.IsoToScreenX(CCX, CCY) - ((_G.IsoToScreenX(CCX, CCY))) *
            (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenY(CCX, CCY) - ((_G.IsoToScreenY(CCX, CCY))) *
            (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - elevationOffsetY * _G.state.scaleX
        CCY = CCY - 1
        self.points[#self.points + 1] = _G.IsoToScreenX(CCX, CCY) - ((_G.IsoToScreenX(CCX, CCY))) *
            (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenY(CCX, CCY) - ((_G.IsoToScreenY(CCX, CCY))) *
            (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - elevationOffsetY * _G.state.scaleX
        CCX = OCX
        CCY = OCY
        self.points[#self.points + 1] = _G.IsoToScreenX(CCX, CCY) - ((_G.IsoToScreenX(CCX, CCY))) *
            (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenY(CCX, CCY) - ((_G.IsoToScreenY(CCX, CCY))) *
            (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - elevationOffsetY * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenX(RCX, RCY) - ((_G.IsoToScreenX(RCX, RCY))) *
            (1 - _G.state.scaleX) + _G.tileWidth * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenY(RCX, RCY) - ((_G.IsoToScreenY(RCX, RCY))) *
            (1 - _G.state.scaleX) + (_G.tileHeight / 2) * _G.state.scaleX - elevationOffsetY * _G.state.scaleX
    else
        self.points[#self.points + 1] = _G.IsoToScreenX(LCX, LCY) - ((_G.IsoToScreenX(LCX, LCY))) *
            (1 - _G.state.scaleX)
        self.points[#self.points + 1] = _G.IsoToScreenY(LCX, LCY) - ((_G.IsoToScreenY(LCX, LCY))) *
            (1 - _G.state.scaleX) + (_G.tileHeight / 2) * _G.state.scaleX - elevationOffsetY * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenX(CCX, CCY) - ((_G.IsoToScreenX(CCX, CCY))) *
            (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenY(CCX, CCY) - ((_G.IsoToScreenY(CCX, CCY))) *
            (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - elevationOffsetY * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenX(RCX, RCY) - ((_G.IsoToScreenX(RCX, RCY))) *
            (1 - _G.state.scaleX) + _G.tileWidth * _G.state.scaleX
        self.points[#self.points + 1] = _G.IsoToScreenY(RCX, RCY) - ((_G.IsoToScreenY(RCX, RCY))) *
            (1 - _G.state.scaleX) + (_G.tileHeight / 2) * _G.state.scaleX - elevationOffsetY * _G.state.scaleX
    end
end

function HighlightView:draw()
    if self.points and next(self.points) and self.lastScale == _G.state.scaleX then
        local points = self:handleViewScroll()
        if _G.DestructionController.active then
            love.graphics.setLineWidth(3)
            love.graphics.setColor(0.9, 0, 0, 1)
        else
            love.graphics.setLineWidth(1)
            love.graphics.setColor(0.9, 0.9, 0.9, 1)
        end
        love.graphics.setLineStyle("smooth")
        love.graphics.line(points)
        if _G.DestructionController.active then
            love.graphics.setLineWidth(3)
            love.graphics.setColor(0.4, 0, 0, 0.75)
        else
            love.graphics.setLineWidth(1)
            love.graphics.setColor(0.4, 0.4, 0.4, 0.75)
        end
        love.graphics.setLineStyle("smooth")
        love.graphics.line(points[#points - 1], points[#points], points[#points - 3], points[#points - 2])
        love.graphics.setColor(1, 1, 1, 1)
    end
end

return HighlightView:new()
