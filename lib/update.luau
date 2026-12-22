--!strict
-- Whether a newer Puppet League is out. Tern records where a git install came from in the copy's
-- `.tern-origin.json`; a linked or folder install has none, and is never offered an update.

local update = {}

-- Checked at most this often.
update.EVERY = 24 * 60 * 60 -- s

export type Origin = {
	manifest: string, -- the newest plugin.toml on GitHub
	changes: string, -- the changelog page
	source: string, -- what `tern plugin install` takes
}

-- Where an install from GitHub can look for a newer version; nil for any other origin.
function update.origin(record: any): Origin?
	if type(record) ~= "table" or type(record.url) ~= "string" then
		return nil
	end
	local url: string = record.url
	local owner, repo = url:match("^https://github%.com/([%w%-_.]+)/([%w%-_.]+)$")
	if not owner then
		owner, repo = url:match("^git@github%.com:([%w%-_.]+)/([%w%-_.]+)$")
	end
	if not (owner and repo) then
		return nil
	end
	repo = (repo :: string):gsub("%.git$", "")
	local path = if type(record.path) == "string" then (record.path :: string):gsub("^/+", ""):gsub("/+$", "") else ""
	if path:find("[^%w%-_./]") or path:find("%.%.") then
		return nil
	end
	local dir = if path == "" then "" else path .. "/"
	return {
		manifest = `https://raw.githubusercontent.com/{owner}/{repo}/HEAD/{dir}plugin.toml`,
		changes = `https://github.com/{owner}/{repo}/blob/HEAD/{dir}CHANGELOG.md`,
		source = if path == "" then url else `github.com/{owner}/{repo}/{path}`,
	}
end

-- The `version` a plugin.toml names.
function update.version(manifest: string): string?
	return manifest:match('^version%s*=%s*"([%w%.%-]+)"') or manifest:match('\nversion%s*=%s*"([%w%.%-]+)"')
end

-- Whether version `a` comes after `b`, comparing the numbers between the dots.
function update.newer(a: string, b: string): boolean
	local x, y = a:split("."), b:split(".")
	for i = 1, math.max(#x, #y) do
		local m, n = tonumber(x[i]) or 0, tonumber(y[i]) or 0
		if m ~= n then
			return m > n
		end
	end
	return false
end

return update
