-- Daily study streak shared by the English games (same G_reader_settings key in every game; keep the copies identical).
local S = { KEY = "english_streak" }

-- Local calendar day number (noon avoids DST edges).
function S.day(t)
    local d = os.date("*t", t)
    return math.floor(os.time{ year = d.year, month = d.month, day = d.day, hour = 12 } / 86400)
end

function S.get()
    local r = G_reader_settings:readSetting(S.KEY) or {}
    r.streak, r.best, r.days = r.streak or 0, r.best or 0, r.days or {}
    return r
end

-- Call whenever the player studies; counts today once. Returns the streak.
function S.touch()
    local r, today = S.get(), S.day()
    if r.last ~= today then
        r.streak = (r.last == today - 1) and r.streak + 1 or 1
        r.best = math.max(r.best, r.streak)
        r.last = today
        table.insert(r.days, today)
        while #r.days > 14 do table.remove(r.days, 1) end
        G_reader_settings:saveSetting(S.KEY, r)
        G_reader_settings:flush()
    end
    return r.streak
end

-- Streak to show now: still alive if the last study day is today or yesterday.
function S.current()
    local r = S.get()
    if not r.last or r.last < S.day() - 1 then return 0, r end
    return r.streak, r
end

-- This week, Monday..Sunday: { label, studied, is_today, future }
function S.week()
    local r, today = S.get(), S.day()
    local studied = {}
    for _, d in ipairs(r.days) do studied[d] = true end
    local monday = today - (os.date("*t").wday + 5) % 7
    local out = {}
    for i, label in ipairs({ "T2", "T3", "T4", "T5", "T6", "T7", "CN" }) do
        local d = monday + i - 1
        out[i] = { label = label, studied = studied[d] == true, is_today = d == today, future = d > today }
    end
    return out
end

return S
