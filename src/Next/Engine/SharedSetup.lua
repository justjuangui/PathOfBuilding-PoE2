-- Path of Building
--
-- Module: Engine Shared Setup
-- A refresh calculates every skill, and the current code prepares a new environment for each one. Those only
-- differ in which skill is the main one, so this prepares each environment once and hands out copies.
--
local ipairs = ipairs
local m_max = math.max
local m_min = math.min

local copyEnv = LoadModule("Next/Engine/EnvCopy")

-- Override fields that a setup can be shared across. Any other change to the build gets a setup of its own.
local sharedFields = { mainSocketGroup = true, weaponSet = true, extraJewelFuncs = true }

---@class SharedSetup
---@field onStore? fun(env: Env) Called with every setup that is going to be shared

---@param calcs Calcs
---@return SharedSetup
return function(calcs)
	local setup = { }
	local original = calcs.initEnv
	local calcFullDPS = calcs.calcFullDPS
	local stored -- the setups of the current refresh, or nil when nothing is shared
	local fullDPS
	local isPreparing = false

	local function getSkillsOfGroup(env, group)
		local skills = { }
		-- Skills of other weapon sets are swapped in after the main skill has been chosen
		for _, skill in ipairs(env.weaponSetValidationSkillList or env.player.activeSkillList) do
			if skill.socketGroup == group then
				skills[#skills + 1] = skill
			end
		end
		return skills
	end

	local function getMainGroup(build, mode, override)
		local groupList = build.skillsTab.socketGroupList
		local selected = mode == "CALCS" and build.calcsTab.input.skill_number or mode ~= "CALCS" and build.mainSocketGroup or 1
		local index = m_min(m_max(#groupList, 1), override.mainSocketGroup or selected)
		return groupList[index], index
	end

	-- Setups with the same key are the same except for the main skill
	local function getKey(mode, weaponSet, group, index, specEnv)
		-- A group that is not enabled is only prepared while it is the main one
		return mode .. weaponSet .. (group and not group.enabled and "group" .. index or "") .. (specEnv and "parent" or "")
	end

	local function isShareable(override, specEnv)
		for field in pairs(override) do
			if not sharedFields[field] then
				return false
			end
		end
		return not override.extraJewelFuncs or override.extraJewelFuncs == stored.extraJewelFuncs
			and not (specEnv and specEnv.env)
	end

	-- The skill that the setup would have chosen, with the same change to the group
	local function selectMainSkill(entry, mode, group)
		local skills = getSkillsOfGroup(entry.env, group)
		if #skills == 0 then
			return
		end
		if mode == "CALCS" then
			group.mainActiveSkillCalcs = m_min(#skills, group.mainActiveSkillCalcs or 1)
			return skills[group.mainActiveSkillCalcs]
		end
		local index = m_min(#skills, group.mainActiveSkill or 1)
		if mode == "MAIN" then
			group.mainActiveSkill = index
		end
		return skills[index]
	end

	-- A step of its own, so that the cost of copying shows up in the pipeline
	function calcs.copySetup(entry, override, index, mainSkill)
		local env, copies = copyEnv(entry.env)
		env.player.mainSkill = copies[mainSkill]
		env.mainSocketGroup = index
		override.extraJewelFuncs = override.extraJewelFuncs or entry.env.override.extraJewelFuncs
		env.override = override
		-- The base databases, which accelerated passes put back underneath the environment
		local bases = entry.bases
		return env, copies[bases[1]] or bases[1], copies[bases[2]] or bases[2], copies[bases[3]] or bases[3]
	end

	local function prepare(...)
		isPreparing = true
		local env, playerDB, enemyDB, minionDB = original(...)
		isPreparing = false
		return env, playerDB, enemyDB, minionDB
	end

	---@param initEnv? function What prepares an environment, if that has been wrapped since
	function setup.install(initEnv)
		original = initEnv or original

		function calcs.initEnv(build, mode, override, specEnv)
			override = override or { }
			if not stored or isPreparing or specEnv and (specEnv.env or specEnv.accelerate) or not isShareable(override, specEnv) then
				if isPreparing then
					return original(build, mode, override, specEnv)
				end
				return prepare(build, mode, override, specEnv)
			end
			local group, index = getMainGroup(build, mode, override)
			local weaponSet = override.weaponSet or build.skillsTab:GetSocketGroupWeaponSet(group)
			local entry = stored[getKey(mode, weaponSet, group, index, specEnv)]
			local mainSkill
			if entry then
				mainSkill = selectMainSkill(entry, mode, group)
			else
				local env, playerDB, enemyDB, minionDB = prepare(build, mode, override, specEnv)
				-- Preparing can add groups to the build and select another one
				index = env.mainSocketGroup
				group = build.skillsTab.socketGroupList[index]
				mainSkill = env.player.mainSkill
				if not mainSkill.socketGroup then
					return env, playerDB, enemyDB, minionDB -- a default skill, because the group has none
				end
				entry = { env = env, bases = { playerDB, enemyDB, minionDB } }
				stored[getKey(mode, env.weaponSet, group, index, specEnv)] = entry
				stored.extraJewelFuncs = stored.extraJewelFuncs or override.extraJewelFuncs
				if setup.onStore then
					setup.onStore(env)
				end
			end
			if not mainSkill then
				return prepare(build, mode, override, specEnv)
			end
			return calcs.copySetup(entry, override, index, mainSkill)
		end

		-- The main output and the Calcs tab show the same Full DPS
		function calcs.calcFullDPS(build, mode, override, specEnv)
			if not stored or next(override or { }) or specEnv and specEnv.fullDPSCache then
				return calcFullDPS(build, mode, override, specEnv)
			end
			fullDPS = fullDPS or calcFullDPS(build, mode, override, specEnv)
			return copyTable(fullDPS)
		end
	end

	-- Shares setups between everything func calculates. The build must not be edited in the meantime.
	function setup.share(func)
		stored, fullDPS, isPreparing = { }, nil, false
		local ok, result = xpcall(func, debug.traceback)
		stored, fullDPS = nil, nil
		if not ok then
			error(result, 0)
		end
		return result
	end

	return setup
end
