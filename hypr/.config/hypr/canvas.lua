-- canvas — wide margins around a workspace's windows, so they sit in the
-- middle with the wallpaper around them. sway's scripts/canvas, made native:
-- a Lua layout (lua:canvas) that a workspace switches to, so there is no
-- watcher process and it refits on every change by itself.
--
-- Smarter than the sway version:
--   * Sizes follow the screen, not fixed pixels: an ultrawide gets a narrower
--     centre than a 16:9 screen, and a portrait screen stacks windows.
--   * Up to 3 side-by-side columns; more windows stack in the last column, so
--     4+ windows still fit.
--   * Top/bottom margins follow the side margins: generous around one window,
--     thin when the columns use the width.
--   * Width is adjustable per workspace (Mod+Ctrl+Left/Right).
--   * On by default: every new workspace opens in canvas, and so do the
--     workspaces that exist at login. Mod+g turns it off for a workspace
--     until that workspace closes (emptied and left); opened again, it is
--     back in canvas.
--   * Mod+g off and on keeps the windows in the same order. Off is not
--     dwindle (which re-sorts the windows, the focused one last) but tile
--     (lua:tile, below): dwindle-like halving splits over the same order,
--     with normal gaps. Mod+e flips the focused window's split, Mod+b / Mod+v
--     open the next window right of / below it.
--   * Survives a config reload (state kept in $XDG_RUNTIME_DIR for this
--     Hyprland instance): workspaces turned off stay off, and each workspace
--     keeps its canvas width and window order.
--
-- Used by hyprland.lua:
--   canvas.toggle()        on/off for the focused workspace     (Mod+g)
--   canvas.width(delta)    wider (+) / narrower (-) by a step   (Mod+Ctrl+Right/Left)
--   canvas.active()        is the focused workspace in canvas?
--   canvas.managed()       is the focused workspace in canvas or tile?
-- Window order: Mod+Shift+arrows move a window in canvas and tile (swapprev/next).

local M = {}

-- ── Tuning ──────────────────────────────────────────────────────────────────
local SINGLE  = 0.62     -- width of one window on a 16:9 screen, share of the width
local MAX_W   = 0.96     -- the columns never take more of the width than this
local MAX_COLS = 3       -- further windows stack in the last column
local STEP    = 0.1      -- Mod+Ctrl+Left/Right
local MIN_SCALE, MAX_SCALE = 0.5, 1.6
local GAPS_IN = 12       -- between windows while in canvas

local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- ── State: workspace id -> { on, scale, order = { stable ids }, split } ─────
-- on = false is tile. Both layouts share the order, so switching keeps it.
-- split: stable id -> "h" | "v", tile's split after that window when set by
-- Mod+e / Mod+b / Mod+v (otherwise along the longer side).
local state = {}
local rules = {}   -- workspace id -> HL.WorkspaceRule

local file = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/hypr-canvas"
local instance = os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""

local function save()
    local f = io.open(file, "w")
    if not f then return end
    f:write(instance, "\n")
    for id, s in pairs(state) do
        f:write(string.format("%d %.2f %d %s\n", id, s.scale, s.on and 1 or 0,
            table.concat(s.order, ",")))
    end
    f:close()
end

local function rule(id)
    if not rules[id] then
        rules[id] = {
            canvas = hl.workspace_rule({
                workspace = tostring(id), layout = "lua:canvas", gaps_in = GAPS_IN, enabled = false,
            }),
            tile = hl.workspace_rule({ workspace = tostring(id), layout = "lua:tile", enabled = false }),
        }
    end
    return rules[id]
end

local function apply(id, on)
    local r = rule(id)
    -- Turn the old layout's rule off first, so only one is ever enabled.
    if on then r.tile:set_enabled(false); r.canvas:set_enabled(true)
    else r.canvas:set_enabled(false); r.tile:set_enabled(true) end
end

local function set(id, on, scale, order)
    state[id] = { on = on, scale = scale or 1, order = order or {}, split = {} }
    apply(id, on)
end

-- Restore after a reload of the same Hyprland instance (a reload rebuilds Lua).
local function restore()
    if instance == "" then return end
    local f = io.open(file)
    if not f then return end
    if f:read() == instance then
        for line in f:lines() do
            local id, scale, on, ids = line:match("^(%-?%d+) ([%d.]+) ([01]) ?(%S*)$")
            if id then
                local order = {}
                for sid in ids:gmatch("[^,]+") do table.insert(order, sid) end
                set(tonumber(id), on == "1", tonumber(scale), order)
            end
        end
    end
    f:close()
end

-- ── Window order (stable across refits; new windows go after the focused) ──
local function tid(t) return t.window and tostring(t.window.stable_id) or ("#" .. t.index) end

-- Stable ids of the windows on workspace id now (closed or moved-away windows
-- are gone from it).
local function windows_on(id)
    local here = {}
    local ok, wins = pcall(hl.get_workspace_windows, id)
    if ok and wins then
        for _, w in ipairs(wins) do here[tostring(w.stable_id)] = true end
    end
    return here
end

-- The order is kept for every window still on the workspace, even one that is
-- missing from this layout pass: switching layouts (Mod+g) hands the windows
-- over one at a time, and forgetting them then would reshuffle the canvas.
local function ordered(s, targets, id)
    local before = table.concat(s.order, ",")
    local by_id, keep = {}, {}
    for _, t in ipairs(targets) do by_id[tid(t)] = t end
    local here = id and windows_on(id) or {}
    for _, sid in ipairs(s.order) do
        if by_id[sid] or here[sid] then table.insert(keep, sid) end
    end
    local focus
    for i, sid in ipairs(keep) do
        local t = by_id[sid]
        if t and t.window and t.window.active then focus = i end
    end
    for _, t in ipairs(targets) do
        local sid = tid(t)
        local known = false
        for _, k in ipairs(keep) do if k == sid then known = true break end end
        if not known then
            local at = focus and focus + 1 or #keep + 1
            table.insert(keep, at, sid)
            focus = at
        end
    end
    s.order = keep
    if table.concat(keep, ",") ~= before then save() end
    local out = {}
    for _, sid in ipairs(keep) do
        if by_id[sid] then table.insert(out, by_id[sid]) end
    end
    return out
end

local function workspace_of(targets)
    for _, t in ipairs(targets) do
        local w = t.window
        if w and w.workspace and w.workspace.id then return w.workspace.id end
    end
end

-- ── Geometry ────────────────────────────────────────────────────────────────
local function recalculate(ctx)
    local n = #ctx.targets
    if n == 0 then return end
    local id = workspace_of(ctx.targets)
    local s = id and state[id] or { scale = 1, order = {} }
    local targets = ordered(s, ctx.targets, id)

    local A = ctx.area
    local aspect = A.w / A.h
    -- Portrait or squarish screens: one column, windows stacked.
    local cols = aspect < 1.2 and 1 or math.min(n, MAX_COLS)

    -- One window's share of the width, narrower the wider the screen; more
    -- columns take more, growing less with each one.
    local single = clamp(SINGLE * (16 / 9) / aspect, 0.35, 0.9)
    local wfrac = clamp(single * s.scale * math.sqrt(cols), 0.3, MAX_W)
    if aspect < 1.2 then wfrac = clamp(0.92 * s.scale, 0.5, MAX_W) end

    local w = math.floor(A.w * wfrac)
    local mx = (A.w - w) / 2
    -- Top/bottom margin: half the side margin, between 3% and 8% of the height.
    local my = clamp(mx / 2, A.h * 0.03, A.h * 0.08)
    local h = math.floor(A.h - 2 * my)
    local x0, y0 = math.floor(A.x + mx), math.floor(A.y + my)

    local cw = w / cols
    local stacked = n - cols + 1         -- windows in the last column
    for i, t in ipairs(targets) do
        local col = math.min(i, cols)
        local box = { x = math.floor(x0 + (col - 1) * cw), y = y0, w = math.floor(cw), h = h }
        if col == cols and stacked > 1 then
            local row = i - cols + 1
            local rh = h / stacked
            box.y = math.floor(y0 + (row - 1) * rh)
            box.h = math.floor(rh)
        end
        t:place(box)
    end
end

-- Trade places with the next / previous window that is in the layout.
local function swap(s, ctx, delta, id)
    local targets = ordered(s, ctx.targets, id)
    local pos = {}   -- position in targets -> index in s.order
    for i, t in ipairs(targets) do
        local sid = tid(t)
        for k, o in ipairs(s.order) do if o == sid then pos[i] = k break end end
    end
    for i, t in ipairs(targets) do
        if t.window and t.window.active then
            local a, b = pos[i], pos[i + delta]
            if a and b then s.order[a], s.order[b] = s.order[b], s.order[a] end
            return
        end
    end
end

hl.layout.register("canvas", {
    recalculate = recalculate,
    layout_msg = function(ctx, msg)
        local id = workspace_of(ctx.targets)
        local s = id and state[id]
        if not s then return true end
        local cmd, arg = msg:match("^(%S+)%s*(%S*)")
        if cmd == "swapnext" then swap(s, ctx, 1, id)
        elseif cmd == "swapprev" then swap(s, ctx, -1, id)
        elseif cmd == "width" then
            s.scale = clamp(s.scale + (tonumber(arg) or 0), MIN_SCALE, MAX_SCALE)
        end
        save()
        -- Anything else (dwindle's preselect, togglesplit) means nothing here.
        return true
    end,
})

-- ── Tile: canvas off ────────────────────────────────────────────────────────
-- Like dwindle: each window takes half of what is left, split along the
-- longer side (or as set with Mod+e / b / v); the last takes the rest.
local function split_dir(s, sid, box)
    return (s.split[sid]) or (box.w >= box.h and "h" or "v")
end

local function tile(ctx)
    local n = #ctx.targets
    if n == 0 then return end
    local id = workspace_of(ctx.targets)
    local s = id and state[id] or { order = {}, split = {} }
    local targets = ordered(s, ctx.targets, id)
    local A = ctx.area
    local r = { x = A.x, y = A.y, w = A.w, h = A.h }
    for i, t in ipairs(targets) do
        if i == n then
            t:place({ x = math.floor(r.x), y = math.floor(r.y), w = math.floor(r.w), h = math.floor(r.h) })
        elseif split_dir(s, tid(t), r) == "h" then
            local w = r.w / 2
            t:place({ x = math.floor(r.x), y = math.floor(r.y), w = math.floor(w), h = math.floor(r.h) })
            r = { x = r.x + w, y = r.y, w = r.w - w, h = r.h }
        else
            local h = r.h / 2
            t:place({ x = math.floor(r.x), y = math.floor(r.y), w = math.floor(r.w), h = math.floor(h) })
            r = { x = r.x, y = r.y + h, w = r.w, h = r.h - h }
        end
    end
end

-- The split a window controls: its own, or for the last window the one
-- before it (where it was split off), as dwindle's togglesplit does.
local function split_of(s, targets)
    for i, t in ipairs(targets) do
        if t.window and t.window.active then
            local k = math.min(i, #targets - 1)
            if k >= 1 then return targets[k], k end
            return
        end
    end
end

hl.layout.register("tile", {
    recalculate = tile,
    layout_msg = function(ctx, msg)
        local id = workspace_of(ctx.targets)
        local s = id and state[id]
        if not s then return true end
        local cmd, arg = msg:match("^(%S+)%s*(%S*)")
        if cmd == "swapnext" then swap(s, ctx, 1, id)
        elseif cmd == "swapprev" then swap(s, ctx, -1, id)
        elseif cmd == "togglesplit" then
            local targets = ordered(s, ctx.targets, id)
            local t = split_of(s, targets)
            if t then
                -- The area that split cuts: replay the splits before it.
                local A = ctx.area
                local r = { w = A.w, h = A.h }
                for _, u in ipairs(targets) do
                    if u == t then break end
                    if split_dir(s, tid(u), r) == "h" then r.w = r.w / 2 else r.h = r.h / 2 end
                end
                s.split[tid(t)] = split_dir(s, tid(t), r) == "h" and "v" or "h"
            end
        elseif cmd == "preselect" then
            -- New windows open right after the focused one: set its split.
            local targets = ordered(s, ctx.targets, id)
            for _, t in ipairs(targets) do
                if t.window and t.window.active then
                    s.split[tid(t)] = (arg == "d" or arg == "u") and "v" or "h"
                end
            end
        end
        return true
    end,
})

-- ── API for hyprland.lua ────────────────────────────────────────────────────
local function focused_id()
    local ws = hl.get_active_workspace()
    if ws and not ws.special and ws.id then return ws.id end
end

function M.active()
    local id = focused_id()
    return id ~= nil and state[id] ~= nil and state[id].on
end

function M.managed()
    local id = focused_id()
    return id ~= nil and state[id] ~= nil
end

-- Off keeps the order and width for the next time it is turned on.
function M.toggle()
    local id = focused_id()
    if not id then return end
    local s = state[id]
    if s then
        s.on = not s.on
        apply(id, s.on)
    else
        set(id, true)
    end
    save()
end

function M.width(sign)
    if M.active() then hl.dispatch(hl.dsp.layout("width " .. (sign * STEP))) end
end

-- ── On by default ───────────────────────────────────────────────────────────
-- Normal workspaces only (id 1 and up): not special ones like the scratchpad.
-- A workspace that opens is new, so it starts fresh in canvas even if the
-- last one with its number was turned off. Events pass an HL.Workspace.
local function default_on(ws)
    if not ws or ws.special then return end
    local id = ws.id
    if not id or id < 1 then return end
    if not (state[id] and state[id].on) then
        set(id, true)
        save()
    end
end

hl.on("workspace.created", default_on)
-- At login the first workspace can exist before this file is read.
hl.on("hyprland.start", function()
    for _, ws in ipairs(hl.get_workspaces()) do default_on(ws) end
end)

restore()
return M
