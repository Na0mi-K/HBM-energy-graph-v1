
local component = require("component")
local computer = require("computer")
local event = require("event")

-- Find HBM energy storage
local address = nil

for addr in component.list("ntm_energy_storage") do
    address = addr
    break
end

if not address then
    error("No HBM Battery Socket / FEnSU found!")
end

local storage = component.proxy(address)

-- Screen
local gpu = component.gpu
local w, h = gpu.getResolution()

-- Configuration
local INTERVAL = 1
local GRAPH_SECONDS = 60
local RATE_WINDOW = 5

-- History
local history = {}
local energyHistory = {}

local function round(n)
    return math.floor(n + 0.5)
end

local function formatEnergy(n)
    local units = {"HE", "kHE", "MHE", "GHE", "THE", "PHE"}

    local i = 1
    while math.abs(n) >= 1000 and i < #units do
        n = n / 1000
        i = i + 1
    end

    return string.format("%.2f %s", n, units[i])
end

local function getEnergy()
    local info = storage.getEnergyInfo()

    -- Both devices store current energy at index 1.
    -- Battery Socket: index 2 = capacity, index 3 = delta.
    -- FEnSU: index 2 = delta.
    local energy = info[1]

    return energy
end

local function drawGraph()
    local graphTop = 7
    local graphBottom = h - 2
    local graphHeight = graphBottom - graphTop

    local graphWidth = math.min(GRAPH_SECONDS, w - 4)

    -- Clear graph area
    gpu.setBackground(0x000000)
    gpu.setForeground(0xFFFFFF)

    for y = graphTop, graphBottom do
        gpu.fill(2, y, w - 2, 1, " ")
    end

    if #history < 2 then
        gpu.set(2, graphTop, "Collecting samples...")
        return
    end

    -- Find graph scale, including zero
    local minRate = 0
    local maxRate = 0

    for _, value in ipairs(history) do
        minRate = math.min(minRate, value)
        maxRate = math.max(maxRate, value)
    end

    if maxRate == minRate then
        maxRate = minRate + 1
    end

    local function getY(value)
        return graphBottom - round(
            (value - minRate) / (maxRate - minRate)
            * graphHeight
        )
    end

    -- Zero line
    local zeroY = getY(0)
    if zeroY >= graphTop and zeroY <= graphBottom then
        gpu.setForeground(0x555555)
        for x = 2, graphWidth + 1 do
            gpu.set(x, zeroY, "-")
        end
    end

    -- Draw graph
    gpu.setForeground(0x00FF55)

    local start = math.max(1, #history - graphWidth + 1)

    for i = start, #history do
        local x = i - start + 2
        local y = getY(history[i])

        if x <= w - 2 then
            gpu.set(x, y, "*")
        end
    end

    gpu.setForeground(0xFFFFFF)
    gpu.set(2, graphTop, "Production (HE/s)")
    gpu.set(2, graphBottom + 1, "Old")
    gpu.set(w - 5, graphBottom + 1, "Now")
end

local function draw()
    gpu.setBackground(0x000000)
    gpu.setForeground(0xFFFFFF)
    gpu.fill(1, 1, w, h, " ")

    gpu.set(2, 1, "HBM ENERGY MONITOR")
    gpu.set(2, 2, "Device: " .. string.sub(address, 1, 8))

    local energy = getEnergy()

    gpu.set(2, 4, "Stored energy: " .. formatEnergy(energy))

    local rate = 0

    if #energyHistory >= RATE_WINDOW + 1 then
        local old = energyHistory[
            #energyHistory - RATE_WINDOW
        ]

        rate = (energy - old) / RATE_WINDOW
    end

    gpu.set(2, 5, "Current rate: " .. formatEnergy(rate) .. "/s")

    -- Energy gained/lost in last 60 seconds
    local delta60 = 0

    if #energyHistory > GRAPH_SECONDS then
        delta60 = energy - energyHistory[
            #energyHistory - GRAPH_SECONDS
        ]
    end

    gpu.set(2, 6, "Last 60s: " .. formatEnergy(delta60))

    -- Compare current 5-second rate with the rate
    -- measured 60 seconds earlier.
    local oldRate = nil

    if #energyHistory >= GRAPH_SECONDS + RATE_WINDOW + 1 then
        local currentIndex = #energyHistory

        local oldNow = energyHistory[
            currentIndex - GRAPH_SECONDS
        ]

        local oldBefore = energyHistory[
            currentIndex - GRAPH_SECONDS - RATE_WINDOW
        ]

        oldRate = (oldNow - oldBefore) / RATE_WINDOW
    end

    if oldRate and math.abs(oldRate) > 0.000001 then
        local change = ((rate - oldRate) / math.abs(oldRate)) * 100

        gpu.set(2, 3,
            string.format("Rate evolution: %+.2f%%", change))
    else
        gpu.set(2, 3, "Rate evolution: collecting baseline...")
    end

    drawGraph()
end

while true do
    local energy = getEnergy()

    table.insert(energyHistory, energy)

    -- Keep enough history for the comparison
    while #energyHistory > 130 do
        table.remove(energyHistory, 1)
    end

    local rate = 0

    if #energyHistory > RATE_WINDOW then
        rate = (
            energyHistory[#energyHistory] -
            energyHistory[#energyHistory - RATE_WINDOW]
        ) / RATE_WINDOW
    end

    table.insert(history, rate)

    while #history > GRAPH_SECONDS do
        table.remove(history, 1)
    end

    draw()

    os.sleep(INTERVAL)
end
