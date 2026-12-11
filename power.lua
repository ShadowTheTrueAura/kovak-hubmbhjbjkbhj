-- Kovak HUB v19 - power
-- Pacote "apelão": assistentes que agem na hora em que VOCÊ usa M1/golpe/ult/dash (interceptados
-- antes do envio ao servidor), defesas, ofensivas e utilitários. Tudo local ao seu personagem:
-- o que depende do jogo usa os comandos gravados na Calibração (nada de IDs inventados).
-- Ideias vindas das listas de recursos dos hubs de TSB (Auto Hit, Auto Dodge, Loop TP Behind,
-- Dash modifiers, Remove Stun, Aimlock, Anti Fling...) e das mecânicas dos guias.

local K = shared.Kovak
local S = {}
K.mods.power = S

local RS = K.Services.RunService
local WS = K.Services.Workspace
local Players = K.Services.Players
local UIS = K.Services.UserInputService
local CFG = K.CFG
local LP = K.LP

local function flat(v) return Vector3.new(v.X, 0, v.Z) end
local function c3(r, g, b) return Color3.fromRGB(r, g, b) end

local function ex() return K.mods.extras end
local function cb() return K.mods.combat end

-- ====================================================================================
-- Hook de ações: M1 / Skill1-4 / Ult / Dash* disparam handlers ANTES do envio ao servidor
-- ====================================================================================
local actionHandlers = {}
local hookOn = false

local function onAction(id)
    for _, h in pairs(actionHandlers) do pcall(h, id) end
end

local function updateHook()
    local any = next(actionHandlers) ~= nil
    if any and not hookOn then
        if K.enableActionHook(onAction) then hookOn = true end
    elseif not any and hookOn then
        K.enableActionHook(nil)
        hookOn = false
    end
end

local function setAction(name, fn)
    actionHandlers[name] = fn
    updateHook()
end

local function nearest(range)
    return K.closestEnemy(range or 60)
end

-- ---- Skill Assist / Ult Assist: vira você e a câmera para o inimigo ao usar golpe ou ult
function S.setSkillAssist(on)
    CFG.SkillAssist = on and true or false
    local function refresh()
        if CFG.SkillAssist or CFG.UltAssist then
            setAction("skillassist", function(id)
                local isUlt = id == "Ult"
                local isSkill = id:sub(1, 5) == "Skill"
                if not ((isSkill and CFG.SkillAssist) or (isUlt and CFG.UltAssist)) then return end
                local e = nearest(CFG.AssistRange)
                if not e then return end
                local root = K.getRoot()
                if not root then return end
                if CFG.AssistClose and e.dist > 14 then
                    local dir = flat(root.Position - e.root.Position)
                    dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.new(0, 0, 1)
                    root.CFrame = CFrame.lookAt(e.root.Position + dir * 6, e.root.Position)
                end
                if ex() then ex().aimAt(e, isUlt and 0.9 or 0.35) end
            end)
        else
            actionHandlers.skillassist = nil
            updateHook()
        end
    end
    refresh()
end

function S.setUltAssist(on)
    CFG.UltAssist = on and true or false
    S.setSkillAssist(CFG.SkillAssist)
end

-- ---- M1 Magnet: o M1 nunca erra (gira para o alvo e, se estiver perto, cola nele)
local magnetLast = 0
function S.setM1Magnet(on)
    CFG.M1Magnet = on and true or false
    if not on then actionHandlers.m1magnet = nil updateHook() return end
    setAction("m1magnet", function(id)
        if id ~= "M1" or not CFG.M1Magnet or tick() - magnetLast < 0.1 then return end
        magnetLast = tick()
        local e = nearest(CFG.M1MagnetRange)
        local root = K.getRoot()
        if not e or not root then return end
        if e.dist > 4 then
            local dir = flat(root.Position - e.root.Position)
            dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.new(0, 0, 1)
            root.CFrame = CFrame.lookAt(e.root.Position + dir * 3, Vector3.new(e.root.Position.X, e.root.Position.Y, e.root.Position.Z))
        end
        if ex() then ex().aimAt(e, 0.18) end
    end)
end

-- ---- Dash Boost: distância extra no dash (modificadores de dash dos hubs)
function S.setDashBoost(on)
    CFG.DashBoost = on and true or false
    if not on then actionHandlers.dashboost = nil updateHook() return end
    setAction("dashboost", function(id)
        if id:sub(1, 4) ~= "Dash" or not CFG.DashBoost then return end
        local studs = id == "DashBack" and CFG.DashBoostBack or (id == "Dash" and CFG.DashBoostFront or CFG.DashBoostSide)
        if not studs or studs <= 0 then return end
        task.spawn(function()
            local root, hum = K.getRoot(), K.getHum()
            if not root or not hum then return end
            local md = hum.MoveDirection
            local dir
            if id == "Dash" then dir = md.Magnitude > 0.1 and md.Unit or root.CFrame.LookVector
            elseif id == "DashBack" then dir = -root.CFrame.LookVector
            elseif id == "DashLeft" then dir = -root.CFrame.RightVector
            else dir = root.CFrame.RightVector end
            dir = flat(dir)
            if dir.Magnitude < 0.1 then return end
            dir = dir.Unit
            local t0, dur = os.clock(), 0.22
            local moved = 0
            while os.clock() - t0 < dur do
                local r = K.getRoot()
                if not r then return end
                local dt = RS.Heartbeat:Wait()
                local step = studs * dt / dur
                -- não atravessa parede: confere o caminho curto
                local hit = WS:Raycast(r.Position, dir * (step + 1.5), RaycastParams.new())
                if not hit then
                    r.CFrame = r.CFrame + dir * step
                    moved = moved + step
                end
            end
        end)
    end)
end

-- ====================================================================================
-- Reações a ataques inimigos (via combat.registerAttackCb)
-- ====================================================================================
local attackRegs = {}
local function onAttack(name, fn)
    local c = cb()
    if not c or not c.registerAttackCb then return end
    attackRegs[name] = true
    c.registerAttackCb(name, fn)
end
local function offAttack(name)
    local c = cb()
    if c and attackRegs[name] then
        c.unregisterAttackCb(name)
        attackRegs[name] = nil
    end
end

local function timeToHit(track)
    local speed = track.Speed > 0 and track.Speed or 1
    return math.max(0, ((CFG.HitMoment or 0.25) - track.TimePosition) / speed)
end

-- ---- Blink Dodge: teleporta para o lado no instante do golpe (esquiva sem dash/cooldown)
local blinkLast = 0
function S.setBlinkDodge(on)
    CFG.BlinkDodge = on and true or false
    offAttack("BlinkDodge")
    if not on then return end
    onAttack("BlinkDodge", function(plr, track, dist, facing)
        if not CFG.BlinkDodge or not facing or dist > CFG.ParryRange then return end
        if tick() - blinkLast < (CFG.BlinkGap or 0.8) then return end
        blinkLast = tick()
        local er = K.getRoot(plr.Character)
        task.delay(math.max(0, timeToHit(track) - 0.07), function()
            local root = K.getRoot()
            if not root or not er or not er.Parent or not CFG.BlinkDodge then return end
            local away = flat(root.Position - er.Position)
            away = away.Magnitude > 0.1 and away.Unit or Vector3.new(0, 0, 1)
            local side = Vector3.new(-away.Z, 0, away.X) * (math.random() < 0.5 and 1 or -1)
            local d = CFG.BlinkDist or 9
            local dirv = (side + away * 0.35).Unit
            local params = RaycastParams.new()
            params.FilterDescendantsInstances = {LP.Character}
            params.FilterType = Enum.RaycastFilterType.Exclude
            local hit = WS:Raycast(root.Position, dirv * d, params)
            if hit then d = math.max(2, (hit.Position - root.Position).Magnitude - 2) end
            local newPos = root.Position + dirv * d
            root.CFrame = CFrame.lookAt(newPos, Vector3.new(er.Position.X, newPos.Y, er.Position.Z))
            root.AssemblyLinearVelocity = Vector3.zero
        end)
    end)
end

-- ---- Punish TP: quando o golpe inimigo ACABA, vai atrás dele e dá 3 M1 seguidos
local punishLast = 0
function S.setPunishTP(on)
    CFG.PunishTP = on and true or false
    offAttack("PunishTP")
    if not on then return end
    onAttack("PunishTP", function(plr, track, dist, facing)
        if not CFG.PunishTP or dist > (CFG.PunishRange or 30) then return end
        if tick() - punishLast < 1.2 then return end
        local conn
        conn = track.Stopped:Connect(function()
            if conn then conn:Disconnect() conn = nil end
            if not CFG.PunishTP or tick() - punishLast < 1.2 then return end
            punishLast = tick()
            task.wait(0.04)
            local root, er = K.getRoot(), K.getRoot(plr.Character)
            if not root or not er or not K.isAlive(plr.Character) then return end
            local look = flat(er.CFrame.LookVector)
            look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
            local pos = er.Position - look * 3
            root.CFrame = CFrame.lookAt(pos, Vector3.new(er.Position.X, pos.Y, er.Position.Z))
            for _ = 1, 3 do
                K.m1()
                task.wait(0.12)
            end
        end)
    end)
end

-- ---- Auto Face Attacker: vira para quem te ataca
function S.setFaceAttacker(on)
    CFG.FaceAttacker = on and true or false
    offAttack("FaceAttacker")
    if not on then return end
    onAttack("FaceAttacker", function(plr, track, dist, facing)
        if not CFG.FaceAttacker or not facing or dist > (CFG.ParryRange or 20) then return end
        local root, er = K.getRoot(), K.getRoot(plr.Character)
        if root and er then
            root.CFrame = CFrame.lookAt(root.Position, Vector3.new(er.Position.X, root.Position.Y, er.Position.Z))
        end
    end)
end

-- ====================================================================================
-- Loops (um Heartbeat cada)
-- ====================================================================================
local loops = {}
local function loop(name, fn)
    if loops[name] then loops[name]:Disconnect() end
    loops[name] = RS.Heartbeat:Connect(fn)
end
local function stopLoop(name)
    if loops[name] then loops[name]:Disconnect() loops[name] = nil end
end

-- ---- M1 Spam
local spamAcc = 0
function S.setM1Spam(on)
    CFG.M1Spam = on and true or false
    stopLoop("m1spam")
    if not on then return end
    loop("m1spam", function(dt)
        spamAcc = spamAcc + dt
        if spamAcc < (CFG.M1SpamGap or 0.07) then return end
        spamAcc = 0
        if CFG.M1SpamNear and not K.closestEnemy(14) then return end
        K.m1()
    end)
end

-- ---- Always Block: mantém o block aberto perto de inimigos (reabre entre ciclos)
local alwaysSince, alwaysOn, alwaysGapUntil = 0, false, 0
function S.setAlwaysBlock(on)
    CFG.AlwaysBlock = on and true or false
    stopLoop("alwaysblock")
    if alwaysOn then alwaysOn = false K.block(false) end
    if not on then return end
    loop("alwaysblock", function()
        if K.bfBusy then return end
        local near = K.closestEnemy(CFG.AlwaysBlockRange or 30)
        if near and not alwaysOn and tick() >= alwaysGapUntil then
            alwaysOn = true
            alwaysSince = tick()
            K.block(true)
        elseif alwaysOn and (not near or tick() - alwaysSince > (CFG.BlockMaxHold or 1.3)) then
            alwaysOn = false
            K.block(false)
            alwaysGapUntil = tick() + 0.14
        end
    end)
end

-- ---- No Knockback: quando você está sendo lançado/ragdolled, corta a velocidade
function S.setNoKnockback(on)
    CFG.NoKnockback = on and true or false
    stopLoop("noknock")
    if not on then return end
    loop("noknock", function()
        if CFG.Fly or K.voidTrapActive then return end
        local root, h = K.getRoot(), K.getHum()
        if not root or not h or h.Health <= 0 then return end
        local st = h:GetState()
        local launched = h.PlatformStand or st == Enum.HumanoidStateType.Ragdoll
            or st == Enum.HumanoidStateType.FallingDown or st == Enum.HumanoidStateType.Physics
        if launched then
            local v = root.AssemblyLinearVelocity
            if flat(v).Magnitude > (CFG.KnockbackLimit or 25) then
                root.AssemblyLinearVelocity = Vector3.new(v.X * 0.25, v.Y, v.Z * 0.25)
            end
        end
    end)
end

-- ---- Air Combo Lock: se o inimigo está no ar e perto, você flutua junto com ele
function S.setAirLock(on)
    CFG.AirLock = on and true or false
    stopLoop("airlock")
    if not on then return end
    loop("airlock", function()
        local root, h = K.getRoot(), K.getHum()
        if not root or not h then return end
        local e = K.closestEnemy(14)
        if not e or not e.hum or e.hum.FloorMaterial ~= Enum.Material.Air then return end
        if h.FloorMaterial ~= Enum.Material.Air then return end
        local v = root.AssemblyLinearVelocity
        root.AssemblyLinearVelocity = Vector3.new(v.X, e.root.AssemblyLinearVelocity.Y, v.Z)
    end)
end

-- ---- Hit & Run: M1, dash para trás, volta e repete
local hrBusy = false
function S.setHitAndRun(on)
    CFG.HitAndRun = on and true or false
    stopLoop("hitrun")
    hrBusy = false
    if not on then return end
    if not K.hasSlot("DashBack") and not K.hasSlot("Dash") then K.needSlot("DashBack") end
    loop("hitrun", function()
        if hrBusy or K.escaping then return end
        local e = K.closestEnemy(60)
        local root = K.getRoot()
        if not e or not root then return end
        hrBusy = true
        task.spawn(function()
            local ok, err = pcall(function()
                local look = flat(e.root.CFrame.LookVector)
                look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
                local pos = e.root.Position - look * 3
                root.CFrame = CFrame.lookAt(pos, Vector3.new(e.root.Position.X, pos.Y, e.root.Position.Z))
                K.m1()
                task.wait(CFG.HitRunHit or 0.22)
                if CFG.HitAndRun then K.dash("back") end
                task.wait(CFG.HitRunBack or 0.6)
            end)
            if not ok then K.log("hitrun: " .. tostring(err)) end
            hrBusy = false
        end)
    end)
end

-- ---- Kill Steal: vai terminar jogadores com pouca vida em qualquer lugar
local ksTarget, ksNext = nil, 0
function S.setKillSteal(on)
    CFG.KillSteal = on and true or false
    stopLoop("killsteal")
    ksTarget = nil
    if not on then K.setStatus("") return end
    loop("killsteal", function()
        if K.escaping then return end
        local root = K.getRoot()
        if not root then return end
        if ksTarget and (not ksTarget.char.Parent or not ksTarget.hum or ksTarget.hum.Health <= 0) then ksTarget = nil end
        if not ksTarget then
            local best
            for _, e in ipairs(K.getEnemiesInRange(CFG.KillStealRange or 250)) do
                if not e.dummy and e.hum and e.hum.MaxHealth > 0 and not e.char:FindFirstChildOfClass("ForceField") then
                    local f = e.hum.Health / e.hum.MaxHealth
                    if f > 0 and f <= (CFG.KillStealPct or 0.25) and (not best or f < best.f) then best = {e = e, f = f} end
                end
            end
            ksTarget = best and best.e
        end
        if not ksTarget then return end
        local tr = K.getRoot(ksTarget.char)
        if not tr then ksTarget = nil return end
        local look = flat(tr.CFrame.LookVector)
        look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
        local pos = tr.Position - look * 2.8
        root.CFrame = CFrame.lookAt(pos, Vector3.new(tr.Position.X, pos.Y, tr.Position.Z))
        root.AssemblyLinearVelocity = Vector3.zero
        K.setStatus(string.format("Kill Steal: %s (%d%%)", ksTarget.player.Name, math.floor(100 * ksTarget.hum.Health / math.max(ksTarget.hum.MaxHealth, 1))))
        if tick() >= ksNext then
            ksNext = tick() + 0.22
            K.m1()
        end
    end)
end

-- ---- Fling Aura (só alvos permitidos pela regra de troll: classe estritamente menor)
local flingSeen = {}
function S.setFlingAura(on)
    CFG.FlingAura = on and true or false
    stopLoop("flingaura")
    flingSeen = {}
    if not on then return end
    local acc = 0
    loop("flingaura", function(dt)
        acc = acc + dt
        if acc < 0.4 then return end
        acc = 0
        local tr, root = K.mods.troll, K.getRoot()
        if not tr or not root then return end
        for _, plr in ipairs(tr.getTrollablePlayers()) do
            local r = K.getRoot(plr.Character)
            if r and (r.Position - root.Position).Magnitude <= (CFG.FlingAuraRange or 15)
                and tick() - (flingSeen[plr] or 0) > 3 then
                flingSeen[plr] = tick()
                tr.flingPlayer(plr)
                break
            end
        end
    end)
end

-- ---- Loop TP (atrás/frente) no jogador escolhido
function S.loopTP(name, mode, on)
    stopLoop("looptp")
    CFG.LoopTP = on and true or false
    if not on then return end
    loop("looptp", function()
        local plr = Players:FindFirstChild(name or "")
        local root = K.getRoot()
        if not plr or not root or not K.isAlive(plr.Character) then return end
        local tr = K.getRoot(plr.Character)
        if not tr then return end
        local look = flat(tr.CFrame.LookVector)
        look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
        local sign = (mode == "front") and 1 or -1
        local pos = tr.Position + look * sign * (CFG.LoopTPDist or 3)
        root.CFrame = CFrame.lookAt(pos, Vector3.new(tr.Position.X, pos.Y, tr.Position.Z))
        root.AssemblyLinearVelocity = Vector3.zero
    end)
end

-- ====================================================================================
-- Mundo: Air Walk e Gravidade Lunar (client-side; sua física replica para os outros)
-- ====================================================================================
local airPart, airY
function S.setAirWalk(on)
    CFG.AirWalk = on and true or false
    stopLoop("airwalk")
    if airPart then airPart:Destroy() airPart = nil end
    if not on then return end
    local root, hum = K.getRoot(), K.getHum()
    if not root or not hum then return end
    airY = root.Position.Y - (hum.HipHeight + root.Size.Y / 2) - 0.25
    airPart = Instance.new("Part")
    airPart.Name = "KovakAirWalk"
    airPart.Size = Vector3.new(8, 0.5, 8)
    airPart.Anchored = true
    airPart.CanQuery = false
    airPart.Transparency = 0.85
    airPart.Material = Enum.Material.Neon
    airPart.Color = c3(139, 92, 246)
    airPart.Parent = WS
    loop("airwalk", function()
        local r = K.getRoot()
        if r and airPart then airPart.CFrame = CFrame.new(r.Position.X, airY, r.Position.Z) end
    end)
end

function S.airWalkShift(dy)
    if airY then airY = airY + dy end
end

local gravSaved
function S.setMoonGravity(on)
    CFG.MoonGravity = on and true or false
    if on then
        gravSaved = gravSaved or WS.Gravity
        WS.Gravity = CFG.GravityValue or 60
    elseif gravSaved then
        WS.Gravity = gravSaved
        gravSaved = nil
    end
end

-- ====================================================================================
-- Painel de botões na tela (celular): M1, Block, Dash, golpes, ult e techs gravadas
-- ====================================================================================
local padGui
local padHandler

local function buildPad()
    if padGui then padGui:Destroy() padGui = nil end
    local gui = Instance.new("ScreenGui")
    gui.Name = "KovakPad"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 12
    gui.Parent = K.getGuiParent()
    padGui = gui
    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromOffset(170, 260)
    frame.Position = UDim2.new(0, 70, 0.5, -130)
    frame.BackgroundColor3 = c3(16, 12, 28)
    frame.BackgroundTransparency = 0.2
    frame.Active = true
    frame.Draggable = true
    frame.Parent = gui
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 12)
    local st = Instance.new("UIStroke", frame)
    st.Color, st.Thickness = c3(139, 92, 246), 1.5
    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 22)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.GothamBold
    title.TextSize = 13
    title.TextColor3 = c3(196, 181, 253)
    title.Text = "Kovak Pad"
    title.Parent = frame
    local scroll = Instance.new("ScrollingFrame")
    scroll.Size = UDim2.new(1, -10, 1, -28)
    scroll.Position = UDim2.fromOffset(5, 24)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = 3
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.CanvasSize = UDim2.new()
    scroll.Parent = frame
    local grid = Instance.new("UIGridLayout")
    grid.CellSize = UDim2.new(0.5, -4, 0, 36)
    grid.CellPadding = UDim2.fromOffset(4, 4)
    grid.Parent = scroll

    local function add(text, fn, color)
        local b = Instance.new("TextButton")
        b.BackgroundColor3 = color or c3(60, 40, 110)
        b.Font = Enum.Font.GothamBold
        b.TextSize = 11
        b.TextWrapped = true
        b.TextColor3 = Color3.new(1, 1, 1)
        b.Text = text
        b.Parent = scroll
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
        b.MouseButton1Click:Connect(function() pcall(fn) end)
        return b
    end
    add("M1", function() K.m1() end)
    local blocking = false
    add("Block", function() blocking = not blocking K.block(blocking) end, c3(40, 90, 160))
    add("Dash", function() K.dash("fwd") end)
    add("Dash trás", function() K.dash("back") end)
    add("Dash esq", function() K.dash("left") end)
    add("Dash dir", function() K.dash("right") end)
    for n = 1, 4 do add("Golpe " .. n, function() K.skill(n) end, c3(110, 50, 170)) end
    add("ULT", function() K.ult() end, c3(190, 120, 20))
    add("Counter", function() K.counter() end)
    local tc = K.mods.techs
    if tc and K.canUse("PREMIUM") then
        for _, name in ipairs(tc.PRESETS) do
            if tc.has(name) then add(name, function() tc.play(name) end, c3(30, 130, 110)) end
        end
    end
end

function S.setPad(on)
    CFG.Pad = on and true or false
    if padHandler then K.off("SLOT_CHANGED", padHandler) padHandler = nil end
    if padGui then padGui:Destroy() padGui = nil end
    if not on then return end
    buildPad()
    padHandler = function() if CFG.Pad then buildPad() end end
    K.on("SLOT_CHANGED", padHandler)
end

-- ====================================================================================
-- Extras: Spectate, Seguir jogador, Server Hop, Rejoin, HUD de kills/mortes
-- ====================================================================================
function S.spectate(name)
    local cam = WS.CurrentCamera
    if not cam then return end
    local plr = name and Players:FindFirstChild(name)
    local hum = plr and plr.Character and K.getHum(plr.Character)
    if hum then
        cam.CameraSubject = hum
        K.setStatus("Assistindo: " .. plr.Name)
    else
        cam.CameraSubject = K.getHum()
        K.setStatus("")
    end
end

function S.follow(name, on)
    stopLoop("follow")
    CFG.Follow = on and true or false
    if not on then return end
    local acc = 0
    loop("follow", function(dt)
        acc = acc + dt
        if acc < 0.15 then return end
        acc = 0
        local plr = Players:FindFirstChild(name or "")
        local h, tr = K.getHum(), plr and K.getRoot(plr.Character)
        if h and tr then h:MoveTo(tr.Position) end
    end)
end

function S.rejoin()
    pcall(function()
        K.Services.TeleportService:Teleport(game.PlaceId, LP)
    end)
end

function S.serverHop()
    task.spawn(function()
        local ok, body = pcall(function()
            return game:HttpGet("https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?sortOrder=Asc&limit=100")
        end)
        if not ok then K.notify("Server Hop", "Não consegui listar servidores (executor sem acesso).", 5) return end
        local okj, data = pcall(function() return K.Services.HttpService:JSONDecode(body) end)
        if not okj or type(data) ~= "table" or not data.data then K.notify("Server Hop", "Resposta inválida.", 5) return end
        local options = {}
        for _, sv in ipairs(data.data) do
            if sv.id ~= game.JobId and sv.playing and sv.maxPlayers and sv.playing < sv.maxPlayers then
                table.insert(options, sv.id)
            end
        end
        if #options == 0 then K.notify("Server Hop", "Nenhum servidor livre.", 4) return end
        pcall(function()
            K.Services.TeleportService:TeleportToPlaceInstance(game.PlaceId, options[math.random(#options)], LP)
        end)
    end)
end

local statGui, statLabel, statConns = nil, nil, {}
local kills, deaths, streak = 0, 0, 0
function S.setStatsHUD(on)
    CFG.StatsHUD = on and true or false
    for _, c in ipairs(statConns) do c:Disconnect() end
    statConns = {}
    if statGui then statGui:Destroy() statGui = nil end
    if not on then return end
    kills, deaths, streak = 0, 0, 0
    statGui = Instance.new("ScreenGui")
    statGui.Name = "KovakStats"
    statGui.ResetOnSpawn = false
    statGui.Parent = K.getGuiParent()
    statLabel = Instance.new("TextLabel")
    statLabel.Size = UDim2.fromOffset(190, 26)
    statLabel.Position = UDim2.new(0.5, -95, 0, 6)
    statLabel.BackgroundColor3 = c3(16, 12, 28)
    statLabel.BackgroundTransparency = 0.25
    statLabel.TextColor3 = c3(196, 181, 253)
    statLabel.Font = Enum.Font.GothamBold
    statLabel.TextSize = 13
    statLabel.Parent = statGui
    Instance.new("UICorner", statLabel).CornerRadius = UDim.new(0, 8)
    local function render()
        if statLabel then statLabel.Text = string.format("Kills perto %d | Streak %d | Mortes %d", kills, streak, deaths) end
    end
    render()
    local lastHit = {}
    local function watch(plr)
        if plr == LP then return end
        local function onChar(char)
            local h = char:WaitForChild("Humanoid", 5)
            if not h then return end
            local conn
            conn = h.Died:Connect(function()
                local my = K.getRoot()
                local r = K.getRoot(char)
                if my and r and (my.Position - r.Position).Magnitude <= (CFG.StatsRange or 30) then
                    kills = kills + 1
                    streak = streak + 1
                    render()
                end
                if conn then conn:Disconnect() end
            end)
        end
        if plr.Character then task.spawn(onChar, plr.Character) end
        table.insert(statConns, plr.CharacterAdded:Connect(onChar))
    end
    for _, plr in ipairs(Players:GetPlayers()) do watch(plr) end
    table.insert(statConns, Players.PlayerAdded:Connect(watch))
    local function mine(char)
        local h = char:WaitForChild("Humanoid", 5)
        if h then
            h.Died:Connect(function() deaths = deaths + 1 streak = 0 render() end)
        end
    end
    if LP.Character then task.spawn(mine, LP.Character) end
    table.insert(statConns, LP.CharacterAdded:Connect(mine))
end

-- ====================================================================================
function S.stopAll()
    for name in pairs(attackRegs) do offAttack(name) end
    for name in pairs(loops) do stopLoop(name) end
    actionHandlers = {}
    updateHook()
    S.setPad(false)
    S.setStatsHUD(false)
    S.spectate(nil)
    S.setAirWalk(false)
    S.setMoonGravity(false)
    if alwaysOn then alwaysOn = false K.block(false) end
    for _, k in ipairs({"SkillAssist", "UltAssist", "M1Magnet", "DashBoost", "BlinkDodge", "PunishTP", "FaceAttacker",
        "M1Spam", "AlwaysBlock", "NoKnockback", "AirLock", "HitAndRun", "KillSteal", "FlingAura", "LoopTP", "AirWalk", "MoonGravity", "Pad", "Follow", "StatsHUD"}) do
        CFG[k] = false
    end
    K.setStatus("")
end

return S
