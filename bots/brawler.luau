-- Brawler: everyone attacks whatever is nearest. The least a bot can do.

puppets = { "tank", "assassin", "ranger" }

function tick(game)
	for _, puppet in game.puppets do
		puppet:attack(puppet:nearest(game.enemies))
	end
end
