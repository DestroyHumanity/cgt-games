-- GAMES: chess vs bot, 2048, carrom, billiards, connect four,
-- checkers, reversi, minesweeper, snake, ludo,
-- tetris, battleship, memory match, rocket run and land tycoon, as a script of their own (CGT Lua API V1.53).
-- Run in Developer Menu > Executor. Chat commands: /chess  /2048  /carrom  /pool  /connect4
-- /checkers  /reversi  /mines  /snake  /ludo
-- /tetris  /battleship  /memory  /rocket  /tycoon  /games  /stopgames
-- No bets and no locks: the games send nothing to the server.

local running = true
local hooks, queue = {}, {}
local commands, extras = {}, {}
local guiOpen = true -- the small game menu (window "panel")

local function say(text) LogToConsole("`8[`9Games`8]`6 " .. text) end
local function post(fn) queue[#queue + 1] = fn end
local function on(event, name, fn)
    Script.On(event, name, fn)
    hooks[#hooks + 1] = {event, name}
end

-- Winner celebration for every game. It remembers the last board drawn, so it can
-- animate confetti on top of it. (Land Tycoon has its own winner screen.)
local Render, UI = Render, UI
do
    local realRender, realUI = Render, UI
    local frame, building, party, lastStatus, records = nil, {}, nil, {}, {}
    local TINTS = {{40, 130, 240}, {225, 55, 70}, {40, 170, 90}, {240, 175, 30}, {180, 90, 220}}

    local function show(now)
        local box = frame.box
        local x, y, w, h = box[1], box[2], box[3] - box[1], box[4] - box[2]
        local age = (now - party.start) / 1000
        if age < 6 then
            for n = 0, 69 do
                local px = x + (n * 0.0731 % 1) * w + math.sin(age * 2.5 + n) * 6
                local py = y + ((n * 0.1618 + age * (0.2 + n % 5 * 0.04)) % 1) * h
                local a = age * (3 + n % 4) + n
                local dx, dy, c = math.cos(a) * 5, math.sin(a) * 5, TINTS[n % 5 + 1]
                realRender.Line({x = px - dx, y = py - dy, x2 = px + dx, y2 = py + dy, thickness = 5,
                    r = c[1], g = c[2], b = c[3], a = 255})
            end
            local grow = 1 - (1 - math.min(1, age / 0.4)) ^ 3
            local cx, cy, half = x + w / 2, y + h * 0.3, 90 * grow
            realRender.Rect({x = cx - half - 3, y = cy - 21, x2 = cx + half + 3, y2 = cy + 21, filled = true,
                r = 236, g = 184, b = 50, a = 255})
            realRender.Rect({x = cx - half, y = cy - 18, x2 = cx + half, y2 = cy + 18, filled = true,
                r = 30, g = 34, b = 52, a = 255})
            if grow > 0.8 then
                realRender.Text({x = math.floor(cx - #party.title * 4), y = math.floor(cy - 7), text = party.title,
                    r = 255, g = 240, b = 150})
            end
        end
    end
    local function replay(now)
        realRender.Begin()
        for _, op in ipairs(frame) do op[1](op[2]) end
        if party then show(now) end
        realRender.Present()
    end

    local function record(name)
        return function(props)
            local draw = realRender[name]
            building[#building + 1] = {draw, props}
            draw(props)
        end
    end
    Render = setmetatable({
        Begin = function() building = {} realRender.Begin() end,
        Rect = record("Rect"), Circle = record("Circle"), Line = record("Line"), Text = record("Text"),
        Present = function()
            local box = {math.huge, math.huge, -math.huge, -math.huge}
            for _, op in ipairs(building) do
                local p = op[2]
                if p.x2 and p.y2 then
                    box[1], box[2] = math.min(box[1], p.x, p.x2), math.min(box[2], p.y, p.y2)
                    box[3], box[4] = math.max(box[3], p.x, p.x2), math.max(box[4], p.y, p.y2)
                end
            end
            frame, building = building, {}
            frame.box = box
            if party then show(Script.GetTime()) end
            realRender.Present()
        end,
        Clear = function() frame, party = nil, nil realRender.Clear() end,
    }, {__index = realRender})

    local function titleFor(id, text)
        if id == "tycoon_status" then return nil end
        if text:find("You win") then return "YOU WIN!" end
        if text:find("made 2048") then return "YOU MADE 2048!" end
        if text:find("Bot wins") then return "BOT WINS!" end
        local name = text:match("(%a+) %(bot%) wins")
        if name then return name:upper() .. " WINS!" end
        -- solo games: celebrate a new best score
        if text:find("^Crashed") or text:find("^Game over!") then
            local score, best = tonumber(text:match("Score (%d+)")), tonumber(text:match("Best:? (%d+)"))
            if score and score > 0 and score == best and score > (records[id] or 0) then
                records[id] = score
                return "NEW BEST: " .. score
            end
        end
    end
    UI = setmetatable({
        Set = function(id, props)
            realUI.Set(id, props)
            local text = props and props.text
            if type(id) ~= "string" or type(text) ~= "string" or not id:find("_status$") then return end
            if text == lastStatus[id] then return end
            lastStatus[id] = text
            local title = titleFor(id, text)
            if title then party = {id = id, title = title, start = Script.GetTime()}
            elseif party and party.id == id and party.title ~= "YOU MADE 2048!" then party = nil end
        end,
    }, {__index = realUI})

    extras.ticks = {}
    extras.ticks.party = function()
        if not party or not frame then return end
        local now = Script.GetTime()
        if now - party.start >= 6000 then
            party = nil
            replay(now) -- leave a clean board behind
            return
        end
        extras.fastUntil = now + 100
        replay(now)
    end
end

---------------------------------------------------------------------------
-- Chess vs bot (/chess). Just a game: no bets, no locks, nothing is sent to the server.
-- Pick White or Black in the window. White moves first; your side is at the bottom.
---------------------------------------------------------------------------
do
    local VALUE = {p = 100, n = 320, b = 330, r = 500, q = 900, k = 0}
    local KNIGHT = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}}
    local DIAG = {{1, 1}, {1, -1}, {-1, 1}, {-1, -1}}
    local LINE = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}}
    local ALL = {{1, 1}, {1, -1}, {-1, 1}, {-1, -1}, {1, 0}, {-1, 0}, {0, 1}, {0, -1}}

    -- square = row * 8 + col + 1, row 0 is Black's back rank. side: 1 = White, -1 = Black.
    local function newGame()
        local g = {side = 1, castle = {K = true, Q = true, k = true, q = true}, ep = 0, half = 0}
        local rows = {"rnbqkbnr", "pppppppp", "........", "........", "........", "........", "PPPPPPPP", "RNBQKBNR"}
        for r = 1, 8 do
            for c = 1, 8 do g[(r - 1) * 8 + c] = rows[r]:sub(c, c) end
        end
        return g
    end
    local function colorOf(p)
        if p == "." then return 0 end
        return p == p:upper() and 1 or -1
    end
    local function at(r, c)
        if r >= 0 and r < 8 and c >= 0 and c < 8 then return r * 8 + c + 1 end
    end

    local function attacked(g, sq, by)
        local r, c = (sq - 1) // 8, (sq - 1) % 8
        local function is(i, a, b)
            if not i then return false end
            local p = g[i]
            if colorOf(p) ~= by then return false end
            p = p:lower()
            return p == a or p == b
        end
        if is(at(r + by, c - 1), "p") or is(at(r + by, c + 1), "p") then return true end
        for _, d in ipairs(KNIGHT) do if is(at(r + d[1], c + d[2]), "n") then return true end end
        for _, d in ipairs(ALL) do if is(at(r + d[1], c + d[2]), "k") then return true end end
        local function ray(dirs, a)
            for _, d in ipairs(dirs) do
                local y, x = r + d[1], c + d[2]
                while at(y, x) do
                    local i = at(y, x)
                    if g[i] ~= "." then
                        if is(i, a, "q") then return true end
                        break
                    end
                    y, x = y + d[1], x + d[2]
                end
            end
            return false
        end
        return ray(DIAG, "b") or ray(LINE, "r")
    end
    local function inCheck(g, side)
        local king = side == 1 and "K" or "k"
        for i = 1, 64 do
            if g[i] == king then return attacked(g, i, -side) end
        end
        return false
    end

    local function pseudo(g)
        local out, side = {}, g.side
        local function add(f, t, kind) out[#out + 1] = {f = f, t = t, kind = kind} end
        for i = 1, 64 do
            local p = g[i]
            if colorOf(p) == side then
                local r, c, k = (i - 1) // 8, (i - 1) % 8, p:lower()
                if k == "p" then
                    local d, start = -side, side == 1 and 6 or 1
                    local one = at(r + d, c)
                    if one and g[one] == "." then
                        add(i, one)
                        local two = at(r + 2 * d, c)
                        if r == start and g[two] == "." then add(i, two, "double") end
                    end
                    for _, dc in ipairs({-1, 1}) do
                        local t = at(r + d, c + dc)
                        if t then
                            if colorOf(g[t]) == -side then add(i, t)
                            elseif t == g.ep then add(i, t, "ep") end
                        end
                    end
                elseif k == "n" or k == "k" then
                    for _, d in ipairs(k == "n" and KNIGHT or ALL) do
                        local t = at(r + d[1], c + d[2])
                        if t and colorOf(g[t]) ~= side then add(i, t) end
                    end
                    if k == "k" then
                        local home = side == 1 and 56 or 0 -- index before the a-file square
                        local rook = side == 1 and "R" or "r"
                        if i == home + 5 and not attacked(g, i, -side) then
                            if g.castle[side == 1 and "K" or "k"] and g[home + 8] == rook and g[home + 6] == "."
                                and g[home + 7] == "." and not attacked(g, home + 6, -side) then
                                add(i, home + 7, "short")
                            end
                            if g.castle[side == 1 and "Q" or "q"] and g[home + 1] == rook and g[home + 2] == "."
                                and g[home + 3] == "." and g[home + 4] == "." and not attacked(g, home + 4, -side) then
                                add(i, home + 3, "long")
                            end
                        end
                    end
                else
                    for _, d in ipairs(k == "b" and DIAG or k == "r" and LINE or ALL) do
                        local y, x = r + d[1], c + d[2]
                        while at(y, x) do
                            local t = at(y, x)
                            if colorOf(g[t]) == side then break end
                            add(i, t)
                            if g[t] ~= "." then break end
                            y, x = y + d[1], x + d[2]
                        end
                    end
                end
            end
        end
        return out
    end

    local CORNER = {[57] = "Q", [64] = "K", [1] = "q", [8] = "k"}
    -- Returns a new position; the old one is not touched. Pawns always promote to a queen.
    local function apply(g, m)
        local n = {side = -g.side, ep = 0,
            castle = {K = g.castle.K, Q = g.castle.Q, k = g.castle.k, q = g.castle.q}}
        for i = 1, 64 do n[i] = g[i] end
        local p = n[m.f]
        n.half = (p:lower() == "p" or n[m.t] ~= ".") and 0 or g.half + 1
        n[m.t], n[m.f] = p, "."
        if m.kind == "double" then n.ep = (m.f + m.t) // 2
        elseif m.kind == "ep" then n[m.t + 8 * g.side] = "."
        elseif m.kind == "short" then n[m.t - 1], n[m.t + 1] = n[m.t + 1], "."
        elseif m.kind == "long" then n[m.t + 1], n[m.t - 2] = n[m.t - 2], "." end
        if p == "P" and m.t <= 8 then n[m.t] = "Q" elseif p == "p" and m.t > 56 then n[m.t] = "q" end
        if p == "K" then n.castle.K, n.castle.Q = false, false
        elseif p == "k" then n.castle.k, n.castle.q = false, false end
        if CORNER[m.f] then n.castle[CORNER[m.f]] = false end
        if CORNER[m.t] then n.castle[CORNER[m.t]] = false end
        return n
    end
    local function legal(g)
        local out = {}
        for _, m in ipairs(pseudo(g)) do
            if not inCheck(apply(g, m), g.side) then out[#out + 1] = m end
        end
        return out
    end

    -- Bot: alpha-beta search. Yields now and then so the game does not freeze.
    local nodes = 0
    local function breathe()
        nodes = nodes + 1
        if nodes % 300 == 0 then Sleep(0) end
    end
    local function evaluate(g)
        local s = 0
        for i = 1, 64 do
            local p = g[i]
            if p ~= "." then
                local col, k = colorOf(p), p:lower()
                local r, c = (i - 1) // 8, (i - 1) % 8
                local v = VALUE[k]
                local center = 6 - math.floor(math.abs(3.5 - r) + math.abs(3.5 - c))
                if k == "n" or k == "b" then v = v + center * 6
                elseif k == "p" then v = v + (col == 1 and 6 - r or r - 1) * 6 + center * 2 end
                s = s + col * v
            end
        end
        return s * g.side
    end
    local function ordered(g, moves)
        for _, m in ipairs(moves) do
            m.score = g[m.t] ~= "." and 10 * VALUE[g[m.t]:lower()] - VALUE[g[m.f]:lower()] + 1000 or 0
        end
        table.sort(moves, function(a, b) return a.score > b.score end)
        return moves
    end
    local function quiet(g, alpha, beta, depth) -- finish capture sequences before judging
        breathe()
        local stand = evaluate(g)
        if stand >= beta then return beta end
        if stand > alpha then alpha = stand end
        if depth == 0 then return alpha end
        for _, m in ipairs(ordered(g, pseudo(g))) do
            if g[m.t] ~= "." then
                local n = apply(g, m)
                if not inCheck(n, g.side) then
                    local s = -quiet(n, -beta, -alpha, depth - 1)
                    if s >= beta then return beta end
                    if s > alpha then alpha = s end
                end
            end
        end
        return alpha
    end
    local function search(g, depth, alpha, beta)
        if depth == 0 then return quiet(g, alpha, beta, 4) end
        breathe()
        local any = false
        for _, m in ipairs(ordered(g, pseudo(g))) do
            local n = apply(g, m)
            if not inCheck(n, g.side) then
                any = true
                local s = -search(n, depth - 1, -beta, -alpha)
                if s >= beta then return beta end
                if s > alpha then alpha = s end
            end
        end
        if not any then return inCheck(g, g.side) and -100000 - depth or 0 end
        return alpha
    end
    local function botMove(g, level)
        local best, bestScore = nil, -math.huge
        for _, m in ipairs(ordered(g, legal(g))) do
            local s = -search(apply(g, m), level - 1, -math.huge, -bestScore)
            if level == 1 then s = s + math.random(-60, 60) end -- easy makes mistakes
            if s > bestScore then best, bestScore = m, s end
        end
        return best
    end

    -- Window
    local game, moves, selected, last, history, seen = newGame(), nil, nil, nil, {}, {}
    local level, thinking, over, gameId, status = 2, false, false, 0, "Your move."
    local built, shown = false, false
    local human = 1 -- 1 = you play White, -1 = Black
    local function view(i) return human == 1 and i or 65 - i end -- turns the board round for Black
    local function squareName(i) return string.char(97 + (i - 1) % 8) .. (8 - (i - 1) // 8) end
    local function key(g)
        return table.concat(g) .. g.side .. g.ep ..
            tostring(g.castle.K) .. tostring(g.castle.Q) .. tostring(g.castle.k) .. tostring(g.castle.q)
    end
    -- Piece shapes on a 40x40 grid: P = polygon {x,y,...}, C = circle {x,y,r}
    local SHAPES = {
        p = {{"C", 20, 12, 6}, {"P", 15, 17, 25, 17, 25, 20, 15, 20}, {"P", 17, 20, 23, 20, 27, 31, 13, 31},
             {"P", 11, 31, 29, 31, 31, 37, 9, 37}},
        r = {{"P", 9, 6, 14, 6, 14, 10, 17, 10, 17, 6, 23, 6, 23, 10, 26, 10, 26, 6, 31, 6, 31, 14, 9, 14},
             {"P", 13, 14, 27, 14, 28, 29, 12, 29}, {"P", 10, 29, 30, 29, 30, 32, 10, 32},
             {"P", 7, 32, 33, 32, 33, 37, 7, 37}},
        n = {{"P", 16, 3, 19, 7, 27, 10, 32, 18, 33, 31, 13, 31, 14, 25, 21, 19, 17, 18, 11, 23, 6, 20, 7, 16, 13, 8},
             {"P", 11, 31, 33, 31, 34, 37, 10, 37}},
        b = {{"C", 20, 5, 3}, {"P", 20, 8, 26, 15, 28, 21, 25, 27, 15, 27, 12, 21, 14, 15},
             {"P", 14, 27, 26, 27, 27, 31, 13, 31}, {"P", 9, 32, 31, 32, 33, 37, 7, 37}},
        q = {{"C", 5, 11, 3}, {"C", 12, 7, 3}, {"C", 20, 5, 3}, {"C", 28, 7, 3}, {"C", 35, 11, 3},
             {"P", 5, 12, 12, 21, 12, 8, 17, 20, 20, 6, 23, 20, 28, 8, 28, 21, 35, 12, 30, 28, 10, 28},
             {"P", 11, 28, 29, 28, 30, 32, 10, 32}, {"P", 8, 32, 32, 32, 33, 37, 7, 37}},
        k = {{"P", 18, 2, 22, 2, 22, 5, 25, 5, 25, 9, 22, 9, 22, 14, 18, 14, 18, 9, 15, 9, 15, 5, 18, 5},
             {"C", 12, 20, 7}, {"C", 28, 20, 7}, {"C", 20, 18, 6},
             {"P", 6, 21, 34, 21, 29, 32, 11, 32}, {"P", 9, 32, 31, 32, 32, 37, 8, 37}},
    }
    -- thin lines drawn on the black pieces so they are readable
    local DETAIL = {
        r = {{13, 15, 27, 15}, {11, 30, 29, 30}}, n = {{13, 32, 31, 32}, {13, 15, 15, 14}},
        b = {{20, 13, 20, 21}, {16, 17, 24, 17}, {14, 29, 26, 29}}, q = {{12, 30, 28, 30}},
        k = {{11, 30, 29, 30}}, p = {},
    }
    local function inside(shape, x, y)
        if shape[1] == "C" then return (x - shape[2]) ^ 2 + (y - shape[3]) ^ 2 <= shape[4] ^ 2 end
        local hit, n = false, (#shape - 1) // 2
        local j = n
        for i = 1, n do
            local xi, yi, xj, yj = shape[2 * i], shape[2 * i + 1], shape[2 * j], shape[2 * j + 1]
            if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then hit = not hit end
            j = i
        end
        return hit
    end
    -- Turns a mask into as few rectangles as possible {x1, y1, x2, y2}.
    local function toRects(mask)
        local rects, open = {}, {}
        for y = 0, 40 do
            local now, x = {}, 0
            while x < 40 do
                if mask[y * 40 + x] and y < 40 then
                    local a = x
                    while x < 40 and mask[y * 40 + x] do x = x + 1 end
                    local k = a * 100 + x
                    now[k] = open[k] or {a, y, x, y}
                    now[k][4] = y + 1
                    open[k] = nil
                else
                    x = x + 1
                end
            end
            for _, r in pairs(open) do rects[#rects + 1] = r end
            open = now
        end
        return rects
    end
    local cache = {}
    local function pieceRects(kind)
        if cache[kind] then return cache[kind] end
        local fill, edge = {}, {}
        for y = 0, 39 do
            for x = 0, 39 do
                for _, sh in ipairs(SHAPES[kind]) do
                    if inside(sh, x + 0.5, y + 0.5) then fill[y * 40 + x] = true break end
                end
            end
        end
        for y = 0, 39 do
            for x = 0, 39 do
                if fill[y * 40 + x] then
                    for dy = -1, 1 do
                        for dx = -1, 1 do edge[(y + dy) * 40 + x + dx] = true end
                    end
                end
            end
        end
        cache[kind] = {fill = toRects(fill), edge = toRects(edge)}
        return cache[kind]
    end

    local LIGHT, DARK = {238, 238, 210}, {118, 150, 86}
    local board -- {x, y, sq} in screen pixels
    local BAR = 24
    local function box(x1, y1, x2, y2, c, a)
        Render.Rect({x = x1, y = y1, x2 = x2, y2 = y2, filled = true, r = c[1], g = c[2], b = c[3], a = a or 255})
    end
    local function drawRects(list, ox, oy, u, c)
        for _, r in ipairs(list) do
            box(math.floor(ox + r[1] * u), math.floor(oy + r[2] * u), math.floor(ox + r[3] * u), math.floor(oy + r[4] * u), c)
        end
    end
    local function drawPiece(p, ox, oy, sq)
        local u, kind = sq / 40, p:lower()
        local rects = pieceRects(kind)
        local white = colorOf(p) == 1
        drawRects(rects.edge, ox, oy, u, {50, 50, 50})
        drawRects(rects.fill, ox, oy, u, white and {255, 255, 255} or {56, 56, 56})
        if not white then
            for _, l in ipairs(DETAIL[kind]) do
                Render.Line({x = ox + l[1] * u, y = oy + l[2] * u, x2 = ox + l[3] * u, y2 = oy + l[4] * u,
                    thickness = math.max(1, u), r = 200, g = 200, b = 200, a = 255})
            end
        end
    end
    local function refresh()
        if not built then return end
        UI.Set("chess_status", {text = status})
        if not shown then return end
        local targets = {}
        if selected then
            for _, m in ipairs(moves) do if m.f == selected then targets[m.t] = true end end
        end
        local sq = board.sq
        Render.Begin()
        for i = 1, 64 do
            local r, c = (view(i) - 1) // 8, (view(i) - 1) % 8 -- place on screen
            local x, y = board.x + c * sq, board.y + r * sq
            local light = (r + c) % 2 == 0
            local color = light and LIGHT or DARK
            if i == selected or (last and (i == last.f or i == last.t)) then
                color = light and {246, 246, 130} or {186, 202, 68}
            end
            box(x, y, x + sq, y + sq, color)
            local ink = light and DARK or LIGHT
            if c == 0 then Render.Text({x = x + 2, y = y + 1, text = tostring(8 - (i - 1) // 8), r = ink[1], g = ink[2], b = ink[3]}) end
            if r == 7 then
                Render.Text({x = x + sq - 9, y = y + sq - 15, text = string.char(97 + (i - 1) % 8), r = ink[1], g = ink[2], b = ink[3]})
            end
            if game[i] ~= "." then drawPiece(game[i], x, y, sq) end
            if targets[i] then
                local capture = game[i] ~= "."
                Render.Circle({x = x + sq / 2, y = y + sq / 2, radius = capture and sq * 0.45 or sq * 0.16,
                    filled = not capture, thickness = math.max(2, sq * 0.08), r = 0, g = 0, b = 0, a = 70})
            end
        end
        -- handle bar above the board
        box(board.x, board.y - BAR, board.x + sq * 8, board.y, {60, 60, 55})
        Render.Text({x = board.x + 8, y = board.y - BAR + 4, text = "Chess  -  drag to move", r = 238, g = 238, b = 210})
        Render.Present()
    end
    -- Sets the result text if the game is finished.
    local function judge()
        moves = legal(game)
        local k = key(game)
        seen[k] = (seen[k] or 0) + 1
        local rest = {}
        for i = 1, 64 do
            local p = game[i]:lower()
            if p ~= "." and p ~= "k" then rest[#rest + 1] = p end
        end
        if #moves == 0 then
            if inCheck(game, game.side) then
                status = game.side == human and "Checkmate. Bot wins." or "Checkmate. You win!"
            else status = "Stalemate. Draw." end
        elseif game.half >= 100 then status = "Draw (50-move rule)."
        elseif seen[k] >= 3 then status = "Draw (position repeated 3 times)."
        elseif #rest == 0 or (#rest == 1 and (rest[1] == "b" or rest[1] == "n")) then
            status = "Draw (not enough pieces)."
        else
            status = (game.side == human and "Your move." or "Bot is thinking...") ..
                (inCheck(game, game.side) and "  CHECK!" or "")
            return
        end
        over = true
    end
    local function play(m)
        history[#history + 1] = {game = game, last = last}
        game, last, selected = apply(game, m), m, nil
        judge()
    end
    local function askBot()
        thinking = true
        local id = gameId
        post(function()
            Sleep(150) -- let your move appear first
            if id ~= gameId then return end
            local m = botMove(game, level)
            if id ~= gameId or not m then return end -- reset while thinking
            play(m)
            thinking = false
            if not over then status = status .. "  Bot played " .. squareName(m.f) .. "-" .. squareName(m.t) end
            refresh()
        end)
    end
    local function reset()
        gameId = gameId + 1
        game, selected, last, history, seen = newGame(), nil, nil, {}, {}
        thinking, over = false, false
        status = human == 1 and "New game. You are White. Your move." or "New game. You are Black. Bot is thinking..."
        moves = legal(game)
        seen[key(game)] = 1
        refresh()
        if human == -1 then askBot() end -- White moves first
    end
    local function undo() -- takes back your last move and the bot's reply
        if thinking then return end
        local canUndo = false
        for _, h in ipairs(history) do
            if h.game.side == human then canUndo = true end
        end
        if not canUndo then return end
        local target
        repeat
            target = table.remove(history)
            if target then
                local k = key(game)
                if seen[k] then seen[k] = seen[k] - 1 end
                game, last = target.game, target.last
            end
        until not target or game.side == human
        if not target then return end
        selected, over, moves, status = nil, false, legal(game), "Move taken back. Your move."
        refresh()
    end
    local function click(i)
        if thinking or over or game.side ~= human then return end
        if selected then
            for _, m in ipairs(moves) do
                if m.f == selected and m.t == i then
                    play(m)
                    refresh()
                    if not over then askBot() end
                    return
                end
            end
        end
        selected = (colorOf(game[i]) == human and selected ~= i) and i or nil
        refresh()
    end

    local PANEL_W = 230
    -- Keeps the board (and its handle bar) inside the screen.
    local function place(x, y)
        local screen = Client.GetScreen()
        local side = board.sq * 8
        board.x = math.floor(math.max(0, math.min(x, screen.width - side)))
        board.y = math.floor(math.max(BAR, math.min(y, screen.height - side)))
    end
    -- The control window follows the board: right side if it fits, otherwise left side.
    local function panelSpot()
        local screen = Client.GetScreen()
        local x = board.x + board.sq * 8 + 10
        if x + PANEL_W > screen.width then x = math.max(0, board.x - PANEL_W - 10) end
        return x, board.y
    end
    local function layout()
        local screen = Client.GetScreen()
        local size = math.min(screen.height * 0.86 - BAR, screen.width - PANEL_W - 30)
        local sq = math.max(16, math.floor(size / 8))
        if board then -- keep where you left it
            board.sq = sq
            place(board.x, board.y)
        else
            board = {sq = sq}
            place((screen.width - sq * 8 - PANEL_W - 10) / 2, (screen.height - sq * 8 + BAR) / 2)
        end
    end
    local function build()
        built = true
        local wx, wy = panelSpot()
        UI.Window("chess", {title = "Chess vs Bot", x = wx, y = wy, width = PANEL_W, height = 295})
        UI.Text("chess_status", {parent = "chess", text = status})
        UI.Combo("chess_level", {parent = "chess", text = "Level", items = "Easy|Normal|Hard", value = level})
        UI.Combo("chess_side", {parent = "chess", text = "You play", items = "White|Black", value = human == 1 and 1 or 2})
        UI.Button("chess_new", {parent = "chess", text = "New game"})
        UI.Button("chess_undo", {parent = "chess", text = "Undo"})
        UI.Button("chess_close", {parent = "chess", text = "Close board"})
    end
    local hidPanel = false
    local function setShown(v)
        if v and extras.close2048 then extras.close2048() end -- one board at a time
        if v and extras.closeCarrom then extras.closeCarrom() end
        if v and extras.closePool then extras.closePool() end
        if v and extras.closeC4 then extras.closeC4() end
        if v and extras.closeMore then extras.closeMore() end
        if not v and not shown then return end
        shown = v
        extras.chessOpen = v
        if not v then Render.Clear() end
        if v then
            layout()
            if not built then
                moves = legal(game)
                seen[key(game)] = seen[key(game)] or 1
                build()
            end
            hidPanel = guiOpen
            if guiOpen then guiOpen = false UI.Set("panel", {visible = false}) end
        elseif hidPanel then
            guiOpen, hidPanel = true, false
            UI.Set("panel", {visible = true})
        end
        local wx, wy = panelSpot()
        UI.Set("chess", {visible = v, x = wx, y = wy})
        refresh()
    end
    extras.closeChess = function() setShown(false) end
    commands.chess = function() post(function() setShown(not shown) end) end

    local okI, ptr = pcall(Input.GetTypes)
    if not okI or type(ptr) ~= "table" then ptr = {} end
    -- A short tap picks a square. Press and slide (board or top bar) to move the board.
    local down, redrawQueued = nil, false
    local function redrawSoon()
        if redrawQueued then return end -- at most one redraw waiting
        redrawQueued = true
        post(function()
            redrawQueued = false
            if shown then refresh() end
        end)
    end
    on("OnInput", "proxy_chessboard", function(kind, x, y, finger)
        if not shown or not ptr.PointerDown then return end
        local side = board.sq * 8
        if kind == ptr.PointerDown then
            if x >= board.x and x < board.x + side and y >= board.y - BAR and y < board.y + side then
                down = {x = x, y = y, bx = board.x, by = board.y, f = finger, moved = false}
            end
        elseif down and finger == down.f and (kind == ptr.PointerDrag or kind == ptr.PointerUp) then
            local dx, dy = x - down.x, y - down.y
            if dx * dx + dy * dy > 144 then down.moved = true end
            if down.moved then
                place(down.bx + dx, down.by + dy)
                redrawSoon()
            end
            if kind ~= ptr.PointerUp then return end
            local d = down
            down = nil
            if d.moved then
                post(function()
                    local wx, wy = panelSpot()
                    UI.Set("chess", {x = wx, y = wy})
                end)
            elseif d.y >= board.y then
                local c, r = math.floor((d.x - board.x) / board.sq), math.floor((d.y - board.y) / board.sq)
                if c >= 0 and c < 8 and r >= 0 and r < 8 then
                    post(function() if shown then click(view(r * 8 + c + 1)) end end)
                end
            end
        end
    end)
    -- While the board is open, taps on it must not punch or place blocks in the world.
    on("OnSendPacketRaw", "proxy_chessguard", function(p)
        return shown and p.type == 3
    end)

    on("OnUI", "proxy_chess", function(id, event, value)
        if type(id) ~= "string" then return end
        if id == "chess" and event == "close" then
            post(function() setShown(false) end)
        elseif event == "click" then
            if id == "chess_new" then post(reset)
            elseif id == "chess_undo" then post(undo)
            elseif id == "chess_close" then post(function() setShown(false) end) end
        elseif event == "change" and id == "chess_side" then
            local pick = tonumber(value) == 2 and -1 or 1
            post(function()
                if pick ~= human then human = pick reset() end
            end)
        elseif event == "change" and id == "chess_level" then
            level = tonumber(value) or 2
        end
    end)
end

---------------------------------------------------------------------------
-- 2048 (/2048). Swipe on the board to slide the tiles; drag the top bar to move the board.
---------------------------------------------------------------------------
do
    local PANEL_W, BAR = 230, 24
    local COLORS = {[0] = {205, 193, 180}, [2] = {238, 228, 218}, [4] = {237, 224, 200}, [8] = {242, 177, 121},
        [16] = {245, 149, 99}, [32] = {246, 124, 95}, [64] = {246, 94, 59}, [128] = {237, 207, 114},
        [256] = {237, 204, 97}, [512] = {237, 200, 80}, [1024] = {237, 197, 63}, [2048] = {237, 194, 46}}
    -- 3x5 digits, because overlay text cannot be made bigger
    local DIGITS = {["0"] = "111101101101111", ["1"] = "010110010010111", ["2"] = "111001111100111",
        ["3"] = "111001111001111", ["4"] = "101101111001001", ["5"] = "111100111001111",
        ["6"] = "111100111101111", ["7"] = "111001001001001", ["8"] = "111101111101111",
        ["9"] = "111101111001111"}

    local grid, score, best, status, previous, won, over = nil, 0, 0, "", nil, false, false
    local board, built, shown, hidPanel = nil, false, false, false

    local function spawn()
        local free = {}
        for i = 1, 16 do if grid[i] == 0 then free[#free + 1] = i end end
        if #free > 0 then grid[free[math.random(#free)]] = math.random(10) == 1 and 4 or 2 end
    end
    -- cell index for line n (1-4), position k (1 = the edge the tiles slide toward)
    local function cell(dir, n, k)
        if dir == "left" then return (n - 1) * 4 + k
        elseif dir == "right" then return (n - 1) * 4 + 5 - k
        elseif dir == "up" then return (k - 1) * 4 + n end
        return (4 - k) * 4 + n
    end
    -- Returns the new grid, points gained, and whether anything moved.
    local function slide(g, dir)
        local out, gained, moved = {}, 0, false
        for n = 1, 4 do
            local line, merged = {}, {}
            for k = 1, 4 do
                local v = g[cell(dir, n, k)]
                if v ~= 0 then
                    if line[#line] == v and not merged[#line] then
                        line[#line] = v * 2
                        merged[#line] = true
                        gained = gained + v * 2
                    else
                        line[#line + 1] = v
                    end
                end
            end
            for k = 1, 4 do
                local i = cell(dir, n, k)
                out[i] = line[k] or 0
                if out[i] ~= g[i] then moved = true end
            end
        end
        return out, gained, moved
    end
    local function canMove()
        for _, d in ipairs({"left", "right", "up", "down"}) do
            if select(3, slide(grid, d)) then return true end
        end
        return false
    end

    local function box(x1, y1, x2, y2, c)
        Render.Rect({x = x1, y = y1, x2 = x2, y2 = y2, filled = true, r = c[1], g = c[2], b = c[3], a = 255})
    end
    local function number(value, cx, cy, size, c)
        local text = tostring(value)
        local u = math.max(1, math.floor(math.min(size * 0.11, size * 0.8 / (#text * 4 - 1))))
        local x, y = math.floor(cx - (#text * 4 - 1) * u / 2), math.floor(cy - 5 * u / 2)
        for ch in text:gmatch(".") do
            local bits = DIGITS[ch]
            for p = 0, 14 do
                if bits:sub(p + 1, p + 1) == "1" then
                    local px, py = x + (p % 3) * u, y + (p // 3) * u
                    box(px, py, px + u, py + u, c)
                end
            end
            x = x + 4 * u
        end
    end
    local function refresh()
        if not shown then return end
        local t, gap = board.tile, board.gap
        local side = 4 * t + 5 * gap
        Render.Begin()
        box(board.x, board.y - BAR, board.x + side, board.y, {119, 110, 101})
        Render.Text({x = board.x + 8, y = board.y - BAR + 4, r = 255, g = 255, b = 255,
            text = "2048   score " .. score .. "   (drag here to move)"})
        box(board.x, board.y, board.x + side, board.y + side, {187, 173, 160})
        for i = 1, 16 do
            local x = board.x + gap + ((i - 1) % 4) * (t + gap)
            local y = board.y + gap + ((i - 1) // 4) * (t + gap)
            local v = grid[i]
            box(x, y, x + t, y + t, COLORS[v] or {60, 58, 50})
            if v > 0 then
                number(v, x + t / 2, y + t / 2, t, v <= 4 and {119, 110, 101} or {249, 246, 242})
            end
        end
        Render.Present()
        UI.Set("g2048_status", {text = "Score: " .. score .. "   Best: " .. best .. "\n" .. status})
    end

    local function reset()
        grid, score, previous, won, over = {}, 0, nil, false, false
        for i = 1, 16 do grid[i] = 0 end
        spawn()
        spawn()
        status = "Swipe on the board. Reach 2048!"
        refresh()
    end
    local function move(dir)
        if over then return end
        local out, gained, moved = slide(grid, dir)
        if not moved then return end
        previous = {grid = grid, score = score, won = won}
        grid, score = out, score + gained
        best = math.max(best, score)
        spawn()
        status = ""
        if not won then
            for i = 1, 16 do
                if grid[i] >= 2048 then won, status = true, "You made 2048! Keep going if you like." end
            end
        end
        if not canMove() then over, status = true, "Game over. Press New game." end
        refresh()
    end
    local function undo() -- one step back
        if not previous then return end
        grid, score, won, over = previous.grid, previous.score, previous.won, false
        previous, status = nil, "Move taken back."
        refresh()
    end

    local function side() return 4 * board.tile + 5 * board.gap end
    local function place(x, y)
        local screen = Client.GetScreen()
        board.x = math.floor(math.max(0, math.min(x, screen.width - side())))
        board.y = math.floor(math.max(BAR, math.min(y, screen.height - side())))
    end
    local function panelSpot()
        local screen = Client.GetScreen()
        local x = board.x + side() + 10
        if x + PANEL_W > screen.width then x = math.max(0, board.x - PANEL_W - 10) end
        return x, board.y
    end
    local function layout()
        local screen = Client.GetScreen()
        local size = math.min(screen.height * 0.8 - BAR, screen.width - PANEL_W - 30)
        local gap = math.max(3, math.floor(size * 0.025))
        local tile = math.max(24, math.floor((size - 5 * gap) / 4))
        if board then
            board.tile, board.gap = tile, gap
            place(board.x, board.y)
        else
            board = {tile = tile, gap = gap}
            place((screen.width - side() - PANEL_W - 10) / 2, (screen.height - side() + BAR) / 2)
        end
    end
    local function build()
        built = true
        local wx, wy = panelSpot()
        UI.Window("g2048", {title = "2048", x = wx, y = wy, width = PANEL_W, height = 300})
        UI.Text("g2048_status", {parent = "g2048", text = ""})
        UI.Button("g2048_up", {parent = "g2048", text = "Up"})
        UI.Button("g2048_left", {parent = "g2048", text = "Left"})
        UI.SameLine("g2048_sl1", {parent = "g2048"})
        UI.Button("g2048_down", {parent = "g2048", text = "Down"})
        UI.SameLine("g2048_sl2", {parent = "g2048"})
        UI.Button("g2048_right", {parent = "g2048", text = "Right"})
        UI.Separator("g2048_sep", {parent = "g2048"})
        UI.Button("g2048_new", {parent = "g2048", text = "New game"})
        UI.Button("g2048_undo", {parent = "g2048", text = "Undo"})
        UI.Button("g2048_close", {parent = "g2048", text = "Close board"})
    end
    local function setShown(v)
        if v == shown then return end
        if v then
            if extras.closeChess then extras.closeChess() end -- one board at a time
            if extras.closeCarrom then extras.closeCarrom() end
            if extras.closePool then extras.closePool() end
            if extras.closeC4 then extras.closeC4() end
            if extras.closeMore then extras.closeMore() end
            layout()
            if not built then build() end
            shown = true
            hidPanel = guiOpen
            if guiOpen then guiOpen = false UI.Set("panel", {visible = false}) end
            local wx, wy = panelSpot()
            UI.Set("g2048", {visible = true, x = wx, y = wy})
            if not grid then reset() else refresh() end
        else
            shown = false
            Render.Clear()
            UI.Set("g2048", {visible = false})
            if hidPanel then
                guiOpen, hidPanel = true, false
                UI.Set("panel", {visible = true})
            end
        end
        extras.g2048Open = shown
    end
    extras.close2048 = function() setShown(false) end
    commands["2048"] = function() post(function() setShown(not shown) end) end

    local okI, ptr = pcall(Input.GetTypes)
    if not okI or type(ptr) ~= "table" then ptr = {} end
    local down, redrawQueued = nil, false
    on("OnInput", "proxy_2048board", function(kind, x, y, finger)
        if not shown or not ptr.PointerDown then return end
        if kind == ptr.PointerDown then
            if x >= board.x and x < board.x + side() and y >= board.y - BAR and y < board.y + side() then
                down = {x = x, y = y, bx = board.x, by = board.y, f = finger, bar = y < board.y}
            end
        elseif down and finger == down.f and (kind == ptr.PointerDrag or kind == ptr.PointerUp) then
            local dx, dy = x - down.x, y - down.y
            if down.bar then -- moving the board
                place(down.bx + dx, down.by + dy)
                if not redrawQueued then
                    redrawQueued = true
                    post(function() redrawQueued = false refresh() end)
                end
            end
            if kind ~= ptr.PointerUp then return end
            local d = down
            down = nil
            if d.bar then
                post(function()
                    local wx, wy = panelSpot()
                    UI.Set("g2048", {x = wx, y = wy})
                end)
            elseif math.max(math.abs(dx), math.abs(dy)) > 20 then
                local dir
                if math.abs(dx) > math.abs(dy) then dir = dx > 0 and "right" or "left"
                else dir = dy > 0 and "down" or "up" end
                post(function() if shown then move(dir) end end)
            end
        end
    end)
    on("OnSendPacketRaw", "proxy_2048guard", function(p)
        return shown and p.type == 3
    end)
    on("OnUI", "proxy_2048", function(id, event)
        if type(id) ~= "string" then return end
        if id == "g2048" and event == "close" then
            post(function() setShown(false) end)
        elseif event == "click" then
            local dir = id:match("^g2048_(%a+)$")
            if dir == "new" then post(reset)
            elseif dir == "undo" then post(undo)
            elseif dir == "close" then post(function() setShown(false) end)
            elseif dir == "up" or dir == "down" or dir == "left" or dir == "right" then
                post(function() move(dir) end)
            end
        end
    end)
end

---------------------------------------------------------------------------
-- Carrom / Karambol (/carrom). Pick white or black; white starts. You shoot from the bottom.
--   * slide along your baseline to move the striker
--   * press the striker, pull back and let go to shoot (longer pull = harder shot)
--   * pocket one of your coins to shoot again; the red queen needs a cover coin
--   * drag the top bar to move the board
---------------------------------------------------------------------------
do
    local PANEL_W, BAR, FRAME, SIZE = 230, 24, 70, 1000 -- board units
    local RC, RS, RP = 26, 36, 46 -- coin, striker, pocket radius
    local LINE_Y = {me = 833, bot = 167}
    local XMIN, XMAX = 220, 780
    local POCKETS = {{RP, RP}, {SIZE - RP, RP}, {RP, SIZE - RP}, {SIZE - RP, SIZE - RP}}

    local coins, striker, turn, moving, over, status
    local mine, theirs = "white", "black"
    local queen = {owner = nil, pending = nil} -- pending: side that still has to cover it
    local shot -- what was pocketed during the current shot
    local board, built, shown, hidPanel, level = nil, false, false, false, 2
    local aim, dirty, botAt, frames = nil, false, nil, 0

    local function colorOf(side) return side == "me" and mine or theirs end
    local function other(side) return side == "me" and "bot" or "me" end
    local function left(color)
        local n = 0
        for _, c in ipairs(coins) do if c.color == color and not c.out then n = n + 1 end end
        return n
    end
    local function freeSpot(x, y, r)
        for _, c in ipairs(coins) do
            if not c.out and (c.x - x) ^ 2 + (c.y - y) ^ 2 < (c.r + r) ^ 2 then return false end
        end
        return true
    end
    local function putBack(c) -- return a coin to the middle of the board
        for ring = 0, 8 do
            for k = 0, 11 do
                local a = k * math.pi / 6
                local x, y = 500 + math.cos(a) * ring * RC, 500 + math.sin(a) * ring * RC
                if freeSpot(x, y, RC) then
                    c.x, c.y, c.vx, c.vy, c.out = x, y, 0, 0, false
                    return
                end
            end
        end
    end
    local function readyStriker()
        local y = LINE_Y[turn]
        for d = 0, XMAX - XMIN, 10 do
            for _, x in ipairs({500 + d / 2, 500 - d / 2}) do
                if freeSpot(x, y, RS) then
                    striker = {x = x, y = y, vx = 0, vy = 0, r = RS, m = 1.6, color = "striker"}
                    return
                end
            end
        end
        striker = {x = 500, y = y, vx = 0, vy = 0, r = RS, m = 1.6, color = "striker"}
    end
    local function newGame()
        coins = {}
        local function add(color, ring, angle)
            local a = math.rad(angle)
            coins[#coins + 1] = {x = 500 + math.cos(a) * ring, y = 500 + math.sin(a) * ring,
                vx = 0, vy = 0, r = RC, m = 1, color = color}
        end
        local d = RC * 2 + 1
        add("red", 0, 0)
        for k = 0, 5 do add(k % 2 == 0 and "white" or "black", d, k * 60 - 90) end
        for k = 0, 11 do
            local ring = k % 2 == 0 and d * 2 or d * math.sqrt(3)
            local color = (k % 2 == 0) and (k % 4 == 0 and "white" or "black") or ((k % 4 == 1) and "white" or "black")
            add(color, ring, k * 30 - 90)
        end
        queen = {owner = nil, pending = nil}
        turn, moving, over, aim, botAt = mine == "white" and "me" or "bot", false, false, nil, nil
        status = turn == "me" and "Your turn (white)." or "You are black. Bot starts."
        if turn == "bot" then botAt = Script.GetTime() + 900 end
        readyStriker()
        dirty = true
    end

    ---- physics
    local function step(dt)
        local bodies = {}
        if not striker.out then bodies[1] = striker end
        for _, c in ipairs(coins) do if not c.out then bodies[#bodies + 1] = c end end
        for _, b in ipairs(bodies) do
            b.x, b.y = b.x + b.vx * dt, b.y + b.vy * dt
            local v = math.sqrt(b.vx * b.vx + b.vy * b.vy)
            if v > 0 then
                local k = math.max(0, v - (260 + v * 0.7) * dt) / v -- friction
                b.vx, b.vy = b.vx * k, b.vy * k
            end
            for _, p in ipairs(POCKETS) do
                if (b.x - p[1]) ^ 2 + (b.y - p[2]) ^ 2 < (RP * 0.92) ^ 2 then
                    b.out, b.vx, b.vy = true, 0, 0
                    shot[#shot + 1] = b
                end
            end
            if not b.out then
                if b.x < b.r then b.x, b.vx = b.r, math.abs(b.vx) * 0.75 end
                if b.x > SIZE - b.r then b.x, b.vx = SIZE - b.r, -math.abs(b.vx) * 0.75 end
                if b.y < b.r then b.y, b.vy = b.r, math.abs(b.vy) * 0.75 end
                if b.y > SIZE - b.r then b.y, b.vy = SIZE - b.r, -math.abs(b.vy) * 0.75 end
            end
        end
        for i = 1, #bodies - 1 do
            local a = bodies[i]
            for j = i + 1, #bodies do
                local b = bodies[j]
                local dx, dy, min = b.x - a.x, b.y - a.y, a.r + b.r
                local d2 = dx * dx + dy * dy
                if d2 < min * min and d2 > 0 and not a.out and not b.out then
                    local d = math.sqrt(d2)
                    local nx, ny = dx / d, dy / d
                    local push = (min - d) / (a.m + b.m)
                    a.x, a.y = a.x - nx * push * b.m, a.y - ny * push * b.m
                    b.x, b.y = b.x + nx * push * a.m, b.y + ny * push * a.m
                    local rel = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny
                    if rel < 0 then
                        local imp = -1.92 * rel / (1 / a.m + 1 / b.m)
                        a.vx, a.vy = a.vx - imp * nx / a.m, a.vy - imp * ny / a.m
                        b.vx, b.vy = b.vx + imp * nx / b.m, b.vy + imp * ny / b.m
                    end
                end
            end
        end
    end
    local function still()
        if not striker.out and striker.vx * striker.vx + striker.vy * striker.vy > 16 then return false end
        for _, c in ipairs(coins) do
            if not c.out and c.vx * c.vx + c.vy * c.vy > 16 then return false end
        end
        return true
    end

    ---- rules, applied when everything has stopped
    local function settle()
        moving = false
        for _, c in ipairs(coins) do c.vx, c.vy = 0, 0 end
        local side = turn
        local own, foul, gotOwn, gotQueen, red = colorOf(side), false, 0, false, coins[1]
        local ownCoins = {}
        for _, c in ipairs(shot) do
            if c.color == "striker" then foul = true
            elseif c.color == "red" then gotQueen = true
            elseif c.color == own then gotOwn = gotOwn + 1 ownCoins[#ownCoins + 1] = c end
        end
        local note = {}
        local covering = queen.pending == side
        if foul then
            note[#note + 1] = "Foul: striker pocketed."
            if ownCoins[1] then
                putBack(table.remove(ownCoins)) gotOwn = gotOwn - 1
            else
                for _, c in ipairs(coins) do
                    if c.color == own and c.out then putBack(c) break end
                end
            end
            if gotQueen or covering then putBack(red) queen.pending = nil gotQueen = false end
        elseif gotQueen or covering then
            if gotOwn > 0 then
                queen.owner, queen.pending = side, nil
                note[#note + 1] = "Queen covered!"
            elseif gotQueen then
                queen.pending = side
                note[#note + 1] = "Queen pocketed: cover it on the next shot."
            else
                putBack(red)
                queen.pending = nil
                note[#note + 1] = "Queen not covered, it goes back."
            end
        end
        -- nobody may clear their coins while the queen is still in play
        for _, color in ipairs({mine, theirs}) do
            if left(color) == 0 and not queen.owner then
                for _, c in ipairs(coins) do
                    if c.color == color and c.out then putBack(c) break end
                end
                if color == own then gotOwn = gotOwn - 1 end
                note[#note + 1] = "Queen first: last coin goes back."
            end
        end
        if left(mine) == 0 or left(theirs) == 0 then
            over = true
            status = left(mine) == 0 and "You win!" or "Bot wins."
            return
        end
        local again = not foul and (gotOwn > 0 or queen.pending == side)
        turn = again and side or other(side)
        note[#note + 1] = turn == "me" and "Your turn." or "Bot's turn."
        status = table.concat(note, " ")
        readyStriker()
        if turn == "bot" then botAt = Script.GetTime() + 900 end
    end
    local function shoot(vx, vy)
        striker.vx, striker.vy = vx, vy
        shot, moving, frames, botAt = {}, true, 0, nil
        status = turn == "me" and "Your shot..." or "Bot shoots..."
    end

    ---- bot
    local function clear(x1, y1, x2, y2, r, skip) -- is the straight path free of coins?
        local dx, dy = x2 - x1, y2 - y1
        local len = dx * dx + dy * dy
        for _, c in ipairs(coins) do
            if not c.out and c ~= skip then
                local t = len > 0 and math.max(0, math.min(1, ((c.x - x1) * dx + (c.y - y1) * dy) / len)) or 0
                if (c.x - x1 - dx * t) ^ 2 + (c.y - y1 - dy * t) ^ 2 < (c.r + r) ^ 2 then return false end
            end
        end
        return true
    end
    local function botShoot()
        local best
        local y = LINE_Y.bot
        for _, c in ipairs(coins) do
            local wanted = not c.out and (c.color == theirs or (c.color == "red" and left(theirs) < 7))
            if wanted then
                for _, p in ipairs(POCKETS) do
                    local px, py = p[1] - c.x, p[2] - c.y
                    local pd = math.sqrt(px * px + py * py)
                    px, py = px / pd, py / pd
                    local gx, gy = c.x - px * (RC + RS), c.y - py * (RC + RS) -- where the striker must hit
                    for x = XMIN, XMAX, 40 do
                        local dx, dy = gx - x, gy - y
                        local d = math.sqrt(dx * dx + dy * dy)
                        if d > 1 and freeSpot(x, y, RS) then
                            local cut = (dx * px + dy * py) / d
                            if cut > 0.35 and clear(x, y, gx, gy, RS, c) and clear(c.x, c.y, p[1], p[2], RC, c) then
                                local score = cut * cut * 1000 / (d + pd)
                                if not best or score > best.score then
                                    best = {score = score, x = x, dx = dx / d, dy = dy / d,
                                        power = 500 + (d + pd / cut) * 1.25}
                                end
                            end
                        end
                    end
                end
            end
        end
        if not best then -- no clean shot: just knock one of its coins
            for _, c in ipairs(coins) do
                if not c.out and c.color == theirs then
                    local dx, dy = c.x - striker.x, c.y - striker.y
                    local d = math.sqrt(dx * dx + dy * dy)
                    best = {x = striker.x, dx = dx / d, dy = dy / d, power = 1800}
                    break
                end
            end
        end
        striker.x = best.x
        local spread = ({6, 2.5, 0.5})[level] -- degrees of aiming error
        local a = math.rad((math.random() * 2 - 1) * spread)
        local dx = best.dx * math.cos(a) - best.dy * math.sin(a)
        local dy = best.dx * math.sin(a) + best.dy * math.cos(a)
        local power = math.min(2600, best.power)
        shoot(dx * power, dy * power)
    end

    ---- drawing
    local function scale() return board.side / (SIZE + FRAME * 2) end
    local function sx(x) return board.x + (x + FRAME) * scale() end
    local function sy(y) return board.y + (y + FRAME) * scale() end
    local function box(x1, y1, x2, y2, r, g, b)
        Render.Rect({x = x1, y = y1, x2 = x2, y2 = y2, filled = true, r = r, g = g, b = b, a = 255})
    end
    local function disc(x, y, rad, r, g, b, a)
        Render.Circle({x = sx(x), y = sy(y), radius = rad * scale(), filled = true, r = r, g = g, b = b, a = a or 255})
    end
    local function ring(x, y, rad, width, r, g, b)
        Render.Circle({x = sx(x), y = sy(y), radius = rad * scale(), filled = false,
            thickness = math.max(1, width * scale()), r = r, g = g, b = b, a = 255})
    end
    local function line(x1, y1, x2, y2, width, r, g, b, a)
        Render.Line({x = sx(x1), y = sy(y1), x2 = sx(x2), y2 = sy(y2),
            thickness = math.max(1, width * scale()), r = r, g = g, b = b, a = a or 255})
    end
    local LOOK = {white = {{238, 232, 220}, {170, 160, 145}}, black = {{48, 46, 46}, {110, 106, 104}},
        red = {{205, 30, 48}, {245, 120, 130}}, striker = {{245, 248, 252}, {35, 130, 215}}}
    local function drawBody(c)
        local look = LOOK[c.color]
        disc(c.x + 4, c.y + 6, c.r, 60, 35, 20, 90) -- shadow
        disc(c.x, c.y, c.r, look[1][1], look[1][2], look[1][3])
        ring(c.x, c.y, c.r * 0.66, 4, look[2][1], look[2][2], look[2][3])
        if c.color == "striker" then
            ring(c.x, c.y, c.r - 3, 6, 35, 130, 215)
            disc(c.x, c.y, c.r * 0.28, 245, 160, 40)
        end
    end
    local function refresh()
        if not shown then return end
        local s = board.side
        Render.Begin()
        box(board.x, board.y - BAR, board.x + s, board.y, 70, 40, 24)
        Render.Text({x = board.x + 8, y = board.y - BAR + 4, r = 255, g = 235, b = 200,
            text = "Karambol   you " .. (9 - left(mine)) .. " - " .. (9 - left(theirs)) .. " bot   (drag to move)"})
        box(board.x, board.y, board.x + s, board.y + s, 128, 72, 40) -- wooden frame
        box(sx(-12), sy(-12), sx(SIZE + 12), sy(SIZE + 12), 92, 52, 30)
        box(sx(0), sy(0), sx(SIZE), sy(SIZE), 214, 172, 126)
        for k = 1, 9 do line(0, k * 100 + (k * 37) % 23, SIZE, k * 100 - (k * 53) % 19, 5, 190, 145, 100, 70) end
        for _, p in ipairs(POCKETS) do
            disc(p[1], p[2], RP + 8, 150, 100, 66)
            disc(p[1], p[2], RP, 55, 30, 22)
        end
        local wood = {120, 66, 34}
        for _, near in ipairs({150, 850}) do
            local far = near < 500 and near + 34 or near - 34
            line(XMIN, near, XMAX, near, 5, wood[1], wood[2], wood[3])
            line(XMIN, far, XMAX, far, 5, wood[1], wood[2], wood[3])
            line(near, XMIN, near, XMAX, 5, wood[1], wood[2], wood[3])
            line(far, XMIN, far, XMAX, 5, wood[1], wood[2], wood[3])
            local mid = (near + far) / 2
            for _, e in ipairs({XMIN, XMAX}) do
                for _, p in ipairs({{e, mid}, {mid, e}}) do
                    disc(p[1], p[2], 19, 184, 110, 55)
                    ring(p[1], p[2], 19, 4, wood[1], wood[2], wood[3])
                end
            end
        end
        ring(500, 500, 150, 3, wood[1], wood[2], wood[3])
        for _, c in ipairs(coins) do if not c.out then drawBody(c) end end
        if not striker.out and not over then drawBody(striker) end
        if aim and not moving then
            local len = aim.power * 0.2
            line(striker.x, striker.y, striker.x + aim.dx * len, striker.y + aim.dy * len, 8, 255, 255, 255, 220)
            disc(striker.x + aim.dx * len, striker.y + aim.dy * len, 12, 255, 255, 255)
        end
        Render.Present()
        UI.Set("carrom_status", {text = status})
    end

    ---- main loop tick
    extras.ticks = extras.ticks or {}
    extras.ticks.carrom = function()
        if not shown then return end
        if moving then
            for _ = 1, 12 do step(1 / 240) end
            frames = frames + 1
            if still() or frames > 300 then settle() end
            dirty = true
        elseif turn == "bot" and not over and botAt and Script.GetTime() >= botAt then
            botShoot()
            dirty = true
        end
        if dirty then dirty = false refresh() end
    end

    ---- window, board position and input
    local function place(x, y)
        local screen = Client.GetScreen()
        board.x = math.floor(math.max(0, math.min(x, screen.width - board.side)))
        board.y = math.floor(math.max(BAR, math.min(y, screen.height - board.side)))
    end
    local function panelSpot()
        local screen = Client.GetScreen()
        local x = board.x + board.side + 10
        if x + PANEL_W > screen.width then x = math.max(0, board.x - PANEL_W - 10) end
        return x, board.y
    end
    local function layout()
        local screen = Client.GetScreen()
        -- leave room under the board for pulling the striker back
        local side = math.floor(math.max(240, math.min(screen.height * 0.82 - BAR, screen.width - PANEL_W - 30)))
        if board then
            board.side = side
            place(board.x, board.y)
        else
            board = {side = side}
            place((screen.width - side - PANEL_W - 10) / 2, BAR + 4)
        end
    end
    local function build()
        built = true
        local wx, wy = panelSpot()
        UI.Window("carrom", {title = "Karambol", x = wx, y = wy, width = PANEL_W, height = 335})
        UI.Text("carrom_status", {parent = "carrom", text = ""})
        UI.Combo("carrom_level", {parent = "carrom", text = "Level", items = "Easy|Normal|Hard", value = level})
        UI.Combo("carrom_side", {parent = "carrom", text = "You play", items = "White|Black", value = mine == "white" and 1 or 2})
        UI.Button("carrom_new", {parent = "carrom", text = "New game"})
        UI.Button("carrom_close", {parent = "carrom", text = "Close board"})
        UI.Text("carrom_help", {parent = "carrom", text = "Slide on your line to move the striker. Pull back from the striker to shoot."})
    end
    local function setShown(v)
        if v == shown then return end
        if v then
            if extras.closeChess then extras.closeChess() end
            if extras.close2048 then extras.close2048() end
            if extras.closePool then extras.closePool() end
            if extras.closeC4 then extras.closeC4() end
            if extras.closeMore then extras.closeMore() end
            layout()
            if not coins then newGame() end
            if not built then build() end
            shown = true
            hidPanel = guiOpen
            if guiOpen then guiOpen = false UI.Set("panel", {visible = false}) end
            local wx, wy = panelSpot()
            UI.Set("carrom", {visible = true, x = wx, y = wy})
            refresh()
        else
            shown, aim = false, nil
            Render.Clear()
            UI.Set("carrom", {visible = false})
            if hidPanel then
                guiOpen, hidPanel = true, false
                UI.Set("panel", {visible = true})
            end
        end
    end
    extras.closeCarrom = function() setShown(false) end
    commands.carrom = function() post(function() setShown(not shown) end) end
    commands.karambol = commands.carrom

    local okI, ptr = pcall(Input.GetTypes)
    if not okI or type(ptr) ~= "table" then ptr = {} end
    local down
    on("OnInput", "games_carrom", function(kind, x, y, finger)
        if not shown or not ptr.PointerDown then return end
        local bx, by = (x - board.x) / scale() - FRAME, (y - board.y) / scale() - FRAME
        if kind == ptr.PointerDown then
            if x >= board.x and x < board.x + board.side and y >= board.y - BAR and y < board.y then
                down = {mode = "board", x = x, y = y, bx = board.x, by = board.y, f = finger}
            elseif turn == "me" and not moving and not over then
                if (bx - striker.x) ^ 2 + (by - striker.y) ^ 2 <= (RS * 1.8) ^ 2 then
                    down = {mode = "aim", f = finger}
                elseif math.abs(by - LINE_Y.me) <= 60 and bx >= XMIN - 60 and bx <= XMAX + 60 then
                    down = {mode = "move", f = finger}
                end
            end
        end
        if not down or finger ~= down.f then return end
        local ended = kind == ptr.PointerUp
        if kind ~= ptr.PointerDown and kind ~= ptr.PointerDrag and not ended then return end
        if down.mode == "board" then
            place(down.bx + x - down.x, down.by + y - down.y)
            dirty = true
            if ended then
                post(function()
                    local wx, wy = panelSpot()
                    UI.Set("carrom", {x = wx, y = wy})
                end)
            end
        elseif turn == "me" and not moving then
            if down.mode == "move" then
                local nx = math.max(XMIN, math.min(XMAX, bx))
                if freeSpot(nx, striker.y, RS) then striker.x, dirty = nx, true end
            else
                local dx, dy = striker.x - bx, striker.y - by -- opposite of the pull
                local d = math.sqrt(dx * dx + dy * dy)
                aim = d > 45 and {dx = dx / d, dy = dy / d, power = math.min(2600, d * 8)} or nil
                dirty = true
                if ended and aim then
                    local a = aim
                    aim = nil
                    shoot(a.dx * a.power, a.dy * a.power)
                end
            end
        end
        if ended then down = nil end
    end)
    on("OnSendPacketRaw", "games_carromguard", function(p)
        return shown and p.type == 3
    end)
    on("OnUI", "games_carromui", function(id, event, value)
        if id == "carrom" and event == "close" then
            post(function() setShown(false) end)
        elseif event == "click" then
            if id == "carrom_new" then post(function() newGame() refresh() end)
            elseif id == "carrom_close" then post(function() setShown(false) end) end
        elseif event == "change" and id == "carrom_side" then
            local pick = tonumber(value) == 2 and "black" or "white"
            post(function()
                if pick ~= mine then
                    mine, theirs = pick, pick == "white" and "black" or "white"
                    newGame()
                    refresh()
                end
            end)
        elseif event == "change" and id == "carrom_level" then
            level = tonumber(value) or 2
        end
    end)
end

---------------------------------------------------------------------------
-- Billiards / 8-ball vs bot (/pool or /billiards).
--   * drag on the table to aim (or use the Aim buttons for small steps)
--   * pull the power bar on the left downward and let go to shoot
--   * after a foul, drag the white ball anywhere (ball in hand)
--   * clear your group (solids 1-7 or stripes 9-15), then pocket the 8
--   * pick Solids or Stripes in the window, or Auto (first ball pocketed decides)
--   * drag the top bar to move the table
---------------------------------------------------------------------------
do
    local PANEL_W, BAR = 230, 44
    local W, H, R = 1000, 500, 13           -- table units
    local LEFT, EDGE = 100, 46              -- space for the power bar, and the wooden rail
    local FULLW, FULLH = LEFT + W + EDGE, H + EDGE * 2
    local MAXPOWER = 2200
    local POCKETS = {{0, 0, 30}, {500, -4, 26}, {W, 0, 30}, {0, H, 30}, {500, H + 4, 26}, {W, H, 30}}
    local COLORS = {{240, 190, 30}, {30, 80, 190}, {200, 40, 40}, {110, 50, 150}, {240, 120, 30},
        {30, 130, 70}, {130, 35, 40}}

    local balls, cue, turn, moving, over, status, groups
    local shot, breaking, inHand, botAt, frames
    local angle, power, dirty, level = 0, 0, false, 2
    local strength = 0.7 -- used by the SHOOT button
    local choice = 1 -- your balls: 1 = Auto, 2 = Solids, 3 = Stripes
    local board, built, shown, hidPanel = nil, false, false, false

    local function other(s) return s == "me" and "bot" or "me" end
    local function groupOf(n)
        if n >= 1 and n <= 7 then return "solid" elseif n >= 9 then return "stripe" end
    end
    local function left(group)
        local n = 0
        for _, b in ipairs(balls) do if not b.out and groupOf(b.n) == group then n = n + 1 end end
        return n
    end
    -- May this side hit (or pocket) this ball right now?
    local function isTarget(side, n)
        if n == 0 then return false end
        local g = groups[side]
        if not g then return n ~= 8 end
        if left(g) == 0 then return n == 8 end
        return groupOf(n) == g
    end
    local function freeSpot(x, y, skip)
        if x < R or x > W - R or y < R or y > H - R then return false end
        for _, b in ipairs(balls) do
            if b ~= skip and not b.out and (b.x - x) ^ 2 + (b.y - y) ^ 2 < (2 * R) ^ 2 then return false end
        end
        return true
    end
    local function spot(b, x, y) -- put a ball at (x, y), or the nearest free place
        for d = 0, 400, 7 do
            for k = 0, 15 do
                local a = k * math.pi / 8
                local nx, ny = x + math.cos(a) * d, y + math.sin(a) * d
                if freeSpot(nx, ny, b) then
                    b.x, b.y, b.vx, b.vy, b.out = nx, ny, 0, 0, false
                    return
                end
            end
        end
    end
    local function newGame()
        cue = {n = 0, x = 250, y = 250, vx = 0, vy = 0}
        balls = {cue}
        local order = {1, 9, 2, 10, 8, 3, 11, 4, 12, 5, 13, 6, 14, 15, 7}
        local i = 1
        for row = 0, 4 do
            for k = 0, row do
                balls[#balls + 1] = {n = order[i], vx = 0, vy = 0,
                    x = 700 + row * R * 1.75 + math.random() * 0.4,
                    y = 250 + (k - row / 2) * (R * 2 + 0.5) + math.random() * 0.4}
                i = i + 1
            end
        end
        groups, turn, moving, over, breaking = {}, "me", false, false, true
        if choice == 2 then groups = {me = "solid", bot = "stripe"}
        elseif choice == 3 then groups = {me = "stripe", bot = "solid"} end
        inHand, botAt, angle, power = false, nil, 0, 0
        status = "Your break." .. (groups.me and " You are " .. groups.me .. "s." or "")
        dirty = true
    end

    ---- physics
    local function step(dt)
        for i, b in ipairs(balls) do
            if not b.out then
                b.x, b.y = b.x + b.vx * dt, b.y + b.vy * dt
                local v = math.sqrt(b.vx * b.vx + b.vy * b.vy)
                if v > 0 then
                    local k = math.max(0, v - (110 + v * 0.6) * dt) / v -- friction
                    b.vx, b.vy = b.vx * k, b.vy * k
                end
                for _, p in ipairs(POCKETS) do
                    if (b.x - p[1]) ^ 2 + (b.y - p[2]) ^ 2 < p[3] ^ 2 then
                        b.out, b.vx, b.vy = true, 0, 0
                        shot.pocketed[#shot.pocketed + 1] = b.n
                        break
                    end
                end
                if not b.out then
                    if b.x < R then b.x, b.vx = R, math.abs(b.vx) * 0.8 end
                    if b.x > W - R then b.x, b.vx = W - R, -math.abs(b.vx) * 0.8 end
                    if b.y < R then b.y, b.vy = R, math.abs(b.vy) * 0.8 end
                    if b.y > H - R then b.y, b.vy = H - R, -math.abs(b.vy) * 0.8 end
                end
            end
        end
        for i = 1, #balls - 1 do
            local a = balls[i]
            for j = i + 1, #balls do
                local b = balls[j]
                local dx, dy = b.x - a.x, b.y - a.y
                local d2 = dx * dx + dy * dy
                if d2 < 4 * R * R and d2 > 0 and not a.out and not b.out then
                    if a == cue and not shot.first then shot.first = b.n end
                    local d = math.sqrt(d2)
                    local nx, ny = dx / d, dy / d
                    local push = (2 * R - d) / 2
                    a.x, a.y = a.x - nx * push, a.y - ny * push
                    b.x, b.y = b.x + nx * push, b.y + ny * push
                    local rel = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny
                    if rel < 0 then
                        local imp = -0.975 * rel
                        a.vx, a.vy = a.vx - imp * nx, a.vy - imp * ny
                        b.vx, b.vy = b.vx + imp * nx, b.vy + imp * ny
                    end
                end
            end
        end
    end
    local function still()
        for _, b in ipairs(balls) do
            if not b.out and b.vx * b.vx + b.vy * b.vy > 36 then return false end
        end
        return true
    end

    ---- rules, applied when everything has stopped
    local function settle()
        moving = false
        for _, b in ipairs(balls) do b.vx, b.vy = 0, 0 end
        local side = turn
        local scratch, eight, own, firstGroup = false, false, 0, nil
        for _, n in ipairs(shot.pocketed) do
            if n == 0 then scratch = true
            elseif n == 8 then eight = true
            else
                firstGroup = firstGroup or groupOf(n)
                if not groups[side] or groups[side] == groupOf(n) then own = own + 1 end
            end
        end
        local foul
        if scratch then foul = "Foul: white ball pocketed."
        elseif not shot.first then foul = "Foul: no ball hit."
        elseif not shot.legal[shot.first] then foul = "Foul: wrong ball first." end

        if eight then
            if breaking then
                for _, b in ipairs(balls) do if b.n == 8 then spot(b, 700, 250) end end
            else
                over = true
                local won = side
                if foul or not shot.onEight then won = other(side) end
                status = won == "me" and "You win!" or "Bot wins."
                return
            end
        end
        if not breaking and not foul and not groups[side] and firstGroup then
            groups[side] = firstGroup
            groups[other(side)] = firstGroup == "solid" and "stripe" or "solid"
        end
        breaking = false
        if scratch then spot(cue, 250, 250) end
        inHand = foul ~= nil
        if foul or own == 0 then turn = other(side) end
        status = (foul and foul .. " " or "") .. (turn == "me" and "Your turn." or "Bot's turn.")
        if groups[turn] then
            status = status .. " (" .. (left(groups[turn]) == 0 and "8-ball" or groups[turn] .. "s") .. ")"
        end
        if inHand and turn == "me" then status = status .. " Ball in hand: drag the white ball." end
        if turn == "bot" then botAt = Script.GetTime() + 900 end
    end
    local function shoot(a, p)
        local legal = {}
        for n = 1, 15 do legal[n] = breaking or isTarget(turn, n) end -- any ball on the break
        shot = {pocketed = {}, legal = legal,
            onEight = groups[turn] ~= nil and left(groups[turn]) == 0}
        cue.vx, cue.vy = math.cos(a) * p, math.sin(a) * p
        angle, power, moving, inHand, botAt, frames = a, 0, true, false, nil, 0
        status = turn == "me" and "Your shot..." or "Bot shoots..."
    end

    ---- bot
    local function clear(x1, y1, x2, y2, skip) -- can a ball roll straight from 1 to 2?
        local dx, dy = x2 - x1, y2 - y1
        local len = dx * dx + dy * dy
        for _, b in ipairs(balls) do
            if not b.out and b ~= cue and b ~= skip then
                local t = len > 0 and math.max(0, math.min(1, ((b.x - x1) * dx + (b.y - y1) * dy) / len)) or 0
                if (b.x - x1 - dx * t) ^ 2 + (b.y - y1 - dy * t) ^ 2 < (2 * R) ^ 2 then return false end
            end
        end
        return true
    end
    local function botShoot()
        if breaking then
            shoot(math.atan(250 - cue.y, 700 - cue.x) + (math.random() - 0.5) * 0.02, MAXPOWER)
            return
        end
        local best
        for _, b in ipairs(balls) do
            if not b.out and isTarget(turn, b.n) then
                for _, p in ipairs(POCKETS) do
                    local px, py = p[1] - b.x, p[2] - b.y
                    local pd = math.sqrt(px * px + py * py)
                    px, py = px / pd, py / pd
                    local gx, gy = b.x - px * 2 * R, b.y - py * 2 * R -- where the white ball must hit
                    local x, y = cue.x, cue.y
                    if inHand then x, y = gx - px * 110, gy - py * 110 end
                    local dx, dy = gx - x, gy - y
                    local d = math.sqrt(dx * dx + dy * dy)
                    if d > 1 and (not inHand or freeSpot(x, y, cue)) then
                        local cut = (dx * px + dy * py) / d
                        if cut > 0.3 and clear(x, y, gx, gy, b) and clear(b.x, b.y, p[1], p[2], b) then
                            local score = cut * cut * 1000 / (d + pd)
                            if not best or score > best.score then
                                best = {score = score, x = x, y = y, a = math.atan(dy, dx),
                                    p = 260 + (d + pd / cut) * 1.1}
                            end
                        end
                    end
                end
            end
        end
        if not best then -- no clean shot: hit the nearest ball it is allowed to hit
            local near
            for _, b in ipairs(balls) do
                if not b.out and isTarget(turn, b.n) then
                    local d = (b.x - cue.x) ^ 2 + (b.y - cue.y) ^ 2
                    if not near or d < near then
                        near = d
                        best = {x = cue.x, y = cue.y, a = math.atan(b.y - cue.y, b.x - cue.x), p = 1200}
                    end
                end
            end
        end
        if inHand then cue.x, cue.y = best.x, best.y end
        local spread = ({3, 1.2, 0.25})[level] -- degrees of aiming error
        shoot(best.a + math.rad((math.random() * 2 - 1) * spread), math.min(MAXPOWER, best.p))
    end

    ---- drawing
    local function scale() return board.w / FULLW end
    local function sx(x) return board.x + (x + LEFT) * scale() end
    local function sy(y) return board.y + (y + EDGE) * scale() end
    local function height() return FULLH * scale() end
    local function box(x1, y1, x2, y2, c, a)
        Render.Rect({x = x1, y = y1, x2 = x2, y2 = y2, filled = true, r = c[1], g = c[2], b = c[3], a = a or 255})
    end
    local function tbox(x1, y1, x2, y2, c) box(sx(x1), sy(y1), sx(x2), sy(y2), c) end
    local function circle(px, py, radius, c, filled, a)
        Render.Circle({x = px, y = py, radius = radius, filled = filled ~= false,
            thickness = math.max(1, 2 * scale()), r = c[1], g = c[2], b = c[3], a = a or 255})
    end
    local function line(x1, y1, x2, y2, width, c, a)
        Render.Line({x = sx(x1), y = sy(y1), x2 = sx(x2), y2 = sy(y2),
            thickness = math.max(1, width * scale()), r = c[1], g = c[2], b = c[3], a = a or 255})
    end
    local WHITE, BLACK = {245, 243, 235}, {25, 25, 28}
    local function ball(n, px, py, r)
        local color = n == 0 and WHITE or n == 8 and BLACK or COLORS[(n - 1) % 8 + 1]
        circle(px + r * 0.2, py + r * 0.3, r, BLACK, true, 80) -- shadow
        if n > 8 then
            circle(px, py, r, WHITE)
            box(px - r * 0.85, py - r * 0.52, px + r * 0.85, py + r * 0.52, color)
        else
            circle(px, py, r, color)
        end
        if n > 0 and r >= 7 then
            circle(px, py, r * 0.55, WHITE)
            Render.Text({x = px - (n > 9 and 7 or 4), y = py - 7, text = tostring(n), r = 20, g = 20, b = 20})
        end
    end
    -- Aim guide: where the white ball hits first, and where both balls go.
    local function guide()
        local dx, dy = math.cos(angle), math.sin(angle)
        local best, hit = math.huge, nil
        for _, b in ipairs(balls) do
            if not b.out and b ~= cue then
                local ox, oy = b.x - cue.x, b.y - cue.y
                local along = ox * dx + oy * dy
                local off = ox * ox + oy * oy - along * along
                if along > 0 and off < 4 * R * R then
                    local t = along - math.sqrt(4 * R * R - off)
                    if t < best then best, hit = t, b end
                end
            end
        end
        if not hit then
            if dx > 0 then best = math.min(best, (W - R - cue.x) / dx) elseif dx < 0 then best = math.min(best, (R - cue.x) / dx) end
            if dy > 0 then best = math.min(best, (H - R - cue.y) / dy) elseif dy < 0 then best = math.min(best, (R - cue.y) / dy) end
        end
        local gx, gy = cue.x + dx * best, cue.y + dy * best
        line(cue.x, cue.y, gx, gy, 3, WHITE, 230)
        circle(sx(gx), sy(gy), R * scale(), WHITE, false)
        if hit then
            local nx, ny = (hit.x - gx) / (2 * R), (hit.y - gy) / (2 * R)
            local cut = math.max(0, dx * nx + dy * ny)
            line(hit.x, hit.y, hit.x + nx * 90 * cut, hit.y + ny * 90 * cut, 3, WHITE, 230)
            line(gx, gy, gx + (dx - nx * cut) * 70, gy + (dy - ny * cut) * 70, 3, WHITE, 230)
        end
        -- cue stick, pulled back with the power
        local back = R + 8 + power * 90
        line(cue.x - dx * back, cue.y - dy * back, cue.x - dx * (back + 90), cue.y - dy * (back + 90), 6, {225, 190, 130})
        line(cue.x - dx * (back + 90), cue.y - dy * (back + 90), cue.x - dx * (back + 330), cue.y - dy * (back + 330), 9, {90, 45, 30})
        line(cue.x - dx * back, cue.y - dy * back, cue.x - dx * (back + 8), cue.y - dy * (back + 8), 6, {60, 140, 220})
    end
    local function refresh()
        if not shown then return end
        local k = scale()
        Render.Begin()
        box(board.x, board.y - BAR, board.x + board.w, board.y, {25, 30, 42})
        local function label(side, name)
            local g = groups[side]
            return name .. (g and " (" .. g .. "s)" or "") .. (turn == side and not over and " <" or "")
        end
        Render.Text({x = board.x + 8, y = board.y - BAR + 4, r = 255, g = 255, b = 255,
            text = label("me", "YOU") .. "    vs    " .. label("bot", "BOT") .. "    (drag to move)"})
        -- balls each side still has to pocket
        for i, side in ipairs({"me", "bot"}) do
            local x = board.x + (i == 1 and 14 or board.w / 2 + 14)
            if groups[side] then
                for _, b in ipairs(balls) do
                    if not b.out and (groupOf(b.n) == groups[side] or (b.n == 8 and left(groups[side]) == 0)) then
                        ball(b.n, x, board.y - 13, 9)
                        x = x + 22
                    end
                end
            end
        end
        box(board.x, board.y, board.x + board.w, board.y + height(), {38, 42, 56})
        tbox(-EDGE, -EDGE, W + EDGE, H + EDGE, {105, 55, 35})  -- wood
        tbox(-20, -20, W + 20, H + 20, {20, 105, 140})         -- cushion
        tbox(0, 0, W, H, {35, 140, 180})                       -- cloth
        line(250, 0, 250, H, 2, WHITE, 60)
        for _, p in ipairs(POCKETS) do circle(sx(p[1]), sy(p[2]), (p[3] - 3) * k, BLACK) end
        for _, b in ipairs(balls) do if not b.out then ball(b.n, sx(b.x), sy(b.y), R * k) end end
        if turn == "me" and not moving and not over then
            guide()
            if inHand then circle(sx(cue.x), sy(cue.y), R * 1.9 * k, {255, 240, 120}, false) end
        end
        -- power bar
        tbox(-86, 40, -62, H - 40, {15, 18, 26})
        if power > 0 then tbox(-84, 42, -64, 42 + (H - 84) * power, {255, math.floor(210 - 170 * power), 40}) end
        tbox(-90, 36 + (H - 84) * power, -58, 48 + (H - 84) * power, WHITE)
        Render.Text({x = sx(-94), y = sy(6), text = "PULL", r = 255, g = 240, b = 120})
        Render.Text({x = sx(-94), y = sy(H - 26), text = "DOWN", r = 255, g = 240, b = 120})
        Render.Present()
        UI.Set("pool_status", {text = status})
    end

    ---- main loop tick
    extras.ticks = extras.ticks or {}
    extras.ticks.pool = function()
        if not shown then return end
        if moving then
            for _ = 1, 24 do step(1 / 480) end
            frames = frames + 1
            if still() or frames > 400 then settle() end
            dirty = true
        elseif turn == "bot" and not over and botAt and Script.GetTime() >= botAt then
            botShoot()
            dirty = true
        end
        if dirty then dirty = false refresh() end
    end

    ---- window, board position and input
    local function place(x, y)
        local screen = Client.GetScreen()
        board.x = math.floor(math.max(0, math.min(x, screen.width - board.w)))
        board.y = math.floor(math.max(BAR, math.min(y, screen.height - height())))
    end
    local function panelSpot()
        local screen = Client.GetScreen()
        local x = board.x + board.w + 10
        if x + PANEL_W > screen.width then x = math.max(0, board.x - PANEL_W - 10) end
        return math.floor(x), board.y
    end
    local function layout()
        local screen = Client.GetScreen()
        local w = math.floor(math.max(320, math.min(screen.width - PANEL_W - 30,
            (screen.height * 0.9 - BAR) * FULLW / FULLH)))
        if board then
            board.w = w
            place(board.x, board.y)
        else
            board = {w = w}
            place((screen.width - w - PANEL_W - 10) / 2, (screen.height - height() + BAR) / 2)
        end
    end
    local function build()
        built = true
        local wx, wy = panelSpot()
        UI.Window("pool", {title = "Billiards", x = wx, y = wy, width = PANEL_W, height = 425})
        UI.Text("pool_status", {parent = "pool", text = ""})
        UI.Slider("pool_power", {parent = "pool", text = "Power", min = 0.1, max = 1, value = strength})
        UI.Button("pool_shoot", {parent = "pool", text = "SHOOT"})
        UI.Combo("pool_level", {parent = "pool", text = "Level", items = "Easy|Normal|Hard", value = level})
        UI.Button("pool_aimleft", {parent = "pool", text = "< Aim"})
        UI.SameLine("pool_sl", {parent = "pool"})
        UI.Button("pool_aimright", {parent = "pool", text = "Aim >"})
        UI.Combo("pool_side", {parent = "pool", text = "Your balls", items = "Auto|Solids|Stripes", value = choice})
        UI.Button("pool_new", {parent = "pool", text = "New game"})
        UI.Button("pool_close", {parent = "pool", text = "Close table"})
        UI.Text("pool_help", {parent = "pool", text = "Drag on the table to aim. Press SHOOT, or pull the left bar down and let go."})
    end
    local function setShown(v)
        if v == shown then return end
        if v then
            if extras.closeChess then extras.closeChess() end
            if extras.close2048 then extras.close2048() end
            if extras.closeCarrom then extras.closeCarrom() end
            if extras.closeC4 then extras.closeC4() end
            if extras.closeMore then extras.closeMore() end
            layout()
            if not balls then newGame() end
            if not built then build() end
            shown = true
            hidPanel = guiOpen
            if guiOpen then guiOpen = false UI.Set("panel", {visible = false}) end
            local wx, wy = panelSpot()
            UI.Set("pool", {visible = true, x = wx, y = wy})
            refresh()
        else
            shown, power = false, 0
            Render.Clear()
            UI.Set("pool", {visible = false})
            if hidPanel then
                guiOpen, hidPanel = true, false
                UI.Set("panel", {visible = true})
            end
        end
    end
    extras.closePool = function() setShown(false) end
    commands.pool = function() post(function() setShown(not shown) end) end
    commands.billiards = commands.pool

    local okI, ptr = pcall(Input.GetTypes)
    if not okI or type(ptr) ~= "table" then ptr = {} end
    local down
    on("OnInput", "games_pool", function(kind, x, y, finger)
        if not shown or not ptr.PointerDown then return end
        local k = scale()
        local bx, by = (x - board.x) / k - LEFT, (y - board.y) / k - EDGE
        local myTurn = turn == "me" and not moving and not over
        if kind == ptr.PointerDown then
            if x >= board.x and x < board.x + board.w and y >= board.y - BAR and y < board.y then
                down = {mode = "board", x = x, y = y, bx = board.x, by = board.y, f = finger}
            elseif myTurn and x >= board.x and x < board.x + board.w and y >= board.y and y < board.y + height() then
                if bx < -EDGE then down = {mode = "power", y = by, f = finger}
                elseif inHand and (bx - cue.x) ^ 2 + (by - cue.y) ^ 2 <= (R * 2.5) ^ 2 then down = {mode = "place", f = finger}
                else down = {mode = "aim", f = finger} end
            end
        end
        if not down or finger ~= down.f then return end
        local ended = kind == ptr.PointerUp
        if kind ~= ptr.PointerDown and kind ~= ptr.PointerDrag and not ended then return end
        if down.mode == "board" then
            place(down.bx + x - down.x, down.by + y - down.y)
            dirty = true
            if ended then
                post(function()
                    local wx, wy = panelSpot()
                    UI.Set("pool", {x = wx, y = wy})
                end)
            end
        elseif myTurn then
            if down.mode == "aim" then
                if (bx - cue.x) ^ 2 + (by - cue.y) ^ 2 > R * R then angle = math.atan(by - cue.y, bx - cue.x) end
            elseif down.mode == "place" then
                if freeSpot(bx, by, cue) then cue.x, cue.y = bx, by end
            else
                power = math.max(0, math.min(1, (by - down.y) / (H * 0.6)))
                if ended and power > 0.04 then shoot(angle, MAXPOWER * power)
                elseif ended then power = 0 end
            end
            dirty = true
        end
        if ended then down = nil end
    end)
    on("OnSendPacketRaw", "games_poolguard", function(p)
        return shown and p.type == 3
    end)
    on("OnUI", "games_poolui", function(id, event, value)
        if id == "pool" and event == "close" then
            post(function() setShown(false) end)
        elseif event == "click" then
            if id == "pool_new" then post(function() newGame() refresh() end)
            elseif id == "pool_shoot" then
                post(function()
                    if shown and turn == "me" and not moving and not over then
                        shoot(angle, MAXPOWER * strength)
                        dirty = true
                    end
                end)
            elseif id == "pool_close" then post(function() setShown(false) end)
            elseif id == "pool_aimleft" then angle, dirty = angle - math.rad(0.5), true
            elseif id == "pool_aimright" then angle, dirty = angle + math.rad(0.5), true end
        elseif event == "change" and id == "pool_power" then
            strength = math.max(0.1, math.min(1, tonumber(value) or strength))
        elseif event == "change" and id == "pool_side" then
            local pick = tonumber(value) or 1
            post(function()
                if pick ~= choice then choice = pick newGame() refresh() end
            end)
        elseif event == "change" and id == "pool_level" then
            level = tonumber(value) or 2
        end
    end)
end

---------------------------------------------------------------------------
-- Connect Four (/connect4 or /c4). Tap a column to drop a disc. Red starts.
-- Line up four across, down or diagonally. Drag the top bar to move the board.
---------------------------------------------------------------------------
do
    local PANEL_W, BAR = 230, 24
    local ORDER = {4, 3, 5, 2, 6, 1, 7} -- the middle columns are usually best
    local COLORS = {{215, 45, 45}, {245, 205, 40}} -- 1 = red, 2 = yellow

    local grid, turn, over, status, last, winning
    local human, level, thinking, gameId, nodes = 1, 2, false, 0, 0
    local board, built, shown, hidPanel = nil, false, false, false

    -- every possible line of four
    local LINES = {}
    for r = 0, 5 do
        for c = 0, 6 do
            for _, d in ipairs({{0, 1}, {1, 0}, {1, 1}, {1, -1}}) do
                local er, ec = r + d[1] * 3, c + d[2] * 3
                if er < 6 and ec >= 0 and ec < 7 then
                    local l = {}
                    for k = 0, 3 do l[#l + 1] = (r + d[1] * k) * 7 + c + d[2] * k + 1 end
                    LINES[#LINES + 1] = l
                end
            end
        end
    end
    local function rowFor(col) -- lowest empty cell in a column
        for r = 5, 0, -1 do
            if grid[r * 7 + col] == 0 then return r * 7 + col end
        end
    end
    local function winner()
        for _, l in ipairs(LINES) do
            local p = grid[l[1]]
            if p ~= 0 and grid[l[2]] == p and grid[l[3]] == p and grid[l[4]] == p then return p, l end
        end
    end
    local function full()
        for c = 1, 7 do if grid[c] == 0 then return false end end
        return true
    end

    ---- bot
    local function evaluate(side)
        local score = 0
        for _, l in ipairs(LINES) do
            local mine, theirs = 0, 0
            for k = 1, 4 do
                local p = grid[l[k]]
                if p == side then mine = mine + 1 elseif p ~= 0 then theirs = theirs + 1 end
            end
            if theirs == 0 then score = score + ({[0] = 0, 1, 5, 30, 10000})[mine]
            elseif mine == 0 then score = score - ({[0] = 0, 1, 5, 40, 10000})[theirs] end
        end
        return score
    end
    local function search(side, depth, alpha, beta)
        nodes = nodes + 1
        if nodes % 150 == 0 then Sleep(0) end
        if winner() then return -100000 - depth end -- the other side just won
        if full() then return 0 end
        if depth == 0 then return evaluate(side) end
        for _, c in ipairs(ORDER) do
            local i = rowFor(c)
            if i then
                grid[i] = side
                local s = -search(3 - side, depth - 1, -beta, -alpha)
                grid[i] = 0
                if s >= beta then return beta end
                if s > alpha then alpha = s end
            end
        end
        return alpha
    end
    local function botColumn(side)
        local real = grid
        local copy = {}
        for i = 1, 42 do copy[i] = real[i] end
        grid = copy -- think on a copy, so a redraw never shows test discs
        local best, bestScore = nil, -math.huge
        local depth = ({1, 3, 5})[level]
        for _, c in ipairs(ORDER) do
            local i = rowFor(c)
            if i then
                grid[i] = side
                local s = -search(3 - side, depth, -math.huge, -bestScore)
                grid[i] = 0
                if level == 1 then s = s + math.random(-12, 12) end
                if not best or s > bestScore then best, bestScore = c, s end
            end
        end
        grid = real
        return best
    end

    ---- drawing
    local function width() return board.cell * 7 end
    local function height() return board.cell * 6 end
    local function refresh()
        if not shown then return end
        local s = board.cell
        Render.Begin()
        Render.Rect({x = board.x, y = board.y - BAR, x2 = board.x + width(), y2 = board.y,
            filled = true, r = 25, g = 35, b = 80, a = 255})
        Render.Text({x = board.x + 8, y = board.y - BAR + 4, r = 255, g = 255, b = 255,
            text = "Connect Four  -  you are " .. (human == 1 and "RED" or "YELLOW") .. "   (drag to move)"})
        Render.Rect({x = board.x, y = board.y, x2 = board.x + width(), y2 = board.y + height(),
            filled = true, r = 35, g = 80, b = 190, a = 255})
        for i = 1, 42 do
            local x = board.x + ((i - 1) % 7 + 0.5) * s
            local y = board.y + ((i - 1) // 7 + 0.5) * s
            local c = COLORS[grid[i]] or {20, 30, 60}
            Render.Circle({x = x, y = y, radius = s * 0.4, filled = true, r = c[1], g = c[2], b = c[3], a = 255})
            local mark = i == last
            for _, w in ipairs(winning or {}) do if w == i then mark = true end end
            if mark then
                Render.Circle({x = x, y = y, radius = s * (winning and 0.3 or 0.15), filled = false,
                    thickness = math.max(2, s * 0.07), r = 255, g = 255, b = 255, a = 230})
            end
        end
        Render.Present()
        UI.Set("c4_status", {text = status})
    end

    ---- turns
    local function drop(col)
        local i = rowFor(col)
        if not i then return end
        grid[i], last = turn, i
        local who, line = winner()
        if who then
            over, winning = true, line
            status = who == human and "Four in a row. You win!" or "Bot wins."
        elseif full() then
            over, status = true, "Board full. Draw."
        else
            turn = 3 - turn
            status = turn == human and "Your turn." or "Bot is thinking..."
        end
        refresh()
        return true
    end
    local function askBot()
        thinking = true
        local id = gameId
        post(function()
            Sleep(250)
            if id ~= gameId then return end
            local col = botColumn(turn)
            if id ~= gameId then return end
            thinking = false
            drop(col)
        end)
    end
    local function newGame()
        gameId = gameId + 1
        grid = {}
        for i = 1, 42 do grid[i] = 0 end
        turn, over, thinking, last, winning = 1, false, false, nil, nil
        status = human == 1 and "Your turn." or "Bot starts..."
        refresh()
        if human ~= 1 then askBot() end
    end

    ---- window, board position and input
    local function place(x, y)
        local screen = Client.GetScreen()
        board.x = math.floor(math.max(0, math.min(x, screen.width - width())))
        board.y = math.floor(math.max(BAR, math.min(y, screen.height - height())))
    end
    local function panelSpot()
        local screen = Client.GetScreen()
        local x = board.x + width() + 10
        if x + PANEL_W > screen.width then x = math.max(0, board.x - PANEL_W - 10) end
        return x, board.y
    end
    local function layout()
        local screen = Client.GetScreen()
        local cell = math.floor(math.max(24, math.min((screen.width - PANEL_W - 30) / 7,
            (screen.height * 0.85 - BAR) / 6)))
        if board then
            board.cell = cell
            place(board.x, board.y)
        else
            board = {cell = cell}
            place((screen.width - cell * 7 - PANEL_W - 10) / 2, (screen.height - cell * 6 + BAR) / 2)
        end
    end
    local function build()
        built = true
        local wx, wy = panelSpot()
        UI.Window("c4", {title = "Connect Four", x = wx, y = wy, width = PANEL_W, height = 260})
        UI.Text("c4_status", {parent = "c4", text = ""})
        UI.Combo("c4_level", {parent = "c4", text = "Level", items = "Easy|Normal|Hard", value = level})
        UI.Combo("c4_side", {parent = "c4", text = "You play", items = "Red|Yellow", value = human})
        UI.Button("c4_new", {parent = "c4", text = "New game"})
        UI.Button("c4_close", {parent = "c4", text = "Close board"})
    end
    local function setShown(v)
        if v == shown then return end
        if v then
            if extras.closeChess then extras.closeChess() end
            if extras.close2048 then extras.close2048() end
            if extras.closeCarrom then extras.closeCarrom() end
            if extras.closePool then extras.closePool() end
            if extras.closeMore then extras.closeMore() end
            layout()
            if not built then build() end
            shown = true
            hidPanel = guiOpen
            if guiOpen then guiOpen = false UI.Set("panel", {visible = false}) end
            local wx, wy = panelSpot()
            UI.Set("c4", {visible = true, x = wx, y = wy})
            if not grid then newGame() else refresh() end
        else
            shown = false
            Render.Clear()
            UI.Set("c4", {visible = false})
            if hidPanel then
                guiOpen, hidPanel = true, false
                UI.Set("panel", {visible = true})
            end
        end
    end
    extras.closeC4 = function() setShown(false) end
    commands.connect4 = function() post(function() setShown(not shown) end) end
    commands.c4 = commands.connect4

    local okI, ptr = pcall(Input.GetTypes)
    if not okI or type(ptr) ~= "table" then ptr = {} end
    local down
    on("OnInput", "games_c4", function(kind, x, y, finger)
        if not shown or not ptr.PointerDown then return end
        if kind == ptr.PointerDown then
            if x >= board.x and x < board.x + width() and y >= board.y - BAR and y < board.y + height() then
                down = {x = x, y = y, bx = board.x, by = board.y, f = finger, bar = y < board.y}
            end
        elseif down and finger == down.f and (kind == ptr.PointerDrag or kind == ptr.PointerUp) then
            if down.bar then
                place(down.bx + x - down.x, down.by + y - down.y)
                post(refresh)
            end
            if kind ~= ptr.PointerUp then return end
            local d = down
            down = nil
            if d.bar then
                post(function()
                    local wx, wy = panelSpot()
                    UI.Set("c4", {x = wx, y = wy})
                end)
            else
                local col = math.floor((d.x - board.x) / board.cell) + 1
                post(function()
                    if shown and not over and not thinking and turn == human and drop(col) and not over then
                        askBot()
                    end
                end)
            end
        end
    end)
    on("OnSendPacketRaw", "games_c4guard", function(p)
        return shown and p.type == 3
    end)
    on("OnUI", "games_c4ui", function(id, event, value)
        if id == "c4" and event == "close" then
            post(function() setShown(false) end)
        elseif event == "click" then
            if id == "c4_new" then post(newGame)
            elseif id == "c4_close" then post(function() setShown(false) end) end
        elseif event == "change" and id == "c4_level" then
            level = tonumber(value) or 2
        elseif event == "change" and id == "c4_side" then
            local pick = tonumber(value) == 2 and 2 or 1
            post(function()
                if pick ~= human then human = pick newGame() end
            end)
        end
    end)
end

---------------------------------------------------------------------------
-- Shared window, board dragging and touch input for the games below.
---------------------------------------------------------------------------
local closers = {}
extras.closeMore = function() for _, close in pairs(closers) do close() end end

local function makeGame(def)
    local PANEL_W, BAR = 230, 24
    local id = def.id
    local game = {shown = false, status = ""}
    local board, built, hidPanel

    local function width() return board.cell * def.cols end
    local function height() return board.cell * def.rows end
    function game.rect(x, y, w, h, c, a) -- in cells
        local s = board.cell
        Render.Rect({x = board.x + x * s, y = board.y + y * s, x2 = board.x + (x + w) * s,
            y2 = board.y + (y + h) * s, filled = true, r = c[1], g = c[2], b = c[3], a = a or 255})
    end
    function game.line(x1, y1, x2, y2, width, c, a) -- in cells
        local s = board.cell
        Render.Line({x = board.x + x1 * s, y = board.y + y1 * s, x2 = board.x + x2 * s, y2 = board.y + y2 * s,
            thickness = math.max(1, width * s), r = c[1], g = c[2], b = c[3], a = a or 255})
    end
    function game.disc(x, y, radius, c, a, hollow)
        local s = board.cell
        Render.Circle({x = board.x + x * s, y = board.y + y * s, radius = radius * s, filled = not hollow,
            thickness = math.max(2, s * 0.08), r = c[1], g = c[2], b = c[3], a = a or 255})
    end
    function game.text(x, y, str, c)
        local s = board.cell
        Render.Text({x = math.floor(board.x + x * s - #str * 4), y = math.floor(board.y + y * s - 7),
            text = str, r = c[1], g = c[2], b = c[3]})
    end
    function game.refresh()
        if not game.shown then return end
        Render.Begin()
        Render.Rect({x = board.x, y = board.y - BAR, x2 = board.x + width(), y2 = board.y,
            filled = true, r = 40, g = 40, b = 48, a = 255})
        Render.Text({x = board.x + 8, y = board.y - BAR + 4, r = 255, g = 255, b = 255,
            text = def.title .. "   (drag to move)"})
        def.draw(game)
        Render.Present()
        UI.Set(id .. "_status", {text = game.status})
    end
    local function place(x, y)
        local screen = Client.GetScreen()
        board.x = math.floor(math.max(0, math.min(x, screen.width - width())))
        board.y = math.floor(math.max(BAR, math.min(y, screen.height - height())))
    end
    local function panelSpot()
        local screen = Client.GetScreen()
        local x = board.x + width() + 10
        if x + PANEL_W > screen.width then x = math.max(0, board.x - PANEL_W - 10) end
        return x, board.y
    end
    local function layout()
        local screen = Client.GetScreen()
        local cell = math.floor(math.max(12, math.min((screen.width - PANEL_W - 30) / def.cols,
            (screen.height * 0.88 - BAR) / def.rows)))
        if board then
            board.cell = cell
            place(board.x, board.y)
        else
            board = {cell = cell}
            place((screen.width - cell * def.cols - PANEL_W - 10) / 2, (screen.height - cell * def.rows + BAR) / 2)
        end
    end
    local function setShown(v)
        if v == game.shown then return end
        if v then
            for _, name in ipairs({"closeChess", "close2048", "closeCarrom", "closePool", "closeC4", "closeMore"}) do
                if extras[name] then extras[name]() end -- one board at a time
            end
            layout()
            local wx, wy = panelSpot()
            if not built then
                built = true
                UI.Window(id, {title = def.title, x = wx, y = wy, width = PANEL_W, height = def.panelHeight or 300})
                UI.Text(id .. "_status", {parent = id, text = ""})
                def.controls(id)
                UI.Button(id .. "_new", {parent = id, text = "New game"})
                UI.Button(id .. "_close", {parent = id, text = "Close board"})
            end
            game.shown = true
            hidPanel = guiOpen
            if guiOpen then guiOpen = false UI.Set("panel", {visible = false}) end
            UI.Set(id, {visible = true, x = wx, y = wy})
            if not game.started then game.started = true def.new(game) end
            game.refresh()
        else
            game.shown = false
            Render.Clear()
            UI.Set(id, {visible = false})
            if hidPanel then
                guiOpen, hidPanel = true, false
                UI.Set("panel", {visible = true})
            end
        end
    end
    closers[id] = function() setShown(false) end
    commands[def.command] = function() post(function() setShown(not game.shown) end) end

    local okI, ptr = pcall(Input.GetTypes)
    if not okI or type(ptr) ~= "table" then ptr = {} end
    local down
    on("OnInput", "games_" .. id, function(kind, x, y, finger)
        if not game.shown or not ptr.PointerDown then return end
        if kind == ptr.PointerDown then
            if x >= board.x and x < board.x + width() and y >= board.y - BAR and y < board.y + height() then
                down = {x = x, y = y, bx = board.x, by = board.y, f = finger, bar = y < board.y}
                if def.press and not down.bar then
                    post(function() if game.shown then def.press(game) end end)
                end
            end
        elseif down and finger == down.f and (kind == ptr.PointerDrag or kind == ptr.PointerUp) then
            local dx, dy = x - down.x, y - down.y
            if down.bar then
                place(down.bx + dx, down.by + dy)
                post(game.refresh)
            end
            if kind ~= ptr.PointerUp then return end
            local d = down
            down = nil
            if d.bar then
                post(function()
                    local wx, wy = panelSpot()
                    UI.Set(id, {x = wx, y = wy})
                end)
            elseif def.swipe and math.max(math.abs(dx), math.abs(dy)) > 20 then
                local dir
                if math.abs(dx) > math.abs(dy) then dir = dx > 0 and "right" or "left"
                else dir = dy > 0 and "down" or "up" end
                post(function() if game.shown then def.swipe(game, dir) end end)
            elseif def.tap then
                local cx, cy = (d.x - board.x) / board.cell, (d.y - board.y) / board.cell
                post(function() if game.shown then def.tap(game, cx, cy) end end)
            end
        end
    end)
    on("OnSendPacketRaw", "games_" .. id .. "guard", function(p)
        return game.shown and p.type == 3
    end)
    on("OnUI", "games_" .. id .. "ui", function(control, event, value)
        if type(control) ~= "string" then return end
        if control == id and event == "close" then
            post(function() setShown(false) end)
        elseif control == id .. "_new" and event == "click" then
            post(function() def.new(game) game.refresh() end)
        elseif control == id .. "_close" and event == "click" then
            post(function() setShown(false) end)
        elseif control:sub(1, #id + 1) == id .. "_" then
            def.ui(game, control:sub(#id + 2), event, value)
        end
    end)
    extras.ticks = extras.ticks or {}
    extras.ticks[id] = function()
        if game.shown and def.tick then def.tick(game) end
    end
    return game
end

local function levelCombo(id, value)
    UI.Combo(id .. "_level", {parent = id, text = "Level", items = "Easy|Normal|Hard", value = value})
end

---------------------------------------------------------------------------
-- Checkers (/checkers). 8x8, captures are compulsory, multi-jumps, kings.
---------------------------------------------------------------------------
do
    local board, turn, human, level, over, selected, moves, botAt, idle, last, nodes = nil, 1, 1, 2, false, nil, {}, nil, 0, nil, 0
    -- 1 = black (moves down, starts), -1 = white (moves up). Value 2 / -2 = king.
    local function sideOf(p) return p > 0 and 1 or p < 0 and -1 or 0 end
    local function dirs(p)
        if math.abs(p) == 2 then return {{1, 1}, {1, -1}, {-1, 1}, {-1, -1}} end
        return {{p, 1}, {p, -1}}
    end
    local function inside(r, c) return r >= 0 and r < 8 and c >= 0 and c < 8 end
    local function jumps(b, from, i, p, caps, out)
        local r, c = (i - 1) // 8, (i - 1) % 8
        local found = false
        for _, d in ipairs(dirs(p)) do
            local mr, mc, tr, tc = r + d[1], c + d[2], r + d[1] * 2, c + d[2] * 2
            if inside(tr, tc) then
                local m, t = mr * 8 + mc + 1, tr * 8 + tc + 1
                local taken = false
                for _, x in ipairs(caps) do if x == m then taken = true end end
                if not taken and sideOf(b[m]) == -sideOf(p) and (b[t] == 0 or t == from) then
                    found = true
                    caps[#caps + 1] = m
                    local crowned = math.abs(p) == 1 and tr == (p > 0 and 7 or 0)
                    if crowned or not jumps(b, from, t, p, caps, out) then
                        out[#out + 1] = {f = from, t = t, caps = {table.unpack(caps)}}
                    end
                    caps[#caps] = nil
                end
            end
        end
        return found
    end
    local function legal(b, side)
        local captures, plain = {}, {}
        for i = 1, 64 do
            if sideOf(b[i]) == side then
                jumps(b, i, i, b[i], {}, captures)
                local r, c = (i - 1) // 8, (i - 1) % 8
                for _, d in ipairs(dirs(b[i])) do
                    local tr, tc = r + d[1], c + d[2]
                    if inside(tr, tc) and b[tr * 8 + tc + 1] == 0 then
                        plain[#plain + 1] = {f = i, t = tr * 8 + tc + 1, caps = {}}
                    end
                end
            end
        end
        return #captures > 0 and captures or plain
    end
    local function apply(b, m)
        local n = {table.unpack(b, 1, 64)}
        local p = n[m.f]
        n[m.f] = 0
        for _, x in ipairs(m.caps) do n[x] = 0 end
        local row = (m.t - 1) // 8
        if math.abs(p) == 1 and row == (p > 0 and 7 or 0) then p = p * 2 end
        n[m.t] = p
        return n
    end
    local function evaluate(b, side)
        local s = 0
        for i = 1, 64 do
            local p = b[i]
            if p ~= 0 then
                local r = (i - 1) // 8
                local v = math.abs(p) == 2 and 175 or 100 + (p > 0 and r or 7 - r) * 4
                s = s + sideOf(p) * v
            end
        end
        return s * side
    end
    local function search(b, side, depth, alpha, beta)
        nodes = nodes + 1
        if nodes % 200 == 0 then Sleep(0) end
        local list = legal(b, side)
        if #list == 0 then return -100000 - depth end
        if depth <= 0 and #list[1].caps == 0 then return evaluate(b, side) end
        for _, m in ipairs(list) do
            local s = -search(apply(b, m), -side, depth - 1, -beta, -alpha)
            if s >= beta then return beta end
            if s > alpha then alpha = s end
        end
        return alpha
    end
    local function botMove()
        local best, bestScore = nil, -math.huge
        for _, m in ipairs(legal(board, turn)) do
            local s = -search(apply(board, m), -turn, ({0, 2, 4})[level], -math.huge, -bestScore)
            if level == 1 then s = s + math.random(-80, 80) end
            if not best or s > bestScore then best, bestScore = m, s end
        end
        return best
    end
    local function view(i) return human == 1 and 65 - i or i end -- your pieces at the bottom
    local function play(g, m)
        idle = (#m.caps > 0 or math.abs(board[m.f]) == 1) and 0 or idle + 1
        board, turn, selected, last = apply(board, m), -turn, nil, m
        moves = legal(board, turn)
        if #moves == 0 then
            over, g.status = true, turn == human and "Bot wins." or "You win!"
        elseif idle >= 80 then
            over, g.status = true, "Draw (40 moves each without progress)."
        else
            g.status = turn == human and "Your turn." .. (#moves[1].caps > 0 and " You must capture!" or "") or "Bot is thinking..."
            if turn ~= human then botAt = Script.GetTime() + 500 end
        end
        g.refresh()
    end
    local function reset(g)
        board = {}
        for i = 1, 64 do
            local r, c = (i - 1) // 8, (i - 1) % 8
            board[i] = (r + c) % 2 == 1 and (r < 3 and 1 or r > 4 and -1 or 0) or 0
        end
        turn, over, selected, idle, last = 1, false, nil, 0, nil
        moves = legal(board, turn)
        botAt = human ~= 1 and Script.GetTime() + 700 or nil
        g.status = human == 1 and "Your turn (black)." or "You are white. Bot starts."
    end
    makeGame({
        id = "checkers", command = "checkers", title = "Checkers", cols = 8, rows = 8,
        new = reset,
        controls = function(id)
            levelCombo(id, level)
            UI.Combo(id .. "_side", {parent = id, text = "You play", items = "Black|White", value = human == 1 and 1 or 2})
        end,
        ui = function(g, name, event, value)
            if event ~= "change" then return end
            if name == "level" then level = tonumber(value) or 2
            elseif name == "side" then
                local pick = tonumber(value) == 2 and -1 or 1
                if pick ~= human then
                    post(function() human = pick reset(g) g.refresh() end)
                end
            end
        end,
        draw = function(g)
            for i = 1, 64 do
                local d = view(i) - 1
                local r, c = d // 8, d % 8
                local dark = (r + c) % 2 == 1
                local mark = i == selected or (last and (i == last.f or i == last.t))
                g.rect(c, r, 1, 1, mark and {200, 180, 70} or dark and {120, 80, 50} or {232, 208, 170})
                local p = board[i]
                if p ~= 0 then
                    g.disc(c + 0.5, r + 0.55, 0.4, {0, 0, 0}, 80)
                    g.disc(c + 0.5, r + 0.5, 0.4, p > 0 and {35, 35, 40} or {240, 238, 230})
                    g.disc(c + 0.5, r + 0.5, 0.27, {140, 140, 140}, 180, true)
                    if math.abs(p) == 2 then g.text(c + 0.5, r + 0.5, "K", {240, 190, 40}) end
                end
            end
            if selected then
                for _, m in ipairs(moves) do
                    if m.f == selected then
                        local d = view(m.t) - 1
                        g.disc(d % 8 + 0.5, d // 8 + 0.5, 0.16, {255, 255, 120}, 220)
                    end
                end
            end
        end,
        tap = function(g, x, y)
            if over or turn ~= human then return end
            local i = view(math.floor(y) * 8 + math.floor(x) + 1)
            local best
            for _, m in ipairs(moves) do
                if m.f == selected and m.t == i and (not best or #m.caps > #best.caps) then best = m end
            end
            if best then play(g, best) return end
            selected = nil
            for _, m in ipairs(moves) do if m.f == i then selected = i end end
            g.refresh()
        end,
        tick = function(g)
            if not over and turn ~= human and botAt and Script.GetTime() >= botAt then
                botAt = nil
                play(g, botMove())
            end
        end,
    })
end

---------------------------------------------------------------------------
-- Reversi / Othello (/reversi). Black starts. Trap discs to flip them.
---------------------------------------------------------------------------
do
    local board, turn, human, level, over, botAt, last, nodes = nil, 1, 1, 2, false, nil, nil, 0
    local ROW = {
        {100, -20, 10, 5, 5, 10, -20, 100}, {-20, -40, -2, -2, -2, -2, -40, -20},
        {10, -2, 3, 1, 1, 3, -2, 10}, {5, -2, 1, 0, 0, 1, -2, 5}}
    local function weight(i)
        local r, c = (i - 1) // 8, (i - 1) % 8
        return ROW[math.min(r, 7 - r) + 1][c + 1]
    end
    local function flips(b, i, side)
        local out = {}
        if b[i] ~= 0 then return out end
        local r, c = (i - 1) // 8, (i - 1) % 8
        for dr = -1, 1 do
            for dc = -1, 1 do
                if dr ~= 0 or dc ~= 0 then
                    local y, x, run = r + dr, c + dc, {}
                    while y >= 0 and y < 8 and x >= 0 and x < 8 and b[y * 8 + x + 1] == -side do
                        run[#run + 1] = y * 8 + x + 1
                        y, x = y + dr, x + dc
                    end
                    if #run > 0 and y >= 0 and y < 8 and x >= 0 and x < 8 and b[y * 8 + x + 1] == side then
                        for _, j in ipairs(run) do out[#out + 1] = j end
                    end
                end
            end
        end
        return out
    end
    local function legal(b, side)
        local out = {}
        for i = 1, 64 do
            local f = flips(b, i, side)
            if #f > 0 then out[#out + 1] = {i = i, flips = f} end
        end
        return out
    end
    local function apply(b, m, side)
        local n = {table.unpack(b, 1, 64)}
        n[m.i] = side
        for _, j in ipairs(m.flips) do n[j] = side end
        return n
    end
    local function count(b)
        local black, white = 0, 0
        for i = 1, 64 do
            if b[i] == 1 then black = black + 1 elseif b[i] == -1 then white = white + 1 end
        end
        return black, white
    end
    local function evaluate(b, side)
        local s = 0
        for i = 1, 64 do s = s + b[i] * weight(i) end
        return s * side
    end
    local function search(b, side, depth, alpha, beta)
        nodes = nodes + 1
        if nodes % 100 == 0 then Sleep(0) end
        local list = legal(b, side)
        if #list == 0 then
            if #legal(b, -side) == 0 then
                local black, white = count(b)
                return (black - white) * side * 1000
            end
            list = nil
        end
        if depth <= 0 then return evaluate(b, side) end
        if not list then return -search(b, -side, depth - 1, -beta, -alpha) end
        for _, m in ipairs(list) do
            local s = -search(apply(b, m, side), -side, depth - 1, -beta, -alpha)
            if s >= beta then return beta end
            if s > alpha then alpha = s end
        end
        return alpha
    end
    local function botMove()
        local best, bestScore = nil, -math.huge
        for _, m in ipairs(legal(board, turn)) do
            local s = -search(apply(board, m, turn), -turn, ({0, 1, 3})[level], -math.huge, -bestScore)
            if level == 1 then s = s + math.random(-60, 60) end
            if not best or s > bestScore then best, bestScore = m, s end
        end
        return best
    end
    local function play(g, m)
        board, last = apply(board, m, turn), m.i
        local note = ""
        turn = -turn
        if #legal(board, turn) == 0 then
            turn = -turn
            if #legal(board, turn) == 0 then
                over = true
                local black, white = count(board)
                local mine, theirs = black, white
                if human == -1 then mine, theirs = white, black end
                g.status = (mine > theirs and "You win! " or mine < theirs and "Bot wins. " or "Draw. ") .. mine .. " - " .. theirs
                g.refresh()
                return
            end
            note = turn == human and "Bot has no move. " or "You have no move. "
        end
        g.status = note .. (turn == human and "Your turn." or "Bot is thinking...")
        if turn ~= human then botAt = Script.GetTime() + 600 end
        g.refresh()
    end
    local function reset(g)
        board = {}
        for i = 1, 64 do board[i] = 0 end
        board[28], board[37], board[29], board[36] = -1, -1, 1, 1
        turn, over, last = 1, false, nil
        botAt = human ~= 1 and Script.GetTime() + 700 or nil
        g.status = human == 1 and "Your turn (black)." or "You are white. Bot starts."
    end
    makeGame({
        id = "reversi", command = "reversi", title = "Reversi", cols = 8, rows = 8, new = reset,
        controls = function(id)
            levelCombo(id, level)
            UI.Combo(id .. "_side", {parent = id, text = "You play", items = "Black|White", value = human == 1 and 1 or 2})
        end,
        ui = function(g, name, event, value)
            if event ~= "change" then return end
            if name == "level" then level = tonumber(value) or 2
            elseif name == "side" then
                local pick = tonumber(value) == 2 and -1 or 1
                post(function() if pick ~= human then human = pick reset(g) g.refresh() end end)
            end
        end,
        draw = function(g)
            g.rect(0, 0, 8, 8, {20, 70, 40})
            for i = 1, 64 do
                local r, c = (i - 1) // 8, (i - 1) % 8
                g.rect(c + 0.03, r + 0.03, 0.94, 0.94, {35, 125, 70})
                if board[i] ~= 0 then
                    g.disc(c + 0.5, r + 0.5, 0.4, board[i] == 1 and {25, 25, 30} or {240, 240, 235})
                    if i == last then g.disc(c + 0.5, r + 0.5, 0.12, {230, 70, 60}) end
                elseif not over and turn == human and #flips(board, i, human) > 0 then
                    g.disc(c + 0.5, r + 0.5, 0.12, {255, 255, 255}, 110)
                end
            end
            local black, white = count(board)
            UI.Set("reversi_score", {text = "Black " .. black .. "   White " .. white})
        end,
        tap = function(g, x, y)
            if over or turn ~= human then return end
            local i = math.floor(y) * 8 + math.floor(x) + 1
            local f = flips(board, i, human)
            if #f > 0 then play(g, {i = i, flips = f}) end
        end,
        tick = function(g)
            if not over and turn ~= human and botAt and Script.GetTime() >= botAt then
                botAt = nil
                play(g, botMove())
            end
        end,
    })
end

---------------------------------------------------------------------------
-- Minesweeper (/mines). The first tap is always safe.
---------------------------------------------------------------------------
do
    local MAX = 16
    local SIZES = {{9, 10}, {12, 24}, {16, 40}} -- width, mines
    local level, size, total = 1, 9, 10
    local mine, open, flag, placed, over, flagging, flags, opened = {}, {}, {}, false, false, false, 0, 0
    local function around(i, fn)
        local r, c = (i - 1) // size, (i - 1) % size
        for dr = -1, 1 do
            for dc = -1, 1 do
                local y, x = r + dr, c + dc
                if (dr ~= 0 or dc ~= 0) and y >= 0 and y < size and x >= 0 and x < size then fn(y * size + x + 1) end
            end
        end
    end
    local function near(i)
        local n = 0
        around(i, function(j) if mine[j] then n = n + 1 end end)
        return n
    end
    local function lay(first)
        local safe = {[first] = true}
        around(first, function(j) safe[j] = true end)
        local free = {}
        for i = 1, size * size do if not safe[i] then free[#free + 1] = i end end
        for _ = 1, total do mine[table.remove(free, math.random(#free))] = true end
        placed = true
    end
    local function reveal(i)
        local stack = {i}
        while #stack > 0 do
            local j = table.remove(stack)
            if not open[j] and not flag[j] and not mine[j] then
                open[j], opened = true, opened + 1
                if near(j) == 0 then around(j, function(k) stack[#stack + 1] = k end) end
            end
        end
    end
    local function reset(g)
        size, total = SIZES[level][1], SIZES[level][2]
        mine, open, flag, placed, over, flags, opened = {}, {}, {}, false, false, 0, 0
        g.status = "Mines: " .. total .. ". Tap a square."
    end
    local NUMBERS = {{30, 60, 220}, {20, 130, 40}, {210, 40, 40}, {90, 30, 140}}
    makeGame({
        id = "mines", command = "mines", title = "Minesweeper", cols = MAX, rows = MAX, new = reset,
        controls = function(id)
            UI.Combo(id .. "_level", {parent = id, text = "Level", items = "Easy|Normal|Hard", value = level})
            UI.Checkbox(id .. "_flag", {parent = id, text = "Flag mode", value = flagging})
        end,
        ui = function(g, name, event, value)
            if event ~= "change" then return end
            if name == "flag" then flagging = value == true or value == 1
            elseif name == "level" then
                local pick = tonumber(value) or 1
                post(function() if pick ~= level then level = pick reset(g) g.refresh() end end)
            end
        end,
        draw = function(g)
            local k = MAX / size
            g.rect(0, 0, MAX, MAX, {90, 90, 95})
            for i = 1, size * size do
                local r, c = (i - 1) // size, (i - 1) % size
                local x, y = c * k, r * k
                g.rect(x + 0.04, y + 0.04, k - 0.08, k - 0.08, open[i] and {214, 214, 208} or {130, 150, 175})
                if over and mine[i] then
                    g.disc(x + k / 2, y + k / 2, k * 0.28, {25, 25, 25})
                elseif flag[i] then
                    g.disc(x + k / 2, y + k / 2, k * 0.25, {220, 50, 40})
                elseif open[i] then
                    local n = near(i)
                    if n > 0 then g.text(x + k / 2, y + k / 2, tostring(n), NUMBERS[math.min(n, 4)]) end
                end
            end
        end,
        tap = function(g, x, y)
            if over then return end
            local i = math.floor(y * size / MAX) * size + math.floor(x * size / MAX) + 1
            if open[i] then return end
            if flagging then
                flags = flags + (flag[i] and -1 or 1)
                flag[i] = not flag[i] or nil
                g.status = "Mines left: " .. (total - flags)
            elseif not flag[i] then
                if not placed then lay(i) end
                if mine[i] then
                    over, g.status = true, "Boom! Press New game."
                else
                    reveal(i)
                    if opened == size * size - total then over, g.status = true, "Cleared! You win!"
                    else g.status = "Mines left: " .. (total - flags) end
                end
            end
            g.refresh()
        end,
    })
end

---------------------------------------------------------------------------
-- Snake (/snake). Swipe on the board (or use the buttons) to turn.
---------------------------------------------------------------------------
do
    local N = 17
    local DIRS = {up = {0, -1}, down = {0, 1}, left = {-1, 0}, right = {1, 0}}
    local snake, dir, turns, food, over, running, level, nextAt, best = {}, "right", {}, 1, false, false, 2, 0, 0
    local function placeFood()
        local used, free = {}, {}
        for _, i in ipairs(snake) do used[i] = true end
        for i = 1, N * N do if not used[i] then free[#free + 1] = i end end
        food = #free > 0 and free[math.random(#free)] or 0
    end
    local function steer(g, d)
        if over then return end
        local prev = turns[#turns] or dir
        local a, b = DIRS[d], DIRS[prev]
        if #turns < 2 and not (a[1] == -b[1] and a[2] == -b[2]) then turns[#turns + 1] = d end
        running = true
    end
    local function reset(g)
        local mid = (N // 2) * N
        snake, dir, turns = {mid + 5, mid + 4, mid + 3}, "right", {}
        over, running = false, false
        placeFood()
        g.status = "Swipe to start. Best: " .. best
    end
    local function step(g)
        dir = table.remove(turns, 1) or dir
        local head = snake[1] - 1
        local x, y = head % N + DIRS[dir][1], head // N + DIRS[dir][2]
        local i = y * N + x + 1
        local grow = i == food
        local hit = x < 0 or x >= N or y < 0 or y >= N
        for k = 1, #snake - (grow and 0 or 1) do if snake[k] == i then hit = true end end
        if hit then
            over, running = true, false
            g.status = "Crashed! Score " .. (#snake - 3) .. ". Best: " .. best
        else
            table.insert(snake, 1, i)
            if grow then placeFood() else snake[#snake] = nil end
            best = math.max(best, #snake - 3)
            g.status = "Score: " .. (#snake - 3) .. "   Best: " .. best
        end
        g.refresh()
    end
    makeGame({
        id = "snake", command = "snake", title = "Snake", cols = N, rows = N, new = reset, panelHeight = 340,
        controls = function(id)
            levelCombo(id, level)
            UI.Button(id .. "_up", {parent = id, text = "Up"})
            UI.Button(id .. "_left", {parent = id, text = "Left"})
            UI.SameLine(id .. "_sl1", {parent = id})
            UI.Button(id .. "_down", {parent = id, text = "Down"})
            UI.SameLine(id .. "_sl2", {parent = id})
            UI.Button(id .. "_right", {parent = id, text = "Right"})
            UI.Button(id .. "_pause", {parent = id, text = "Pause"})
        end,
        ui = function(g, name, event, value)
            if name == "level" and event == "change" then level = tonumber(value) or 2
            elseif event == "click" and name == "pause" then running = false
            elseif event == "click" and DIRS[name] then post(function() steer(g, name) end) end
        end,
        swipe = steer,
        draw = function(g)
            g.rect(0, 0, N, N, {25, 45, 30})
            if food > 0 then g.disc((food - 1) % N + 0.5, (food - 1) // N + 0.5, 0.4, {230, 60, 50}) end
            for k = #snake, 1, -1 do
                local i = snake[k] - 1
                g.rect(i % N + 0.08, i // N + 0.08, 0.84, 0.84, k == 1 and {170, 240, 90} or {90, 190, 70})
            end
        end,
        tick = function(g)
            if running and Script.GetTime() >= nextAt then
                nextAt = Script.GetTime() + ({260, 170, 110})[level]
                step(g)
            end
        end,
    })
end

---------------------------------------------------------------------------
-- Ludo (/ludo). Roll a 6 to leave home. Land on a rival to send it back.
-- Dotted squares are safe. A 6 gives another roll; three 6s in a row lose the turn.
---------------------------------------------------------------------------
do
    local TRACK = {{1,6},{2,6},{3,6},{4,6},{5,6},{6,5},{6,4},{6,3},{6,2},{6,1},{6,0},{7,0},{8,0},
        {8,1},{8,2},{8,3},{8,4},{8,5},{9,6},{10,6},{11,6},{12,6},{13,6},{14,6},{14,7},{14,8},
        {13,8},{12,8},{11,8},{10,8},{9,8},{8,9},{8,10},{8,11},{8,12},{8,13},{8,14},{7,14},{6,14},
        {6,13},{6,12},{6,11},{6,10},{6,9},{5,8},{4,8},{3,8},{2,8},{1,8},{0,8},{0,7},{0,6}}
    local NAMES = {"Red", "Blue", "Yellow", "Green"}
    local COLORS = {{255, 0, 0}, {0, 112, 224}, {250, 210, 48}, {0, 155, 24}}
    local BASE = {{0, 0}, {9, 0}, {9, 9}, {0, 9}}
    local SAFE = {[1] = true, [9] = true, [14] = true, [22] = true, [27] = true, [35] = true, [40] = true, [48] = true}
    -- progress: -1 home, 0..50 on the track, 51..55 home column, 56 finished
    local tokens, seats, at, die, rolled, over, human, rivals, level, waitUntil, sixes = {}, {}, 1, 0, false, false, 1, 3, 2, 0, 0

    local spinUntil, spinning = 0, false
    local function square(player, p) return (p + (player - 1) * 13) % 52 + 1 end
    local function canMove(player, t, n)
        local p = tokens[player][t]
        if p < 0 then return n == 6 end
        return p + n <= 56
    end
    local function movable(player, n)
        local out = {}
        for t = 1, 4 do if canMove(player, t, n) then out[#out + 1] = t end end
        return out
    end
    local function victims(player, p)
        local out = {}
        if p > 50 then return out end
        local s = square(player, p)
        if SAFE[s] then return out end
        for _, other in ipairs(seats) do
            if other ~= player then
                for t = 1, 4 do
                    local q = tokens[other][t]
                    if q >= 0 and q <= 50 and square(other, q) == s then out[#out + 1] = {other, t} end
                end
            end
        end
        return out
    end
    local function danger(player, p) -- could a rival reach this place with one roll?
        if p < 0 or p > 50 or SAFE[square(player, p)] then return false end
        local s = square(player, p)
        for _, other in ipairs(seats) do
            if other ~= player then
                for t = 1, 4 do
                    local q = tokens[other][t]
                    if q >= 0 and q <= 50 then
                        local gap = (s - square(other, q)) % 52
                        if gap >= 1 and gap <= 6 and q + gap <= 50 then return true end
                    end
                end
            end
        end
        return false
    end
    local function choose(player, list)
        if level == 1 then return list[math.random(#list)] end
        local best, bestScore
        for _, t in ipairs(list) do
            local p = tokens[player][t]
            local to = p < 0 and 0 or p + die
            local score = to + (p < 0 and 40 or 0) + (to == 56 and 80 or 0) + #victims(player, to) * 100
                + (to > 50 and p <= 50 and 30 or 0)
            if level == 3 then
                score = score + (danger(player, p) and 45 or 0) - (danger(player, to) and 55 or 0)
                    + (to <= 50 and SAFE[square(player, to)] and 20 or 0)
            end
            if not best or score > bestScore then best, bestScore = t, score end
        end
        return best
    end
    local function prompt(g)
        local who = seats[at]
        g.status = who == human and "Your turn (" .. NAMES[who] .. "). Tap ROLL." or NAMES[who] .. " (bot) is playing..."
        waitUntil = Script.GetTime() + 600
    end
    local function nextTurn(g)
        at, rolled, sixes = at % #seats + 1, false, 0
        prompt(g)
    end
    local function move(g, t)
        local who = seats[at]
        local p = tokens[who][t]
        local to = p < 0 and 0 or p + die
        local hit = victims(who, to)
        tokens[who][t] = to
        for _, v in ipairs(hit) do tokens[v[1]][v[2]] = -1 end
        local done = true
        for k = 1, 4 do if tokens[who][k] < 56 then done = false end end
        if done then
            over, rolled = true, false
            g.status = who == human and "You win!" or NAMES[who] .. " (bot) wins."
        elseif die == 6 then
            rolled = false
            prompt(g)
        else
            nextTurn(g)
        end
        g.refresh()
    end
    local function roll(g)
        if over or rolled or spinning then return end
        local who = seats[at]
        die, rolled = math.random(6), true
        sixes = die == 6 and sixes + 1 or 0
        local list = movable(who, die)
        local name = who == human and "You" or NAMES[who]
        if sixes == 3 then
            g.status = name .. " rolled three sixes. Turn lost."
            list = {}
        elseif #list == 0 then
            g.status = name .. " rolled " .. die .. ". No move."
        else
            g.status = name .. " rolled " .. die .. "." .. (who == human and " Tap a token." or "")
        end
        spinUntil, spinning = Script.GetTime() + 600, true -- the die tumbles first
        g.result, g.status = g.status, "Rolling..."
        waitUntil = spinUntil + 600
        g.pending = list
        g.refresh()
    end
    local function reset(g)
        local others = {{3}, {2, 3}, {2, 3, 4}} -- seats after yours, going round
        seats = {human}
        for _, step in ipairs(others[rivals]) do seats[#seats + 1] = (human + step - 2) % 4 + 1 end
        tokens = {}
        for _, s in ipairs(seats) do tokens[s] = {-1, -1, -1, -1} end
        at, die, rolled, over, sixes = 1, 0, false, false, 0
        spinUntil, spinning = 0, false
        g.pending = {}
        prompt(g)
    end
    local function spot(player, t) -- centre of a token in cells
        local p = tokens[player][t]
        if p < 0 then
            local b = BASE[player]
            return b[1] + 2 + ((t - 1) % 2) * 2, b[2] + 2 + ((t - 1) // 2) * 2
        elseif p <= 50 then
            local c = TRACK[square(player, p)]
            return c[1] + 0.5, c[2] + 0.5
        elseif p <= 55 then
            local k = p - 50
            local home = {{k, 7}, {7, k}, {14 - k, 7}, {7, 14 - k}}
            return home[player][1] + 0.5, home[player][2] + 0.5
        end
        local goal = {{6.35, 7.5}, {7.5, 6.35}, {8.65, 7.5}, {7.5, 8.65}}
        return goal[player][1], goal[player][2]
    end
    -- drawing helpers, all measured in board squares
    local PIPS = {{{0, 0}}, {{-1, -1}, {1, 1}}, {{-1, -1}, {0, 0}, {1, 1}}, {{-1, -1}, {1, -1}, {-1, 1}, {1, 1}},
        {{-1, -1}, {1, -1}, {0, 0}, {-1, 1}, {1, 1}}, {{-1, -1}, {1, -1}, {-1, 0}, {1, 0}, {-1, 1}, {1, 1}}}
    local function rounded(g, x, y, size, r, c)
        g.rect(x + r, y, size - r * 2, size, c)
        g.rect(x, y + r, size, size - r * 2, c)
        for i = 0, 3 do g.disc(x + r + (i % 2) * (size - r * 2), y + r + (i // 2) * (size - r * 2), r, c) end
    end
    local function fill(g, pts, c, step) -- polygon {x, y, ...} filled with thin strips
        step = step or 1 / 24
        local top, bottom = pts[2], pts[2]
        for i = 2, #pts, 2 do top, bottom = math.min(top, pts[i]), math.max(bottom, pts[i]) end
        local y = top
        while y < bottom - 0.001 do
            local mid, xs, j = y + step / 2, {}, #pts - 1
            for i = 1, #pts - 1, 2 do
                local x1, y1, x2, y2 = pts[j], pts[j + 1], pts[i], pts[i + 1]
                if (y1 > mid) ~= (y2 > mid) then xs[#xs + 1] = x1 + (mid - y1) / (y2 - y1) * (x2 - x1) end
                j = i
            end
            table.sort(xs)
            for i = 1, #xs - 1, 2 do g.rect(xs[i], y, xs[i + 1] - xs[i], step, c) end
            y = y + step
        end
    end
    local function star(g, x, y, r, c)
        local pts = {}
        for i = 0, 9 do
            local a, d = math.rad(i * 36 - 90), i % 2 == 0 and r or r * 0.45
            pts[#pts + 1], pts[#pts + 2] = x + math.cos(a) * d, y + math.sin(a) * d
        end
        fill(g, pts, c, r / 8)
    end
    makeGame({
        id = "ludo", command = "ludo", title = "Ludo", cols = 15, rows = 15, new = reset, panelHeight = 360,
        controls = function(id)
            UI.Button(id .. "_roll", {parent = id, text = "ROLL"})
            levelCombo(id, level)
            UI.Combo(id .. "_side", {parent = id, text = "You play", items = "Red|Blue|Yellow|Green", value = human})
            UI.Combo(id .. "_rivals", {parent = id, text = "Bots", items = "1|2|3", value = rivals})
        end,
        ui = function(g, name, event, value)
            if name == "roll" and event == "click" then
                post(function() if seats[at] == human then roll(g) end end)
            elseif event == "change" and name == "level" then level = tonumber(value) or 2
            elseif event == "change" and (name == "side" or name == "rivals") then
                local pick = tonumber(value) or 1
                post(function()
                    if name == "side" and pick ~= human then human = pick
                    elseif name == "rivals" and pick ~= rivals then rivals = pick
                    else return end
                    reset(g)
                    g.refresh()
                end)
            end
        end,
        draw = function(g)
            local WHITE, LINE = {255, 255, 255}, {25, 25, 25}
            g.rect(0, 0, 15, 15, LINE)
            local function cell(x, y, c) -- one square with a thin black border
                g.rect(x, y, 1, 1, LINE)
                g.rect(x + 0.035, y + 0.035, 0.93, 0.93, c)
            end
            for i, b in ipairs(BASE) do -- corners: white rounded box with four dots
                g.rect(b[1], b[2], 6, 6, COLORS[i])
                rounded(g, b[1] + 0.8, b[2] + 0.8, 4.4, 0.6, WHITE)
                rounded(g, b[1] + 1, b[2] + 1, 4, 0.5, COLORS[i])
                rounded(g, b[1] + 1.12, b[2] + 1.12, 3.76, 0.45, WHITE)
                for t = 0, 3 do g.disc(b[1] + 2 + (t % 2) * 2, b[2] + 2 + (t // 2) * 2, 0.55, COLORS[i]) end
            end
            for i, c in ipairs(TRACK) do
                local start = (i - 1) % 13 == 0
                local color = COLORS[(i - 1) // 13 + 1]
                cell(c[1], c[2], start and color or WHITE)
                if start then star(g, c[1] + 0.5, c[2] + 0.52, 0.34, WHITE) end
            end
            -- the other safe squares: a coloured dot with a star
            for _, safe in ipairs({{9, 2}, {22, 3}, {35, 4}, {48, 1}}) do
                local c = TRACK[safe[1]]
                g.disc(c[1] + 0.5, c[2] + 0.5, 0.36, COLORS[safe[2]])
                star(g, c[1] + 0.5, c[2] + 0.52, 0.27, WHITE)
            end
            for k = 1, 5 do
                local home = {{k, 7}, {7, k}, {14 - k, 7}, {7, 14 - k}}
                for i = 1, 4 do cell(home[i][1], home[i][2], COLORS[i]) end
            end
            -- centre triangles
            fill(g, {6, 6, 7.5, 7.5, 6, 9}, COLORS[1])
            fill(g, {6, 6, 9, 6, 7.5, 7.5}, COLORS[2])
            fill(g, {9, 6, 9, 9, 7.5, 7.5}, COLORS[3])
            fill(g, {6, 9, 7.5, 7.5, 9, 9}, COLORS[4])
            -- die, framed in the colour of whoever is playing
            local face = spinning and math.random(6) or (die > 0 and die or 6)
            local lift = spinning and math.random() * 0.16 - 0.08 or 0
            rounded(g, 6.68 + lift, 6.68 - lift, 1.64, 0.36, COLORS[seats[at]])
            rounded(g, 6.76 + lift, 6.76 - lift, 1.48, 0.3, {150, 150, 155})
            rounded(g, 6.76 + lift, 6.76 - lift, 1.4, 0.3, {236, 236, 238})
            for _, pip in ipairs(PIPS[face]) do
                g.disc(7.46 + lift + pip[1] * 0.4, 7.46 - lift + pip[2] * 0.4, 0.14, {30, 30, 34})
            end
            local stack = {}
            for _, s in ipairs(seats) do
                for t = 1, 4 do
                    local x, y = spot(s, t)
                    local key = x .. ":" .. y
                    stack[key] = (stack[key] or 0) + 1
                    local shift = (stack[key] - 1) * 0.14
                    g.disc(x + shift, y - shift, 0.44, LINE)
                    g.disc(x + shift, y - shift, 0.38, WHITE)
                    g.disc(x + shift, y - shift, 0.29, COLORS[s])
                    g.text(x + shift, y - shift, tostring(t), s == 3 and LINE or WHITE)
                end
            end
            if rolled and not spinning and seats[at] == human then
                for _, t in ipairs(g.pending) do
                    local x, y = spot(human, t)
                    g.disc(x, y, 0.56, LINE, 255, true)
                end
            end
            if not over and not rolled and seats[at] == human then g.text(7.5, 8.66, "ROLL", WHITE) end
        end,
        tap = function(g, x, y)
            if over or spinning or seats[at] ~= human then return end
            if not rolled then
                if x >= 6 and x < 9 and y >= 6 and y < 9 then roll(g) end
                return
            end
            local best, dist
            for _, t in ipairs(g.pending) do
                local tx, ty = spot(human, t)
                local d = (tx - x) ^ 2 + (ty - y) ^ 2
                if d < 1 and (not dist or d < dist) then best, dist = t, d end
            end
            if best then move(g, best) end
        end,
        tick = function(g)
            if spinning then
                if Script.GetTime() >= spinUntil then spinning, g.status = false, g.result end
                g.refresh()
                return
            end
            if over or Script.GetTime() < waitUntil then return end
            local who = seats[at]
            if not rolled then
                if who ~= human then roll(g) end
            elseif #g.pending == 0 then
                nextTurn(g)
                g.refresh()
            elseif who ~= human then
                move(g, choose(who, g.pending))
            elseif #g.pending == 1 then
                move(g, g.pending[1])
            end
        end,
    })
end

---------------------------------------------------------------------------
-- Tetris (/tetris). Swipe left/right to move, up (or tap) to turn, down to drop.
---------------------------------------------------------------------------
do
    local W, H = 10, 20
    -- {box size, {cells}, colour}
    local SHAPES = {
        {4, {{0, 1}, {1, 1}, {2, 1}, {3, 1}}, {0, 205, 215}}, {2, {{0, 0}, {1, 0}, {0, 1}, {1, 1}}, {245, 215, 0}},
        {3, {{1, 0}, {0, 1}, {1, 1}, {2, 1}}, {255, 135, 0}}, {3, {{1, 0}, {2, 0}, {0, 1}, {1, 1}}, {90, 205, 20}},
        {3, {{0, 0}, {1, 0}, {1, 1}, {2, 1}}, {225, 25, 30}}, {3, {{0, 0}, {0, 1}, {1, 1}, {2, 1}}, {0, 120, 230}},
        {3, {{2, 0}, {0, 1}, {1, 1}, {2, 1}}, {170, 60, 220}}}
    local well, piece, nextKind, score, lines, best, level = {}, nil, 1, 0, 0, 0, 2
    local over, running, fallAt = false, false, 0

    local function fits(p, x, y, cells)
        for _, c in ipairs(cells or p.cells) do
            local cx, cy = x + c[1], y + c[2]
            if cx < 0 or cx >= W or cy >= H or (cy >= 0 and well[cy * W + cx + 1]) then return false end
        end
        return true
    end
    local function spawn()
        local s = SHAPES[nextKind]
        piece = {size = s[1], cells = s[2], color = s[3], x = (W - s[1]) // 2, y = 0}
        nextKind = math.random(#SHAPES)
        if not fits(piece, piece.x, piece.y) then over, running = true, false end
    end
    local function report(g)
        best = math.max(best, score)
        g.status = (over and "Game over! " or running and "" or "Tap to start. ")
            .. "Score " .. score .. "  Lines " .. lines .. "  Best " .. best
    end
    local function lock()
        for _, c in ipairs(piece.cells) do well[(piece.y + c[2]) * W + piece.x + c[1] + 1] = piece.color end
        local kept, cleared = {}, 0
        for y = H - 1, 0, -1 do
            local full = true
            for x = 1, W do if not well[y * W + x] then full = false end end
            if full then cleared = cleared + 1 else kept[#kept + 1] = y end
        end
        if cleared > 0 then
            local new = {}
            for k, y in ipairs(kept) do
                for x = 1, W do new[(H - k) * W + x] = well[y * W + x] end
            end
            well = new
            lines = lines + cleared
            score = score + ({100, 300, 500, 800})[cleared]
        end
        spawn()
    end
    local function act(g, what)
        if over then return end
        if not running then running = true fallAt = Script.GetTime() + 500 report(g) g.refresh() return end
        if what == "left" or what == "right" then
            local x = piece.x + (what == "left" and -1 or 1)
            if fits(piece, x, piece.y) then piece.x = x end
        elseif what == "up" then
            local turned = {}
            for _, c in ipairs(piece.cells) do turned[#turned + 1] = {piece.size - 1 - c[2], c[1]} end
            for _, shift in ipairs({0, -1, 1, -2, 2}) do -- nudge away from walls
                if fits(piece, piece.x + shift, piece.y, turned) then
                    piece.cells, piece.x = turned, piece.x + shift
                    break
                end
            end
        elseif what == "down" then
            while fits(piece, piece.x, piece.y + 1) do piece.y, score = piece.y + 1, score + 2 end
            lock()
        end
        report(g)
        g.refresh()
    end
    makeGame({
        id = "tetris", command = "tetris", title = "Tetris", cols = 16, rows = 20, panelHeight = 340,
        new = function(g)
            well, score, lines, over, running = {}, 0, 0, false, false
            nextKind = math.random(#SHAPES)
            spawn()
            report(g)
        end,
        controls = function(id)
            levelCombo(id, level)
            UI.Button(id .. "_up", {parent = id, text = "Turn"})
            UI.Button(id .. "_left", {parent = id, text = "Left"})
            UI.SameLine(id .. "_sl1", {parent = id})
            UI.Button(id .. "_right", {parent = id, text = "Right"})
            UI.Button(id .. "_down", {parent = id, text = "Drop"})
            UI.Button(id .. "_pause", {parent = id, text = "Pause"})
        end,
        ui = function(g, name, event, value)
            if name == "level" and event == "change" then level = tonumber(value) or 2
            elseif event == "click" and name == "pause" then
                post(function() running = false report(g) g.refresh() end)
            elseif event == "click" then post(function() act(g, name) end) end
        end,
        swipe = act,
        tap = function(g) act(g, "up") end,
        draw = function(g)
            for k = 0, 19 do -- deep blue background, lighter towards the middle
                local glow = 1 - math.abs(k - 9) / 10
                g.rect(0, k, 16, 1, {8, math.floor(14 + 34 * glow), math.floor(48 + 70 * glow)})
            end
            for x = 1, W - 1 do g.rect(x - 0.015, 0, 0.03, H, {255, 255, 255}, 14) end
            g.rect(W, 0, 0.1, H, {90, 150, 255}, 150)
            local function shade(c, k) -- k > 0 lighter, k < 0 darker
                local to = k > 0 and 255 or 0
                local m = math.abs(k)
                return {math.floor(c[1] + (to - c[1]) * m), math.floor(c[2] + (to - c[2]) * m),
                    math.floor(c[3] + (to - c[3]) * m)}
            end
            local function block(x, y, c) -- bevelled gem tile with a dotted face
                g.rect(x + 0.02, y + 0.02, 0.96, 0.96, shade(c, -0.45))
                g.rect(x + 0.06, y + 0.06, 0.88, 0.14, shade(c, 0.6))
                g.rect(x + 0.06, y + 0.2, 0.14, 0.6, shade(c, 0.3))
                g.rect(x + 0.8, y + 0.2, 0.14, 0.6, shade(c, -0.2))
                g.rect(x + 0.2, y + 0.2, 0.6, 0.6, c)
                for i = 0, 3 do
                    g.rect(x + 0.32 + (i % 2) * 0.24, y + 0.32 + (i // 2) * 0.24, 0.12, 0.12, shade(c, 0.4))
                end
            end
            for i = 1, W * H do
                if well[i] then block((i - 1) % W, (i - 1) // W, well[i]) end
            end
            if not over then
                local ghost = piece.y
                while fits(piece, piece.x, ghost + 1) do ghost = ghost + 1 end
                for _, c in ipairs(piece.cells) do
                    g.rect(piece.x + c[1] + 0.08, ghost + c[2] + 0.08, 0.84, 0.84, piece.color, 55)
                end
                for _, c in ipairs(piece.cells) do block(piece.x + c[1], piece.y + c[2], piece.color) end
            end
            local function panel(y, h) g.rect(10.5, y, 5, h, {0, 0, 0}, 110) end
            panel(0.5, 4.5)
            g.text(13, 1.1, "NEXT", {255, 255, 255})
            local s = SHAPES[nextKind]
            for _, c in ipairs(s[2]) do block(13 - s[1] / 2 + c[1], 2 + c[2], s[3]) end
            panel(6, 2.6)
            g.text(13, 6.7, "SCORE", {140, 200, 255})
            g.text(13, 7.8, tostring(score), {255, 230, 90})
            panel(9.2, 2.6)
            g.text(13, 9.9, "LINES", {140, 200, 255})
            g.text(13, 11, tostring(lines), {255, 230, 90})
        end,
        tick = function(g)
            if running and Script.GetTime() >= fallAt then
                fallAt = Script.GetTime() + math.max(90, ({800, 500, 280})[level] - lines * 8)
                if fits(piece, piece.x, piece.y + 1) then piece.y = piece.y + 1 else lock() end
                report(g)
                g.refresh()
            end
        end,
    })
end

---------------------------------------------------------------------------
-- Battleship (/battleship). Tap the right-hand sea to fire. You and the bot take turns.
---------------------------------------------------------------------------
do
    local SIZES = {5, 4, 3, 3, 2}
    local NAMES = {"CARRIER", "BATTLESHIP", "CRUISER", "SUBMARINE", "DESTROYER"}
    local mine, theirs, level, over, botAt, started = nil, nil, 2, false, nil, false
    local GY = 3.2 -- top of the grids, in board squares
    local NAVY, PAPER, INK, RED = {32, 62, 100}, {240, 234, 220}, {25, 35, 55}, {205, 35, 40}

    -- A ship hull lying over its cells, drawn in thin strips.
    local function hull(g, x, y, size, across, color)
        local function part(along, side, len, thick, c) -- along the ship, across the ship
            if across then g.rect(x + along, y + side, len, thick, c)
            else g.rect(x + side, y + along, thick, len, c) end
        end
        local n = size * 8
        local step = size / n
        for k = 0, n - 1 do
            local u = (k + 0.5) * step
            local half = 0.34 * math.min(1, math.sqrt(u / 0.8), math.sqrt((size - u) / 0.45))
            part(k * step, 0.5 - half, step, half * 2, INK)
            if half > 0.07 and u > 0.12 and u < size - 0.1 then part(k * step, 0.5 - half + 0.06, step, half * 2 - 0.12, color) end
        end
        part(size * 0.38, 0.36, size * 0.26, 0.28, {105, 112, 124}) -- bridge
        for _, u in ipairs({size * 0.2, size * 0.78}) do
            if across then g.disc(x + u, y + 0.5, 0.13, {105, 112, 124})
            else g.disc(x + 0.5, y + u, 0.13, {105, 112, 124}) end
        end
    end
    local function peg(g, x, y, hit, radius)
        g.disc(x, y, radius, INK)
        g.disc(x, y, radius * 0.78, hit and RED or {252, 252, 250})
    end

    local function fleet()
        local sea = {ship = {}, shot = {}, ships = {}}
        for _, size in ipairs(SIZES) do
            while true do
                local across = math.random(2) == 1
                local r = math.random(0, across and 9 or 10 - size)
                local c = math.random(0, across and 10 - size or 9)
                local cells, free = {}, true
                for k = 0, size - 1 do
                    local i = (r + (across and 0 or k)) * 10 + c + (across and k or 0) + 1
                    if sea.ship[i] then free = false end
                    cells[#cells + 1] = i
                end
                if free then
                    local ship = {cells = cells, left = size}
                    for _, i in ipairs(cells) do sea.ship[i] = ship end
                    sea.ships[#sea.ships + 1] = ship
                    break
                end
            end
        end
        return sea
    end
    local function fire(sea, i)
        sea.shot[i] = true
        local ship = sea.ship[i]
        if not ship then return "miss" end
        ship.left = ship.left - 1
        return ship.left == 0 and "sunk" or "hit"
    end
    local function afloat(sea)
        local n = 0
        for _, s in ipairs(sea.ships) do if s.left > 0 then n = n + 1 end end
        return n
    end
    -- The bot only uses what a player could see: its hits, misses and sunk ships.
    local function botTarget()
        local function wounded(i)
            return mine.shot[i] and mine.ship[i] and mine.ship[i].left > 0
        end
        local near, inLine, open, checker = {}, {}, {}, {}
        for i = 1, 100 do
            if not mine.shot[i] then
                local r, c = (i - 1) // 10, (i - 1) % 10
                open[#open + 1] = i
                if (r + c) % 2 == 0 then checker[#checker + 1] = i end
                local touching, lined = false, false
                for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
                    local y, x = r + d[1], c + d[2]
                    if y >= 0 and y < 10 and x >= 0 and x < 10 and wounded(y * 10 + x + 1) then
                        touching = true
                        local y2, x2 = y + d[1], x + d[2]
                        if y2 >= 0 and y2 < 10 and x2 >= 0 and x2 < 10 and wounded(y2 * 10 + x2 + 1) then lined = true end
                    end
                end
                if touching then near[#near + 1] = i end
                if lined then inLine[#inLine + 1] = i end
            end
        end
        local list = open
        if level == 3 and #inLine > 0 then list = inLine
        elseif level >= 2 and #near > 0 then list = near
        elseif level == 3 and #checker > 0 then list = checker end
        return list[math.random(#list)]
    end
    local function reset(g)
        mine, theirs, over, botAt, started = fleet(), fleet(), false, nil, false
        g.status = "Fire at the right-hand sea. Shuffle ships first if you like."
    end
    makeGame({
        id = "battleship", command = "battleship", title = "Battleship", cols = 23, rows = 18,
        new = reset, panelHeight = 320,
        controls = function(id)
            levelCombo(id, level)
            UI.Button(id .. "_shuffle", {parent = id, text = "Shuffle ships"})
        end,
        ui = function(g, name, event, value)
            if name == "level" and event == "change" then level = tonumber(value) or 2
            elseif name == "shuffle" and event == "click" then
                post(function() if not started then mine = fleet() g.refresh() end end)
            end
        end,
        draw = function(g)
            g.rect(0, 0, 23, 18, PAPER)
            g.rect(0.2, 1.15, 22.6, 0.08, NAVY)
            g.text(11.5, 0.6, "BATTLESHIP - THE CLASSIC BOARD GAME", NAVY)
            g.text(6, 1.7, "OUR FLEET (" .. afloat(mine) .. " AFLOAT)", INK)
            g.text(18, 1.7, "ENEMY TARGET (" .. afloat(theirs) .. " AFLOAT)", INK)
            for side, sea in ipairs({mine, theirs}) do
                local ox = side == 1 and 1 or 13
                g.rect(ox - 0.9, GY - 0.95, 10.95, 11, NAVY)
                g.rect(ox, GY, 10, 10, {110, 122, 140})
                for k = 0, 9 do
                    g.text(ox + k + 0.5, GY - 0.45, string.char(65 + k), {255, 255, 255})
                    g.text(ox - 0.45, GY + k + 0.5, tostring(k + 1), {255, 255, 255})
                end
                local water = side == 1 and {250, 249, 244} or {198, 205, 214}
                for i = 0, 99 do g.rect(ox + i % 10 + 0.03, GY + i // 10 + 0.03, 0.94, 0.94, water) end
                for _, ship in ipairs(sea.ships) do
                    if side == 1 or over or ship.left == 0 then
                        local first = ship.cells[1] - 1
                        hull(g, ox + first % 10, GY + first // 10, #ship.cells, ship.cells[2] - ship.cells[1] == 1,
                            ship.left == 0 and {120, 100, 100} or {165, 173, 184})
                    end
                end
                for i = 1, 100 do
                    if sea.shot[i] then
                        local x, y = ox + (i - 1) % 10 + 0.5, GY + (i - 1) // 10 + 0.5
                        local ship = sea.ship[i]
                        peg(g, x, y, ship ~= nil, 0.3)
                        if ship and ship.left == 0 then g.text(x, y, "X", {20, 0, 0}) end
                    end
                end
            end
            for k, name in ipairs(NAMES) do
                local y = GY + 10.1 + k * 0.72
                local own, foe = mine.ships[k], theirs.ships[k]
                g.text(3, y, name .. " " .. SIZES[k], INK)
                for n, i in ipairs(own.cells) do peg(g, 5.6 + n * 0.75, y, mine.shot[i], 0.28) end
                g.text(15.5, y, "ENEMY " .. name, INK)
                hull(g, 18.4, y - 0.5, SIZES[k] * 0.6, true, foe.left == 0 and {120, 100, 100} or {165, 173, 184})
                if foe.left == 0 then g.text(21.9, y, "SUNK", RED) end
            end
            peg(g, 6.9, 17.55, false, 0.25)
            g.text(9.6, 17.55, "WHITE PEG (MISS)", INK)
            peg(g, 12.5, 17.55, true, 0.25)
            g.text(14.9, 17.55, "RED PEG (HIT)", INK)
        end,
        tap = function(g, x, y)
            if over or botAt then return end
            local cx, cy = math.floor(x - 13), math.floor(y - GY)
            if cx < 0 or cx > 9 or cy < 0 or cy > 9 then return end
            local i = cy * 10 + cx + 1
            if theirs.shot[i] then return end
            started = true
            local result = fire(theirs, i)
            if afloat(theirs) == 0 then
                over, g.status = true, "All enemy ships sunk. You win!"
            else
                g.status = (result == "miss" and "Miss." or result == "hit" and "Hit!" or "You sank a ship!") .. " Bot is aiming..."
                botAt = Script.GetTime() + 800
            end
            g.refresh()
        end,
        tick = function(g)
            if over or not botAt or Script.GetTime() < botAt then return end
            botAt = nil
            local result = fire(mine, botTarget())
            if afloat(mine) == 0 then
                over, g.status = true, "Your fleet is sunk. Bot wins."
            else
                g.status = (result == "miss" and "Bot missed." or result == "hit" and "Bot hit your ship!"
                    or "Bot sank your ship!") .. " Your shot."
            end
            g.refresh()
        end,
    })
end

---------------------------------------------------------------------------
-- Memory Match (/memory) with playing cards, against the bot.
-- A pair is the same rank in the same colour (7 hearts + 7 diamonds). A pair gives another turn.
---------------------------------------------------------------------------
do
    local GRIDS = {{4, 4}, {6, 4}, {6, 6}} -- columns, rows
    local RANKS = {"A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"}
    local suits = {} -- 1 spade, 2 heart, 3 club, 4 diamond
    local level, cols, rows = 2, 6, 4
    local cards, gone, flipped, known, score, turn, over, waitUntil = {}, {}, {}, {}, {0, 0}, 1, false, nil

    local function reset(g)
        cols, rows = GRIDS[level][1], GRIDS[level][2]
        -- pair ids 1..13 are the black ranks, 14..26 the red ones
        local ids = {}
        for i = 1, 26 do ids[i] = i end
        cards, suits = {}, {}
        for i = 1, cols * rows // 2 do
            local id = table.remove(ids, math.random(#ids))
            cards[#cards + 1], suits[#suits + 1] = id, id > 13 and 2 or 1
            cards[#cards + 1], suits[#suits + 1] = id, id > 13 and 4 or 3
        end
        for i = #cards, 2, -1 do
            local j = math.random(i)
            cards[i], cards[j] = cards[j], cards[i]
            suits[i], suits[j] = suits[j], suits[i]
        end
        gone, flipped, known, score, turn, over, waitUntil = {}, {}, {}, {0, 0}, 1, false, nil
        g.status = "Your turn. Flip two cards."
    end
    local function flip(g, i)
        flipped[#flipped + 1] = i
        -- the bot remembers a card it has seen only some of the time
        if math.random() < ({0.25, 0.55, 0.9})[level] then known[i] = cards[i] end
        if #flipped == 2 then waitUntil = Script.GetTime() + 1100 end
        g.refresh()
    end
    local function botPick()
        local hidden = {}
        for i = 1, #cards do
            if not gone[i] and i ~= flipped[1] then hidden[#hidden + 1] = i end
        end
        for _, i in ipairs(hidden) do
            if flipped[1] then
                if known[i] == cards[flipped[1]] then return i end
            elseif known[i] then
                for _, j in ipairs(hidden) do
                    if j ~= i and known[j] == known[i] then return i end
                end
            end
        end
        local fresh = {}
        for _, i in ipairs(hidden) do if not known[i] then fresh[#fresh + 1] = i end end
        local list = #fresh > 0 and fresh or hidden
        return list[math.random(#list)]
    end
    local function settle(g)
        local a, b = flipped[1], flipped[2]
        flipped, waitUntil = {}, nil
        if cards[a] == cards[b] then
            gone[a], gone[b], known[a], known[b] = turn, turn, nil, nil
            score[turn] = score[turn] + 1
        else
            turn = 3 - turn
        end
        local tally = "  You " .. score[1] .. " - " .. score[2] .. " Bot"
        if score[1] + score[2] == #cards // 2 then
            over = true
            g.status = (score[1] > score[2] and "You win!" or score[1] < score[2] and "Bot wins." or "Draw.") .. tally
        else
            g.status = (turn == 1 and "Your turn." or "Bot's turn.") .. tally
            if turn == 2 then waitUntil = Script.GetTime() + 700 end
        end
        g.refresh()
    end
    local function suit(g, x, y, r, kind) -- r = half the symbol's width
        local c = (kind == 2 or kind == 4) and {205, 25, 40} or {25, 25, 30}
        local function taper(top, height, from, to) -- stack of strips
            for k = 0, 9 do
                local w = from + (to - from) * (k + 0.5) / 10
                g.rect(x - w, top + k * height / 10, w * 2, height / 10, c)
            end
        end
        if kind == 2 then -- heart
            g.disc(x - r * 0.48, y - r * 0.3, r * 0.54, c)
            g.disc(x + r * 0.48, y - r * 0.3, r * 0.54, c)
            taper(y - r * 0.16, r * 1.2, r * 0.98, 0)
        elseif kind == 4 then -- diamond
            taper(y - r * 1.15, r * 1.15, 0, r * 0.85)
            taper(y, r * 1.15, r * 0.85, 0)
        elseif kind == 1 then -- spade
            taper(y - r * 1.15, r * 1.3, 0, r * 0.98)
            g.disc(x - r * 0.48, y + r * 0.2, r * 0.54, c)
            g.disc(x + r * 0.48, y + r * 0.2, r * 0.54, c)
            taper(y + r * 0.35, r * 0.8, 0, r * 0.36)
        else -- club
            g.disc(x, y - r * 0.55, r * 0.5, c)
            g.disc(x - r * 0.52, y + r * 0.2, r * 0.5, c)
            g.disc(x + r * 0.52, y + r * 0.2, r * 0.5, c)
            taper(y, r * 1.15, 0, r * 0.36)
        end
    end
    local function rounded(g, x, y, w, h, c)
        local r = w * 0.1
        g.rect(x + r, y, w - r * 2, h, c)
        g.rect(x, y + r, w, h - r * 2, c)
        for i = 0, 3 do g.disc(x + r + (i % 2) * (w - r * 2), y + r + (i // 2) * (h - r * 2), r, c) end
    end
    makeGame({
        id = "memory", command = "memory", title = "Memory Match", cols = 6, rows = 8, new = reset,
        controls = function(id) levelCombo(id, level) end,
        ui = function(g, name, event, value)
            if name == "level" and event == "change" then
                local pick = tonumber(value) or 2
                post(function() if pick ~= level then level = pick reset(g) g.refresh() end end)
            end
        end,
        draw = function(g)
            g.rect(0, 0, 6, 8, {18, 100, 62}) -- green felt
            local w, h = 6 / cols, 8 / rows
            local cw = math.min(w - 0.1, (h - 0.1) * 0.72)
            local ch = math.min(h - 0.1, cw * 1.45)
            for i = 1, #cards do
                local x = ((i - 1) % cols) * w + (w - cw) / 2
                local y = ((i - 1) // cols) * h + (h - ch) / 2
                local up = i == flipped[1] or i == flipped[2]
                if gone[i] then -- taken: an empty place, tinted with the winner's colour
                    rounded(g, x, y, cw, ch, gone[i] == 1 and {40, 135, 85} or {105, 85, 60})
                else
                    rounded(g, x + 0.03, y + 0.05, cw, ch, {8, 50, 30})
                    rounded(g, x, y, cw, ch, {250, 250, 247})
                    if up then
                        local rank = RANKS[(cards[i] - 1) % 13 + 1]
                        local ink = cards[i] > 13 and {205, 25, 40} or {25, 25, 30}
                        g.text(x + cw * 0.22, y + ch * 0.14, rank, ink)
                        g.text(x + cw * 0.78, y + ch * 0.86, rank, ink)
                        suit(g, x + cw / 2, y + ch / 2, cw * 0.24, suits[i])
                    else -- card back
                        g.rect(x + cw * 0.09, y + ch * 0.07, cw * 0.82, ch * 0.86, {170, 30, 45})
                        g.rect(x + cw * 0.17, y + ch * 0.12, cw * 0.66, ch * 0.76, {245, 225, 190})
                        g.rect(x + cw * 0.21, y + ch * 0.145, cw * 0.58, ch * 0.71, {170, 30, 45})
                        suit(g, x + cw / 2, y + ch / 2, cw * 0.17, 4)
                    end
                end
            end
        end,
        tap = function(g, x, y)
            if over or turn ~= 1 or #flipped >= 2 then return end
            local i = math.floor(y * rows / 8) * cols + math.floor(x * cols / 6) + 1
            if not gone[i] and i ~= flipped[1] then flip(g, i) end
        end,
        tick = function(g)
            if over or not waitUntil or Script.GetTime() < waitUntil then return end
            if #flipped == 2 then settle(g)
            elseif turn == 2 then
                waitUntil = Script.GetTime() + 700
                flip(g, botPick())
            end
        end,
    })
end

---------------------------------------------------------------------------
-- Rocket Run (/rocket or /flappy). Touch the board to boost. Fly between the crystals.
---------------------------------------------------------------------------
do
    local W, H, GROUND = 12, 18, 16.5
    local BIRD_X, R = 3.5, 0.55
    local y, speed, pipes, score, best, level = 8, 0, {}, 0, 0, 2
    local running, over, lastTime, overAt = false, false, 0, 0
    local MODES = {{gap = 6, pace = 3.6}, {gap = 5.2, pace = 4.5}, {gap = 4.5, pace = 5.4}}

    local lastTop = 5
    local function newPipe(x)
        local gap = MODES[level].gap
        -- never too far above or below the gap before it
        local low, high = math.max(1.5, lastTop - 3), math.min(GROUND - gap - 1.5, lastTop + 3)
        lastTop = math.min(low, high) + math.random() * math.abs(high - low)
        return {x = x, top = lastTop, gap = gap, passed = false}
    end
    local drift = 0 -- how far the scenery has moved
    local function reset(g)
        y, speed, score, running, over, lastTop = 8, 0, 0, false, false, 5
        pipes = {newPipe(W + 2), newPipe(W + 9), newPipe(W + 16)}
        g.status = "Touch the board to start. Best: " .. best
    end
    local function flap(g)
        if over then
            if Script.GetTime() - overAt < 800 then return end -- no accidental restart
            reset(g)
        end
        if not running then
            running, lastTime = true, Script.GetTime()
        end
        speed = -9.5
        g.status = "Score: " .. score .. "   Best: " .. best
    end
    local function crash(g)
        running, over, overAt = false, true, Script.GetTime()
        g.status = "Crashed! Score " .. score .. ". Best: " .. best .. ". Touch to retry."
    end
    local function advance(g, dt)
        speed = math.min(14, speed + 28 * dt)
        y = y + speed * dt
        if y < R then y, speed = R, 0 end
        if y + R >= GROUND then y = GROUND - R crash(g) return end
        local last = 0
        for _, p in ipairs(pipes) do last = math.max(last, p.x) end
        for i, p in ipairs(pipes) do
            p.x = p.x - MODES[level].pace * dt
            -- closest point of the pillar to the bird
            local nx = math.max(p.x, math.min(BIRD_X, p.x + 2))
            local dx = BIRD_X - nx
            local upper = y - math.min(y, p.top)
            local lower = y - math.max(y, p.top + p.gap)
            if dx * dx + upper * upper < R * R or dx * dx + lower * lower < R * R then crash(g) return end
            if not p.passed and p.x + 2 < BIRD_X - R then
                p.passed, score = true, score + 1
                best = math.max(best, score)
                g.status = "Score: " .. score .. "   Best: " .. best
            end
            if p.x < -2.4 then pipes[i] = newPipe(last + 7) last = last + 7 end
        end
    end
    makeGame({
        id = "flappy", command = "flappy", title = "Rocket Run", cols = W, rows = H, new = reset,
        controls = function(id)
            levelCombo(id, level)
            UI.Button(id .. "_flap", {parent = id, text = "Boost"})
        end,
        ui = function(g, name, event, value)
            if name == "flap" and event == "click" then post(function() flap(g) g.refresh() end)
            elseif name == "level" and event == "change" then
                local pick = tonumber(value) or 2
                post(function() if pick ~= level then level = pick reset(g) g.refresh() end end)
            end
        end,
        press = function(g) flap(g) g.refresh() end,
        draw = function(g)
            local function span(x, top, w, h, col, alpha) -- a box cut off at the sides of the board
                local l, r = math.max(0, x), math.min(W, x + w)
                if r > l and h > 0 then g.rect(l, top, r - l, h, col, alpha) end
            end
            g.rect(0, 0, W, H, {14, 16, 42})
            for i = 0, 39 do -- two layers of stars, the near one moves faster
                local near = i % 3 == 0
                local x = (i * 5.37 - drift * (near and 0.5 or 0.2)) % (W - 0.2)
                local sy, size = (i * 7.91) % (H - 0.4), near and 0.11 or 0.06
                g.rect(x, sy, size, size, {255, 255, 255}, near and 230 or 130)
            end
            g.disc(9, 13.5, 1.7, {110, 80, 190})
            g.disc(8.6, 13.1, 1.15, {135, 100, 215})
            g.rect(6.4, 13.55, 5.2, 0.16, {235, 190, 120}, 210)
            for _, p in ipairs(pipes) do -- crystal columns with pointed ends
                for _, part in ipairs({{0, p.top, -1}, {p.top + p.gap, H, 1}}) do
                    local tip = part[3] < 0 and part[2] or part[1] -- the edge beside the gap
                    local body = part[3] < 0 and part[1] or part[1] + 0.6
                    local length = part[2] - part[1] - 0.6
                    span(p.x, body, 0.6, length, {120, 240, 255})
                    span(p.x + 0.6, body, 0.9, length, {50, 185, 235})
                    span(p.x + 1.5, body, 0.5, length, {30, 115, 190})
                    for k = 0, 5 do
                        local half = 1 - k / 7
                        local sy = part[3] < 0 and tip - 0.6 + k * 0.1 or tip + 0.5 - k * 0.1
                        span(p.x + 1 - half, sy, half, 0.1, {120, 240, 255})
                        span(p.x + 1, sy, half, 0.1, {50, 185, 235})
                    end
                end
            end
            g.rect(0, GROUND, W, H - GROUND, {92, 96, 118}) -- moon surface
            g.rect(0, GROUND, W, 0.18, {170, 175, 198})
            for i = 0, 7 do
                local x = (i * 1.7 - drift) % (W - 1)
                g.rect(x, GROUND + 0.45 + (i % 3) * 0.28, 0.7, 0.18, {66, 70, 90})
            end
            -- the rocket
            local x = BIRD_X
            if running and speed < 0 then
                local flicker = math.random() * 0.25
                g.disc(x - 0.8, y, 0.25, {255, 140, 30})
                g.disc(x - 1.05 - flicker, y, 0.16, {255, 190, 50})
                g.disc(x - 0.75, y, 0.13, {255, 245, 180})
            end
            for k = 0, 4 do -- fins
                g.rect(x - 0.6 + k * 0.07, y - 0.62 + k * 0.08, 0.32, 0.09, {225, 55, 70})
                g.rect(x - 0.6 + k * 0.07, y + 0.53 - k * 0.08, 0.32, 0.09, {225, 55, 70})
            end
            g.rect(x - 0.6, y - 0.32, 0.9, 0.64, {236, 240, 248})
            g.rect(x - 0.6, y + 0.14, 0.9, 0.18, {185, 195, 215})
            g.rect(x - 0.65, y - 0.22, 0.1, 0.44, {120, 128, 150})
            for k = 0, 7 do -- nose cone
                local half = 0.32 * math.sqrt(1 - k / 8)
                g.rect(x + 0.3 + k * 0.08, y - half, 0.09, half * 2, {225, 55, 70})
            end
            g.disc(x, y, 0.2, {60, 70, 100})
            g.disc(x, y, 0.14, {120, 215, 255})
            g.text(W / 2, 1.2, "SCORE " .. score, {255, 255, 255})
            if over then g.text(W / 2, 8, "GAME OVER", {255, 255, 255})
            elseif not running then g.text(W / 2, 11, "TOUCH TO BOOST", {255, 255, 255}) end
        end,
        tick = function(g)
            if not running then return end
            local now = Script.GetTime()
            local dt = math.min(0.1, (now - lastTime) / 1000) -- a hitch must not teleport the bird
            lastTime = now
            drift = drift + MODES[level].pace * dt
            advance(g, dt)
            g.refresh()
        end,
    })
    commands.rocket = commands.flappy
end

---------------------------------------------------------------------------
-- Land Tycoon (/tycoon). Roll, buy places, collect rent, outlast the bots.
-- Own both places of a colour for double rent and to add floors.
-- After 30 rounds the richest player wins. Play gems only, nothing is real.
---------------------------------------------------------------------------
do
    local START_CASH, BONUS, MAXROUND = 1000, 200, 30
    local NAMES = {"You", "Ruby", "Jade", "Amber"}
    local PCOL = {{40, 130, 240}, {225, 55, 70}, {40, 170, 90}, {240, 165, 30}}
    local DIST = {{150, 100, 70}, {90, 200, 220}, {225, 100, 180}, {245, 140, 40},
        {215, 60, 60}, {235, 205, 50}, {70, 170, 80}, {90, 90, 200}}
    local SPACES = {{kind = "start", name = "START"}}
    do
        local places = {"Mud Hut", "Cottage", "Ice Cap", "Igloo", "Candy", "Bakery", "Docks", "Harbor",
            "Forge", "Volcano", "Desert", "Oasis", "Forest", "Treetop", "Castle", "Sky City"}
        local others = {{kind = "camp", name = "CAMP"}, {kind = "gift", name = "CHEST"}, {kind = "trap", name = "TRAP"}}
        local n = 0
        for side = 1, 4 do
            for k = 1, 5 do
                if k == 3 then
                    SPACES[#SPACES + 1] = side % 2 == 1 and {kind = "luck", name = "LUCK"} or {kind = "fine", name = "PENALTY"}
                else
                    n = n + 1
                    SPACES[#SPACES + 1] = {kind = "land", name = places[n], district = (n + 1) // 2,
                        price = 60 + n * 20}
                end
            end
            if others[side] then SPACES[#SPACES + 1] = others[side] end
        end
    end
    local CARDS = {{"Found a gem pouch", 100}, {"Won a fishing contest", 150}, {"Sold rare seeds", 80},
        {"Roof repairs", -80}, {"Lost a parrot bet", -50}, {"Festival costs", -120},
        {"A tailwind! Move 3", 0, 3}, {"Shortcut! Move 5", 0, 5}}
    -- penalty cards: money, move (negative = backwards), and special effects
    local FINES = {{"Parking fine", -60}, {"Tax collector visits", -100}, {"Go back 3 spaces", 0, -3},
        {"Caught napping: miss a turn", 0, nil, "skip"}, {"Storm: lose one floor", 0, nil, "floor"},
        {"Party time: pay each rival", 0, nil, "party"}, {"Muddy boots: clean up", -40}}
    local dir, overAt, winner, settled = 1, 0, nil, false
    local HOP, SPIN = 260, 850 -- milliseconds per hop, and for the die to tumble
    local card, hopStart, spinStart = nil, 0, 0
    local players, owner, floors, turn, round, die, phase, nextAt, over = {}, {}, {}, 1, 1, 0, "roll", 0, false
    local level, rivals, steps, note = 2, 3, 0, ""

    local function pairOwned(i)
        local d, who = SPACES[i].district, owner[i]
        for j, s in ipairs(SPACES) do
            if s.district == d and owner[j] ~= who then return false end
        end
        return who ~= nil
    end
    local function rent(i)
        local base = SPACES[i].price // 5
        if not pairOwned(i) then return base end
        return base * ({2, 4, 7, 10})[(floors[i] or 0) + 1]
    end
    local function worth(p)
        local total = players[p].cash
        for i, who in pairs(owner) do
            if who == p then total = total + SPACES[i].price + (floors[i] or 0) * SPACES[i].price // 2 end
        end
        return total
    end
    local function say2(g, text)
        note = text
        g.status = "Round " .. math.min(round, MAXROUND) .. "/" .. MAXROUND .. ". " .. text
    end
    local function finish(g)
        over, phase = true, "over"
        local best
        for p, pl in ipairs(players) do
            if not pl.out and (not best or worth(p) > worth(best)) then best = p end
        end
        winner, overAt = best, Script.GetTime()
        say2(g, (best == 1 and "You win!" or NAMES[best] .. " wins.") .. " Worth " .. worth(best))
    end
    local function raise(p) -- sell things until the debt is covered
        local pl = players[p]
        for i, s in ipairs(SPACES) do
            while pl.cash < 0 and owner[i] == p and (floors[i] or 0) > 0 do
                floors[i] = floors[i] - 1
                pl.cash = pl.cash + s.price // 4
            end
        end
        for i, s in ipairs(SPACES) do
            if pl.cash < 0 and owner[i] == p then
                owner[i], floors[i] = nil, nil
                pl.cash = pl.cash + s.price // 2
            end
        end
        if pl.cash < 0 then
            pl.out = true
            for i, who in pairs(owner) do if who == p then owner[i], floors[i] = nil, nil end end
        end
    end
    local function endTurn(g)
        local alive = 0
        for _, pl in ipairs(players) do if not pl.out then alive = alive + 1 end end
        if players[1].out or alive == 1 then return finish(g) end
        repeat
            turn = turn % #players + 1
            if turn == 1 then round = round + 1 end
            local pl = players[turn]
            local skip = not pl.out and pl.skip
            if skip then pl.skip = false end
        until not pl.out and not skip
        if round > MAXROUND then return finish(g) end
        phase, nextAt = "roll", Script.GetTime() + 900
    end
    local function wait(ms) phase, nextAt = "done", Script.GetTime() + (ms or 1100) end
    local function land(g)
        local pl = players[turn]
        local i, s = pl.pos, SPACES[pl.pos]
        local who = NAMES[turn]
        if s.kind == "land" then
            local o = owner[i]
            if not o then
                if pl.cash >= s.price then
                    phase = "buy"
                    say2(g, who .. " at " .. s.name .. ". Price " .. s.price)
                    nextAt = Script.GetTime() + 900
                    return
                end
                say2(g, s.name .. " costs too much.")
            elseif o == turn then
                if pairOwned(i) and (floors[i] or 0) < 3 and pl.cash >= s.price // 2 then
                    phase = "build"
                    say2(g, "Add a floor at " .. s.name .. " for " .. s.price // 2 .. "?")
                    nextAt = Script.GetTime() + 900
                    return
                end
                say2(g, who .. " visits home: " .. s.name)
            else
                local fee = rent(i)
                pl.cash = pl.cash - fee
                players[o].cash = players[o].cash + fee
                say2(g, who .. " paid " .. fee .. " rent to " .. NAMES[o])
            end
        elseif s.kind == "luck" or s.kind == "gift" or s.kind == "fine" then
            local c = s.kind == "gift" and {"A chest full of gems!", 150} or s.kind == "fine" and FINES[math.random(#FINES)]
                or CARDS[math.random(#CARDS)]
            card = {title = s.kind == "gift" and "CHEST" or s.kind == "fine" and "PENALTY" or "LUCK", text = c[1], money = c[2],
                move = c[3], effect = c[4],
                start = Script.GetTime()}
            phase, nextAt = "card", card.start + 2300
            say2(g, who .. " drew a card...")
            return
        elseif s.kind == "trap" then
            pl.cash, pl.skip = pl.cash - 50, true
            say2(g, who .. " fell in a trap: -50, miss a turn")
        else
            say2(g, who .. " rests.")
        end
        if pl.cash < 0 then
            raise(turn)
            if pl.out then say2(g, who .. " went bankrupt!") end
        end
        wait()
    end
    local function useCard(g)
        local pl, who, c = players[turn], NAMES[turn], card
        card = nil
        say2(g, who .. ": " .. c.text)
        pl.cash = pl.cash + c.money
        if c.move then
            dir = c.move < 0 and -1 or 1
            steps, phase, hopStart = math.abs(c.move), "move", Script.GetTime()
            return
        end
        if c.effect == "skip" then pl.skip = true
        elseif c.effect == "party" then
            for q, other in ipairs(players) do
                if q ~= turn and not other.out then
                    pl.cash, other.cash = pl.cash - 30, other.cash + 30
                end
            end
        elseif c.effect == "floor" then
            local lost = false
            for i, who in pairs(owner) do
                if not lost and who == turn and (floors[i] or 0) > 0 then floors[i], lost = floors[i] - 1, true end
            end
            if not lost then
                pl.cash = pl.cash - 60
                say2(g, who .. ": no floors, pays 60")
            end
        end
        if pl.cash < 0 then
            raise(turn)
            if pl.out then say2(g, who .. " went bankrupt!") end
        end
        wait(800)
    end
    local function roll(g)
        if phase ~= "roll" or over then return end
        die = math.random(6)
        spinStart = Script.GetTime()
        dir = 1
        steps, phase, nextAt = die, "spin", spinStart + SPIN
        say2(g, NAMES[turn] .. (turn == 1 and " are rolling..." or " is rolling..."))
        g.refresh()
    end
    local function choose(g, yes)
        if phase ~= "buy" and phase ~= "build" then return end
        local pl = players[turn]
        local i, s = pl.pos, SPACES[pl.pos]
        if yes and phase == "buy" then
            pl.cash, owner[i] = pl.cash - s.price, turn
            say2(g, NAMES[turn] .. " bought " .. s.name)
        elseif yes then
            pl.cash, floors[i] = pl.cash - s.price // 2, (floors[i] or 0) + 1
            say2(g, NAMES[turn] .. " added a floor at " .. s.name)
        else
            say2(g, NAMES[turn] .. " passed.")
        end
        wait()
        g.refresh()
    end
    local function botWants()
        local pl = players[turn]
        local s = SPACES[pl.pos]
        local cost = phase == "buy" and s.price or s.price // 2
        if level == 1 then return math.random() < 0.5 end
        return pl.cash - cost >= (level == 2 and 60 or 180 - math.min(150, round * 6))
    end
    local function reset(g)
        players, owner, floors = {}, {}, {}
        for p = 1, rivals + 1 do players[p] = {cash = START_CASH, pos = 1} end
        turn, round, die, over, phase, steps, card = 1, 1, 0, false, "roll", 0, nil
        dir, winner = 1, nil
        say2(g, "Your turn. Tap ROLL.")
    end
    local function cellOf(i) -- top left corner of a space, in board squares
        local k = i - 1
        if k < 6 then return 0, (6 - k) * 2
        elseif k < 12 then return (k - 6) * 2, 0
        elseif k < 18 then return 12, (k - 12) * 2 end
        return (24 - k) * 2, 12
    end
    local PIPS = {{{0, 0}}, {{-1, -1}, {1, 1}}, {{-1, -1}, {0, 0}, {1, 1}}, {{-1, -1}, {1, -1}, {-1, 1}, {1, 1}},
        {{-1, -1}, {1, -1}, {0, 0}, {-1, 1}, {1, 1}}, {{-1, -1}, {1, -1}, {-1, 0}, {1, 0}, {-1, 1}, {1, 1}}}
    makeGame({
        id = "tycoon", command = "tycoon", title = "Land Tycoon", cols = 14, rows = 14, new = reset, panelHeight = 360,
        controls = function(id)
            UI.Button(id .. "_roll", {parent = id, text = "ROLL"})
            UI.Button(id .. "_yes", {parent = id, text = "Buy / Build"})
            UI.SameLine(id .. "_sl", {parent = id})
            UI.Button(id .. "_no", {parent = id, text = "Pass"})
            levelCombo(id, level)
            UI.Combo(id .. "_rivals", {parent = id, text = "Bots", items = "1|2|3", value = rivals})
        end,
        ui = function(g, name, event, value)
            if event == "click" and name == "roll" then
                post(function() if turn == 1 then roll(g) end end)
            elseif event == "click" and (name == "yes" or name == "no") then
                post(function() if turn == 1 then choose(g, name == "yes") end end)
            elseif event == "change" and name == "level" then level = tonumber(value) or 2
            elseif event == "change" and name == "rivals" then
                local pick = tonumber(value) or 3
                post(function() if pick ~= rivals then rivals = pick reset(g) g.refresh() end end)
            end
        end,
        draw = function(g)
            local INK, WHITE, SOFT = {38, 46, 66}, {255, 255, 255}, {118, 128, 150}
            local TEAL = {44, 122, 140}
            local function round(x, y, w, h, r, c) -- smooth rounded box
                g.rect(x + r, y, w - 2 * r, h, c)
                g.rect(x, y + r, w, h - 2 * r, c)
                g.disc(x + r, y + r, r, c) g.disc(x + w - r, y + r, r, c)
                g.disc(x + r, y + h - r, r, c) g.disc(x + w - r, y + h - r, r, c)
            end
            local function poly(width, c, pts) -- joined smooth strokes
                for i = 1, #pts - 3, 2 do
                    g.line(pts[i], pts[i + 1], pts[i + 2], pts[i + 3], width, c)
                    g.disc(pts[i + 2], pts[i + 3], width / 2, c)
                end
                g.disc(pts[1], pts[2], width / 2, c)
            end
            local function clover(x, y, r, c)
                for _, o in ipairs({{-1, 0}, {1, 0}, {0, -1}, {0, 1}}) do g.disc(x + o[1] * r, y + o[2] * r, r, c) end
                g.line(x, y + r, x + r * 0.7, y + r * 2.4, r * 0.4, c)
            end
            local function chest(x, y, w)
                round(x - w / 2, y - w * 0.32, w, w * 0.68, w * 0.12, {166, 104, 52})
                g.rect(x - w / 2, y - w * 0.07, w, w * 0.08, {236, 190, 70})
                g.disc(x, y - w * 0.03, w * 0.1, {250, 214, 100})
            end
            local function icon(d, x, y) -- one picture for each colour group
                local c = DIST[d]
                if d == 1 then -- house
                    poly(0.11, c, {x - 0.34, y, x, y - 0.3, x + 0.34, y})
                    g.rect(x - 0.23, y - 0.02, 0.46, 0.32, c)
                    g.rect(x - 0.07, y + 0.08, 0.14, 0.22, WHITE)
                elseif d == 2 then -- snowflake
                    for k = 0, 2 do
                        local a = k * math.pi / 3 + math.pi / 2
                        local dx, dy = math.cos(a) * 0.32, math.sin(a) * 0.32
                        poly(0.08, c, {x - dx, y - dy, x + dx, y + dy})
                    end
                elseif d == 3 then -- sweet
                    poly(0.1, c, {x - 0.36, y - 0.16, x, y, x - 0.36, y + 0.16})
                    poly(0.1, c, {x + 0.36, y - 0.16, x, y, x + 0.36, y + 0.16})
                    g.disc(x, y, 0.2, c)
                    g.disc(x - 0.06, y - 0.06, 0.06, WHITE)
                elseif d == 4 then -- waves
                    for k = -1, 1 do
                        poly(0.07, c, {x - 0.34, y + k * 0.18, x - 0.17, y + k * 0.18 - 0.09, x, y + k * 0.18,
                            x + 0.17, y + k * 0.18 - 0.09, x + 0.34, y + k * 0.18})
                    end
                elseif d == 5 then -- flame
                    g.disc(x, y + 0.08, 0.22, c)
                    poly(0.12, c, {x - 0.14, y, x + 0.04, y - 0.3, x + 0.14, y})
                    g.disc(x, y + 0.15, 0.11, {255, 200, 70})
                elseif d == 6 then -- sun
                    g.disc(x, y, 0.17, c)
                    for k = 0, 7 do
                        local a = k * math.pi / 4
                        g.line(x + math.cos(a) * 0.24, y + math.sin(a) * 0.24,
                            x + math.cos(a) * 0.36, y + math.sin(a) * 0.36, 0.07, c)
                    end
                elseif d == 7 then -- tree
                    g.rect(x - 0.05, y + 0.05, 0.1, 0.27, {130, 90, 60})
                    g.disc(x, y - 0.14, 0.2, c) g.disc(x - 0.17, y + 0.02, 0.15, c) g.disc(x + 0.17, y + 0.02, 0.15, c)
                else -- tower
                    g.rect(x - 0.2, y - 0.14, 0.4, 0.46, c)
                    poly(0.09, c, {x - 0.22, y - 0.14, x, y - 0.34, x + 0.22, y - 0.14})
                    g.rect(x - 0.1, y - 0.05, 0.07, 0.09, WHITE) g.rect(x + 0.03, y - 0.05, 0.07, 0.09, WHITE)
                end
            end
            local SKIN = {{255, 213, 170}, {240, 190, 150}, {198, 142, 100}, {255, 224, 189}}
            local function hero(x, y, p, k, happy) -- x, y = between the feet; k = size
                local c = PCOL[p]
                local function at(dx, dy) return x + dx * k, y + dy * k end
                local function bar(x1, y1, x2, y2, w, col)
                    local ax, ay = at(x1, y1)
                    local bx, by = at(x2, y2)
                    g.line(ax, ay, bx, by, w * k, col)
                end
                local function dot(dx, dy, r, col)
                    local ax, ay = at(dx, dy)
                    g.disc(ax, ay, r * k, col)
                end
                bar(-0.09, -0.16, -0.09, 0, 0.11, INK) -- legs
                bar(0.09, -0.16, 0.09, 0, 0.11, INK)
                local arm = happy and -0.52 or -0.18
                bar(-0.14, -0.34, -0.29, arm, 0.09, c)
                bar(0.14, -0.34, 0.29, arm, 0.09, c)
                dot(0, -0.29, 0.19, c) -- body
                dot(0, -0.6, 0.26, WHITE)
                dot(0, -0.6, 0.23, SKIN[p])
                dot(-0.08, -0.6, 0.04, INK)
                dot(0.09, -0.6, 0.04, INK)
                bar(-0.06, -0.49, 0.07, -0.49, 0.04, {170, 70, 70}) -- smile
                if p == 1 then -- cap
                    bar(-0.19, -0.78, 0.19, -0.78, 0.13, c)
                    dot(0, -0.83, 0.13, c)
                    bar(0.1, -0.74, 0.34, -0.74, 0.07, c)
                elseif p == 2 then -- bow
                    dot(-0.12, -0.85, 0.11, c)
                    dot(0.12, -0.85, 0.11, c)
                    dot(0, -0.84, 0.06, WHITE)
                elseif p == 3 then -- sprout
                    bar(0, -0.82, 0, -0.97, 0.05, c)
                    dot(-0.1, -0.98, 0.09, c)
                    dot(0.1, -0.98, 0.09, c)
                else -- crown
                    bar(-0.17, -0.82, 0.17, -0.82, 0.09, c)
                    for _, dx in ipairs({-0.14, 0, 0.14}) do
                        bar(dx, -0.84, dx, -0.98, 0.07, c)
                        dot(dx, -0.99, 0.045, c)
                    end
                end
            end
            -- board
            round(0, 0, 14, 14, 0.45, {48, 58, 84})
            round(2.1, 2.1, 9.8, 9.8, 0.4, {236, 241, 248})
            for i, sp in ipairs(SPACES) do
                local x, y = cellOf(i)
                if sp.kind == "land" then
                    round(x + 0.07, y + 0.07, 1.86, 1.86, 0.2, WHITE)
                    round(x + 0.17, y + 0.15, 1.66, 0.24, 0.12, DIST[sp.district])
                    g.text(x + 1, y + 0.62, sp.name, INK)
                    icon(sp.district, x + 1, y + 1.12)
                    local o = owner[i]
                    if o then
                        round(x + 0.17, y + 1.5, 1.66, 0.36, 0.17, PCOL[o])
                        g.text(x + 1, y + 1.68, "rent " .. rent(i), WHITE)
                        for f = 1, floors[i] or 0 do g.disc(x + 0.35 + (f - 1) * 0.3, y + 0.27, 0.1, WHITE) end
                    else
                        g.text(x + 1, y + 1.68, tostring(sp.price), SOFT)
                    end
                else
                    local tint = {start = {214, 244, 224}, luck = {222, 244, 228}, camp = {255, 232, 214},
                        gift = {255, 242, 204}, trap = {255, 222, 222}, fine = {240, 224, 250}}
                    round(x + 0.07, y + 0.07, 1.86, 1.86, 0.2, tint[sp.kind])
                    g.text(x + 1, y + 0.4, sp.name, INK)
                    local cx, cy = x + 1, y + 1.2
                    if sp.kind == "luck" then clover(cx, cy - 0.08, 0.2, {46, 154, 90})
                    elseif sp.kind == "gift" then chest(cx, cy, 0.95)
                    elseif sp.kind == "fine" then -- judge's hammer
                        poly(0.3, {140, 80, 180}, {cx - 0.34, cy - 0.05, cx + 0.06, cy - 0.35})
                        poly(0.13, {140, 80, 180}, {cx - 0.1, cy - 0.16, cx + 0.34, cy + 0.34})
                        poly(0.14, INK, {cx - 0.46, cy + 0.42, cx - 0.04, cy + 0.42})
                    elseif sp.kind == "start" then
                        poly(0.16, {40, 150, 90}, {cx, cy + 0.42, cx, cy - 0.38})
                        poly(0.16, {40, 150, 90}, {cx - 0.32, cy - 0.06, cx, cy - 0.38, cx + 0.32, cy - 0.06})
                    elseif sp.kind == "camp" then -- campfire
                        poly(0.14, {140, 92, 58}, {cx - 0.42, cy + 0.2, cx + 0.42, cy + 0.44})
                        poly(0.14, {140, 92, 58}, {cx - 0.42, cy + 0.44, cx + 0.42, cy + 0.2})
                        g.disc(cx, cy, 0.25, {232, 112, 46})
                        poly(0.14, {232, 112, 46}, {cx - 0.16, cy - 0.08, cx + 0.02, cy - 0.42, cx + 0.17, cy - 0.06})
                        g.disc(cx, cy + 0.07, 0.13, {255, 204, 72})
                    else
                        poly(0.12, {204, 58, 62}, {cx, cy - 0.4, cx + 0.48, cy + 0.38, cx - 0.48, cy + 0.38, cx, cy - 0.4})
                        poly(0.12, {204, 58, 62}, {cx, cy - 0.08, cx, cy + 0.1})
                        g.disc(cx, cy + 0.24, 0.07, {204, 58, 62})
                    end
                end
            end
            -- centre
            round(4, 2.55, 6, 0.95, 0.47, TEAL)
            g.text(7, 3.02, "LAND TYCOON", WHITE)
            for p, pl in ipairs(players) do
                local y = 3.6 + p * 0.74
                round(3.1, y - 0.31, 7.8, 0.64, 0.3, p == turn and PCOL[p] or WHITE)
                g.disc(3.55, y, 0.29, {226, 232, 244})
                hero(3.55, y + 0.3, p, 0.6, winner == p)
                g.text(5.1, y, NAMES[p], p == turn and WHITE or INK)
                g.text(8.9, y, pl.out and "bankrupt" or pl.cash .. " gems", p == turn and WHITE or INK)
            end
            -- die: a thick line is a smooth square at any angle
            local u = phase == "spin" and math.min(1, (Script.GetTime() - spinStart) / SPIN) or 1
            local spin = (1 - u) ^ 2 * 11
            local lift = math.abs(math.sin(u * math.pi * 3)) * (1 - u) * 1.3
            local face = u < 0.85 and math.floor(u * 13) % 6 + 1 or (die > 0 and die or 1)
            local cx, cy = 7, 7.9 - lift
            local ca, sa = math.cos(spin), math.sin(spin)
            local function at(dx, dy) return cx + dx * ca - dy * sa, cy + dx * sa + dy * ca end
            local function square(h, c)
                local x1, y1 = at(-h, 0)
                local x2, y2 = at(h, 0)
                g.line(x1, y1, x2, y2, h * 2, c)
            end
            g.disc(7, 8.65, 0.55 - lift * 0.2, {208, 215, 228})
            square(0.72, {150, 160, 182})
            square(0.67, WHITE)
            for _, pip in ipairs(PIPS[face]) do
                local x, y = at(pip[1] * 0.36, pip[2] * 0.36)
                g.disc(x, y, 0.13, INK)
            end
            g.text(7, 9.35, note:sub(1, 46), INK)
            local function button(x, label, c)
                round(x, 10.11, 2.6, 1.14, 0.5, {190, 198, 214})
                round(x, 10.02, 2.6, 1.14, 0.5, c)
                g.text(x + 1.3, 10.59, label, WHITE)
            end
            if turn == 1 and phase == "roll" then button(5.7, "ROLL", TEAL)
            elseif turn == 1 and (phase == "buy" or phase == "build") then
                button(4, phase == "buy" and "BUY" or "BUILD", {46, 148, 92})
                button(7.4, "PASS", {196, 88, 84})
            end
            -- pawns
            for p, pl in ipairs(players) do
                if not pl.out then
                    local x, y = cellOf(pl.pos)
                    local hop = 0
                    if phase == "move" and p == turn then
                        local f = math.max(0, math.min(1, (Script.GetTime() - hopStart) / HOP))
                        local nx, ny = cellOf((pl.pos - 1 + dir) % #SPACES + 1)
                        local e = f * f * (3 - 2 * f)
                        x, y = x + (nx - x) * e, y + (ny - y) * e
                        hop = math.sin(f * math.pi) * 0.8
                    end
                    local px, py = x + 0.34 + (p - 1) * 0.44, y + 1.82
                    g.disc(px, py, 0.2 - hop * 0.08, {150, 156, 172}, 140) -- shadow
                    if p == turn and not over then
                        g.disc(px, py, 0.27, PCOL[p], 120)
                    end
                    hero(px, py - hop, p, 0.82, hop > 0)
                end
            end
            -- card that flies out and flips
            if phase == "card" and card then
                local age = Script.GetTime() - card.start
                local grow = 1 - (1 - math.min(1, age / 400)) ^ 3
                local flip = math.max(0, math.min(1, (age - 450) / 450))
                local wide = math.abs(math.cos(flip * math.pi))
                local mx, my = 7, 9.5 - 2.7 * grow
                local w, h = math.max(0.5, (1.6 + 5.2 * grow) * wide), 1.8 + 2.8 * grow
                local back = card.title == "LUCK" and {46, 154, 90} or card.title == "PENALTY" and {196, 62, 70} or {222, 164, 50}
                round(mx - w / 2 + 0.14, my - h / 2 + 0.2, w, h, 0.25, {150, 158, 178})
                round(mx - w / 2, my - h / 2, w, h, 0.25, flip < 0.5 and back or WHITE)
                if flip < 0.5 then
                    if wide > 0.5 then
                        g.disc(mx, my, 0.95 * grow, WHITE)
                        if card.title == "LUCK" then clover(mx, my - 0.15, 0.3 * grow, back)
                        elseif card.title == "CHEST" then chest(mx, my, 1.2 * grow)
                        else
                            poly(0.2 * grow, back, {mx, my - 0.45 * grow, mx, my + 0.12 * grow})
                            g.disc(mx, my + 0.48 * grow, 0.12 * grow, back)
                        end
                    end
                elseif wide > 0.75 then
                    round(mx - w / 2 + 0.2, my - h / 2 + 0.2, w - 0.4, 0.9, 0.2, back)
                    g.text(mx, my - h / 2 + 0.65, card.title, WHITE)
                    g.text(mx, my - 0.1, card.text, INK)
                    local gain = card.money
                    local effect = card.effect == "skip" and "Sit this one out" or card.effect == "floor" and "Crash!"
                        or card.effect == "party" and "30 gems to each" or "Off you go!"
                    g.text(mx, my + 1.2, gain > 0 and "+" .. gain .. " gems" or gain < 0 and gain .. " gems" or effect,
                        (gain < 0 or card.effect) and {196, 60, 60} or {36, 134, 76})
                end
            end
            if over and winner then
                local age = (Script.GetTime() - overAt) / 1000
                local pop = 1 - (1 - math.min(1, age / 0.5)) ^ 3
                local top = 3.4 + (1 - pop) * 1.5
                round(3, top, 8, 7.2, 0.6, {222, 164, 50})
                round(3.18, top + 0.18, 7.64, 6.84, 0.5, WHITE)
                g.text(7, top + 0.8, winner == 1 and "YOU WIN!" or NAMES[winner] .. " WINS!", INK)
                local jump = age < 8 and math.abs(math.sin(age * 5)) * 0.35 or 0
                hero(5.6, top + 5.1 - jump, winner, 3, true)
                -- trophy
                local gold = {236, 184, 50}
                g.disc(9, top + 3.2, 0.7, gold)
                g.line(8.3, top + 2.75, 9.7, top + 2.75, 0.9, gold)
                g.disc(8.25, top + 2.95, 0.28, gold) g.disc(9.75, top + 2.95, 0.28, gold)
                g.line(9, top + 3.7, 9, top + 4.5, 0.28, gold)
                g.line(8.4, top + 4.65, 9.6, top + 4.65, 0.34, gold)
                g.disc(8.75, top + 2.9, 0.14, {255, 228, 140})
                g.text(7, top + 5.8, "Worth " .. worth(winner) .. " gems", INK)
                g.text(7, top + 6.5, "Press New game to play again", SOFT)
                if age < 8 then -- confetti
                    local tints = {PCOL[1], PCOL[2], PCOL[3], PCOL[4], {180, 90, 220}}
                    for n = 0, 69 do
                        local x = (n * 3.77) % 13.4 + 0.3 + math.sin(age * 2.5 + n) * 0.25
                        local y = (n * 2.31 + age * (2.6 + n % 5 * 0.5)) % 13.6 + 0.2
                        local a = age * (3 + n % 4) + n
                        local dx, dy = math.cos(a) * 0.13, math.sin(a) * 0.13
                        g.line(x - dx, y - dy, x + dx, y + dy, 0.13, tints[n % 5 + 1])
                    end
                end
            end
        end,
        tap = function(g, x, y)
            if turn ~= 1 or over or y < 10.05 or y > 11.2 then return end
            if phase == "roll" and x >= 5.7 and x <= 8.3 then roll(g)
            elseif x >= 4 and x <= 6.6 then choose(g, true)
            elseif x >= 7.4 and x <= 10 then choose(g, false) end
        end,
        tick = function(g)
            local now = Script.GetTime()
            if over then
                if winner and now - overAt < 8000 then
                    extras.fastUntil = now + 150
                    g.refresh()
                elseif winner and not settled then
                    settled = true
                    g.refresh() -- one last frame without confetti
                end
                return
            end
            settled = false
            if phase == "spin" or phase == "move" or phase == "card" then
                extras.fastUntil = now + 150 -- redraw faster while something moves
                if phase == "spin" then
                    if now >= nextAt then
                        phase, hopStart = "move", now
                        say2(g, NAMES[turn] .. " rolled " .. die)
                    end
                elseif phase == "move" then
                    if now - hopStart >= HOP then
                        local pl = players[turn]
                        pl.pos = (pl.pos - 1 + dir) % #SPACES + 1
                        if pl.pos == 1 and dir == 1 then pl.cash = pl.cash + BONUS end
                        -- carry the spare time into the next hop so it never stutters
                        steps, hopStart = steps - 1, math.max(hopStart + HOP, now - 60)
                        if steps == 0 then land(g) end
                    end
                elseif now >= nextAt then useCard(g) end
                g.refresh()
                return
            end
            if now < nextAt then return end
            if phase == "done" then endTurn(g)
            elseif turn ~= 1 and phase == "roll" then roll(g)
            elseif turn ~= 1 then choose(g, botWants())
            else return end
            g.refresh()
        end,
    })
end

---------------------------------------------------------------------------
-- Game menu, chat commands and main loop
---------------------------------------------------------------------------
guiOpen = false -- the menu is a native dialog now, so no window needs hiding

-- Each icon is a list of item names to try in order; Dirt (2) if none exist.
-- To pick your own, put an item ID first, for example {242, "Crown"}.
local function icon(choices)
    for _, choice in ipairs(choices) do
        if type(choice) == "number" then return choice end
        local ok, info = pcall(GetItemInfo, choice)
        if ok and info and info.id and info.id > 0 then return info.id end
    end
    Log("No menu icon found for: " .. table.concat(choices, ", "))
    return 2
end

-- Short names are padded so the game draws every label at a similar size.
local function pad(label)
    local space = math.max(0, 11 - #label)
    return string.rep(" ", space // 2) .. label .. string.rep(" ", space - space // 2)
end

local MENU = {
    {"Board games", {
        {"chess", "Chess", {"Golden Crown", "Crown", "Small Lock"}},
        {"checkers", "Checkers", {"Checker Wallpaper", "Black Block"}},
        {"reversi", "Reversi", {"Black Block", "Rock"}},
        {"connect4", "Connect 4", {"Red Block", "Huge Lock"}},
        {"ludo", "Ludo", {"Dice Block"}},
        {"battleship", "Battleship", {"Pirate Hat", "Anchor", "Water Bucket"}},
        {"tycoon", "Tycoon", {"Golden Block", "Gold Block", "World Lock"}}}},
    {"Table games", {
        {"pool", "Billiards", {"Top Hat", "World Lock"}},
        {"carrom", "Karambol", {"Wooden Table", "Wood Block"}},
        {"memory", "Memory", {"Magic Hat", "Sign"}}}},
    {"Arcade and puzzle", {
        {"2048", "2048", {"Diamond Lock"}},
        {"tetris", "Tetris", {"Rainbow Block", "Bricks"}},
        {"snake", "Snake", {"Green Block", "Grass"}},
        {"mines", "Mines", {"Dynamite", "TNT", "Lava"}},
        {"rocket", "Rocket Run", {"Jet Pack", "Rocket Thruster"}}}},
}

local function showMenu()
    local d = {"set_default_color|`o",
        "add_label_with_icon|big|`wGame Generator``|left|" .. icon({"Game Generator", "Dice Block"}) .. "|",
        "add_spacer|small|",
        "add_smalltext|Tap an icon to start playing. Nothing is sent to the server.|left|",
        "add_spacer|small|"}
    for _, group in ipairs(MENU) do
        d[#d + 1] = "add_label|small|`w" .. group[1] .. "``|left|"
        for _, game in ipairs(group[2]) do
            d[#d + 1] = "add_button_with_icon|g_" .. game[1] .. "|" .. pad(game[2]) .. "|staticBlueFrame|" .. icon(game[3]) .. "||"
        end
        d[#d + 1] = "add_button_with_icon||END_LIST|noflags|0||"
        d[#d + 1] = "add_spacer|small|"
    end
    d[#d + 1] = "add_button|g_stopgames|`4Stop games``|noflags|0|0|"
    d[#d + 1] = "add_quick_exit|"
    d[#d + 1] = "end_dialog|cgt_games|Close||"
    local ok, queued = pcall(Client.ShowDialog, table.concat(d, "\n") .. "\n")
    if not ok or queued == false then say("`4Could not open the menu.`6 Use the chat commands, like /chess.") end
end

commands.games = function() post(showMenu) end
commands.stopgames = function() running = false end

on("OnDialogResult", "games_dialog", function(text)
    if not text:find("dialog_name|cgt_games", 1, true) then return end
    local name = text:match("buttonClicked|g_(%w+)")
    if name and commands[name] then commands[name]() end
end)

on("OnSendPacket", "games_cmd", function(kind, text)
    if kind ~= 2 then return false end
    local name = text:match("^action|input\n|text|/(%S+)")
    local handler = name and commands[name:lower()]
    if not handler then return false end
    handler()
    return true
end)

say("`2/games `6opens the game menu.")
post(showMenu)
while running do
    Sleep((extras.fastUntil and Script.GetTime() < extras.fastUntil) and 20 or 50)
    while #queue > 0 do
        local job = table.remove(queue, 1)
        local ok, err = pcall(job)
        if not ok then
            if tostring(err):find("Killed") then error(err, 0) end
            Log("Game job failed: " .. tostring(err))
        end
    end
    for name, tick in pairs(extras.ticks or {}) do
        local ok, err = pcall(tick)
        if not ok then
            if tostring(err):find("Killed") then error(err, 0) end
            Log(name .. " failed: " .. tostring(err))
        end
    end
end

UI.Clear()
Render.Clear()
for _, h in ipairs(hooks) do Script.Off(h[1], h[2]) end
