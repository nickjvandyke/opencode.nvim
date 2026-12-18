local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local child = MiniTest.new_child_neovim()

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.restart({ "--noplugin", "-u", "scripts/minimal_init.lua" })
    end,
    post_once = child.stop,
  },
})

local function digest_hex(message)
  return child.lua_get(
    [=[(function(message)
      local digest = require("opencode.editor.sha1").sha1(message)
      return (digest:gsub(".", function(char)
        return string.format("%02x", char:byte())
      end))
    end)(...)]=],
    { message }
  )
end

T["sha1 matches standard vectors"] = function()
  eq(digest_hex(""), "da39a3ee5e6b4b0d3255bfef95601890afd80709")
  eq(digest_hex("abc"), "a9993e364706816aba3e25717850c26c9cd0d89d")
  eq(digest_hex("The quick brown fox jumps over the lazy dog"), "2fd4e1c67a2d28fced849ee1bb76e7391b93eb12")
  eq(digest_hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"), "84983e441c3bd26ebaae4aa1f95129e5e54670f1")
end

T["sha1 handles padding boundaries and multiple blocks"] = function()
  local expected = {
    [0] = "da39a3ee5e6b4b0d3255bfef95601890afd80709",
    [1] = "86f7e437faa5a7fce15d1ddcb9eaeaea377667b8",
    [55] = "c1c8bbdc22796e28c0e15163d20899b65621d65a",
    [56] = "c2db330f6083854c99d4b5bfb6e8f29f201be699",
    [57] = "f08f24908d682555111be7ff6f004e78283d989a",
    [63] = "03f09f5b158a7a8cdad920bddc29b81c18a551f5",
    [64] = "0098ba824b5c16427bd7a1122a5a442a25ec644d",
    [65] = "11655326c708d70319be2610e8a57d9a5b959d3b",
    [119] = "ee971065aaa017e0632a8ca6c77bb3bf8b1dfc56",
    [120] = "f34c1488385346a55709ba056ddd08280dd4c6d6",
    [128] = "ad5b3fdbcb526778c2839d2f151ea753995e26a0",
  }
  for length, hex in pairs(expected) do
    eq(digest_hex(string.rep("a", length)), hex, { fail_reason = "length " .. length })
  end
end

return T
