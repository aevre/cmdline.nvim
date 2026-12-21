vim.opt.runtimepath:prepend(vim.fn.getcwd())

local original_attach, original_detach = vim.ui_attach, vim.ui_detach
local attach_count, detach_count, dispatch = 0, 0
vim.ui_attach = function(_, _, callback)
	attach_count = attach_count + 1
	dispatch = callback
end
vim.ui_detach = function()
	detach_count = detach_count + 1
end
vim.o.cmdheight = 2
local baseline = #vim.api.nvim_list_wins()
local cmdline = require("cmdline")
assert(attach_count == 0 and #vim.api.nvim_list_wins() == baseline)
cmdline.close_history()
assert(cmdline.setup() == cmdline)
cmdline.setup()
assert(attach_count == 1)
assert(#vim.api.nvim_get_autocmds({ group = "cmdline.nvim" }) >= 4)

local function drain()
	local done = false
	vim.schedule(function()
		done = true
	end)
	assert(vim.wait(500, function()
		return done
	end))
end

assert(dispatch("cmdline_show", { { 0, "stale" } }, 5, ":", "", 0, 1))
assert(dispatch("cmdline_hide", 1, false))
drain()
assert(#vim.api.nvim_list_wins() == baseline)

-- Preview can draw before scheduled work runs, so the new text must be ready now.
assert(dispatch("cmdline_show", { { 0, "%s/cs" } }, 5, ":", "", 0, 1))
local substitute_win
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).relative ~= "" then
		substitute_win = win
	end
end
assert(substitute_win)
local function substitute_line()
	return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(substitute_win), 0, 1, false)[1]
end
assert(substitute_line():sub(-5) == "%s/cs")
assert(dispatch("cmdline_show", { { 0, "%s/c" } }, 4, ":", "", 0, 1))
assert(substitute_line():sub(-4) == "%s/c")
local fast_show
local show_timer = vim.uv.new_timer()
show_timer:start(0, 0, function()
	fast_show = { pcall(dispatch, "cmdline_show", { { 0, "%s/cs" } }, 5, ":", "", 0, 1) }
	show_timer:close()
end)
assert(vim.wait(500, function()
	return fast_show ~= nil
end))
assert(fast_show[1] and fast_show[2], fast_show[2])
drain()
assert(substitute_line():sub(-5) == "%s/cs")
assert(dispatch("cmdline_hide", 1, true))
drain()

assert(dispatch("cmdline_show", { { 0, "echo input(" } }, 11, ":", "", 0, 1))
drain()
local nested_win
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).relative ~= "" then
		nested_win = win
	end
end
assert(nested_win)
local commandline_module = require("cmdline.commandline")
local get_mode = vim.api.nvim_get_mode
local function has_title(win, title)
	return vim.inspect(vim.api.nvim_win_get_config(win).title):find(title, 1, true) ~= nil
end
assert(has_title(nested_win, "Command"))
vim.cmd.tabnew()
vim.cmd.tabprevious()
assert(vim.api.nvim_win_is_valid(nested_win))
assert(vim.api.nvim_win_get_config(nested_win).relative == "editor")
vim.cmd.tabnext()
vim.cmd.tabclose()
vim.api.nvim_win_close(nested_win, true)
vim.api.nvim_get_mode = function()
	return { mode = "c", blocking = false }
end
commandline_module.recover()
vim.api.nvim_get_mode = get_mode
nested_win = nil
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).relative ~= "" then
		nested_win = win
	end
end
assert(nested_win and has_title(nested_win, "Command"))
assert(dispatch("cmdline_show", { { 0, "1 + 2" } }, 5, "=", "", 0, 2))
drain()
assert(vim.api.nvim_win_is_valid(nested_win))
assert(has_title(nested_win, "Expression"))
local inner_line = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(nested_win), 0, -1, false)[1]
assert(
	inner_line:find("", 1, true) and inner_line:find("1 + 2", 1, true),
	vim.inspect(inner_line)
)
assert(dispatch("cmdline_pos", 2, 2))
drain()
assert(dispatch("cmdline_hide", 2, false))
drain()
assert(vim.api.nvim_win_is_valid(nested_win))
assert(has_title(nested_win, "Command"))
local parent_line =
	vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(nested_win), 0, -1, false)[1]
assert(parent_line:find("echo input(", 1, true), vim.inspect(parent_line))
assert(dispatch("cmdline_hide", 1, false))
drain()
assert(not vim.api.nvim_win_is_valid(nested_win))

assert(dispatch("cmdline_show", { { 0, "= print(1 + 2)" } }, 15, ":", "", 0, 1))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).relative ~= "" then
		nested_win = win
	end
end
assert(has_title(nested_win, "Lua"))
local lua_line = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(nested_win), 0, -1, false)[1]
assert(
	lua_line:find("", 1, true) and lua_line:find("print(1 + 2)", 1, true),
	vim.inspect(lua_line)
)
local lua_buf = vim.api.nvim_win_get_buf(nested_win)
local lua_marks = vim.api.nvim_buf_get_extmarks(
	lua_buf,
	vim.api.nvim_get_namespaces()["cmdline.nvim"],
	0,
	-1,
	{ details = true }
)
local highlighted_print, highlighted_number = false, false
for _, mark in ipairs(lua_marks) do
	local text = lua_line:sub(mark[3] + 1, mark[4].end_col)
	highlighted_print = highlighted_print
		or (text == "print" and mark[4].hl_group == "@function.builtin.lua")
	highlighted_number = highlighted_number or (text == "1" and mark[4].hl_group == "@number.lua")
end
assert(highlighted_print and highlighted_number)
assert(has_title(nested_win, "Lua"))
assert(not lua_line:find(":=", 1, true), vim.inspect(lua_line))
assert(dispatch("cmdline_show", { { 0, "lua print(1 + 2)" } }, 16, ":", "", 0, 1))
drain()
local lua_command_line =
	vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(nested_win), 0, -1, false)[1]
assert(lua_command_line:find("print(1 + 2)", 1, true), vim.inspect(lua_command_line))
lua_buf = vim.api.nvim_win_get_buf(nested_win)
lua_marks = vim.api.nvim_buf_get_extmarks(
	lua_buf,
	vim.api.nvim_get_namespaces()["cmdline.nvim"],
	0,
	-1,
	{ details = true }
)
highlighted_print = false
for _, mark in ipairs(lua_marks) do
	local text = lua_command_line:sub(mark[3] + 1, mark[4].end_col)
	highlighted_print = highlighted_print
		or (text == "print" and mark[4].hl_group == "@function.builtin.lua")
end
assert(highlighted_print)
for _, partial in ipairs({ 'lua print("', 'lua print("hello', 'lua print("hello")' }) do
	assert(dispatch("cmdline_show", { { 0, partial } }, #partial, ":", "", 0, 1))
	drain()
	local partial_line =
		vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(nested_win), 0, -1, false)[1]
	local partial_marks = vim.api.nvim_buf_get_extmarks(
		vim.api.nvim_win_get_buf(nested_win),
		vim.api.nvim_get_namespaces()["cmdline.nvim"],
		0,
		-1,
		{ details = true }
	)
	local function_hl = false
	for _, mark in ipairs(partial_marks) do
		if partial_line:sub(mark[3] + 1, mark[4].end_col) == "print" then
			function_hl = function_hl
				or mark[4].hl_group == "@function.call.lua"
				or mark[4].hl_group == "@function.builtin.lua"
		end
	end
	assert(function_hl, partial)
end
assert(dispatch("cmdline_hide", 1, false))
drain()

local config = require("cmdline.config")
local mini_parent = config.merge()
mini_parent.cmdline.format.cmdline.view = "mini"
require("cmdline.commandline").configure(mini_parent, vim.api.nvim_create_namespace("cmdline.test"))
assert(dispatch("cmdline_show", { { 0, "echo input(" } }, 11, ":", "", 0, 1))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).relative ~= "" then
		nested_win = win
	end
end
assert(dispatch("cmdline_show", { { 0, "1 + 2" } }, 5, "=", "", 0, 2))
drain()
local mini_config = vim.api.nvim_win_get_config(nested_win)
assert(mini_config.col == 0 and mini_config.width == vim.o.columns)
assert(mini_config.border == nil or mini_config.border == "none")
local mini_line = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(nested_win), 0, -1, false)[1]
assert(mini_line:find("", 1, true) and mini_line:find("1 + 2", 1, true), vim.inspect(mini_line))
assert(dispatch("cmdline_hide", 2, false))
drain()
assert(vim.api.nvim_win_get_config(nested_win).width == vim.o.columns)
assert(dispatch("cmdline_hide", 1, false))
drain()
local resolved_config = require("cmdline.config").merge()
require("cmdline.commandline").configure(
	resolved_config,
	vim.api.nvim_create_namespace("cmdline.nvim")
)

assert(dispatch("cmdline_show", { { 0, "search" } }, 6, "/", "", 0, 1))
drain()
assert(vim.o.cmdheight == 1)
assert(#vim.api.nvim_list_wins() == baseline + 1)
local cmd_buf
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).relative ~= "" then
		cmd_win = win
		cmd_buf = vim.api.nvim_win_get_buf(win)
	end
end
assert(dispatch("cmdline_show", { { { foreground = 0xff0000 }, "abc", 77 } }, 1, "", ">", 0, 1))
assert(dispatch("cmdline_special_char", string.char(22), true, 1))
assert(dispatch("cmdline_pos", 2, 1))
drain()
local cmd_marks = vim.api.nvim_buf_get_extmarks(
	cmd_buf,
	vim.api.nvim_get_namespaces()["cmdline.nvim"],
	0,
	-1,
	{ details = true }
)
local special_text
for _, mark in ipairs(cmd_marks) do
	if mark[4].virt_text then
		special_text = mark[4].virt_text[1][1]
	end
end
assert(special_text == "^V")
assert(dispatch("cmdline_show", { { { foreground = 0xff0000 }, "abc", 77 } }, 1, "", ">", 0, 1))
assert(dispatch("cmdline_block_show", { { { { bold = true }, "function Foo()", 78 } } }))
assert(dispatch("cmdline_block_append", { { { italic = true }, "  echo 'foo'", 79 } }))
drain()
local rendered = vim.api.nvim_buf_get_lines(cmd_buf, 0, -1, false)
assert(rendered[1] == "function Foo()" and rendered[2] == "  echo 'foo'")
assert(rendered[3] == ">abc")
cmd_marks = vim.api.nvim_buf_get_extmarks(
	cmd_buf,
	vim.api.nvim_get_namespaces()["cmdline.nvim"],
	0,
	-1,
	{ details = true }
)
local has_special, has_chunk_hl = false, false
for _, mark in ipairs(cmd_marks) do
	local details = mark[4]
	has_special = has_special or details.virt_text ~= nil
	has_chunk_hl = has_chunk_hl or details.hl_group ~= nil
end
assert(not has_special and has_chunk_hl)
local chunk_group
for _, mark in ipairs(cmd_marks) do
	if mark[4].hl_group then
		chunk_group = mark[4].hl_group
	end
end
assert(chunk_group and vim.api.nvim_get_hl(0, { name = chunk_group }).fg == 0xff0000)
assert(dispatch("cmdline_show", { { 0, 'echo "hi"' } }, 8, ":", "", 0, 1))
drain()
local vim_buf = vim.api.nvim_win_get_buf(cmd_win)
local vim_line = vim.api.nvim_buf_get_lines(vim_buf, 0, -1, false)[1]
local vim_marks = vim.api.nvim_buf_get_extmarks(
	vim_buf,
	vim.api.nvim_get_namespaces()["cmdline.nvim"],
	0,
	-1,
	{ details = true }
)
local highlighted_echo, highlighted_string = false, false
for _, mark in ipairs(vim_marks) do
	local text = vim_line:sub(mark[3] + 1, mark[4].end_col)
	highlighted_echo = highlighted_echo or (text == "echo" and mark[4].hl_group == "@keyword.vim")
	highlighted_string = highlighted_string
		or (text == '"hi"' and mark[4].hl_group == "@string.vim")
end
assert(highlighted_echo and highlighted_string)
assert(dispatch("cmdline_show", { { 0, "abcd" } }, 4, "", ">", 0, 1))
drain()
cmd_marks = vim.api.nvim_buf_get_extmarks(
	cmd_buf,
	vim.api.nvim_get_namespaces()["cmdline.nvim"],
	0,
	-1,
	{ details = true }
)
for _, mark in ipairs(cmd_marks) do
	assert(mark[4].virt_text == nil)
end
assert(dispatch("cmdline_block_hide"))
drain()
assert(not vim.api.nvim_win_is_valid(cmd_win))
assert(dispatch("cmdline_show", { { 0, "search" } }, 6, "/", "", 0, 1))
drain()
local source_buf = vim.api.nvim_get_current_buf()
vim.o.hlsearch = true
vim.fn.setreg("/", "foo")
vim.v.hlsearch = 1
vim.api.nvim_buf_set_lines(source_buf, 0, -1, false, { "foo bar foo", "another foo" })
vim.api.nvim_win_set_cursor(0, { 2, 8 })
-- UI callbacks may run directly from a fast event.
local fast_result
local timer = vim.uv.new_timer()
timer:start(0, 0, function()
	fast_result = {
		pcall(function()
			assert(vim.in_fast_event())
			assert(
				dispatch("msg_show", "search_count", { { 0, " /foo" }, { 0, " [3/10]  " } }, false)
			)
		end),
	}
	timer:close()
end)
assert(vim.wait(500, function()
	return fast_result ~= nil
end))
assert(fast_result[1], fast_result[2])
drain()
local marks = vim.api.nvim_buf_get_extmarks(
	source_buf,
	vim.api.nvim_get_namespaces()["cmdline.search_count"],
	0,
	-1,
	{ details = true }
)
local found_search_count = false
for _, mark in ipairs(marks) do
	local details = mark[4]
	if
		details.virt_text
		and table.concat({
				details.virt_text[1][1],
				details.virt_text[2][1],
				details.virt_text[3][1],
			})
			== "[3/10]"
	then
		found_search_count = true
	end
end
assert(found_search_count and marks[1][2] == 1 and marks[1][4].virt_text_pos == "win_col")
local virtual_text = marks[1][4].virt_text
assert(table.concat({ virtual_text[1][1], virtual_text[2][1], virtual_text[3][1] }) == "[3/10]")
assert(
	virtual_text[1][2] == "CmdlineSearchCount" and virtual_text[2][2] == "CmdlineSearchCountCurrent"
)
local count_hl = vim.api.nvim_get_hl(0, { name = "CmdlineSearchCount" })
local current_hl = vim.api.nvim_get_hl(0, { name = "CmdlineSearchCountCurrent" })
assert(count_hl.fg and not count_hl.bg and not count_hl.italic and count_hl.bold)
assert(current_hl.fg and not current_hl.bg and not current_hl.italic and current_hl.bold)
assert(dispatch("cmdline_hide", 1, true))
-- A final search count can arrive after the aborted command line was hidden.
assert(dispatch("msg_show", "search_count", { { 0, " [3/10]  " } }, false))
drain()
assert(
	#vim.api.nvim_buf_get_extmarks(
			source_buf,
			vim.api.nvim_get_namespaces()["cmdline.search_count"],
			0,
			-1,
			{}
		) == 0
)
assert(vim.o.cmdheight == 0 and vim.g.ui_cmdline_pos == nil)
vim.fn.setreg("/", "foo")
vim.api.nvim_win_set_cursor(0, { 1, 0 })
assert(
	dispatch("msg_show", "search_count", { { 0, " W [1/10]  " } }, false, false, false, 0, "search")
)
drain()
marks = vim.api.nvim_buf_get_extmarks(
	source_buf,
	vim.api.nvim_get_namespaces()["cmdline.search_count"],
	0,
	-1,
	{ details = true }
)
assert(#marks == 1 and marks[1][2] == 0 and table.concat({
	marks[1][4].virt_text[1][1],
	marks[1][4].virt_text[2][1],
	marks[1][4].virt_text[3][1],
}) == "[1/10]" and marks[1][4].virt_text_pos == "win_col" and marks[1][4].virt_text_win_col == 6)
vim.api.nvim_win_set_cursor(0, { 1, 4 })
require("cmdline.commandline").refresh_search_count()
drain()
assert(
	#vim.api.nvim_buf_get_extmarks(
			source_buf,
			vim.api.nvim_get_namespaces()["cmdline.search_count"],
			0,
			-1,
			{}
		) == 0
)
vim.api.nvim_win_set_cursor(0, { 1, 8 })
require("cmdline.commandline").refresh_search_count()
drain()
marks = vim.api.nvim_buf_get_extmarks(
	source_buf,
	vim.api.nvim_get_namespaces()["cmdline.search_count"],
	0,
	-1,
	{ details = true }
)
assert(#marks == 1 and marks[1][2] == 0, vim.inspect(marks))
vim.api.nvim_win_set_cursor(0, { 1, 12 })
require("cmdline.commandline").refresh_search_count()
drain()
marks = vim.api.nvim_buf_get_extmarks(
	source_buf,
	vim.api.nvim_get_namespaces()["cmdline.search_count"],
	0,
	-1,
	{ details = true }
)
assert(#marks == 1 and marks[1][2] == 0)
vim.api.nvim_win_set_cursor(0, { 1, 0 })
require("cmdline.commandline").refresh_search_count()
drain()
assert(
	#vim.api.nvim_buf_get_extmarks(
			source_buf,
			vim.api.nvim_get_namespaces()["cmdline.search_count"],
			0,
			-1,
			{}
		) == 1
)
vim.api.nvim_buf_set_lines(source_buf, 0, -1, false, { "foo bar foo baz foo" })
vim.fn.setreg("/", "foo")
for _, col in ipairs({ 8, 16 }) do
	vim.api.nvim_win_set_cursor(0, { 1, col })
	require("cmdline.commandline").refresh_search_count()
	drain()
	marks = vim.api.nvim_buf_get_extmarks(
		source_buf,
		vim.api.nvim_get_namespaces()["cmdline.search_count"],
		0,
		-1,
		{ details = true }
	)
	assert(#marks == 1 and marks[1][2] == 0)
end
local edge_col = vim.api.nvim_win_get_width(0) - 4
vim.api.nvim_buf_set_lines(source_buf, 0, -1, false, { string.rep("x", edge_col) .. "foo" })
vim.fn.setreg("/", "foo")
vim.api.nvim_win_set_cursor(0, { 1, edge_col })
assert(
	dispatch("msg_show", "search_count", { { 0, " [1/10]  " } }, false, false, false, 0, "search")
)
drain()
marks = vim.api.nvim_buf_get_extmarks(
	source_buf,
	vim.api.nvim_get_namespaces()["cmdline.search_count"],
	0,
	-1,
	{ details = true }
)
assert(#marks == 1 and marks[1][4].virt_text_win_col < edge_col)
vim.api.nvim_buf_set_lines(source_buf, 0, -1, false, { "中foo foo" })
vim.fn.setreg("/", "foo\\zs")
vim.v.hlsearch = 1
vim.api.nvim_win_set_cursor(0, { 1, 6 })
assert(
	dispatch("msg_show", "search_count", { { 0, " [1/2]  " } }, false, false, false, 0, "search")
)
drain()
marks = vim.api.nvim_buf_get_extmarks(
	source_buf,
	vim.api.nvim_get_namespaces()["cmdline.search_count"],
	0,
	-1,
	{ details = true }
)
assert(#marks == 1 and marks[1][3] == 6)
vim.api.nvim_win_set_cursor(0, { 1, 5 })
require("cmdline.commandline").refresh_search_count()
drain()
assert(
	#vim.api.nvim_buf_get_extmarks(
			source_buf,
			vim.api.nvim_get_namespaces()["cmdline.search_count"],
			0,
			-1,
			{}
		) == 0
)
vim.fn.setreg("/", "foo")
vim.api.nvim_buf_set_lines(source_buf, 0, -1, false, { "中foo foo" })
vim.api.nvim_win_set_cursor(0, { 1, 3 })
assert(
	dispatch("msg_show", "search_count", { { 0, " [1/2]  " } }, false, false, false, 0, "search")
)
drain()
marks = vim.api.nvim_buf_get_extmarks(
	source_buf,
	vim.api.nvim_get_namespaces()["cmdline.search_count"],
	0,
	-1,
	{ details = true }
)
assert(#marks == 1 and marks[1][3] == 3)
assert(dispatch("cmdline_show", { { 0, "command" } }, 4, ":", "", 0, 1))
drain()
assert(
	#vim.api.nvim_buf_get_extmarks(
			source_buf,
			vim.api.nvim_get_namespaces()["cmdline.search_count"],
			0,
			-1,
			{}
		) == 0
)
assert(dispatch("cmdline_hide"))
drain()

assert(dispatch("cmdline_show", { { 0, "lua print('中文')" } }, 19, ":", "", 0, 1))
drain()
local cmd_win
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).relative ~= "" then
		cmd_win = win
	end
end
assert(cmd_win and vim.wo[cmd_win].virtualedit == "onemore")
local popup_config = require("cmdline.config").merge()
require("cmdline.popupmenu").configure(popup_config)
local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(cmd_win), 0, -1, false)
assert(lines[1]:find("print('中文')", 1, true) and not lines[1]:find("lua", 1, true))
local function popup_col()
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		local opts = vim.api.nvim_win_get_config(win)
		if opts.zindex == 201 then
			return opts.col
		end
	end
end
local popup_items = { { "one", "f" }, { "two", "Unknown" }, { "three", "" } }
assert(dispatch("popupmenu_show", popup_items, 0, 0, #"lua ", -1))
drain()
local lua_start_col = popup_col()
assert(lua_start_col)
assert(dispatch("popupmenu_show", popup_items, 0, 0, #"lua print('中文", -1))
drain()
local multibyte_col = popup_col()
assert(multibyte_col - lua_start_col == vim.fn.strdisplaywidth("print('中文"))
assert(#vim.api.nvim_list_wins() == baseline + 2)
local kind_icon_lines, kind_icon_win
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).zindex == 201 then
		kind_icon_win = win
		kind_icon_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
	end
end
assert(
	kind_icon_lines
		and kind_icon_lines[1] == "ƒ one"
		and kind_icon_lines[2] == "󰘦 two"
		and kind_icon_lines[3] == "󰘦 three"
)
assert(popup_config.popupmenu.kind_icons.f == "ƒ")
assert(vim.api.nvim_win_get_config(kind_icon_win).border[1] == "╭")
assert(vim.api.nvim_win_get_width(kind_icon_win) >= vim.fn.strdisplaywidth("ƒ one"))
local selected_marks = vim.api.nvim_buf_get_extmarks(
	vim.api.nvim_win_get_buf(kind_icon_win),
	vim.api.nvim_get_namespaces()["cmdline.popupmenu"],
	0,
	-1,
	{ details = true }
)
assert(#selected_marks == 1 and selected_marks[1][4].hl_group == "PmenuSel")
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if opts.relative == "win" then
		assert(opts.win == cmd_win)
	end
end
assert(dispatch("popupmenu_select", 1))
drain()
local popup_without_icons = require("cmdline.config").merge({
	popupmenu = { kind_icons = false, border = "single" },
})
require("cmdline.popupmenu").configure(popup_without_icons)
local completion_items = {}
for i = 1, 20 do
	completion_items[i] = { "item" .. i }
end
assert(dispatch("popupmenu_show", completion_items, 0, 0, 0, -1))
drain()
local popup_lines
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if opts.relative == "win" and opts.zindex == 201 then
		popup_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
	end
end
assert(popup_lines and popup_lines[1] == "item1" and popup_lines[12] == "item12")
assert(dispatch("popupmenu_select", 7))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if opts.relative == "win" and opts.zindex == 201 then
		popup_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
	end
end
assert(popup_lines and popup_lines[1] == "item1")
assert(dispatch("popupmenu_select", 11))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if opts.relative == "win" and opts.zindex == 201 then
		popup_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
		assert(opts.height == 12)
	end
end
assert(
	popup_lines and #popup_lines == 12 and popup_lines[1] == "item3" and popup_lines[10] == "item12"
)
assert(dispatch("popupmenu_select", 4))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if opts.relative == "win" and opts.zindex == 201 then
		popup_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
	end
end
assert(popup_lines and popup_lines[1] == "item3")
assert(dispatch("popupmenu_select", 3))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if opts.relative == "win" and opts.zindex == 201 then
		popup_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
	end
end
assert(popup_lines and popup_lines[1] == "item2")
assert(dispatch("popupmenu_select", 2))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if opts.relative == "win" and opts.zindex == 201 then
		popup_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
		assert(opts.border[1] == "┌")
	end
end
assert(popup_lines and popup_lines[1] == "item1")
assert(dispatch("cmdline_hide"))
drain()
assert(#vim.api.nvim_list_wins() == baseline)
assert(dispatch("popupmenu_show", { { "fallback" } }, 0, 3, 5, 0))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if opts.zindex == 201 then
		assert(opts.relative == "editor" and opts.row == 3 and opts.col == 5)
	end
end
assert(dispatch("popupmenu_hide"))
drain()
assert(#vim.api.nvim_list_wins() == baseline)
vim.api.nvim_get_mode = function()
	return { mode = "ic", blocking = false }
end
assert(
	dispatch(
		"popupmenu_show",
		{ { "call_parentheses" }, { "collapse_simple_statement" } },
		0,
		3,
		5,
		0
	)
)
drain()
local insert_pum
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if vim.api.nvim_win_get_config(win).zindex == 201 then
		insert_pum = win
	end
end
assert(
	insert_pum
		and vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(insert_pum), 0, 1, false)[1]
			== "call_parentheses"
)
assert(dispatch("popupmenu_select", 1))
drain()
assert(dispatch("popupmenu_hide"))
drain()
assert(not vim.api.nvim_win_is_valid(insert_pum))
vim.api.nvim_get_mode = get_mode
assert(dispatch("cmdline_block_show", { { { 0, "pending block" } } }))
assert(dispatch("cmdline_block_append", { { { 0, " pending append" } } }))
assert(dispatch("cmdline_block_hide"))
drain()
assert(#vim.api.nvim_list_wins() == baseline)
cmdline.setup()

local error_hl = vim.api.nvim_get_hl_id_by_name("ErrorMsg")
assert(
	dispatch(
		"msg_show",
		"progress",
		{ { 0, "match 1 of 30" } },
		false,
		false,
		false,
		"nvim.completion"
	)
)
drain()
assert(#vim.api.nvim_list_wins() == baseline)
local received_search_failure = {}
local original_search_notify = vim.notify
vim.notify = function(text, level, opts)
	received_search_failure[#received_search_failure + 1] =
		{ text = text, level = level, opts = opts }
end
assert(
	dispatch(
		"msg_show",
		"progress",
		{ { 0, "match 1 of 30" } },
		false,
		false,
		false,
		"nvim.completion"
	)
)
assert(
	dispatch(
		"msg_show",
		"progress",
		{ { 0, "Pattern not found" } },
		false,
		false,
		false,
		"nvim.completion"
	)
)
drain()
assert(#received_search_failure == 0)
assert(dispatch("msg_show", "search_cmd", { { 0, "/foo" } }, false, false, false) == nil)
assert(
	dispatch(
		"msg_show",
		"emsg",
		{ { 0, "E486: Pattern not found: foo", error_hl } },
		false,
		false,
		false
	)
)
drain()
assert(#received_search_failure == 1 and received_search_failure[1].text:find("E486", 1, true))
assert(#vim.api.nvim_list_wins() == baseline)
vim.notify = original_search_notify
local ordinary_messages = {}
local saved_ordinary_notify = vim.notify
vim.notify = function(text, level, opts)
	ordinary_messages[#ordinary_messages + 1] = { text, level, opts }
end
assert(dispatch("msg_show", "emsg", { { 0, "first\nsecond", error_hl } }, false, true, false, 7))
drain()
assert(#ordinary_messages == 1 and ordinary_messages[1][1] == "first\nsecond")
assert(ordinary_messages[1][2] == vim.log.levels.ERROR and ordinary_messages[1][3].id)
assert(#vim.api.nvim_list_wins() == baseline)
assert(dispatch("msg_show", "echo", { { 0, "second" } }, false, true, false, 10))
assert(dispatch("msg_show", "echo", { { 0, " tail" } }, false, true, true, 8))
assert(dispatch("msg_show", "echo", { { 0, "replacement" } }, true, true, false, 9))
assert(dispatch("msg_show", "progress", { { 0, "updated first" } }, false, false, false, 7))
drain()
assert(#ordinary_messages >= 2)
assert(
	vim.inspect(ordinary_messages):find("updated first", 1, true),
	vim.inspect(ordinary_messages)
)
assert(dispatch("msg_clear"))
drain()
assert(#vim.api.nvim_list_wins() == baseline)
assert(dispatch("msg_show", "shell_err", { { 0, "shell stderr" } }, false, false, false, 14))
assert(dispatch("msg_show", "shell_out", { { 0, "shell stdout" } }, false, false, false, 15))
assert(dispatch("msg_show", "shell_ret", { { 0, "shell status" } }, false, false, false, 16))
assert(
	dispatch("msg_show", "shell_cmd", { { 0, "shell command" } }, false, false, false, 17) == nil
)
drain()
assert(#ordinary_messages >= 5)
assert(ordinary_messages[#ordinary_messages - 2][1] == "shell stderr")
assert(ordinary_messages[#ordinary_messages - 1][1] == "shell stdout")
assert(ordinary_messages[#ordinary_messages][1] == "shell status")
vim.notify = saved_ordinary_notify
assert(dispatch("msg_clear"))
drain()
assert(#vim.api.nvim_list_wins() == baseline)
cmdline.setup({ cmdline = { opts = { presets = { input = { position = "middle" } } } } })
local confirmation_notifications = {}
local saved_confirmation_notify = vim.notify
vim.notify = function(text)
	confirmation_notifications[#confirmation_notifications + 1] = text
end
local confirmation = table.concat({
	'E325: ATTENTION Found a swap file by the name ".file.lua.swp"',
	"While opening file.lua",
	string.rep("Details about the existing swap file.\n", 12),
	string.rep("Review recovery options before continuing.\n", 12),
}, "\n")
local confirmation_prompt =
	"Open Read-Only ([O]), Edit anyway ((E)), Recover ((R)), Delete swap file ((D)), Quit ((Q)), Abort ((A)): "
assert(dispatch("msg_show", "emsg", { { 0, "E325: ATTENTION" } }, false, false, false, 10))
drain()
assert(#confirmation_notifications == 1 and confirmation_notifications[1]:find("E325", 1, true))
confirmation_notifications = {}
assert(dispatch("msg_show", "confirm", { { 0, confirmation } }, false, false, false, 11))
assert(dispatch("cmdline_show", { { 0, "" } }, 0, "", confirmation_prompt, 0, 1))
drain()
local confirm_win
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local opts = vim.api.nvim_win_get_config(win)
	if vim.inspect(opts.title):find("Confirm", 1, true) then
		confirm_win = win
	end
end
assert(confirm_win and vim.wo[confirm_win].wrap)
local confirm_config = vim.api.nvim_win_get_config(confirm_win)
assert(confirm_config.width < vim.o.columns and confirm_config.height >= 4)
local confirm_buf = vim.api.nvim_win_get_buf(confirm_win)
local confirm_lines = vim.api.nvim_buf_get_lines(confirm_buf, 0, -1, false)
assert(confirm_lines[1] == confirmation_prompt)
assert(confirm_lines[2] == "")
assert(confirm_lines[3] == 'E325: ATTENTION Found a swap file by the name ".file.lua.swp"')
assert(confirm_lines[4] == "While opening file.lua")
assert(confirm_lines[#confirm_lines] ~= "")
local confirm_height = vim.api.nvim_win_get_height(confirm_win)
assert(confirm_height <= math.floor(vim.o.lines / 2))
assert(vim.api.nvim_buf_line_count(confirm_buf) > confirm_height)
local scroll_ns = vim.api.nvim_get_namespaces()["cmdline.confirmation.scroll"]
assert(scroll_ns and #vim.api.nvim_buf_get_extmarks(confirm_buf, scroll_ns, 0, -1, {}) > 0)
local top_before = vim.fn.getwininfo(confirm_win)[1].topline
assert(top_before == 1)
local ctrl_d = vim.api.nvim_replace_termcodes("<C-d>", true, false, true)
assert(vim._on_key("", ctrl_d))
assert(vim.fn.getwininfo(confirm_win)[1].topline > top_before)
local ctrl_u = vim.api.nvim_replace_termcodes("<C-u>", true, false, true)
assert(vim._on_key("", ctrl_u))
assert(vim.fn.getwininfo(confirm_win)[1].topline == top_before)
local wheel_down = vim.api.nvim_replace_termcodes("<ScrollWheelDown>", true, false, true)
assert(vim._on_key("", wheel_down))
assert(vim.fn.getwininfo(confirm_win)[1].topline > top_before)
local wheel_up = vim.api.nvim_replace_termcodes("<ScrollWheelUp>", true, false, true)
assert(vim._on_key("", wheel_up))
assert(vim.fn.getwininfo(confirm_win)[1].topline == top_before)
assert(#confirmation_notifications == 0)
vim.notify = saved_confirmation_notify
local confirmation_input_visible = false
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if has_title(win, "Input") then
		local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
		confirmation_input_visible = true
		assert(vim.api.nvim_win_get_config(win).row == 4)
		assert(not table.concat(lines, "\n"):find(confirmation_prompt, 1, true))
	end
end
assert(confirmation_input_visible)
assert(dispatch("cmdline_show", { { 0, "x" } }, 1, "", confirmation_prompt, 0, 1))
drain()
for _, win in ipairs(vim.api.nvim_list_wins()) do
	if has_title(win, "Input") then
		local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
		assert(not table.concat(lines, "\n"):find(confirmation_prompt, 1, true))
	end
end
assert(dispatch("cmdline_hide", 1, true))
local empty_notifications = {}
vim.notify = function(text)
	empty_notifications[#empty_notifications + 1] = text
end
assert(dispatch("msg_show", "", { { 0, "\n" } }, false, false, false, 12))
drain()
assert(#empty_notifications == 0)
vim.notify = saved_confirmation_notify
local return_prompt = "Press ENTER or type command to continue"
assert(dispatch("cmdline_show", { { 0, "" } }, 0, "", return_prompt, 0, 1))
drain()
assert(not vim.api.nvim_win_is_valid(confirm_win))
local return_prompt_visible = false
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
	if table.concat(lines, "\n"):find(return_prompt, 1, true) ~= nil then
		return_prompt_visible = true
		assert(vim.api.nvim_win_get_config(win).row > 4)
	end
end
assert(return_prompt_visible)
assert(dispatch("cmdline_hide", 1, false))
drain()
assert(dispatch("msg_show", "confirm", { { 0, "Save changes?" } }, true, false, false, 11))
drain()
assert(not vim.api.nvim_win_is_valid(confirm_win))
local replacement_visible = false
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
	replacement_visible = replacement_visible or table.concat(lines, "\n") == "Save changes?"
end
assert(replacement_visible)
assert(dispatch("msg_clear"))
drain()
assert(#vim.api.nvim_list_wins() == baseline)
cmdline.setup()
local unknown_messages = {}
local saved_unknown_notify = vim.notify
vim.notify = function(text)
	unknown_messages[#unknown_messages + 1] = text
end
assert(dispatch("msg_show", "future_kind", { { 0, "unknown message" } }, false, false, false, 12))
drain()
assert(#unknown_messages == 1 and unknown_messages[1] == "unknown message")
vim.notify = saved_unknown_notify
assert(dispatch("msg_clear"))
drain()
local saved_notify = vim.notify
local received = {}
vim.notify = function(text, level, opts)
	received[#received + 1] = { text = text, level = level, id = opts.id }
end
assert(dispatch("msg_show", "shell_out", { { 0, "first commit" } }, false, false, true, 1))
drain()
assert(#received == 1 and received[1].text == "first commit")
assert(dispatch("msg_show", "shell_cmd", { { 0, "git commit" } }, false, false, false, 2) == nil)
assert(dispatch("msg_show", "shell_out", { { 0, "second commit" } }, false, false, true, 3))
drain()
assert(#received == 2 and received[2].text == "second commit" and received[2].id == received[1].id)
received = {}
assert(dispatch("msg_show", "progress", { { 0, '"file.lua" ' } }, false, false, false, "bufwrite"))
assert(
	dispatch(
		"msg_show",
		"progress",
		{ { 0, '"file.lua" 89L, 1454B 已写入' } },
		true,
		false,
		false,
		"bufwrite"
	)
)
drain()
assert(#received == 1 and received[1].text == '"file.lua" 89L, 1454B 已写入')
assert(dispatch("msg_show", "progress", { { 0, "updated" } }, false, false, false, "bufwrite"))
drain()
assert(#received == 2 and received[2].id == received[1].id)
assert(dispatch("msg_clear"))
drain()
assert(dispatch("msg_show", "progress", { { 0, "new batch" } }, false, false, false, "bufwrite"))
drain()
assert(#received == 3 and received[3].id ~= received[2].id)
assert(dispatch("msg_show", "echo", { { 0, "start" } }, false, false, false))
assert(dispatch("msg_show", "echo", { { 0, " tail" } }, false, false, true))
drain()
assert(#received == 4 and received[4].text == "start tail")
local last_id = received[4].id
assert(dispatch("msg_show", "echo", { { 0, "replaced" } }, true, false, false))
drain()
assert(#received == 5 and received[5].text == "replaced" and received[5].id == last_id)
assert(dispatch("msg_show", "echo", { { 0, "number" } }, false, false, false, 7))
assert(dispatch("msg_show", "echo", { { 0, "string" } }, false, false, false, "7"))
drain()
assert(#received == 7 and received[6].id ~= received[7].id)
assert(dispatch("msg_show", "echo", { { 0, "cancelled" } }, false))
assert(dispatch("msg_clear"))
drain()
assert(#received == 7)
assert(dispatch("msg_show", "echo", { { 0, "stale" } }, false))
require("cmdline.messages").close()
drain()
assert(#received == 7)
vim.notify = saved_notify
cmdline.setup({ messages = { enabled = false } })
assert(not dispatch("msg_show", "echo", { { 0, "not consumed" } }, false, false, false, 13))
cmdline.setup({ messages = { enabled = true } })
local previous = vim.api.nvim_get_current_win()
assert(dispatch("cmdline_show", { { 0, "messages" } }, 8, ":", "", 0, 1))
assert(dispatch("cmdline_hide", 1, false))
drain()
local command_empty_history_win
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local win_config = vim.api.nvim_win_get_config(win)
	if win_config.relative ~= "" then
		local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
		if table.concat(lines, "\n") == "No messages" then
			command_empty_history_win = win
		end
	end
end
assert(command_empty_history_win and vim.api.nvim_get_current_win() == previous)
assert(dispatch("msg_history_show", {}))
drain()
local empty_history_win
for _, win in ipairs(vim.api.nvim_list_wins()) do
	local win_config = vim.api.nvim_win_get_config(win)
	if win_config.relative ~= "" then
		local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
		if table.concat(lines, "\n") == "No messages" then
			empty_history_win = win
		end
	end
end
assert(empty_history_win and vim.api.nvim_get_current_win() == previous)
local empty_history_notify
local saved_empty_history_notify = vim.notify
vim.notify = function(text, level, opts)
	empty_history_notify = { text, level, opts }
end
assert(dispatch("msg_history_show", {}))
drain()
assert(
	vim.deep_equal(
		empty_history_notify,
		{ "No messages", vim.log.levels.INFO, { title = "Messages" } }
	)
)
assert(vim.api.nvim_get_current_win() == previous)
vim.notify = saved_empty_history_notify
assert(dispatch("msg_history_show", {
	{ "echo", { { 0, "old\nline" } }, false },
	{ "echon", { { 0, " continued" } }, true },
	{ "echo", { { 0, "new" } }, false },
}))
drain()
local history_buf = vim.api.nvim_get_current_buf()
assert(
	vim.deep_equal(
		vim.api.nvim_buf_get_lines(history_buf, 0, -1, false),
		{ "new", "old", "line continued" }
	)
)
local keys = vim.api.nvim_buf_get_keymap(history_buf, "n")
local close
for _, key in ipairs(keys) do
	if key.lhs == "q" then
		close = key.callback
	end
end
assert(type(close) == "function")
close()
assert(vim.api.nvim_get_current_win() == previous)
assert(not vim.api.nvim_buf_is_valid(history_buf))
cmdline.setup({ messages = { search_count = { position = "line_end" } } })
vim.api.nvim_buf_set_lines(source_buf, 0, -1, false, { "foo" })
vim.api.nvim_win_set_cursor(0, { 1, 0 })
assert(
	dispatch("msg_show", "search_count", { { 0, " [1/10]  " } }, false, false, false, 0, "search")
)
drain()
marks = vim.api.nvim_buf_get_extmarks(
	source_buf,
	vim.api.nvim_get_namespaces()["cmdline.search_count"],
	0,
	-1,
	{ details = true }
)
assert(#marks == 1 and marks[1][4].virt_text_pos == "eol")
-- Clearing highlights must remove the count without moving the cursor.
vim.cmd.nohlsearch()
assert(vim.wait(500, function()
	return #vim.api.nvim_buf_get_extmarks(
		source_buf,
		vim.api.nvim_get_namespaces()["cmdline.search_count"],
		0,
		-1,
		{}
	) == 0
end))
require("cmdline.commandline").refresh_search_count()
drain()
assert(
	#vim.api.nvim_buf_get_extmarks(
			source_buf,
			vim.api.nvim_get_namespaces()["cmdline.search_count"],
			0,
			-1,
			{}
		) == 0
)
-- A subsequent accepted search can display a new count.
vim.v.hlsearch = 1
assert(dispatch("cmdline_show", { { 0, "foo" } }, 3, "?", "", 0, 1))
assert(dispatch("cmdline_hide", 1, false))
assert(dispatch("msg_show", "search_count", { { 0, " [1/10]  " } }, false))
drain()
assert(
	#vim.api.nvim_buf_get_extmarks(
			source_buf,
			vim.api.nvim_get_namespaces()["cmdline.search_count"],
			0,
			-1,
			{}
		) == 1
)
assert(dispatch("cmdline_show", { { 0, "search" } }, 6, "/", "", 0, 1))
assert(dispatch("popupmenu_show", { { "one" }, { "two" } }, 0, 0, 0, -1))
drain()
assert(#vim.api.nvim_list_wins() == baseline + 2)
assert(cmdline.setup({ cmdline = { enabled = false }, messages = { enabled = false } }) == cmdline)
drain()
assert(detach_count == 1 and vim.o.cmdheight == 2)
assert(not pcall(vim.api.nvim_get_autocmds, { group = "cmdline.nvim" }))
assert(#vim.api.nvim_list_wins() == baseline and vim.g.ui_cmdline_pos == nil)
assert(
	#vim.api.nvim_buf_get_extmarks(
			source_buf,
			vim.api.nvim_get_namespaces()["cmdline.search_count"],
			0,
			-1,
			{}
		) == 0
)
cmdline.setup()
assert(attach_count == 2)
cmdline.disable()
assert(detach_count == 2 and vim.o.cmdheight == 2)
vim.ui_attach, vim.ui_detach = original_attach, original_detach
print("cmdline.nvim lifecycle: ok")
