-- VehicleClimb - Climb on top of stopped vehicles
-- Hooks into OnFillWorldObjectContextMenu (same pattern as HorseMod/damnlib)
-- Does NOT override ISVehicleMenu — uses world object context menu instead
-- Safe for multiplayer hosted: client-side only, no server sync needed

VehicleClimb = VehicleClimb or {}

-- How many tiles above ground the roof position is (most cars = 1 tile up)
local ROOF_Z_OFFSET = 1

-- Max distance from player to vehicle to allow climbing
local MAX_CLIMB_DIST = 2.5

-- ─── Helpers ─────────────────────────────────────────────────────────────────

local function getVehicleFromObjects(worldObjects)
    for i = 1, #worldObjects do
        local obj = worldObjects[i]
        if obj and instanceof(obj, "IsoDriveable") then
            return obj
        end
    end
    return nil
end

local function isVehicleStopped(vehicle)
    -- getCurrentSpeedKmHour returns 0 when stopped
    local speed = vehicle:getCurrentSpeedKmHour and vehicle:getCurrentSpeedKmHour() or 0
    return math.abs(speed) < 0.5
end

local function isPlayerNearVehicle(player, vehicle)
    local vx = vehicle:getX()
    local vy = vehicle:getY()
    local px = player:getX()
    local py = player:getY()
    local dist = math.sqrt((px - vx)^2 + (py - vy)^2)
    return dist <= MAX_CLIMB_DIST
end

local function isPlayerOnVehicle(player)
    return player:getModData().VehicleClimb_onVehicle == true
end

-- ─── Climb Action (ISBaseTimedAction) ────────────────────────────────────────

VehicleClimbAction = ISBaseTimedAction:derive("VehicleClimbAction")

function VehicleClimbAction:new(player, vehicle, targetZ)
    local o = ISBaseTimedAction.new(self, player)
    o.vehicle  = vehicle
    o.targetZ  = targetZ
    o.maxTime  = 40  -- ~0.7s at 60fps
    return o
end

function VehicleClimbAction:isValid()
    if not self.vehicle or not self.vehicle:getSquare() then return false end
    if not isVehicleStopped(self.vehicle) then return false end
    return true
end

function VehicleClimbAction:waitToStart()
    -- Face the vehicle before starting
    self.character:faceThisObject(self.vehicle)
    return self.character:shouldBeTurning()
end

function VehicleClimbAction:start()
    -- Use the vault/climb animation variable if available
    local ok = pcall(function()
        self.character:setVariable("isClimbing", true)
    end)
    if not ok then
        -- fallback: use generic action animation
        self:setActionAnim("Climb")
    end
end

function VehicleClimbAction:update()
    -- Keep facing the vehicle during the action
    self.character:faceThisObject(self.vehicle)
end

function VehicleClimbAction:perform()
    -- Place player on top of the vehicle
    local vx = self.vehicle:getX()
    local vy = self.vehicle:getY()
    local vz = self.vehicle:getZ()

    local targetZ = vz + self.targetZ

    -- Find the square on top of the vehicle
    local topSquare = getSquare(math.floor(vx), math.floor(vy), math.floor(targetZ))

    if topSquare then
        self.character:setX(vx)
        self.character:setY(vy)
        self.character:setZ(targetZ)
        self.character:getModData().VehicleClimb_onVehicle = true
        self.character:getModData().VehicleClimb_vehicleId = tostring(self.vehicle:getID and self.vehicle:getID() or "")
    end

    -- Clear climb animation variable
    pcall(function()
        self.character:setVariable("isClimbing", false)
    end)

    ISBaseTimedAction.perform(self)
end

function VehicleClimbAction:stop()
    pcall(function()
        self.character:setVariable("isClimbing", false)
    end)
    ISBaseTimedAction.stop(self)
end

-- ─── Dismount Action ─────────────────────────────────────────────────────────

VehicleClimbDownAction = ISBaseTimedAction:derive("VehicleClimbDownAction")

function VehicleClimbDownAction:new(player, vehicle)
    local o = ISBaseTimedAction.new(self, player)
    o.vehicle = vehicle
    o.maxTime = 30
    return o
end

function VehicleClimbDownAction:isValid()
    return isPlayerOnVehicle(self.character)
end

function VehicleClimbDownAction:start()
    self:setActionAnim("Climb")
end

function VehicleClimbDownAction:perform()
    local vx = self.vehicle and self.vehicle:getX() or self.character:getX()
    local vy = self.vehicle and self.vehicle:getY() or self.character:getY()
    local vz = self.vehicle and self.vehicle:getZ() or (self.character:getZ() - ROOF_Z_OFFSET)

    -- Place player back on ground next to vehicle
    local groundZ = math.floor(vz)
    local groundSquare = getSquare(math.floor(vx) + 1, math.floor(vy), groundZ)
        or getSquare(math.floor(vx) - 1, math.floor(vy), groundZ)
        or getSquare(math.floor(vx), math.floor(vy) + 1, groundZ)
        or getSquare(math.floor(vx), math.floor(vy) - 1, groundZ)

    if groundSquare then
        self.character:setX(groundSquare:getX())
        self.character:setY(groundSquare:getY())
        self.character:setZ(groundSquare:getZ())
    end

    self.character:getModData().VehicleClimb_onVehicle = false
    self.character:getModData().VehicleClimb_vehicleId = nil

    ISBaseTimedAction.perform(self)
end

-- ─── Context Menu ─────────────────────────────────────────────────────────────

local function onClimbRoof(player, vehicle)
    ISTimedActionQueue.add(VehicleClimbAction:new(player, vehicle, ROOF_Z_OFFSET))
end

local function onClimbDown(player, vehicle)
    ISTimedActionQueue.add(VehicleClimbDownAction:new(player, vehicle))
end

local function onFillWorldObjectContextMenu(playerNum, context, worldObjects, test)
    if test then return end

    local player = getSpecificPlayer(playerNum)
    if not player then return end

    -- If player is already on a vehicle, offer to climb down
    if isPlayerOnVehicle(player) then
        local option = context:addOption("Descer do veículo", player, onClimbDown, player, nil)
        option.iconTexture = getTexture("media/ui/vehicles/vehicle_exit.png")
        return
    end

    local vehicle = getVehicleFromObjects(worldObjects)
    if not vehicle then return end

    -- Only allow climbing stopped vehicles
    if not isVehicleStopped(vehicle) then return end

    -- Only allow if player is close enough
    if not isPlayerNearVehicle(player, vehicle) then return end

    -- Don't offer if player is inside the vehicle
    if player:getVehicle() == vehicle then return end

    local option = context:addOption("Subir no teto", player, onClimbRoof, player, vehicle)
    option.iconTexture = getTexture("media/ui/vehicles/vehicle_changeseats.png")
end

-- ─── Safety: auto-dismount if vehicle starts moving ──────────────────────────

local function onPlayerUpdate(eventPlayer)
    local player = getPlayer()
    if not player or eventPlayer ~= player then return end
    if not isPlayerOnVehicle(player) then return end

    local vehicleId = player:getModData().VehicleClimb_vehicleId
    if not vehicleId then
        player:getModData().VehicleClimb_onVehicle = false
        return
    end

    -- Find the vehicle and check if it moved
    local vehicles = getCell() and getCell():getVehicles()
    if not vehicles then return end

    for i = 0, vehicles:size() - 1 do
        local v = vehicles:get(i)
        if v and tostring(v:getID and v:getID() or "") == vehicleId then
            if not isVehicleStopped(v) then
                -- Vehicle started moving — force dismount
                ISTimedActionQueue.clear(player)
                ISTimedActionQueue.add(VehicleClimbDownAction:new(player, v))
            end
            return
        end
    end
end

-- ─── Events ──────────────────────────────────────────────────────────────────

Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
