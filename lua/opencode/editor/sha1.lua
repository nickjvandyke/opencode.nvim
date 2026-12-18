---Pure Lua SHA-1 (LuaJIT bit operations).
local M = {}

---@param message string
---@return string binary 20-byte digest
function M.sha1(message)
  local bit = require("bit")
  local band, bor, bxor = bit.band, bit.bor, bit.bxor
  local lshift, rshift, rol = bit.lshift, bit.rshift, bit.rol
  local tobit = bit.tobit

  local function u32(n)
    return tobit(n)
  end

  local function bytes_to_u32(s, i)
    local b1, b2, b3, b4 = s:byte(i, i + 3)
    return bor(lshift(b1, 24), lshift(b2, 16), lshift(b3, 8), b4)
  end

  local len = #message
  local bit_len = len * 8
  local pad_len = (56 - ((len + 1) % 64)) % 64
  local message_padded = message .. string.char(0x80) .. string.rep("\0", pad_len)
  -- 64-bit big-endian bit length. Messages are short, so the high word is zero
  -- except for very large inputs.
  local high = math.floor(bit_len / 4294967296)
  local low = bit_len % 4294967296
  message_padded = message_padded
    .. string.char(
      band(rshift(high, 24), 0xff),
      band(rshift(high, 16), 0xff),
      band(rshift(high, 8), 0xff),
      band(high, 0xff),
      band(rshift(low, 24), 0xff),
      band(rshift(low, 16), 0xff),
      band(rshift(low, 8), 0xff),
      band(low, 0xff)
    )

  local h0 = 0x67452301
  local h1 = 0xEFCDAB89
  local h2 = 0x98BADCFE
  local h3 = 0x10325476
  local h4 = 0xC3D2E1F0

  local w = {}
  for chunk = 1, #message_padded, 64 do
    for i = 0, 15 do
      w[i] = bytes_to_u32(message_padded, chunk + i * 4)
    end
    for i = 16, 79 do
      w[i] = rol(bxor(w[i - 3], w[i - 8], w[i - 14], w[i - 16]), 1)
    end

    local a, b, c, d, e = h0, h1, h2, h3, h4
    for i = 0, 79 do
      local f, k
      if i <= 19 then
        f = bxor(d, band(b, bxor(c, d)))
        k = 0x5A827999
      elseif i <= 39 then
        f = bxor(b, c, d)
        k = 0x6ED9EBA1
      elseif i <= 59 then
        f = bor(band(b, c), band(d, bor(b, c)))
        k = 0x8F1BBCDC
      else
        f = bxor(b, c, d)
        k = 0xCA62C1D6
      end
      local temp = u32(rol(a, 5) + f + e + k + w[i])
      e = d
      d = c
      c = rol(b, 30)
      b = a
      a = temp
    end

    h0 = u32(h0 + a)
    h1 = u32(h1 + b)
    h2 = u32(h2 + c)
    h3 = u32(h3 + d)
    h4 = u32(h4 + e)
  end

  local function word_bytes(word)
    return string.char(
      band(rshift(word, 24), 0xff),
      band(rshift(word, 16), 0xff),
      band(rshift(word, 8), 0xff),
      band(word, 0xff)
    )
  end
  return word_bytes(h0) .. word_bytes(h1) .. word_bytes(h2) .. word_bytes(h3) .. word_bytes(h4)
end

---@param message string
---@return string hex digest
function M.hex(message)
  return (M.sha1(message):gsub(".", function(c)
    return string.format("%02x", c:byte())
  end))
end

return M
