----------------------------------------------------------------
-- Core/FeatureRegistry.lua
-- Lazy feature registry. Does NOT replace existing F/S/Feat systems.
-- New packs can register metadata; effects only init when enabled.
----------------------------------------------------------------
VE_Registry = VE_Registry or {
	byId = {},
	order = {},
	initialized = {},
	enabled = {},
}

local Registry = VE_Registry

function Registry.register(def)
	if type(def) ~= "table" or type(def.id) ~= "string" then return false end
	if Registry.byId[def.id] then
		-- already registered — do not overwrite (protection rule)
		return false
	end
	Registry.byId[def.id] = {
		id = def.id,
		name = def.name or def.id,
		category = def.category or "Misc",
		description = def.description or "",
		deps = def.deps or {},
		init = def.init,
		cleanup = def.cleanup,
		perf = def.perf or "light", -- light | medium | heavy
	}
	table.insert(Registry.order, def.id)
	return true
end

function Registry.enable(id)
	local def = Registry.byId[id]
	if not def then return false, "unknown" end
	if Registry.enabled[id] then return true, "already" end
	for _, dep in ipairs(def.deps) do
		if not Registry.enabled[dep] then
			local ok = Registry.enable(dep)
			if not ok then return false, "dep:" .. dep end
		end
	end
	if not Registry.initialized[id] and type(def.init) == "function" then
		local ok, err = pcall(def.init)
		if not ok then return false, tostring(err) end
		Registry.initialized[id] = true
	end
	Registry.enabled[id] = true
	return true
end

function Registry.disable(id)
	local def = Registry.byId[id]
	if not def then return false end
	if not Registry.enabled[id] then return true end
	Registry.enabled[id] = false
	if type(def.cleanup) == "function" then
		pcall(def.cleanup)
	end
	return true
end

function Registry.isEnabled(id)
	return Registry.enabled[id] == true
end

function Registry.list(category)
	local out = {}
	for _, id in ipairs(Registry.order) do
		local d = Registry.byId[id]
		if not category or d.category == category then
			table.insert(out, d)
		end
	end
	return out
end

function Registry.disableAll()
	for i = #Registry.order, 1, -1 do
		Registry.disable(Registry.order[i])
	end
end
