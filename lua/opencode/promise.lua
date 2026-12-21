-- https://github.com/notomo/promise.nvim with modifications.

-- Known limitations (LuaLS annotations):
-- - Callbacks are annotated to return only `Promise<U> | nil`. Bare values work at
--   runtime (see `_start_resolve` and `_start_reject`), but allowing LuaLS to infer `U`
--   from both `Promise<U>` and bare `U` widens it to `U | Promise<U> | unknown`. Return a
--   Promise from typed callbacks (`Promise.resolve(value)`) or annotate the chain result
--   manually.
-- - LuaLS cannot infer `T` for `Promise.new` from `resolve(value)` calls. Annotate the
--   result when the executor does not provide enough context.
-- - LuaLS does not enforce generic arguments on `Promise<...>` assignments, so static
--   type assertions on `Promise<U>` can pass silently. Assert on downstream callback
--   parameters instead.
--
-- Unintuitive runtime behavior:
-- - Handler timing is not uniform: a handler queued before settlement can run
--   synchronously during settlement, while a handler attached after settlement runs on a
--   later `vim.schedule` tick. Derived promises settle on scheduled ticks.
-- - `Promise.resolve` always returns a new Promise, even when passed a Promise.
-- - `finally` ignores its callback's return value and runs it on both outcomes; a thrown
--   error rejects the returned Promise.
-- - Unhandled rejection errors are reported from a GC finalizer via `vim.schedule`, so
--   detection timing is nondeterministic; attaching a handler late may still suppress it.
-- - Settlement is first-wins: later `resolve`/`reject` calls are ignored once settled.

---Equivalent to [JavaScript's `Promise`](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Promise).
---Typed specifically for LuaLS to correctly infer generics.
---@class Promise<T>
---@field private _status "pending" | "fulfilled" | "rejected"
---@field private _value any
---@field private _queued Promise[]
---@field private _unhandled_detector table
---@field private _on_fulfilled? fun(value: T): any
---@field private _on_rejected? fun(reason: any): any
---@field private _handled boolean
local Promise = {
  _is_promise = true,
}
Promise.__index = Promise

local PromiseStatus = { Pending = "pending", Fulfilled = "fulfilled", Rejected = "rejected" }

local is_promise = function(v)
  local tbl = getmetatable(v)
  return tbl ~= nil and tbl._is_promise == true
end

local new_empty_userdata = function()
  return newproxy(true)
end

local new_pending = function(on_fulfilled, on_rejected)
  local tbl = {
    _status = PromiseStatus.Pending,
    _queued = {},
    _value = nil,
    _on_fulfilled = on_fulfilled,
    _on_rejected = on_rejected,
    _handled = false,
  }
  local self = setmetatable(tbl, Promise)

  local userdata = new_empty_userdata()
  ---@diagnostic disable-next-line: invisible
  self._unhandled_detector = setmetatable({ [self] = userdata }, { __mode = "k" })
  getmetatable(userdata).__gc = function()
    ---@diagnostic disable-next-line: invisible
    if self._status ~= PromiseStatus.Rejected or self._handled then
      return
    end
    ---@diagnostic disable-next-line: invisible
    self._handled = true
    vim.schedule(function()
      ---@diagnostic disable-next-line: invisible
      error("unhandled promise rejection: " .. vim.inspect(self._value, { newline = "", indent = "" }), 0)
    end)
  end

  return self
end

---Create a new Promise and run `executor` synchronously.
---
---`resolve` accepts a value or a Promise (assimilating its state). Errors thrown by
---`executor` reject the Promise unless it already settled.
---
---LuaLS cannot infer `T` from how `resolve` is called; annotate the result when needed.
---@generic T
---@param executor fun(resolve: fun(value: T), reject: fun(reason: any))
---@return Promise<T>
---@nodiscard
function Promise.new(executor)
  local self = new_pending()

  local resolve = function(value)
    if is_promise(value) then
      value
        :next(function(v)
          self:_resolve(v)
        end)
        :catch(function(e)
          self:_reject(e)
        end)
      return
    end
    self:_resolve(value)
  end
  local reject = function(reason)
    self:_reject(reason)
  end
  local ok, err = pcall(executor, resolve, reject)
  if not ok then
    self:_reject(err)
  end

  return self
end

---Return a new fulfilled Promise for `value`.
---
---If `value` is a Promise, the new Promise adopts its state; it is not returned directly.
---@generic T
---@param value T
---@return Promise<T>
---@nodiscard
function Promise.resolve(value)
  return Promise.new(function(resolve, _)
    resolve(value)
  end)
end

---Return a new rejected Promise with `reason`.
---
---`T` cannot be inferred from `reason`; annotate the destination when needed.
---@generic T
---@param reason any
---@return Promise<T>
---@nodiscard
function Promise.reject(reason)
  return Promise.new(function(_, reject)
    reject(reason)
  end)
end

function Promise._resolve(self, value)
  if self._status == PromiseStatus.Rejected then
    return
  end
  if self._status == PromiseStatus.Pending then
    self._status = PromiseStatus.Fulfilled
    self._value = value
  end
  for _ = 1, #self._queued do
    local promise = table.remove(self._queued, 1)
    promise:_start_resolve(self._value)
  end
end

function Promise._start_resolve(self, value)
  if not self._on_fulfilled then
    return vim.schedule(function()
      self:_resolve(value)
    end)
  end
  local ok, result = pcall(self._on_fulfilled, value)
  if not ok then
    return vim.schedule(function()
      self:_reject(result)
    end)
  end
  if not is_promise(result) then
    return vim.schedule(function()
      self:_resolve(result)
    end)
  end
  result
    :next(function(v)
      self:_resolve(v)
    end)
    :catch(function(e)
      self:_reject(e)
    end)
end

function Promise._reject(self, reason)
  if self._status == PromiseStatus.Fulfilled then
    return
  end
  if self._status == PromiseStatus.Pending then
    self._status = PromiseStatus.Rejected
    self._value = reason
  end
  self._handled = self._handled or #self._queued > 0
  for _ = 1, #self._queued do
    local promise = table.remove(self._queued, 1)
    promise:_start_reject(self._value)
  end
end

function Promise._start_reject(self, reason)
  if not self._on_rejected then
    return vim.schedule(function()
      self:_reject(reason)
    end)
  end
  local ok, result = pcall(self._on_rejected, reason)
  if not ok then
    return vim.schedule(function()
      self:_reject(result)
    end)
  end
  if not is_promise(result) then
    return vim.schedule(function()
      self:_resolve(result)
    end)
  end
  result
    :next(function(v)
      self:_resolve(v)
    end)
    :catch(function(e)
      self:_reject(e)
    end)
end

---Attach fulfillment and rejection handlers and return a derived Promise.
---
---Callbacks receive one argument and may return a Promise or a bare value at runtime.
---The annotations restrict return values to `Promise<U> | nil` to keep LuaLS narrowing
---`U`; wrap bare results with `Promise.resolve(value)` when relying on typed chaining.
---At runtime `nil` callbacks are ignored.
---@generic T, U
---@param self Promise<T>
---@param on_fulfilled fun(value: T): (Promise<U> | nil)
---@param on_rejected? fun(reason: any): (Promise<U> | nil)
---@return Promise<U>
function Promise.next(self, on_fulfilled, on_rejected)
  local promise = new_pending(on_fulfilled, on_rejected)
  table.insert(self._queued, promise)
  vim.schedule(function()
    ---@diagnostic disable-next-line: invisible
    if self._status == PromiseStatus.Fulfilled then
      ---@diagnostic disable-next-line: invisible
      return self:_resolve(self._value)
    end
    ---@diagnostic disable-next-line: invisible
    if self._status == PromiseStatus.Rejected then
      ---@diagnostic disable-next-line: invisible
      return self:_reject(self._value)
    end
  end)
  return promise
end

---Handle rejection only; equivalent to `self:next(nil, on_rejected)`.
---
---The callback receives the rejection reason, which is an arbitrary value at runtime.
---@generic T, U
---@param self Promise<T>
---@param on_rejected fun(reason: any): (Promise<U> | nil)
---@return Promise<U>
function Promise.catch(self, on_rejected)
  ---@diagnostic disable-next-line: param-type-mismatch
  return self:next(nil, on_rejected)
end

---Run `on_finally` after fulfillment or rejection and preserve the original outcome.
---
---The callback receives no arguments and its return value is ignored. If it throws, the
---thrown error rejects the returned Promise.
---@generic T
---@param self Promise<T>
---@param on_finally fun()
---@return Promise<T>
function Promise.finally(self, on_finally)
  return self
    :next(function(value)
      on_finally()
      return Promise.resolve(value)
    end)
    :catch(function(reason)
      on_finally()
      return Promise.reject(reason)
    end)
end

return Promise
