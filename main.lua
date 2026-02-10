-- PowerTouch: Tap as fast as you can!
-- LÖVE2D prototype

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local touchCount   = 0
local tps          = 0          -- touches per second (display)
local tpsTimer     = 0
local tpsAccum     = 0          -- accumulator for tps window
local comboLevel   = 0          -- 0‑4 based on tps
local screenShake  = 0
local screenFlash  = 0

-- ring‑buffer for precise TPS calculation (rolling 1‑second window)
local TAP_WINDOW   = 1.0
local tapTimes     = {}

-- visual effects pool
local effects      = {}         -- { x, y, timer, maxTime, particles, ring, combo }

-- sound data (generated at load time)
local sfx = {}

-- colors per combo level
local COMBO_COLORS = {
    {0.40, 0.80, 1.00},  -- level 0  cyan
    {0.20, 1.00, 0.40},  -- level 1  green
    {1.00, 0.90, 0.20},  -- level 2  yellow
    {1.00, 0.50, 0.10},  -- level 3  orange
    {1.00, 0.15, 0.15},  -- level 4  red
}

local COMBO_LABELS = { "NICE", "FAST!", "SUPER!!", "INSANE!!!", "GODLIKE!!!!" }
local COMBO_TPS    = { 3, 6, 10, 15, 20 }

local bigFont, smallFont, comboFont

---------------------------------------------------------------------------
-- Sound generation helpers (no external files needed)
---------------------------------------------------------------------------
local function generateTapSound()
    local sampleRate = 44100
    local duration   = 0.08
    local samples    = math.floor(sampleRate * duration)
    local data       = love.sound.newSoundData(samples, sampleRate, 16, 1)
    for i = 0, samples - 1 do
        local t = i / sampleRate
        local env = 1 - (t / duration)
        local wave = math.sin(2 * math.pi * 800 * t) * 0.3
                   + math.sin(2 * math.pi * 1200 * t) * 0.2
        data:setSample(i, wave * env * env)
    end
    return love.audio.newSource(data)
end

local function generateComboSound(freq)
    local sampleRate = 44100
    local duration   = 0.15
    local samples    = math.floor(sampleRate * duration)
    local data       = love.sound.newSoundData(samples, sampleRate, 16, 1)
    for i = 0, samples - 1 do
        local t = i / sampleRate
        local env = 1 - (t / duration)
        local sweep = freq + 400 * (t / duration)
        local wave = math.sin(2 * math.pi * sweep * t) * 0.35
                   + math.sin(2 * math.pi * sweep * 1.5 * t) * 0.15
        data:setSample(i, wave * env)
    end
    return love.audio.newSource(data)
end

---------------------------------------------------------------------------
-- Particle image (white circle, generated in‑memory)
---------------------------------------------------------------------------
local function makeParticleImage(radius)
    local size = radius * 2
    local imgData = love.image.newImageData(size, size)
    imgData:mapPixel(function(x, y)
        local dx = x - radius + 0.5
        local dy = y - radius + 0.5
        local d  = math.sqrt(dx*dx + dy*dy) / radius
        local a  = math.max(0, 1 - d)
        return 1, 1, 1, a * a
    end)
    return love.graphics.newImage(imgData)
end

local particleImg

---------------------------------------------------------------------------
-- LÖVE callbacks
---------------------------------------------------------------------------

function love.load()
    love.window.setTitle("PowerTouch")
    love.graphics.setBackgroundColor(0.06, 0.06, 0.12)

    bigFont   = love.graphics.newFont(72)
    smallFont = love.graphics.newFont(20)
    comboFont = love.graphics.newFont(36)

    particleImg = makeParticleImage(16)

    -- pre‑generate a pool of tap sounds so rapid taps don't stall
    sfx.taps = {}
    for i = 1, 16 do
        sfx.taps[i] = generateTapSound()
    end
    sfx.tapIdx = 1

    sfx.combo = {}
    for i = 1, 5 do
        sfx.combo[i] = generateComboSound(400 + i * 150)
    end
end

local function playTap()
    local s = sfx.taps[sfx.tapIdx]
    s:stop()
    s:setPitch(0.9 + math.random() * 0.2)
    s:setVolume(0.5)
    s:play()
    sfx.tapIdx = sfx.tapIdx % #sfx.taps + 1
end

local function playCombo(level)
    if level >= 1 and level <= #sfx.combo then
        local s = sfx.combo[level]
        s:stop()
        s:play()
    end
end

---------------------------------------------------------------------------
-- Register a touch / click at position (x, y)
---------------------------------------------------------------------------
local function registerTouch(x, y)
    touchCount = touchCount + 1
    table.insert(tapTimes, love.timer.getTime())

    -- play sound
    playTap()

    -- screen shake proportional to combo
    screenShake = math.min(screenShake + 2 + comboLevel * 1.5, 20)

    -- screen flash
    screenFlash = 0.15

    -- spawn particle effect
    local ps = love.graphics.newParticleSystem(particleImg, 64)
    local c = COMBO_COLORS[comboLevel + 1] or COMBO_COLORS[1]
    ps:setColors(c[1], c[2], c[3], 1,  c[1], c[2], c[3], 0)
    ps:setParticleLifetime(0.2, 0.5 + comboLevel * 0.1)
    ps:setEmissionRate(0)
    ps:setSizes(0.4 + comboLevel * 0.15, 0)
    ps:setSpeed(100 + comboLevel * 60, 250 + comboLevel * 80)
    ps:setSpread(math.pi * 2)
    ps:setLinearDamping(2)
    ps:emit(12 + comboLevel * 6)

    local eff = {
        x = x, y = y,
        timer = 0,
        maxTime = 0.6 + comboLevel * 0.1,
        particles = ps,
        ring = 0,
        combo = comboLevel,
        count = touchCount,
    }
    table.insert(effects, eff)

    -- combo level change?
    local oldCombo = comboLevel
    comboLevel = 0
    for i = #COMBO_TPS, 1, -1 do
        if tps >= COMBO_TPS[i] then
            comboLevel = i
            break
        end
    end
    if comboLevel > oldCombo then
        playCombo(comboLevel)
        screenShake = math.min(screenShake + 8, 25)
    end
end

---------------------------------------------------------------------------
-- Input callbacks (both mouse and touch for mobile)
---------------------------------------------------------------------------

function love.mousepressed(x, y, button)
    if button == 1 then
        registerTouch(x, y)
    end
end

function love.touchpressed(id, x, y)
    registerTouch(x, y)
end

---------------------------------------------------------------------------
-- Update
---------------------------------------------------------------------------

function love.update(dt)
    -- TPS calculation: count taps within the last TAP_WINDOW seconds
    local now = love.timer.getTime()
    while #tapTimes > 0 and tapTimes[1] < now - TAP_WINDOW do
        table.remove(tapTimes, 1)
    end
    tps = #tapTimes / TAP_WINDOW

    -- update combo level continuously
    comboLevel = 0
    for i = #COMBO_TPS, 1, -1 do
        if tps >= COMBO_TPS[i] then
            comboLevel = i
            break
        end
    end

    -- screen shake decay
    screenShake = screenShake * (1 - dt * 12)
    if screenShake < 0.3 then screenShake = 0 end

    -- screen flash decay
    screenFlash = math.max(0, screenFlash - dt * 4)

    -- update effects
    for i = #effects, 1, -1 do
        local e = effects[i]
        e.timer = e.timer + dt
        e.particles:update(dt)
        e.ring = e.ring + dt * 400
        if e.timer > e.maxTime then
            table.remove(effects, i)
        end
    end
end

---------------------------------------------------------------------------
-- Draw
---------------------------------------------------------------------------

function love.draw()
    local W, H = love.graphics.getDimensions()

    -- apply screen shake
    love.graphics.push()
    if screenShake > 0 then
        love.graphics.translate(
            (math.random() - 0.5) * screenShake * 2,
            (math.random() - 0.5) * screenShake * 2
        )
    end

    -- screen flash overlay (behind everything)
    if screenFlash > 0 then
        local c = COMBO_COLORS[comboLevel + 1] or COMBO_COLORS[1]
        love.graphics.setColor(c[1], c[2], c[3], screenFlash * 0.3)
        love.graphics.rectangle("fill", 0, 0, W, H)
    end

    -- draw effects
    for _, e in ipairs(effects) do
        -- expanding ring
        local ringAlpha = math.max(0, 1 - e.timer / e.maxTime)
        local c = COMBO_COLORS[e.combo + 1] or COMBO_COLORS[1]
        love.graphics.setColor(c[1], c[2], c[3], ringAlpha * 0.6)
        love.graphics.setLineWidth(2 + e.combo)
        love.graphics.circle("line", e.x, e.y, e.ring * 0.4)

        -- particles
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(e.particles, e.x, e.y)

        -- floating number
        local numAlpha = math.max(0, 1 - e.timer / (e.maxTime * 0.8))
        love.graphics.setFont(smallFont)
        love.graphics.setColor(1, 1, 1, numAlpha)
        local txt = tostring(e.count)
        local tw  = smallFont:getWidth(txt)
        love.graphics.print(txt, e.x - tw/2, e.y - 30 - e.timer * 60)
    end

    -- HUD background
    love.graphics.setColor(0, 0, 0, 0.5)
    love.graphics.rectangle("fill", 0, 0, W, 160)

    -- touch count
    love.graphics.setFont(bigFont)
    local countStr = tostring(touchCount)
    local cw = bigFont:getWidth(countStr)
    local c = COMBO_COLORS[comboLevel + 1] or COMBO_COLORS[1]
    -- glow
    love.graphics.setColor(c[1], c[2], c[3], 0.3 + screenFlash)
    love.graphics.print(countStr, W/2 - cw/2 - 1, 20 - 1)
    love.graphics.print(countStr, W/2 - cw/2 + 1, 20 + 1)
    -- main text
    love.graphics.setColor(c[1], c[2], c[3], 1)
    love.graphics.print(countStr, W/2 - cw/2, 20)

    -- TPS display
    love.graphics.setFont(smallFont)
    local tpsStr = string.format("%.1f taps/sec", tps)
    local tw = smallFont:getWidth(tpsStr)
    love.graphics.setColor(0.8, 0.8, 0.8, 0.9)
    love.graphics.print(tpsStr, W/2 - tw/2, 100)

    -- combo label
    if comboLevel >= 1 then
        love.graphics.setFont(comboFont)
        local label = COMBO_LABELS[comboLevel] or ""
        local lw = comboFont:getWidth(label)
        local pulse = 1 + math.sin(love.timer.getTime() * 12) * 0.1
        love.graphics.setColor(c[1], c[2], c[3], 1)
        love.graphics.print(label, W/2 - lw/2 * pulse, 130, 0, pulse, pulse, lw/2 / pulse, 0)
    end

    -- instruction text at bottom
    love.graphics.setFont(smallFont)
    love.graphics.setColor(0.5, 0.5, 0.6, 0.7)
    local hint = "TAP ANYWHERE!"
    local hw = smallFont:getWidth(hint)
    love.graphics.print(hint, W/2 - hw/2, H - 50)

    love.graphics.pop()
end

---------------------------------------------------------------------------
-- Mobile: prevent touch from being consumed by system
---------------------------------------------------------------------------
function love.touchmoved() end
