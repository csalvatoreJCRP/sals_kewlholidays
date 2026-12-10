--[[
    Vehicle keys for sleigh rides.

    A ride is a hidden golf cart under the sleigh (server/sleigh.lua). On a
    server whose key script locks every vehicle the player has no key for,
    the rider sat in it with a dead engine and a "hotwire" prompt (1.6.2 and
    before). So the rider is handed a key to the cart BEFORE they are put in
    it, and it is taken back when the ride ends.

    WHICH KEY SCRIPT. Settings > Sleigh > Vehicle key script
    (Config.Sleigh.Ride.KeySystem):

        auto      the first supported script that is running (the default)
        <name>    one of the names below, to pick it yourself
        custom    your own calls (KeysCustomGive / KeysCustomTake)
        none      never touch keys

    Supported: wasabi_carlock, qs-vehiclekeys, qbx_vehiclekeys,
    qb-vehiclekeys, Renewed-Vehiclekeys, MrNewbVehicleKeys, mk_vehiclekeys,
    ak47_vehiclekeys, ak47_qb_vehiclekeys, tgiann-hotwire, dusa_vehiclekeys,
    t1ger_keys, vehicles_keys (jaksam), fusion-vehicles, okokGarage, cd_garage.
    With none of them running, the event most key scripts listen for
    (`vehiclekeys:client:SetOwner`) is sent anyway.

    CUSTOM. Each of "give" and "take back" is one of:
        client:<event>                  client event on the rider's game (plate, model)
        server:<event>                  server event (player id, plate, model)
        export:<resource>:<name>        server export (player id, plate, model)
        clientexport:<resource>:<name>  client export on the rider's game (plate, model)

    Every call into a key script is pcall'd: one that renamed an export logs
    a line and the ride goes on. The rider's own game also keeps the cart
    from needing a hotwire and its engine running (client/sleigh.lua), so a
    key script we do not know still cannot strand a rider.

    The same calls as sals_kewlmechanic's server/keys.lua; keep them in step.
]]

Keys = {}

local function up(res) return GetResourceState(res) == 'started' end
local function info(msg, ...) print(Config.Debug.Prefix .. ' ' .. msg:format(...)) end

--- Key scripts that only offer client calls: client/sleigh.lua makes them.
local function onClient(action)
    return function(k)
        TriggerClientEvent('sals_kewlholidays:keys', k.src, action, { system = k.system, plate = k.plate, model = k.model, net = k.net })
    end
end

local function ownerEvent(k) TriggerClientEvent('vehiclekeys:client:SetOwner', k.src, k.plate) end
local function removeEvent(k) TriggerClientEvent('qb-vehiclekeys:client:RemoveKeys', k.src, k.plate) end

-- In the order 'auto' tries them: scripts that only do keys first, garages
-- that happen to have a key feature last.
local SYSTEMS = {
    { id = 'wasabi_carlock',
      give = function(k) return exports.wasabi_carlock:GiveKey(k.src, k.plate) end,
      take = function(k) return exports.wasabi_carlock:RemoveKey(k.src, k.plate) end },
    { id = 'qs-vehiclekeys',
      give = function(k) return exports['qs-vehiclekeys']:GiveServerKeys(k.src, k.plate, k.model, true) end,
      take = function(k) return exports['qs-vehiclekeys']:RemoveServerKeys(k.src, k.plate, k.model) end },
    { id = 'qbx_vehiclekeys',
      give = function(k) return exports.qbx_vehiclekeys:GiveKeys(k.src, k.veh) end,
      take = function(k)
          if k.veh and DoesEntityExist(k.veh) then return exports.qbx_vehiclekeys:RemoveKeys(k.src, k.veh) end
      end },
    { id = 'Renewed-Vehiclekeys',  give = onClient('give'), take = onClient('take') },
    { id = 'MrNewbVehicleKeys',    give = onClient('give'), take = onClient('take') },
    { id = 'mk_vehiclekeys',       give = onClient('give'), take = onClient('take') },
    { id = 'ak47_vehiclekeys',     give = onClient('give'), take = onClient('take') },
    { id = 'ak47_qb_vehiclekeys',  give = onClient('give'), take = onClient('take') },
    { id = 'tgiann-hotwire',       give = onClient('give') },
    { id = 'dusa_vehiclekeys',     give = onClient('give'), take = onClient('take') },
    { id = 't1ger_keys',           give = onClient('give'), take = onClient('take') },
    { id = 'vehicles_keys',        give = onClient('give') },
    { id = 'fusion-vehicles',
      give = function(k) return exports['fusion-vehicles']:GiveKeys(k.src, k.plate) end,
      take = function(k) return exports['fusion-vehicles']:RemoveKeys(k.src, k.plate) end },
    { id = 'qb-vehiclekeys',
      -- Older versions have no exports, only the events.
      give = function(k)
          if not pcall(function() exports['qb-vehiclekeys']:GiveKeys(k.src, k.plate) end) then ownerEvent(k) end
      end,
      take = function(k)
          if not pcall(function() exports['qb-vehiclekeys']:RemoveKeys(k.src, k.plate) end) then removeEvent(k) end
      end },
    { id = 'okokGarage',           give = onClient('give') },
    { id = 'cd_garage',            give = onClient('give') },
}
local BY_ID = {}
for _, s in ipairs(SYSTEMS) do BY_ID[s.id] = s end

-- No key script found: the events most of them listen for.
BY_ID.events = { id = 'events', give = ownerEvent, take = removeEvent }

--- A custom call, from the settings.
local function custom(field)
    return function(k)
        local spec = Util.Trim(tostring(Config.Sleigh.Ride[field] or ''))
        if spec == '' then return end
        local kind, rest = spec:match('^(%a+):(.+)$')
        if kind == 'client' then
            TriggerClientEvent(rest, k.src, k.plate, k.model)
        elseif kind == 'server' then
            TriggerEvent(rest, k.src, k.plate, k.model)
        elseif kind == 'export' then
            local res, name = rest:match('^([^:]+):(.+)$')
            if not res then error(('"%s" needs export:<resource>:<name>'):format(spec)) end
            return exports[res][name](exports[res], k.src, k.plate, k.model)
        elseif kind == 'clientexport' then
            TriggerClientEvent('sals_kewlholidays:keys', k.src, 'export', { spec = rest, plate = k.plate, model = k.model })
        else
            error(('"%s" must start with client:, server:, export: or clientexport:'):format(spec))
        end
    end
end
BY_ID.custom = { id = 'custom', give = custom('KeysCustomGive'), take = custom('KeysCustomTake') }

--- The key script in use right now, or nil when keys are turned off.
local function chosen()
    local id = Util.Trim(tostring(Config.Sleigh.Ride.KeySystem or 'auto'))
    if id == 'none' then return nil end
    if id ~= 'auto' and id ~= '' then
        if BY_ID[id] then return BY_ID[id] end
        info('vehicle keys: "%s" is not a key script this resource knows; using auto', id)
    end
    for _, s in ipairs(SYSTEMS) do
        if up(s.id) then return s end
    end
    return BY_ID.events
end

--- Every choice for the key script setting.
function Keys.List()
    local out = { 'auto' }
    for _, s in ipairs(SYSTEMS) do out[#out + 1] = s.id end
    out[#out + 1] = 'custom'
    out[#out + 1] = 'none'
    return out
end

local function call(system, action, k)
    local fn = system[action]
    if not fn then return end
    k.system = system.id
    local ok, err = pcall(fn, k)
    if not ok then info('vehicle keys: %s (%s) failed: %s', system.id, action, tostring(err)) end
end

--- Gives `src` the key to a ride vehicle. Returns a ticket for Keys.Take
--- (nil when keys are off).
function Keys.Give(src, veh, plate)
    local system = chosen()
    if not system or not veh or not DoesEntityExist(veh) then return nil end
    local k = { src = src, veh = veh, net = NetworkGetNetworkIdFromEntity(veh), plate = plate, model = GetEntityModel(veh) }
    call(system, 'give', k)
    return { system = system.id, src = src, veh = veh, net = k.net, plate = plate, model = k.model }
end

--- Takes back a key Keys.Give handed out, with the same script that gave it.
function Keys.Take(ticket)
    if type(ticket) ~= 'table' or not GetPlayerName(ticket.src) then return end
    local system = BY_ID[ticket.system]
    if system then call(system, 'take', { src = ticket.src, veh = ticket.veh, net = ticket.net, plate = ticket.plate, model = ticket.model }) end
end
