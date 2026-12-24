-- Path of Building
--
-- Module: Calculate Party Buffs
-- Buffs, auras, warcries and links of party members, and what your party tab passes on to them.
--
local ipairs = ipairs
local pairs = pairs

local effects = LoadModule("Next/Calculate/BuffEffects")
local combine, scale, merge = effects.combine, effects.scale, effects.merge

local steps = { }

local function isAffected(actor, name)
	return actor.modDB.conditions["AffectedBy" .. name:gsub(" ", "")]
end

local function hasRemnant(mods)
	for _, mod in ipairs(mods) do
		for _, tag in ipairs(mod) do
			if tag.remnant then
				return true
			end
		end
	end
	return false
end

-- Applies something to you and your minion, unless they have it already
---@param kind string
---@param targets { actor: Actor, buffs: table }[]
---@param getMods fun(): ModList
local function applyToAll(targets, name, kind, getMods)
	for _, target in ipairs(targets) do
		if not isAffected(target.actor, name) then
			effects.setAffectedBy(target.actor, name, kind)
			merge(getMods(), target.buffs, name)
		end
	end
end

local function getTargets(env, context, canAffectYou)
	local targets, minion = { }, effects.getMinion(env)
	if canAffectYou then
		targets[1] = { actor = env.player, buffs = context.buffs }
	end
	if minion then
		targets[#targets + 1] = { actor = minion, buffs = context.minionBuffs }
	end
	return targets
end

-- Buffs that aren't auras. They apply on top of your own.
local function applyOtherEffects(env, context)
	for name, buff in pairs(env.partyMembers.Aura.otherEffects or { }) do
		local canReceive
		if hasRemnant(buff.modList) then
			canReceive = context.minionGetsRemnants
		else
			canReceive = effects.getMinion(env)
		end
		for _, target in ipairs({ { env.player, context.buffs }, canReceive and { env.minion, context.minionBuffs } or nil }) do
			local modDB = target[1].modDB
			effects.setAffectedBy(target[1], name)
			local inc, more = modDB:Sum("INC", nil, "BuffEffectOnSelf", "AuraEffectOnSelf"), modDB:More(nil, "BuffEffectOnSelf", "AuraEffectOnSelf")
			merge(scale((buff.effectMult + inc) / 100 * more, buff.modList), target[2], name)
		end
	end
end

local function applyAuras(env, context, auras, isVaal)
	for name, aura in pairs(auras) do
		if name ~= "Vaal" then
			local canAffectYou = not env.modDB:Flag(nil, "AlliesAurasCannotAffectSelf")
			if isVaal and canAffectYou and not isAffected(env.player, name) then
				effects.setAffectedByAura(env.player, name)
				merge(scale(aura.effectMult / 100, aura.modList), context.buffs, name)
			end
			applyToAll(getTargets(env, context, canAffectYou), name, "Aura", function() return scale(aura.effectMult / 100, aura.modList) end)
		end
	end
end

local function applyDebuffs(env, context, auras)
	for name, aura in pairs(auras) do
		if name ~= "Vaal" and not isAffected(env.enemy, name) then
			effects.setAffectedBy(env.enemy, name)
			effects.setAffectedBy(env.player, name)
			merge(scale(aura.effectMult / 100, aura.modList), context.debuffs, name)
		end
	end
end

function steps.partyBuffs(env, actor, context)
	local party = env.partyMembers
	local auras, debuffs, warcries, links = party.Aura.Aura or { }, party.Aura.AuraDebuff or { }, party.Warcry and party.Warcry.Warcry or { }, party.Link and party.Link.Link or { }
	applyOtherEffects(env, context)
	applyAuras(env, context, auras)
	applyAuras(env, context, auras.Vaal or { }, true)
	if env.mode_effective then
		applyDebuffs(env, context, debuffs)
		applyDebuffs(env, context, debuffs.Vaal or { })
	end
	for name, warcry in pairs(warcries) do
		applyToAll(getTargets(env, context, true), name, "Warcry", function() return effects.scaleWarcry(warcry.modList, (warcry.effectMult or 100) / 100) end)
	end
	for name, link in pairs(links) do
		applyToAll({ { actor = env.player, buffs = context.buffs } }, name, "Link", function() return scale((link.effectMult or 100) / 100, link.modList) end)
	end
end

return steps
