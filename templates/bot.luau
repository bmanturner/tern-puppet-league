-- Your bot. Its name is this folder's name.
-- AGENTS.md beside this file says where the full guide is and how to test the bot.

-- Three different types of: "tank", "ranger", "healer", "assassin", "mage", "catcher".
puppets = { "tank", "ranger", "healer" }

-- Called ten times a second. Give each living puppet one order; without one it stands still.
function tick(game)
	for _, puppet in game.puppets do
		if not puppet:safe_from_tower() then
			-- The enemy tower would shoot this puppet: step back until soldiers go first.
			puppet:retreat()
		else
			-- A soldier's experience goes only to the killing blow, so finish off weak ones first.
			local finish = puppet:last_hits()[1]
			puppet:attack(finish or puppet:nearest(game.enemies))
		end
	end
end
