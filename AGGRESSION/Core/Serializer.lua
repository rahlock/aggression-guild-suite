-- AGGRESSION :: Core/Serializer.lua
-- Compact, length-prefixed serializer for addon messages. Length-prefixed strings mean
-- payloads never need escaping (item links with "|" survive intact). NUL bytes are stripped.
--   n = nil   T/F = booleans   i<int>;  d<number>;  s<len>:<bytes>   { k v k v ... }
local _, ns = ...
local S = {}
ns.Serializer = S

local tconcat, tostring, type, floor = table.concat, tostring, type, math.floor
local MAX_DEPTH = 12

local function write(v, out, depth)
    local t = type(v)
    if t == "nil" then
        out[#out + 1] = "n"
    elseif t == "boolean" then
        out[#out + 1] = v and "T" or "F"
    elseif t == "number" then
        if v == floor(v) and v > -2 ^ 53 and v < 2 ^ 53 then
            out[#out + 1] = "i" .. string.format("%d", v) .. ";"
        elseif v ~= v or v == math.huge or v == -math.huge then
            out[#out + 1] = "i0;"
        else
            out[#out + 1] = "d" .. string.format("%.6g", v) .. ";"
        end
    elseif t == "string" then
        v = v:gsub("%z", "")
        out[#out + 1] = "s" .. #v .. ":" .. v
    elseif t == "table" then
        if depth > MAX_DEPTH then error("serialize: table too deep") end
        out[#out + 1] = "{"
        for k, val in pairs(v) do
            local kt = type(k)
            if (kt == "string" or kt == "number") and type(val) ~= "function" and type(val) ~= "userdata" then
                write(k, out, depth + 1)
                write(val, out, depth + 1)
            end
        end
        out[#out + 1] = "}"
    else
        out[#out + 1] = "n"
    end
end

function S:Serialize(v)
    local out = {}
    write(v, out, 0)
    return tconcat(out)
end

local function read(s, pos, depth)
    if depth > MAX_DEPTH then error("deserialize: too deep") end
    local c = s:sub(pos, pos)
    if c == "n" then return nil, pos + 1
    elseif c == "T" then return true, pos + 1
    elseif c == "F" then return false, pos + 1
    elseif c == "i" or c == "d" then
        local e = s:find(";", pos + 1, true)
        if not e then error("deserialize: bad number") end
        local num = tonumber(s:sub(pos + 1, e - 1))
        if not num then error("deserialize: bad number") end
        return num, e + 1
    elseif c == "s" then
        local colon = s:find(":", pos + 1, true)
        if not colon then error("deserialize: bad string") end
        local len = tonumber(s:sub(pos + 1, colon - 1))
        if not len then error("deserialize: bad length") end
        local str = s:sub(colon + 1, colon + len)
        if #str ~= len then error("deserialize: truncated string") end
        return str, colon + len + 1
    elseif c == "{" then
        local t = {}
        pos = pos + 1
        while true do
            if pos > #s then error("deserialize: unterminated table") end
            if s:sub(pos, pos) == "}" then return t, pos + 1 end
            local k, v
            k, pos = read(s, pos, depth + 1)
            v, pos = read(s, pos, depth + 1)
            if k ~= nil then t[k] = v end
        end
    end
    error("deserialize: unexpected '" .. tostring(c) .. "' at " .. pos)
end

-- Returns ok, value. Never throws.
function S:Deserialize(s)
    if type(s) ~= "string" or s == "" then return false, "empty" end
    local ok, v, pos = pcall(read, s, 1, 0)
    if not ok then return false, v end
    if pos <= #s then return false, "trailing data" end
    return true, v
end
