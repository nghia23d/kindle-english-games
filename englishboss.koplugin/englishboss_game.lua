-- Pure battle logic (no KOReader deps) so it can be tested with plain Lua.
local Game = {
    PLAYER_HP = 5,
    ROUNDS = 3,     -- default rounds per boss (boss.rounds overrides)
    HEAL = 1,       -- hearts restored when a round is cleared
    COMBO_AT = 3,   -- every 3rd correct answer in a row hits twice
    RAGE_HIT = 2,   -- damage taken for a wrong answer in the boss's last round
}
Game.__index = Game

local function shuffled(list, rng)
    local t = {}
    for i, v in ipairs(list) do t[i] = v end
    for i = #t, 2, -1 do
        local j = rng(i)
        t[i], t[j] = t[j], t[i]
    end
    return t
end

-- boss: { hp = per-round hp, rounds = n? }; pool: questions { q, options[4], answer (0-based), explain_vi, more_vi, kind }
-- rng(n) returns an integer in 1..n (defaults to math.random)
-- deck: { order = {pool indices}, pos = n }, shared by every stage of a level and saved by the caller,
--   so no question comes back (other stages, replays) until the whole pool has been shown.
function Game.new(boss, pool, rng, deck)
    assert(#pool > 0, "empty question pool")
    rng = rng or math.random
    return setmetatable({
        boss = boss, pool = pool, rng = rng,
        round = 1, rounds = boss.rounds or Game.ROUNDS,
        boss_hp = boss.hp, player_hp = Game.PLAYER_HP, streak = 0,
        deck = deck or { order = {}, pos = 0 },
    }, Game)
end

function Game:isRage()
    return self.rounds > 1 and self.round == self.rounds
end

-- Next question with options in a fresh random order; `answer` is 1-based into the shown options.
function Game:nextQuestion()
    local d = self.deck
    d.pos = d.pos + 1
    if d.pos > #d.order or #d.order ~= #self.pool then -- pool used up, or changed by an update
        local idx = {}
        for i = 1, #self.pool do idx[i] = i end
        d.order, d.pos = shuffled(idx, self.rng), 1
    end
    local q = self.pool[d.order[d.pos]]
    local order = shuffled({ 1, 2, 3, 4 }, self.rng)
    local cur = { q = q.q, kind = q.kind, explain = q.explain_vi, more = q.more_vi, options = {} }
    for shown, orig in ipairs(order) do
        cur.options[shown] = q.options[orig]
        if orig == q.answer + 1 then cur.answer = shown end
    end
    self.current = cur
    return cur
end

-- choice: 1..4. Returns { correct, right, damage, combo, taken, healed,
--   state = "fight" | "round" (boss revived for the next round) | "won" | "lost" }
function Game:answer(choice)
    local cur = assert(self.current, "no current question")
    local r = { correct = choice == cur.answer, right = cur.answer, damage = 0, taken = 0, healed = 0 }
    self.current = nil
    if r.correct then
        self.streak = self.streak + 1
        r.combo = self.streak % Game.COMBO_AT == 0
        r.damage = r.combo and 2 or 1
        self.boss_hp = math.max(0, self.boss_hp - r.damage)
        if self.boss_hp > 0 then
            r.state = "fight"
        elseif self.round < self.rounds then
            self.round = self.round + 1
            self.boss_hp = self.boss.hp
            local before = self.player_hp
            self.player_hp = math.min(Game.PLAYER_HP, self.player_hp + Game.HEAL)
            r.healed = self.player_hp - before
            r.state = "round"
        else
            r.state = "won"
        end
    else
        self.streak = 0
        r.taken = self:isRage() and Game.RAGE_HIT or 1
        self.player_hp = math.max(0, self.player_hp - r.taken)
        r.state = self.player_hp == 0 and "lost" or "fight"
    end
    return r
end

return Game
