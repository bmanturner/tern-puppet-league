-- The player's own bots, a card for each: its camp (art/camp.luau), its agent, and how it does against the
-- practice bots and the ladder's beaten ones. One field names a new bot or renames one; it stays while the cards below it change, so what is being typed is
-- never lost.

local art = require("art")
local camp = require("camp")
local coach = require("coach")
local scenery = require("scenery")
local w = require("widgets")

local TICK = 40 -- ms
local SLOT, FEET = 44, 42 -- a tower's picture, as in mybots.css

local shown -- the view on show
local typed = "" -- what the field holds
local typing = false -- whether the field has the focus
local chosen: string? = nil -- the name of the bot the keys act on; opening an agent may move its file
local deleting: string? = nil -- the path of the bot in the question on show
local clock = 0
local lit = {} -- the towers just won, still in their dust: { row =, tower =, at = }

-- The card has no room for the longest name.
local SHORT = { battering_ram = "ram" }
-- The messages a card offers to send its agent: coach request kind, button label.
local COACH = { { "review", "Last match" }, { "test", "Test all" }, { "plan", "The plan" } }

local MORE = {
	{ id = "edit", label = "Edit file" },
	{ id = "rename_start", label = "Rename" },
	{ id = "reveal", label = "Show folder" },
	{ id = "copy", label = "Copy path" },
	{ id = "delete_start", label = "Delete…", destructive = true },
}

local function set_field(ui, value)
	typed = value
	ui.field("sh.name", value)
end

local function row_of(field, value)
	for i, row in shown.rows do
		if row[field] == value then
			return row, i
		end
	end
	return nil
end

local function mark_chosen(ui)
	if not row_of("name", chosen) then
		chosen = if shown.rows[1] then shown.rows[1].name else nil
	end
	for i, row in shown.rows do
		ui.classes(`sh.rows.{i}`, if row.name == chosen then "mb-card mb-on" else "mb-card")
	end
end

-- ---------------------------------------------------------------- a card
local function draw_camp(ui, i)
	local row = shown.rows[i]
	local items = {}
	camp.front(items, row.team, row.agent and row.agent.state, clock)
	ui.canvas(`sh.rows.{i}.in.folk`, items)
end

-- Tower `n` of row `i`: yours once the bot wins most matches with its owner.
local function draw_tower(ui, i, n, dust)
	local score = shown.rows[i].score
	local tower, items = score.towers[n], {}
	if tower.won then
		if score.old then
			art.draw(items, "tower0y", art.inks("you"), SLOT / 2, FEET, 1, false, "--bb-you-ghost2")
		else
			art.put(items, "tower0", "you", SLOT / 2, FEET, 1)
		end
	else
		art.draw(items, "tower0f", art.inks("foe"), SLOT / 2, FEET, 1, true, if tower.wins then "--bb-foe-ghost2" else "--bb-unlit")
	end
	if dust then
		scenery.puff(items, SLOT / 2, FEET, dust, 1)
	end
	ui.canvas(`sh.rows.{i}.in.score.body.{n}.art`, items)
end

local function draw_score(ui, i, row)
	local under = `sh.rows.{i}.in.score`
	local key = under .. ".body"
	ui.remove(key)
	w.el(ui, key, under, "div", if row.score and row.score.old then "mb-body mb-old" else "mb-body")
	w.el(ui, key .. ".head", key, "div", "mb-head")
	if row.error then
		w.el(ui, key .. ".title", key .. ".head", "span", "mn-title", "What went wrong")
		w.el(ui, key .. ".error", key, "div", "mb-error", row.error)
		return
	end
	local score = row.score
	w.el(ui, key .. ".title", key .. ".head", "span", "mn-title", score.title)
	w.el(ui, key .. ".note", key .. ".head", "span", "sh-note mb-note", score.note)
	-- The practice bots in the first row, the ladder in the second.
	for _, row_of_towers in { ".practice", ".ladder" } do
		w.el(ui, key .. row_of_towers, key, "div", "mb-towers")
	end
	for n, tower in score.towers do
		local slot = `{key}.{n}`
		local class = if tower.won then "mb-tower mb-won" elseif tower.locked then "mb-tower mb-locked" else "mb-tower"
		w.el(ui, slot, key .. if n <= shown.practice then ".practice" else ".ladder", "div", class)
		ui.attr(slot, "title", if tower.wins then `{tower.name}: {tower.wins} of {shown.games} won` elseif tower.locked then `{tower.name}: beat it on the ladder first` else tower.name)
		w.el(ui, slot .. ".art", slot, "div", "mb-art")
		w.el(ui, slot .. ".wins", slot, "div", "mb-wins", if tower.wins then tostring(tower.wins) else "–")
		w.el(ui, slot .. ".name", slot, "div", "mb-foe", SHORT[tower.name] or tower.name)
		draw_tower(ui, i, n, nil)
	end
end

local function set_test(ui, i, row)
	local key = `sh.rows.{i}.in.test`
	ui.text(key, if row.test == "score_stop" then "Stop" else "Test")
	ui.classes(key, if row.test then "sh-btn" else "sh-btn sh-off")
	w.actions[key] = if row.test then { row.test, row.path } else nil
end

local function draw_card(ui, i, row)
	local card = `sh.rows.{i}`
	local key = card .. ".in"
	w.el(ui, key, card, "div", "mb-in")
	w.el(ui, key .. ".camp", key, "div", "mb-camp")
	w.el(ui, key .. ".land", key .. ".camp", "div", "bb-layer")
	w.el(ui, key .. ".folk", key .. ".camp", "div", "bb-layer")
	local land = {}
	camp.back(land, row.team == nil)
	ui.canvas(key .. ".land", land)
	draw_camp(ui, i)

	w.el(ui, key .. ".words", key, "div", "mb-words")
	w.el(ui, key .. ".name", key .. ".words", "div", "mb-name", row.name)
	if row.error then
		w.el(ui, key .. ".note", key .. ".words", "div", "sh-bad", "Does not load")
	else
		w.el(ui, key .. ".note", key .. ".words", "div", "sh-note", row.puppets)
	end
	if row.agent then
		w.el(ui, key .. ".state", key .. ".words", "div", `mb-agent mb-{row.agent.state}`, row.agent.label)
	elseif row.error then
		w.el(ui, key .. ".state", key .. ".words", "div", "sh-note mb-help", "Your agent can fix this")
	end

	w.el(ui, key .. ".score", key, "div", "mb-score")
	draw_score(ui, i, row)

	w.el(ui, key .. ".act", key, "div", "mb-act")
	w.button(ui, key .. ".agent", key .. ".act", "Open agent", "sh-btn mb-open", "agent", row.path)
	w.button(ui, key .. ".fight", key .. ".act", "Fight", "sh-btn", if row.error then nil else "fight_with", row.path)
	w.button(ui, key .. ".test", key .. ".act", "Test", "sh-btn", row.test, row.path)
	set_test(ui, i, row)
	w.button(ui, key .. ".more", key .. ".act", "More", "sh-btn", "more", row.path)

	-- Ways to talk to the agent, for players who do not know yet what to tell it.
	local talk = key .. ".coach"
	w.el(ui, talk, key, "div", "mb-coach")
	w.el(ui, talk .. ".label", talk, "span", "sh-note", "Ask your agent:")
	for _, ask in COACH do
		w.button(ui, `{talk}.{ask[1]}`, talk, ask[2], "sh-btn mb-ask", "coach", coach.value(ask[1], row.path))
	end
end

local function draw_rows(ui)
	lit = {}
	w.el(ui, "sh.rows", "sh.list", "div", "mb-cards")
	if shown.loading then
		w.el(ui, "sh.rows.wait", "sh.rows", "div", "sh-note", "Loading…")
	elseif shown.empty then
		w.el(ui, "sh.rows.wait", "sh.rows", "div", "sh-line", "No teams yet. Name your first one above.")
	end
	for i, row in shown.rows do
		local key = `sh.rows.{i}`
		w.el(ui, key, "sh.rows", "div", "mb-card")
		ui.bind(key, "click")
		for corner = 1, 4 do
			w.el(ui, `{key}.corner{corner}`, key, "i", `hr-corner hr-corner{corner}`)
		end
		draw_card(ui, i, row)
	end
	if #shown.rows > 0 then
		local most = shown.games // 2 + 1
		w.el(ui, "sh.rows.hint", "sh.rows", "div", "sh-note", `Test plays {shown.games} matches with each practice team{if shown.rest then " and each ladder team you have beaten" else " and each ladder team"}. {most} wins or more take its tower here.`)
	end
	mark_chosen(ui)
end

-- What of a row its card shows apart from the score and the Test button, which change by themselves.
local function frame_of(row)
	local frame = table.clone(row)
	frame.score, frame.test = nil, nil
	return w.sig(frame)
end

local function update_rows(ui, before)
	if #before.rows ~= #shown.rows or #shown.rows == 0 then
		w.remove(ui, "sh.rows")
		draw_rows(ui)
		return
	end
	for i, row in shown.rows do
		local old = before.rows[i]
		if frame_of(row) ~= frame_of(old) then
			w.remove(ui, `sh.rows.{i}.in`)
			draw_card(ui, i, row)
			continue
		end
		if row.test ~= old.test then
			set_test(ui, i, row)
		end
		if w.sig(row.score) ~= w.sig(old.score) then
			draw_score(ui, i, row)
			for n, tower in if row.score then row.score.towers else {} do
				if tower.won and not old.score.towers[n].wins then
					table.insert(lit, { row = i, tower = n, at = clock })
				end
			end
		end
	end
	mark_chosen(ui)
end

local function step(ui)
	clock += 1
	if clock % 6 == 0 then
		for i in shown.rows do
			draw_camp(ui, i)
		end
	end
	for k = #lit, 1, -1 do
		local at = lit[k]
		local t = (clock - at.at) / 12
		if t >= 1 then
			table.remove(lit, k)
		end
		draw_tower(ui, at.row, at.tower, if t < 1 then t else nil)
	end
end

-- ---------------------------------------------------------------- the field
-- The field's button and words, for a new bot or for the one being renamed.
local function draw_form(ui)
	w.el(ui, "sh.form", "sh.top", "div", "sh-bar")
	local row = row_of("path", shown.renaming)
	if row then
		ui.text("sh.top.title", `Rename {row.name}`)
		ui.text("sh.top.note", "Its folder gets the new name too")
		w.button(ui, "sh.form.ok", "sh.form", "Rename", "sh-btn mb-go", "submit")
		w.button(ui, "sh.form.cancel", "sh.form", "Cancel", "sh-btn", "rename_cancel")
	else
		ui.text("sh.top.title", "Set up a new camp")
		ui.text("sh.top.note", "Your agent opens in the new team's folder")
		w.button(ui, "sh.form.ok", "sh.form", "Create and open agent", "sh-btn mb-go", "submit")
	end
end

local function send_name(ui)
	ui.send("sh.name", if shown.renaming then "rename" else "new_bot", typed)
end

local function choose(ui, step)
	local _, at = row_of("name", chosen)
	if at then
		chosen = shown.rows[math.clamp(at + step, 1, #shown.rows)].name
		mark_chosen(ui)
	end
end

local screen = {}

function screen.render(ui, parent, view)
	shown, typed, typing = view, "", false
	w.head(ui, parent, "My teams")
	w.el(ui, "sh.keys", "sh.head", "div", "sh-note mb-keys", "N new · ↑ ↓ choose · A agent · F fight · T test")
	w.el(ui, "sh.top", parent, "div", "mb-top")
	w.el(ui, "sh.top.art", "sh.top", "div", "mb-fire")
	local fire = {}
	art.draw(fire, "fire0", art.inks("you"), 16, 28, 2, false, "--bb-unlit")
	ui.canvas("sh.top.art", fire)
	w.el(ui, "sh.top.words", "sh.top", "div", "mn-words")
	w.el(ui, "sh.top.title", "sh.top.words", "div", "mn-title")
	w.el(ui, "sh.top.note", "sh.top.words", "div", "sh-note")
	w.el(ui, "sh.name", "sh.top", "input", "sh-field")
	ui.attr("sh.name", "placeholder", "Team name")
	ui.attr("sh.name", "aria-label", "Team name")
	ui.bind("sh.name", "input")
	ui.bind("sh.name", "focus")
	ui.bind("sh.name", "blur")
	ui.shortcut("sh.name", "enter", "name_ok")
	ui.shortcut("sh.name", "escape", "name_cancel")
	draw_form(ui)
	w.el(ui, "sh.problem", parent, "div", "sh-bad mb-problem", view.problem or "")
	w.el(ui, "sh.list", parent, "div", "mb-list")
	draw_rows(ui)
	ui.every(TICK, w.live(step), w.clock(ui, "sh.list"))
end

-- Returns whether the pane should put the focus back: a rebuilt button may have held it.
function screen.update(ui, view)
	local before = shown
	shown = view
	ui.text("sh.problem", view.problem or "")
	if view.renaming ~= before.renaming then
		w.remove(ui, "sh.form")
		draw_form(ui)
		local row = row_of("path", view.renaming)
		set_field(ui, if row then row.name else "")
		if row then
			ui.focus("sh.name")
			typing = true
		end
	elseif view.drafts ~= before.drafts then
		set_field(ui, "")
	end
	update_rows(ui, before)
	return not typing
end

-- Returns whether the event was this screen's.
function screen.event(ui, ev)
	if ev.key == "sh.name" then
		if ev.ev == "input" then
			typed = ev.value or ""
		elseif ev.ev == "focus" then
			typing = true
		elseif ev.ev == "blur" then
			typing = false
		elseif ev.value == "name_ok" then
			send_name(ui)
		elseif ev.value == "name_cancel" then
			ui.focus("sh.root")
			typing = false
			if shown.renaming then
				ui.send("sh.name", "rename_cancel", "")
			else
				set_field(ui, "")
			end
		end
		return true
	elseif ev.ev == "menu" then
		local action = w.actions[ev.key]
		if action and ev.value ~= "" then
			ui.send(ev.key, ev.value, action[2])
			local row = row_of("path", action[2])
			if ev.value == "delete_start" and row then
				deleting = row.path
				-- On the list, because a card may be drawn again while the question is open.
				ui.confirm("sh.list", {
					title = `Move {row.name} to the Trash?`,
					message = if row.dir == shown.folder
						then "It is a single file."
						else "With its code and notes.",
					confirm = "Move to Trash",
					destructive = true,
					default = "cancel",
				})
			end
		end
		return true
	elseif ev.ev == "confirm" then
		if deleting and ev.value == "confirm" then
			ui.send("sh.list", "delete", deleting)
		end
		deleting = nil
		return true
	elseif ev.ev == "click" then
		local action = w.actions[ev.key]
		if action and action[1] == "submit" then
			send_name(ui)
			return true
		elseif action and action[1] == "more" then
			ui.menu(ev.key, MORE)
			return true
		end
		local card = tonumber(ev.key:match("^sh%.rows%.(%d+)$"))
		if card then
			chosen = shown.rows[card].name
			mark_chosen(ui)
			return true
		end
	elseif ev.ev == "shortcut" then
		local row = row_of("name", chosen)
		if ev.value == "n" then
			ui.focus("sh.name")
		elseif ev.value == "up" or ev.value == "down" then
			ui.focus("sh.root")
			choose(ui, if ev.value == "up" then -1 else 1)
		elseif ev.value == "a" and row then
			ui.send("sh.root", "agent", row.path)
		elseif ev.value == "f" and row and not row.error then
			ui.send("sh.root", "fight_with", row.path)
		elseif ev.value == "t" and row and row.test then
			ui.send("sh.root", row.test, row.path)
		else
			return ev.value ~= "escape"
		end
		return true
	end
	return false
end

return screen
