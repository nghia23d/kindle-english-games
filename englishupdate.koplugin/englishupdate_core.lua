-- Update logic without UI (tested on the Mac with a fake HTTP layer, see test_update.lua).
-- The games are published to a public GitHub repo by ~/kindle/src/ota/release.sh: manifest.json + manifest.sig + the files,
-- served at <base url>/<package name>/<relpath>. Each version is also tagged (ref "v5"): the manifest is read from
-- the branch, the files from its tag, so a manifest and its files always match.
-- manifest.json: { n, ref, version, notes, packages = { { name, base, files = { [relpath] = { md5, size } } } },
--   remove = { plugin folder names no longer shipped } }
--   base "plugins" = the folder holding KOReader's plugins; any other base is an absolute folder.
-- manifest.sig = HMAC-SHA256 of manifest.json with the secret in ota_key (only on the Mac and the Kindle, never in the repo),
-- so only what was signed on the Mac gets installed, whatever network the Kindle is on.
local lfs = require("libs/libkoreader-lfs")

local U = {}
U.__index = U
U.REPO = "nghia23d/kindle-english-games"

function U:new(o) return setmetatable(o or {}, self) end

-- Device helpers (tests replace these).
function U.http_get(url, sink)
    local http = require("socket.http") -- https:// goes through luasec, as in KOReader's own Wikipedia lookups
    local socketutil = require("socketutil")
    socketutil:set_timeout(10, 120) -- give up fast when offline; big data files still have 2 minutes
    local ok, code = http.request{ url = url, sink = sink() }
    socketutil:reset_timeout()
    if ok ~= 1 or code ~= 200 then return nil, type(code) == "number" and "HTTP " .. code or tostring(code) end
    return true
end
function U.md5(path) return require("ffi/MD5").sumFile(path) end
function U.hmac(key, s) local sha2 = require("ffi/sha2"); return sha2.hmac(sha2.sha256, key, s) end
function U.decode(s) return require("rapidjson").decode(s) end
function U.encode(t) return require("rapidjson").encode(t) end
-- Sinks are made inside http_get, after set_timeout, because socketutil's sinks read the timeout when created.
function U.sink_table(t) return function() return require("socketutil").table_sink(t) end end
function U.sink_file(f) return function() return require("socketutil").file_sink(f) end end

local function read(path)
    local f = io.open(path, "rb"); if not f then return nil end
    local s = f:read("*a"); f:close(); return s
end

local function mkdirs(path) -- mkdir -p
    local acc = path:sub(1, 1) == "/" and "" or "."
    for part in path:gmatch("[^/]+") do
        acc = acc .. "/" .. part
        if lfs.attributes(acc, "mode") ~= "directory" then lfs.mkdir(acc) end
    end
end

local function rmtree(path)
    if lfs.attributes(path, "mode") == "directory" then
        for f in lfs.dir(path) do
            if f ~= "." and f ~= ".." then rmtree(path .. "/" .. f) end
        end
        lfs.rmdir(path)
    else
        os.remove(path)
    end
end

-- Where to download from, in order: GitHub, a mirror of it (in case GitHub's file server is blocked),
-- then the Mac at home from source.txt (written by the cable installer), a rescue path only.
-- "%s" is the branch or tag (GitHub's API is not used: shared networks run out of its 60 calls an hour).
function U:sources()
    local out = {
        "https://raw.githubusercontent.com/" .. U.REPO .. "/%s",
        "https://cdn.jsdelivr.net/gh/" .. U.REPO .. "@%s",
    }
    for line in (read(self.dir .. "/source.txt") or ""):gmatch("[^\r\n]+") do
        local url = line:gsub("%s+", ""):gsub("/$", "")
        if url ~= "" then table.insert(out, url) end
    end
    return out
end

function U:fetchManifest()
    local key = (read(self.dir .. "/ota_key") or ""):match("%x+")
    if not key then return nil, "thiếu tệp ota_key" end
    local first, stale
    local have = (self:installed() or {}).n
    for _, src in ipairs(self:sources()) do
        local base = src:gsub("%%s", "main")
        local body, sig = {}, {}
        local ok, err = U.http_get(base .. "/manifest.json", U.sink_table(body))
        if ok then ok, err = U.http_get(base .. "/manifest.sig", U.sink_table(sig)) end
        body = table.concat(body)
        if ok and U.hmac(key, body):lower() ~= (table.concat(sig):match("%x+") or ""):lower() then
            ok, err = nil, "chữ ký không khớp"
        end
        if ok then
            local okj, m = pcall(U.decode, body)
            if okj and type(m) == "table" and type(m.packages) == "table" then
                if type(have) == "number" and type(m.n) == "number" and m.n < have then
                    -- signed but older than what is installed (a stale mirror, a replayed file): never go back
                    ok, err, stale = nil, "bản trên máy chủ cũ hơn bản đang cài", true
                else
                    local ref = type(m.ref) == "string" and m.ref:match("^[%w._-]+$") or "main" -- older manifests have no tag
                    self.base = src:gsub("%%s", ref)
                    return m
                end
            else
                err = "manifest.json không hợp lệ"
            end
        end
        first = first or tostring(err)
    end
    return nil, first, stale -- stale: only older versions were found, the device is up to date
end

function U:installed()
    local s = read(self.dir .. "/installed.json")
    if not s then return nil end
    local ok, m = pcall(U.decode, s)
    return ok and m or nil
end

function U:saveInstalled(m) -- written aside, then moved over the old one: never a half-written file
    local path = self.dir .. "/installed.json"
    local f = io.open(path .. ".tmp", "wb")
    if not f then return end
    f:write(U.encode(m)); f:close()
    if not os.rename(path .. ".tmp", path) then os.remove(path); os.rename(path .. ".tmp", path) end
end

-- Folder a package lives in, or nil when it isn't on this device.
function U:dest(pkg)
    local root = pkg.base == "plugins" and self.plugins or pkg.base
    if not root or lfs.attributes(root, "mode") ~= "directory" then return nil end
    return root .. "/" .. pkg.name
end

-- Files to download: new, changed (md5) or missing on disk. Returns the list and the total size.
function U:changes(manifest)
    local old = {}
    for _, p in ipairs((self:installed() or {}).packages or {}) do old[p.name] = p.files or {} end
    local todo, bytes = {}, 0
    for _, p in ipairs(manifest.packages) do
        local dest = self:dest(p)
        if dest then
            local paths = {}
            for rel in pairs(p.files) do table.insert(paths, rel) end
            table.sort(paths)
            for _, rel in ipairs(paths) do
                local f = p.files[rel]
                local had = (old[p.name] or {})[rel]
                if not had or had.md5 ~= f.md5 or lfs.attributes(dest .. "/" .. rel, "mode") ~= "file" then
                    table.insert(todo, { pkg = p.name, dest = dest, rel = rel, md5 = f.md5, size = f.size, offset = f.offset })
                    bytes = bytes + (f.size or 0)
                end
            end
        end
    end
    return todo, bytes
end

-- From this many files of one package, download the package's pack once instead: on the Kindle every file costs
-- a new secure connection (about 1.5 s), so 124 single files took 3 minutes.
local PACK_MIN = 6

-- Copy `size` bytes at `offset` of file `src` into the new file `dst`.
local function copy_range(src, offset, size, dst)
    local i, o = io.open(src, "rb"), io.open(dst, "wb")
    if not (i and o) then
        if i then i:close() end
        if o then o:close() end
        return nil, "không ghi được " .. dst
    end
    i:seek("set", offset)
    local left = size
    while left > 0 do
        local chunk = i:read(math.min(left, 65536))
        if not chunk then break end
        o:write(chunk)
        left = left - #chunk
    end
    i:close(); o:close()
    if left > 0 then return nil, "gói tải về bị thiếu" end
    return true
end

-- Download everything into a staging folder and check it; only then move the files into place.
-- progress(done, total): bytes downloaded so far, for the screen.
function U:apply(manifest, todo, progress)
    if type(progress) ~= "function" then progress = nil end -- apply(m, up:changes(m)) passes the byte count here
    local stage = self.plugins .. "/.englishupdate_staging"
    rmtree(stage)
    mkdirs(stage)
    local pkg, count, packs, done, total = {}, {}, {}, 0, 0
    for _, p in ipairs(manifest.packages) do pkg[p.name] = p end
    for _, t in ipairs(todo) do count[t.pkg] = (count[t.pkg] or 0) + 1 end
    for name, n in pairs(count) do
        local pk = pkg[name] and pkg[name].pack
        if n >= PACK_MIN and type(pk) == "table" and pk.size and name:match("^[%w._-]+$") then
            packs[name] = pk; total = total + pk.size
        end
    end
    for _, t in ipairs(todo) do if not packs[t.pkg] then total = total + (t.size or 0) end end
    local function counted(sink) -- passes the data on, counting it
        return function()
            local s = sink()
            return function(chunk, err)
                if chunk then
                    done = done + #chunk
                    if progress then progress(done, total) end
                end
                return s(chunk, err)
            end
        end
    end
    for name, pk in pairs(packs) do -- a failed pack is not an error: its files then come one by one
        local path = stage .. "/" .. name .. ".pack"
        local f = io.open(path, "wb")
        local ok = f and U.http_get(self.base .. "/packs/" .. name .. ".pack", counted(U.sink_file(f)))
        if f then pcall(io.close, f) end
        packs[name] = ok and lfs.attributes(path, "size") == pk.size and path or nil
    end
    for i, t in ipairs(todo) do
        if t.rel:find("%.%.") or t.rel:sub(1, 1) == "/" then rmtree(stage); return nil, "đường dẫn không hợp lệ: " .. t.rel end
        local tmp = string.format("%s/%d", stage, i)
        local ok, err
        if packs[t.pkg] and t.offset then
            ok, err = copy_range(packs[t.pkg], t.offset, t.size, tmp)
        else
            local f = io.open(tmp, "wb")
            if not f then rmtree(stage); return nil, "không ghi được " .. tmp end
            ok, err = U.http_get(self.base .. "/" .. t.pkg .. "/" .. t.rel, counted(U.sink_file(f)))
            pcall(io.close, f)
        end
        if not ok then rmtree(stage); return nil, t.rel .. ": " .. tostring(err) end
        if lfs.attributes(tmp, "size") ~= t.size or U.md5(tmp) ~= t.md5 then
            rmtree(stage); return nil, t.rel .. ": tệp tải về bị lỗi"
        end
        t.tmp = tmp
    end
    -- every file is in staging and checked: move them into place, each old file kept aside in staging, so a failure
    -- part-way puts every file back as it was (all or nothing)
    local moved = {}
    for _, t in ipairs(todo) do
        local target = t.dest .. "/" .. t.rel
        mkdirs(target:match("^(.*)/[^/]+$"))
        local old = lfs.attributes(target, "mode") == "file" and (t.tmp .. ".old") or nil
        local ok, err = true, nil
        if old then ok, err = os.rename(target, old) end
        if ok then ok, err = os.rename(t.tmp, target) end
        if not ok then
            if old and lfs.attributes(old, "mode") == "file" then os.rename(old, target) end
            for k = #moved, 1, -1 do
                local mv = moved[k]
                os.remove(mv.target)
                if mv.old then os.rename(mv.old, mv.target) end
            end
            rmtree(stage)
            return nil, "không thay được " .. t.rel .. ": " .. tostring(err)
        end
        moved[#moved + 1] = { target = target, old = old }
    end
    rmtree(stage) -- the old copies go with it
    -- a plugin of ours that is no longer shipped (merged into another): its folder goes, after the rest is in place.
    -- Only "<name>.koplugin" folders right in the plugins folder, never one the manifest ships, never the updater.
    for _, name in ipairs(type(manifest.remove) == "table" and manifest.remove or {}) do
        if type(name) == "string" and name:match("^[%w_-]+%.koplugin$") and not pkg[name] and name ~= "englishupdate.koplugin" then
            local path = self.plugins .. "/" .. name
            if lfs.attributes(path, "mode") == "directory" then rmtree(path) end
        end
    end
    self:saveInstalled(manifest)
    return true
end

return U
