-- Open links and files by clicking them, mostly for paths Claude Code prints.
--
-- Terminals do not report Cmd with mouse clicks, so Cmd+click arrives here as
-- a plain click. In terminal-input mode a plain click on a file path therefore
-- opens the file in the editor window; any other click still goes to the
-- program running in the terminal. Option+click also opens URLs, and works in
-- normal mode.

-- Returns a URL, or an existing path and an optional line number.
local function target_under_mouse()
    local pos = vim.fn.getmousepos()
    if pos.winid == 0 or pos.line == 0 then return end
    local buf = vim.api.nvim_win_get_buf(pos.winid)
    local target

    -- The text under the mouse, up to a space, quote or bracket.
    local text = vim.api.nvim_buf_get_lines(buf, pos.line - 1, pos.line, false)[1] or ""
    for s, word, e in text:gmatch("()([^%s`'\"<>()%[%]]+)()") do
        if pos.column >= s and pos.column < e then target = word end
    end
    if not target then return end
    target = target:gsub("[.,;:]+$", "")

    if target:match("^%a[%w+.-]*://") and not target:match("^file://") then
        return { url = target }
    end

    local path, line = target, nil
    if path:match("^file://") then
        path = vim.uri_to_fname((path:gsub("#.*$", "")))
    end
    if not vim.uv.fs_stat(vim.fs.normalize(path)) then
        local p, l = path:match("^(.-):(%d+)")
        if p then path, line = p, tonumber(l) end
    end
    path = vim.fs.normalize(path)
    local stat = vim.uv.fs_stat(path)
    if stat and stat.type == "file" then
        return { path = vim.fn.fnamemodify(path, ":p"), line = line, text = target }
    end
end

local function open(target)
    if target.url then
        vim.ui.open(target.url)
        return
    end

    if not require("quiddam.windows").focus_editor() then return end
    vim.cmd.edit(vim.fn.fnameescape(target.path))
    if target.line then
        local last = vim.api.nvim_buf_line_count(0)
        vim.api.nvim_win_set_cursor(0, { math.max(1, math.min(target.line, last)), 0 })
    end
end

vim.keymap.set({ "n", "t" }, "<M-LeftMouse>", function()
    local target = target_under_mouse()
    if target then
        vim.schedule(function() open(target) end)
    end
end, { desc = "Open link or file under mouse" })

-- Buffer-local, so the debug toolbar can add and remove its own global mouse
-- mappings without deleting this one.
local function map_plain_click(buf)
    vim.keymap.set("t", "<LeftMouse>", function()
        local pos = vim.fn.getmousepos()
        if pos.winid ~= 0 and vim.api.nvim_win_get_buf(pos.winid) == buf then
            local target = target_under_mouse()
            -- Needs a dot or slash, so ordinary words are never taken as files.
            if target and target.path and target.text:find("[./]") then
                vim.schedule(function() open(target) end)
                return ""
            end
        end

        -- Let the debug toolbar see the click when it is showing.
        for _, map in ipairs(vim.api.nvim_get_keymap("t")) do
            if map.lhs == "<LeftMouse>" and map.callback then
                return map.callback()
            end
        end
        return "<LeftMouse>"
    end, {
        buffer = buf,
        expr = true,
        replace_keycodes = true,
        desc = "Open file under mouse, or pass the click on",
    })
end

vim.api.nvim_create_autocmd("TermOpen", {
    group = vim.api.nvim_create_augroup("LinkClick", { clear = true }),
    callback = function(event) map_plain_click(event.buf) end,
})

for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "terminal" then
        map_plain_click(buf)
    end
end
