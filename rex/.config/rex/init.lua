-- Rex config. Validate: `rex config check`   Apply: `rex config reload`

-- Remote Rex servers. Installed with `rex server install ssh://batcave`.
-- batcave shares this file, so it skips declaring itself.
local hostname_file = io.open("/etc/hostname")
local this_host = hostname_file and hostname_file:read("*l")
if hostname_file then
  hostname_file:close()
end
if this_host ~= "batcave" then
  rex.host{ label = "batcave", endpoint = "ssh://batcave" }
end

-- Seamless Ctrl+h/j/k/l across Rex panes and Neovim splits — the Rex port of
-- herdr's herdr-smart-nav. Neovim side: smart-splits.nvim with smart-splits-backend-rex
-- (nvim/.config/nvim/lua/plugins/smart-splits.lua).
--   1. Focused pane runs (n)vim: let the key through; smart-splits moves
--      between Neovim splits and, at Neovim's edge, calls back into Rex.
--   2. Otherwise move Rex focus. With no pane that way, let the key through
--      so the shell keeps it (C-l clears, C-h backspaces).
-- Returning false from a bound function sends the key to the focused terminal.

local terminal = "com.superlogical.terminal"

-- vim-tmux-navigator's matcher: vi, vim, nvim, view, gvim, vimdiff, ...
-- (^g?(view|l?n?vim?x?)(diff)?$, spelled in Lua patterns)
local function is_vim(name)
  name = name:lower():gsub("diff$", "")
  for _, n in ipairs({ name, (name:gsub("^g", "")) }) do
    if n == "view" or n:match("^l?n?vim?x?$") then
      return true
    end
  end
  return false
end

local function smart_nav(direction)
  return function()
    local proc = rex.block.call(terminal, "process", {})
    local fg = proc and proc.foreground and proc.foreground.name
    if fg and is_vim(fg) then
      return false
    end
    local before = rex.session.view{}
    local after = rex.session.focus_direction{ direction = direction }
    -- The revision only moves when focus changed; at an edge, keep the key.
    return before ~= nil and after ~= nil and after.revision ~= before.revision
  end
end

rex.bind("ctrl+h", smart_nav("left"))
rex.bind("ctrl+j", smart_nav("down"))
rex.bind("ctrl+k", smart_nav("up"))
rex.bind("ctrl+l", smart_nav("right"))
