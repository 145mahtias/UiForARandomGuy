-- SaveManager.lua
-- Config save/load/autoload for a Linoria-style UI library.
-- Expects the library to expose Toggles and Options tables (Library.Toggles / Library.Options,
-- or the globals Toggles / Options) and the usual Linoria element setters:
--   Toggle:SetValue(bool), Slider:SetValue(n), Dropdown:SetValue(v), Input:SetValue(s),
--   ColorPicker:SetValueRGB(Color3) + .Transparency, KeyPicker:SetValue({key, mode}).
-- Not tested against your library build: see the status notes in the chat.

local HttpService = game:GetService("HttpService")

local SaveManager = {}
SaveManager.Folder = "LinoriaLibSettings"
SaveManager.Library = nil
SaveManager.Ignore = {}

local function resolveTables(self)
	local lib = assert(self.Library, "SaveManager: call SetLibrary(Library) first")
	local env = (getgenv and getgenv()) or {}
	local toggles = lib.Toggles or env.Toggles
	local options = lib.Options or env.Options
	assert(type(toggles) == "table", "SaveManager: library has no Toggles table")
	assert(type(options) == "table", "SaveManager: library has no Options table")
	return toggles, options
end

local Parser = {
	Toggle = {
		Save = function(idx, object)
			return { type = "Toggle", idx = idx, value = object.Value }
		end,
		Load = function(idx, data, toggles)
			local object = toggles[idx]
			if object and type(data.value) == "boolean" then
				object:SetValue(data.value)
			end
		end,
	},
	Slider = {
		Save = function(idx, object)
			return { type = "Slider", idx = idx, value = tostring(object.Value) }
		end,
		Load = function(idx, data, _, options)
			local object = options[idx]
			local n = tonumber(data.value)
			if object and n then
				object:SetValue(n)
			end
		end,
	},
	Dropdown = {
		Save = function(idx, object)
			return { type = "Dropdown", idx = idx, value = object.Value, multi = object.Multi }
		end,
		Load = function(idx, data, _, options)
			local object = options[idx]
			if object and data.value ~= nil then
				object:SetValue(data.value)
			end
		end,
	},
	ColorPicker = {
		Save = function(idx, object)
			return {
				type = "ColorPicker",
				idx = idx,
				value = object.Value:ToHex(),
				transparency = object.Transparency or 0,
			}
		end,
		Load = function(idx, data, _, options)
			local object = options[idx]
			if object and type(data.value) == "string" then
				object:SetValueRGB(Color3.fromHex(data.value), data.transparency)
			end
		end,
	},
	KeyPicker = {
		Save = function(idx, object)
			return { type = "KeyPicker", idx = idx, mode = object.Mode, key = object.Value }
		end,
		Load = function(idx, data, _, options)
			local object = options[idx]
			if object and data.key ~= nil and data.mode ~= nil then
				object:SetValue({ data.key, data.mode })
			end
		end,
	},
	Input = {
		Save = function(idx, object)
			return { type = "Input", idx = idx, text = object.Value }
		end,
		Load = function(idx, data, _, options)
			local object = options[idx]
			if object and type(data.text) == "string" then
				object:SetValue(data.text)
			end
		end,
	},
}

local function settingsPath(self)
	return self.Folder .. "/settings"
end

local function configPath(self, name)
	return settingsPath(self) .. "/" .. name .. ".json"
end

local function isValidName(name)
	return type(name) == "string" and name ~= "" and not name:find("[/\\:%*%?\"<>|]")
end

function SaveManager:SetLibrary(library)
	self.Library = library
end

function SaveManager:SetIgnoreIndexes(list)
	for _, key in ipairs(list) do
		self.Ignore[key] = true
	end
end

function SaveManager:IgnoreThemeSettings()
	self:SetIgnoreIndexes({
		"BackgroundColor", "MainColor", "AccentColor", "OutlineColor", "FontColor",
		"ThemeManager_ThemeList", "ThemeManager_CustomThemeList", "ThemeManager_CustomThemeName",
	})
end

function SaveManager:SetFolder(folder)
	self.Folder = folder
	self:BuildFolderTree()
end

function SaveManager:BuildFolderTree()
	local paths = {}
	local acc = ""
	for part in string.gmatch(self.Folder, "[^/\\]+") do
		acc = (acc == "") and part or (acc .. "/" .. part)
		table.insert(paths, acc)
	end
	table.insert(paths, settingsPath(self))
	for _, path in ipairs(paths) do
		if not isfolder(path) then
			makefolder(path)
		end
	end
end

function SaveManager:Save(name)
	if not isValidName(name) then
		return false, "invalid config name"
	end
	local toggles, options = resolveTables(self)
	local data = { objects = {} }

	for idx, toggle in pairs(toggles) do
		if not self.Ignore[idx] and Parser[toggle.Type] then
			table.insert(data.objects, Parser[toggle.Type].Save(idx, toggle))
		end
	end
	for idx, option in pairs(options) do
		if not self.Ignore[idx] and Parser[option.Type] then
			table.insert(data.objects, Parser[option.Type].Save(idx, option))
		end
	end

	local okEncode, encoded = pcall(HttpService.JSONEncode, HttpService, data)
	if not okEncode then
		return false, "failed to encode config"
	end
	self:BuildFolderTree()
	local okWrite, err = pcall(writefile, configPath(self, name), encoded)
	if not okWrite then
		return false, "failed to write file: " .. tostring(err)
	end
	return true
end

function SaveManager:Load(name)
	if not isValidName(name) then
		return false, "invalid config name"
	end
	local path = configPath(self, name)
	if not isfile(path) then
		return false, "config file does not exist"
	end
	local okRead, content = pcall(readfile, path)
	if not okRead then
		return false, "failed to read file"
	end
	local okDecode, decoded = pcall(HttpService.JSONDecode, HttpService, content)
	if not okDecode or type(decoded) ~= "table" or type(decoded.objects) ~= "table" then
		return false, "config file is corrupted"
	end

	local toggles, options = resolveTables(self)
	for _, entry in ipairs(decoded.objects) do
		if type(entry) == "table" and entry.idx and not self.Ignore[entry.idx] then
			local parser = Parser[entry.type]
			if parser then
				task.spawn(function()
					pcall(parser.Load, entry.idx, entry, toggles, options)
				end)
			end
		end
	end
	return true
end

function SaveManager:Delete(name)
	if not isValidName(name) then
		return false, "invalid config name"
	end
	local path = configPath(self, name)
	if not isfile(path) then
		return false, "config file does not exist"
	end
	local ok, err = pcall(delfile, path)
	if not ok then
		return false, "failed to delete: " .. tostring(err)
	end
	return true
end

function SaveManager:RefreshConfigList()
	local ok, files = pcall(listfiles, settingsPath(self))
	if not ok then
		return {}
	end
	local out = {}
	for _, file in ipairs(files) do
		local name = file:match("([^/\\]+)%.json$")
		if name then
			table.insert(out, name)
		end
	end
	table.sort(out)
	return out
end

function SaveManager:GetAutoloadConfig()
	local path = self.Folder .. "/settings/autoload.txt"
	if isfile(path) then
		local ok, content = pcall(readfile, path)
		if ok and content ~= "" then
			return content
		end
	end
	return "none"
end

function SaveManager:SaveAutoloadConfig(name)
	if not isValidName(name) then
		return false, "invalid config name"
	end
	self:BuildFolderTree()
	local ok, err = pcall(writefile, self.Folder .. "/settings/autoload.txt", name)
	if not ok then
		return false, "failed to write autoload file: " .. tostring(err)
	end
	return true
end

function SaveManager:LoadAutoloadConfig()
	local name = self:GetAutoloadConfig()
	if name == "none" then
		return
	end
	local ok, err = self:Load(name)
	if not ok then
		self.Library:Notify("Failed to load autoload config: " .. tostring(err))
		return
	end
	self.Library:Notify(string.format("Auto loaded config %q", name))
end

function SaveManager:BuildConfigSection(tab)
	assert(self.Library, "SaveManager: call SetLibrary(Library) first")
	local library = self.Library
	local _, options = resolveTables(self)

	-- never save the manager's own controls
	self:SetIgnoreIndexes({ "SaveManager_ConfigList", "SaveManager_ConfigName" })
	self:BuildFolderTree()

	local section = tab:AddRightGroupbox("Configuration")

	section:AddInput("SaveManager_ConfigName", { Text = "Config name" })
	section:AddDropdown("SaveManager_ConfigList", {
		Text = "Config list",
		Values = self:RefreshConfigList(),
		AllowNull = true,
	})
	section:AddDivider()

	section:AddButton("Create config", function()
		local name = options.SaveManager_ConfigName.Value
		if type(name) ~= "string" or name:gsub(" ", "") == "" then
			return library:Notify("Config name cannot be empty")
		end
		local ok, err = self:Save(name)
		if not ok then
			return library:Notify("Failed to create config: " .. tostring(err))
		end
		library:Notify(string.format("Created config %q", name))
		options.SaveManager_ConfigList:SetValues(self:RefreshConfigList())
		options.SaveManager_ConfigList:SetValue(nil)
	end)

	section:AddButton("Load config", function()
		local name = options.SaveManager_ConfigList.Value
		if not name then
			return library:Notify("Select a config first")
		end
		local ok, err = self:Load(name)
		if not ok then
			return library:Notify("Failed to load config: " .. tostring(err))
		end
		library:Notify(string.format("Loaded config %q", name))
	end)

	section:AddButton("Overwrite config", function()
		local name = options.SaveManager_ConfigList.Value
		if not name then
			return library:Notify("Select a config first")
		end
		local ok, err = self:Save(name)
		if not ok then
			return library:Notify("Failed to overwrite config: " .. tostring(err))
		end
		library:Notify(string.format("Overwrote config %q", name))
	end)

	section:AddButton("Delete config", function()
		local name = options.SaveManager_ConfigList.Value
		if not name then
			return library:Notify("Select a config first")
		end
		local ok, err = self:Delete(name)
		if not ok then
			return library:Notify("Failed to delete config: " .. tostring(err))
		end
		library:Notify(string.format("Deleted config %q", name))
		options.SaveManager_ConfigList:SetValues(self:RefreshConfigList())
		options.SaveManager_ConfigList:SetValue(nil)
	end)

	section:AddButton("Refresh list", function()
		options.SaveManager_ConfigList:SetValues(self:RefreshConfigList())
		options.SaveManager_ConfigList:SetValue(nil)
	end)

	local autoloadButton
	autoloadButton = section:AddButton("Set as autoload", function()
		local name = options.SaveManager_ConfigList.Value
		if not name then
			return library:Notify("Select a config first")
		end
		local ok, err = self:SaveAutoloadConfig(name)
		if not ok then
			return library:Notify("Failed to set autoload: " .. tostring(err))
		end
		self.AutoloadLabel:SetText("Current autoload config: " .. name)
		library:Notify(string.format("Set %q to autoload", name))
	end)

	self.AutoloadLabel = section:AddLabel("Current autoload config: " .. self:GetAutoloadConfig(), true)
end

return SaveManager
