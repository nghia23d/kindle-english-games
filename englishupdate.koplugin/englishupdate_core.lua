-- Update logic without UI (tested on the Mac with a fake HTTP layer, see test_update.lua).
-- The games are published to a public GitHub repo by ~/kindle/src/ota/release.sh: manifest.json + manifest.sig + the files,
-- served at <base url>/<package name>/<relpath>.
-- manifest.json: { n, version, notes, packages = { { name, base, files = { [relpath] = { md5, size } } } } }
--   base "plugins" = the folder holding KOReader's plugins; any other base is an absolute folder.
-- manifest.sig = HMAC-SHA256 of manifest.json with the secret in ota_key (only on the Mac and the Kindle, never in the repo),
-- so only what was signed on the Mac gets installed, whatever network the Kindle is on.
local lfs = require("libs/libkoreader-lfs")

local U = {}
U.__index = U
U.REPO = "nghia23d/kindle-english-games"

function U:new(o) return setmetatable(o or {}, self) end

-- Device helpers (tests replace these).
function U.http_get(url, sink, headers)
    local http = require("socket.http") -- https:// goes through luasec, as in KOReader's own Wikipedia lookups
    local socketutil = require("socketutil")
    socketutil:set_timeout(10, 120) -- give up fast when offline; big data files still have 2 minutes
    local ok, code = http.request{ url = url, sink = sink(), headers = headers }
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

-- The newest commit, so the manifest and every file come from the same push
-- (branch links can lag a few minutes behind a push). nil when GitHub's API can't be reached.
function U:latestCommit()
    local t = {}
    if not U.http_get("https://api.github.com/repos/" .. U.REPO .. "/commits/main", U.sink_table(t),
            { accept = "application/vnd.github.sha" }) then return nil end
    local sha = table.concat(t):match("^(%x+)%s*$")
    return sha and #sha == 40 and sha or nil
end

-- Where to download from, in order: GitHub, a mirror of it (in case GitHub's file server is blocked),
-- then the Mac at home from source.txt (written by the cable installer), a rescue path only.
function U:sources()
    local sha = self:latestCommit()
    local out = sha and {
        "https://raw.githubusercontent.com/" .. U.REPO .. "/" .. sha,
        "https://cdn.jsdelivr.net/gh/" .. U.REPO .. "@" .. sha,
    } or { "https://raw.githubusercontent.com/" .. U.REPO .. "/main" }
    for line in (read(self.dir .. "/source.txt") or ""):gmatch("[^\r\n]+") do
        local url = line:gsub("%s+", ""):gsub("/$", "")
        if url ~= "" then table.insert(out, url) end
    end
    return out
end

function U:fetchManifest()
    local key = (read(self.dir .. "/ota_key") or ""):match("%x+")
    if not key then return nil, "thiếu tệp ota_key" end
    local first
    for _, base in ipairs(self:sources()) do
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
                self.base = base
                return m
            end
            err = "manifest.json không hợp lệ"
        end
        first = first or tostring(err)
    end
    return nil, first
end

function U:installed()
    local s = read(self.dir .. "/installed.json")
    if not s then return nil end
    local ok, m = pcall(U.decode, s)
    return ok and m or nil
end

function U:saveInstalled(m)
    local f = io.open(self.dir .. "/installed.json", "wb")
    if f then f:write(U.encode(m)); f:close() end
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
                    table.insert(todo, { pkg = p.name, dest = dest, rel = rel, md5 = f.md5, size = f.size })
                    bytes = bytes + (f.size or 0)
                end
            end
        end
    end
    return todo, bytes
end

-- Download everything into a staging folder and check it; only then move the files into place.
function U:apply(manifest, todo)
    local stage = self.plugins .. "/.englishupdate_staging"
    rmtree(stage)
    for i, t in ipairs(todo) do
        if t.rel:find("%.%.") or t.rel:sub(1, 1) == "/" then rmtree(stage); return nil, "đường dẫn không hợp lệ: " .. t.rel end
        local tmp = string.format("%s/%d", stage, i)
        mkdirs(stage)
        local f = io.open(tmp, "wb")
        if not f then rmtree(stage); return nil, "không ghi được " .. tmp end
        local ok, err = U.http_get(self.base .. "/" .. t.pkg .. "/" .. t.rel, U.sink_file(f))
        pcall(io.close, f)
        if not ok then rmtree(stage); return nil, t.rel .. ": " .. tostring(err) end
        if lfs.attributes(tmp, "size") ~= t.size or U.md5(tmp) ~= t.md5 then
            rmtree(stage); return nil, t.rel .. ": tệp tải về bị lỗi"
        end
        t.tmp = tmp
    end
    for _, t in ipairs(todo) do
        local target = t.dest .. "/" .. t.rel
        mkdirs(target:match("^(.*)/[^/]+$"))
        os.remove(target)
        local ok, err = os.rename(t.tmp, target)
        if not ok then rmtree(stage); return nil, "không thay được " .. t.rel .. ": " .. tostring(err) end
    end
    rmtree(stage)
    self:saveInstalled(manifest)
    return true
end

return U
