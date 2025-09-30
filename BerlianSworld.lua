-- Server_KatanaSetup.lua  (letakkan di ServerScriptService)
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPack = game:GetService("StarterPack")
local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local Debris = game:GetService("Debris")

-- Config
local TOOL_NAME = "LavaKatana"
local REMOTE_NAME = "LavaKatana_SlashEvent"
local SLASH_RANGE = 6         -- jangkauan tebas (studs)
local KILL_DAMAGE = 1e6      -- langsung kill
local COOLDOWN = 0.8         -- cooldown per pemain

-- Create RemoteEvent if belum ada
local slashEvent = ReplicatedStorage:FindFirstChild(REMOTE_NAME)
if not slashEvent then
    slashEvent = Instance.new("RemoteEvent")
    slashEvent.Name = REMOTE_NAME
    slashEvent.Parent = ReplicatedStorage
end

-- Utility: make a Tool (Handle + Blade + Particle + LocalScript)
local function createTool()
    local tool = Instance.new("Tool")
    tool.Name = TOOL_NAME
    tool.RequiresHandle = true
    tool.CanBeDropped = true

    -- Handle (official handle for Tool)
    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = Vector3.new(0.4, 1, 0.4)
    handle.Anchored = false
    handle.CanCollide = false
    handle.Material = Enum.Material.Metal
    handle.Color = Color3.fromRGB(60, 60, 60)
    handle.Parent = tool

    -- Blade visual (separate part welded to handle)
    local blade = Instance.new("Part")
    blade.Name = "Blade"
    blade.Size = Vector3.new(0.2, 5, 0.6)
    blade.Anchored = false
    blade.CanCollide = false
    blade.Material = Enum.Material.Neon
    blade.Color = Color3.fromRGB(255, 50, 0) -- merah lava
    blade.Parent = tool

    -- Weld Blade to Handle
    local weld = Instance.new("WeldConstraint")
    weld.Part0 = handle
    weld.Part1 = blade
    weld.Parent = handle
    -- position blade relative to handle
    blade.CFrame = handle.CFrame * CFrame.new(0, 2.7, 0)

    -- Particle emitter (lava/fire)
    local fire = Instance.new("ParticleEmitter")
    fire.Name = "LavaParticles"
    fire.Texture = "rbxassetid://241594784"
    fire.Rate = 40
    fire.Lifetime = NumberRange.new(0.4, 0.9)
    fire.Speed = NumberRange.new(1, 3)
    fire.Size = NumberSequence.new({NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0)})
    fire.Parent = blade

    -- Make blade a child of handle visually (already welded)
    -- Ensure Tool.Handle points to correct part
    tool.Grip = CFrame.new(0, -1, 0) -- optional grip adjust
    tool.Handle = handle

    -- Add LocalScript to Tool (client-side input & animation + request to server)
    local localScript = Instance.new("LocalScript")
    localScript.Name = "Client_LavaKatana"
    localScript.Source = [[
        local tool = script.Parent
        local player = game:GetService("Players").LocalPlayer
        local ReplicatedStorage = game:GetService("ReplicatedStorage")
        local slashEvent = ReplicatedStorage:WaitForChild("]] .. REMOTE_NAME .. [[")
        local debounce = false

        -- animation id (ganti dengan id kamu kalau ada)
        local ANIM_ID = "rbxassetid://2185045948"

        local function playSlashAnim(character)
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            if humanoid then
                local anim = Instance.new("Animation")
                anim.AnimationId = ANIM_ID
                local track = humanoid:LoadAnimation(anim)
                track:Play()
                -- optional: stop after 1s
                delay(1, function() track:Stop() end)
            end
        end

        tool.Activated:Connect(function()
            if debounce then return end
            debounce = true

            local character = player.Character
            if character then
                -- play local animation & small client VFX (optional)
                playSlashAnim(character)

                -- origin for server validation: use Handle or HumanoidRootPart
                local originPart = tool:FindFirstChild("Handle") or (character:FindFirstChild("RightHand") or character:FindFirstChild("HumanoidRootPart"))
                if originPart then
                    -- send CFrame to server (server will validate distance)
                    slashEvent:FireServer(originPart.CFrame)
                end
            end

            wait(]] .. tostring(COOLDOWN) .. [[)
            debounce = false
        end)
    ]]
    localScript.Parent = tool

    return tool
end

-- Create tool if not exists in ServerStorage
local storedTool = ServerStorage:FindFirstChild(TOOL_NAME)
if not storedTool then
    storedTool = createTool()
    storedTool.Parent = ServerStorage
end

-- Also place a copy into StarterPack so new players receive it automatically
if not StarterPack:FindFirstChild(TOOL_NAME) then
    local clone = storedTool:Clone()
    clone.Parent = StarterPack
end

-- Server-side cooldown table (per player)
local playerCooldowns = {}

-- Server handler: validate and apply kill if raycast hits other humanoid
slashEvent.OnServerEvent:Connect(function(player, originCFrame)
    -- basic sanity checks
    if not player or not player.Character then return end
    local root = player.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end

    -- cooldown per player
    local last = playerCooldowns[player] or 0
    if tick() - last < COOLDOWN - 0.05 then
        return
    end
    playerCooldowns[player] = tick()

    -- Validate origin is near player (within 6 studs)
    if (originCFrame.Position - root.Position).Magnitude > 8 then
        -- suspicious, ignore
        return
    end

    -- Raycast (slash in player's right direction)
    local direction = originCFrame.RightVector * SLASH_RANGE
    local params = RaycastParams.new()
    params.FilterDescendantsInstances = {player.Character}
    params.FilterType = Enum.RaycastFilterType.Blacklist
    params.IgnoreWater = true

    local result = Workspace:Raycast(originCFrame.Position, direction, params)
    if result and result.Instance then
        local hitModel = result.Instance:FindFirstAncestorOfClass("Model")
        if hitModel then
            local hitHum = hitModel:FindFirstChildOfClass("Humanoid")
            if hitHum and hitModel ~= player.Character then
                -- kill server-side -> everyone sees respawn
                hitHum.Health = hitHum.Health - KILL_DAMAGE
                -- small impact effect in workspace (visible to all)
                local p = Instance.new("Part")
                p.Size = Vector3.new(1,1,1)
                p.Anchored = true
                p.CanCollide = false
                p.CFrame = CFrame.new(result.Position)
                p.Material = Enum.Material.Neon
                p.Color = Color3.fromRGB(255,120,0)
                p.Parent = Workspace
                Debris:AddItem(p, 0.5)
            end
        end
    end
end)

print("[LavaKatana] Server setup complete.")
