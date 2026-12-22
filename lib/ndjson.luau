--!strict
-- Splits a stream of newline-separated JSON into lines.

local ndjson = {}

-- Adds a chunk to what was left over; returns the new leftover and every complete, non-empty line.
function ndjson.feed(buffer: string, chunk: string): (string, { string })
	local pieces = string.split(buffer .. chunk, "\n")
	local rest = table.remove(pieces) :: string
	local lines = {}
	for _, piece in pieces do
		if piece ~= "" then
			table.insert(lines, piece)
		end
	end
	return rest, lines
end

return ndjson
