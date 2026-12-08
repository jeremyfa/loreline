--- Loreline - interactive fiction scripting language.
-- @module loreline

local core = require("loreline.core")

local M = {}

-- -- Internal helpers ----------------------------------------------------

--- Convert an internal Haxe array to a plain Lua table (1-indexed).
local function hx_array_to_lua(arr)
    if arr == nil then return {} end
    local t = {}
    for i = 0, arr.length - 1 do
        t[#t + 1] = arr[i]
    end
    return t
end

--- Wrap an internal TextTag into a plain Lua table. Its offset is where the tag
-- appears in the text, in characters from its start, the same on every target.
-- Characters, not bytes: on Lua 5.3 and later, `utf8.offset(text, offset + 1)`
-- gives the byte where the tag goes.
local function wrap_tag(tag)
    return {
        value = tag.value,
        offset = tag.offset,
        closing = tag.closing,
    }
end

--- Wrap a list of internal TextTags into a plain Lua table.
local function wrap_tags(tags)
    if tags == nil then return {} end
    local result = {}
    for i = 0, tags.length - 1 do
        result[#result + 1] = wrap_tag(tags[i])
    end
    return result
end

--- Wrap an internal ChoiceOption into a plain Lua table.
local function wrap_option(opt)
    return {
        text = opt.text,
        tags = wrap_tags(opt.tags),
        enabled = opt.enabled,
    }
end

--- Wrap a list of internal ChoiceOptions into a plain Lua table.
local function wrap_options(options)
    local result = {}
    for i = 0, options.length - 1 do
        result[#result + 1] = wrap_option(options[i])
    end
    return result
end

-- -- Node ----------------------------------------------------------------

--- Base class for Loreline AST nodes.
-- Provides access to the node type, unique ID, and JSON export.
-- @type Node
local Node = {}
Node.__index = Node

--- Get the type of this node (e.g. "Script", "Beat", "Text", "Dialogue").
-- @return string The node type.
function Node:node_type()
    return self._internal:type()
end

--- Get the line number in the source code where this node appears (1-based).
-- @return number The line number.
function Node:line()
    return self._internal.pos.line
end

--- Get the column in the source code where this node appears (1-based), in
-- bytes of the UTF-8 source, as Lua strings count: a character beyond ASCII
-- takes two to four.
-- @return number The column number.
function Node:column()
    return self._internal.pos.column
end

--- Get the offset from the start of the source code, in bytes of the UTF-8
-- source: an index into the source as a Lua string.
-- @return number The offset.
function Node:offset()
    return self._internal.pos.offset
end

--- Get the length of the source text span this node represents.
-- @return number The length.
function Node:length()
    return self._internal.pos.length
end

--- Return the human-readable node ID string (e.g. '1.0.0.0').
-- @return string The dotted node ID.
function Node:node_id_to_string()
    return self._internal.id:toString()
end

--- Export this node as a JSON string.
-- @param pretty boolean|nil Whether to format with indentation (default: false).
-- @return string A JSON string representation of the node tree.
function Node:to_json(pretty)
    return __loreline_Json.stringify(self._internal:toJson(), pretty or false)
end

--- Reconstruct a Node from a JSON string.
-- @param json_str string A JSON string (as returned by `to_json()`).
-- @return Node The reconstructed Node.
function Node.from_json(json_str)
    local parsed = __loreline_Json.parse(json_str)
    local internal = __loreline_Node.fromJson(parsed)
    return setmetatable({ _internal = internal }, Node)
end

-- -- Script --------------------------------------------------------------

--- A parsed Loreline script AST.
-- Obtain via `loreline.parse()`. Pass to `loreline.play()` or
-- `loreline.resume()` to execute.
-- Inherits from Node: `node_type()`, `node_id_to_string()`, `to_json()`.
-- @type Script
local Script = setmetatable({}, { __index = Node })
Script.__index = Script

--- @param internal table The internal Haxe script object.
function Script._new(internal)
    return setmetatable({ _internal = internal }, Script)
end

--- Get a field of the story's metadata block, like its title, author or IFID.
-- Values have the same types as state fields.
-- @param name string The field name to retrieve.
-- @return any The field value, or nil if the block doesn't give it.
function Script:get_metadata_field(name)
    return self._internal:getMetadataField(name)
end

--- Reconstruct a Script from a JSON string.
-- @param json_str string A JSON string (as returned by `to_json()`).
-- @return Script The reconstructed Script.
function Script.from_json(json_str)
    local parsed = __loreline_Json.parse(json_str)
    local internal = __loreline_Script.fromJson(parsed)
    return Script._new(internal)
end

-- -- Interpreter ---------------------------------------------------------

--- A running Loreline script interpreter.
-- Provides methods to save/restore state and access character data.
-- @type Interpreter
local Interpreter = {}
Interpreter.__index = Interpreter

--- @param internal table The internal Haxe interpreter object.
function Interpreter._new(internal)
    return setmetatable({ _internal = internal }, Interpreter)
end

--- Return the single Interpreter wrapper bound to a raw core interpreter.
-- Cached on the interpreter's own `wrapper` field, so the exact same instance is
-- reused for every callback and custom-function call (and is the object returned
-- by `play`/`resume`). Lifetime is tied to the interpreter; no global cache to leak.
-- @param internal table|nil The internal Haxe interpreter object.
function Interpreter._of(internal)
    if internal == nil then return nil end
    local wrapper = internal.wrapper
    if wrapper == nil then
        wrapper = Interpreter._new(internal)
        internal.wrapper = wrapper
    end
    return wrapper
end

--- Save the current interpreter state.
-- @return table Opaque save-data that can be passed to `loreline.resume()`
--   or `interpreter:restore()` later.
function Interpreter:save()
    return self._internal:save()
end

--- Restore the interpreter to a previously saved state.
-- @param save_data table The opaque save-data from `save()`.
function Interpreter:restore(save_data)
    self._internal:restore(save_data)
end

--- Resume execution after restoring state.
function Interpreter:resume()
    self._internal:resume()
end

--- Start or restart execution from a specific beat.
-- @param beat_name string|nil Name of the beat to start from.
--   If nil, starts from the first beat.
function Interpreter:start(beat_name)
    self._internal:start(beat_name)
end

--- Get a character's fields by name.
-- @param name string The character identifier.
-- @return table|nil The character's fields, or nil if not found.
function Interpreter:get_character(name)
    return self._internal:getCharacter(name)
end

--- Get a specific field of a character.
-- @param character string The character identifier.
-- @param field string The field name to retrieve.
-- @return any The field value, or nil if not found.
function Interpreter:get_character_field(character, field)
    return self._internal:getCharacterField(character, field)
end

--- Set a specific field of a character.
-- @param character string The character identifier.
-- @param field string The field name to set.
-- @param value any The value to assign.
function Interpreter:set_character_field(character, field, value)
    self._internal:setCharacterField(character, field, value)
end

--- Get a state field by name, resolving from the current scope outward.
-- @param name string The field name to retrieve.
-- @return any The field value, or nil if not found.
function Interpreter:get_state_field(name)
    return self._internal:getStateField(name)
end

--- Set a state field by name, resolving from the current scope outward.
-- @param name string The field name to set.
-- @param value any The value to assign.
function Interpreter:set_state_field(name, value)
    self._internal:setStateField(name, value)
end

--- Get a field from the top-level state directly.
-- @param name string The field name to retrieve.
-- @return any The field value, or nil if not found.
function Interpreter:get_top_level_state_field(name)
    return self._internal:getTopLevelStateField(name)
end

--- Set a field on the top-level state directly.
-- @param name string The field name to set.
-- @param value any The value to assign.
function Interpreter:set_top_level_state_field(name, value)
    self._internal:setTopLevelStateField(name, value)
end

--- Get the current node being executed.
-- During a dialogue callback, this returns the dialogue statement node.
-- During a choice callback, this returns the choice statement node.
-- @return Node|nil The current node, or nil if no node is being executed.
function Interpreter:current_node()
    local node = self._internal:currentNode()
    if node == nil then return nil end
    return setmetatable({ _internal = node }, Node)
end

-- -- Callback bridges ----------------------------------------------------

-- Adapt custom functions to the documented `(interpreter, args)` signature.
-- The core passes the raw interpreter followed by the script arguments as an
-- array; convert the interpreter to its Lua wrapper here.
local function wrap_functions(functions)
    if functions == nil then return nil end
    local wrapped = {}
    for name, fn in pairs(functions) do
        wrapped[name] = function(interp, args)
            return fn(Interpreter._of(interp), hx_array_to_lua(args))
        end
    end
    return wrapped
end

local function make_dialogue_bridge(handle_dialogue)
    return function(interp, character, text, tags, advance)
        handle_dialogue(Interpreter._of(interp), character, text, wrap_tags(tags), advance)
    end
end

local function make_choice_bridge(handle_choice)
    return function(interp, options, select)
        handle_choice(Interpreter._of(interp), wrap_options(options), select)
    end
end

local function make_finish_bridge(handle_finish)
    return function(interp)
        handle_finish(Interpreter._of(interp))
    end
end

-- -- Child interpreters --------------------------------------------------

-- Bridges for a spawned child. A missing handler stays nil so the core reuses
-- the (already bridged) handler of the parent interpreter.
local function child_bridges(handle_dialogue, handle_choice, handle_finish)
    return
        handle_dialogue ~= nil and make_dialogue_bridge(handle_dialogue) or nil,
        handle_choice ~= nil and make_choice_bridge(handle_choice) or nil,
        handle_finish ~= nil and make_finish_bridge(handle_finish) or nil
end

--- Key of this interpreter when it was spawned from another one.
-- @return string|nil The key, or nil for a root interpreter.
function Interpreter:key()
    return self._internal.key
end

--- Whether this interpreter is a root interpreter (not spawned from another one).
-- @return boolean
function Interpreter:is_root()
    return self._internal:isRoot()
end

--- Spawn a child interpreter sharing everything with this one except the playhead.
-- The child shares the script, state, characters and custom functions, and is
-- not started: call `start()` on it. Any live child using the same key is
-- disposed first, and a restored flow still pending for that key is discarded
-- (use `resume_spawn()` to continue it instead). Calling `save()` on any
-- interpreter of the family saves the shared state and every playhead.
-- @param key string Identifies the child, notably to resume it after a restore.
-- @param handle_dialogue function|nil Dialogue handler of the child (default: the one of this interpreter).
-- @param handle_choice function|nil Choice handler of the child (default: the one of this interpreter).
-- @param handle_finish function|nil Finish handler of the child (default: the one of this interpreter).
-- @return Interpreter The child interpreter.
function Interpreter:spawn(key, handle_dialogue, handle_choice, handle_finish)
    return Interpreter._of(self._internal:spawn(key, child_bridges(handle_dialogue, handle_choice, handle_finish)))
end

--- Rebuild a child interpreter from the flow saved under `key`.
-- Use it after `restore()` on the root interpreter (or `loreline.resume()`).
-- The child is not resumed yet: call `resume()` on it.
-- @param key string The key the child had when it was saved (see `resumable_spawn_keys()`).
-- @param handle_dialogue function|nil Dialogue handler of the child (default: the one of this interpreter).
-- @param handle_choice function|nil Choice handler of the child (default: the one of this interpreter).
-- @param handle_finish function|nil Finish handler of the child (default: the one of this interpreter).
-- @return Interpreter The restored child interpreter.
function Interpreter:resume_spawn(key, handle_dialogue, handle_choice, handle_finish)
    return Interpreter._of(self._internal:resumeSpawn(key, child_bridges(handle_dialogue, handle_choice, handle_finish)))
end

--- Keys of the saved children not resumed with `resume_spawn()` (nor replaced with `spawn()`) yet.
-- @return table A Lua array of keys.
function Interpreter:resumable_spawn_keys()
    return hx_array_to_lua(self._internal:resumableSpawnKeys())
end

--- Reseed the random generator shared by this interpreter, its root and every child.
-- The generator is part of save data, so a restored game draws the same random
-- values as it would have without the save. Call this after a restore to break
-- that on purpose.
-- @param seed number|nil The seed of the new sequence (default: a seed taken from the clock).
function Interpreter:seed_random(seed)
    self._internal:seedRandom(seed)
end

--- Build now what the interpreter would otherwise build the first time it needs it.
-- The cost is then paid at a chosen moment, like a loading screen, rather than
-- during play: for now, what each `when` block needs to pick a rule, which takes a
-- moment on blocks of thousands of rules. Optional, it never changes what the script
-- plays, and a second call only builds what is missing. Interpreters spawned from
-- this one share these caches. See also the `prepare_caches` option of `play()`.
function Interpreter:prepare_caches()
    self._internal:prepareCaches()
end

--- Stop a child interpreter for good.
-- Its playhead is cleared, it is not part of saves anymore, and callbacks it
-- handed out become no-ops. Raises an error on a root interpreter.
function Interpreter:dispose()
    self._internal:dispose()
end

-- -- Public API ----------------------------------------------------------

--- Parse a Loreline script string into a Script AST.
-- @param source string The `.lor` script content.
-- @param file_path string|nil Optional file path for resolving imports.
-- @param handle_file function|nil Optional handler `function(path, callback)` to load imported files.
-- @param callback function|nil Optional callback `function(script)` receiving the parsed Script.
-- @return Script|nil The parsed Script, or nil if loaded asynchronously.
function M.parse(source, file_path, handle_file, callback)
    local wrapped_callback = nil
    if callback ~= nil then
        wrapped_callback = function(internal_script)
            callback(Script._new(internal_script))
        end
    end

    local result = __loreline_Loreline.parse(source, file_path, handle_file, wrapped_callback)
    if result ~= nil then
        return Script._new(result)
    end
    return nil
end

--- Start playing a parsed script.
-- @param script Script A parsed Script from `parse()`.
-- @param handle_dialogue function Called when dialogue text should be displayed:
--   `function(interpreter, character, text, tags, advance)`
-- @param handle_choice function Called when the player must make a choice:
--   `function(interpreter, options, select)`
-- @param handle_finish function Called when script execution completes:
--   `function(interpreter)`
-- @param beat_name string|nil Optional beat to start from (default: first beat).
-- @param options table|nil Optional table with fields:
--   `functions` (table), `strict_access` (bool), `translations` (table),
--   `prepare_caches` (bool, prepares the caches before the script starts, like
--   `Interpreter:prepare_caches()`), `dynamic_fields` (bool, true when the
--   objects that hold fields may hold names the script doesn't declare for
--   them; when false, the default, the interpreter takes shortcuts from what
--   the script declares to run faster).
-- @return Interpreter The running Interpreter instance.
function M.play(script, handle_dialogue, handle_choice, handle_finish, beat_name, options)
    local hx_options = nil
    if options ~= nil then
        hx_options = _G._hx_o({
            __fields__ = {
                functions = options.functions ~= nil,
                strictAccess = options.strict_access ~= nil,
                translations = options.translations ~= nil,
                prepareCaches = options.prepare_caches ~= nil,
                dynamicFields = options.dynamic_fields ~= nil,
            },
            functions = wrap_functions(options.functions),
            strictAccess = options.strict_access or false,
            translations = options.translations,
            prepareCaches = options.prepare_caches or false,
            dynamicFields = options.dynamic_fields or false,
        })
    end

    local internal = __loreline_Loreline.play(
        script._internal,
        make_dialogue_bridge(handle_dialogue),
        make_choice_bridge(handle_choice),
        make_finish_bridge(handle_finish),
        beat_name,
        hx_options
    )
    return Interpreter._of(internal)
end

--- Resume a script from saved state.
-- @param script Script A parsed Script from `parse()`.
-- @param handle_dialogue function Called when dialogue text should be displayed.
-- @param handle_choice function Called when the player must make a choice.
-- @param handle_finish function Called when script execution completes.
-- @param save_data table The opaque save-data from `Interpreter:save()`.
-- @param beat_name string|nil Optional beat name to override resume point.
-- @param options table|nil Optional table (same as `play()`).
-- @return Interpreter The running Interpreter instance.
function M.resume(script, handle_dialogue, handle_choice, handle_finish, save_data, beat_name, options)
    local hx_options = nil
    if options ~= nil then
        hx_options = _G._hx_o({
            __fields__ = {
                functions = options.functions ~= nil,
                strictAccess = options.strict_access ~= nil,
                translations = options.translations ~= nil,
                prepareCaches = options.prepare_caches ~= nil,
                dynamicFields = options.dynamic_fields ~= nil,
            },
            functions = wrap_functions(options.functions),
            strictAccess = options.strict_access or false,
            translations = options.translations,
            prepareCaches = options.prepare_caches or false,
            dynamicFields = options.dynamic_fields or false,
        })
    end

    local internal = __loreline_Loreline.resume(
        script._internal,
        make_dialogue_bridge(handle_dialogue),
        make_choice_bridge(handle_choice),
        make_finish_bridge(handle_finish),
        save_data,
        beat_name,
        hx_options
    )
    return Interpreter._of(internal)
end

--- Extract the translations of a parsed translation file, by their `#id`.
-- To play a story in a language, use `load_locale()` instead: the interpreter
-- looks translations up by file, which this map doesn't hold.
-- @param script Script A parsed translation script (`.XX.lor` file).
-- @return table The translations of the file, by `#id`.
function M.extract_translations(script)
    return __loreline_Loreline.extractTranslations(script._internal)
end

--- Enable or disable runtime support for an alternative translation file format.
-- By default only `.<locale>.lor` files are tried by `load_locale`. Call this
-- to opt in to additional formats. Known names: "po" (.po), "xliff" (.xliff,
-- .xlf), "csv" (.csv, .tsv). Unknown names are accepted silently for
-- forward compatibility.
-- @param name string The format short name.
-- @param enabled boolean Whether to enable (true) or disable (false) the format.
function M.translation_format(name, enabled)
    __loreline_Loreline.translationFormat(name, enabled)
end

--- Return the error from the most recent failed `parse()` or `load_locale()`
-- call, or `nil` on success.
-- In async mode (callback supplied) the callback fires with `nil` on failure
-- and this function tells you what went wrong. In sync mode the call throws,
-- and this function returns the same error so it can be inspected after the catch.
-- Not thread-safe: read immediately after the call returns.
function M.last_error()
    return __loreline_Loreline.lastError()
end

--- Load translations for a specific locale, walking the script's full import tree.
-- For each file involved in the script (root + transitively imported), looks up the
-- corresponding translation file by inserting `.<locale>` before the extension
-- (e.g. `characters.lor` -> `characters.fr.lor`). Missing translation files are
-- silently skipped.
-- @param locale string The locale code (e.g. "fr").
-- @param script Script The parsed source script.
-- @param file_path string|nil Optional override for where to look for translation files.
--   Defaults to the script's own file path. Can be a `.lor`/`.lor.txt` path or a directory.
-- @param handle_file function File handler used to read translation files.
-- @param callback function|nil Called with the merged translations map.
--   Required when `handle_file` is asynchronous.
-- @return table The merged translations map (synchronously, when `handle_file` is sync).
function M.load_locale(locale, script, file_path, handle_file, callback)
    return __loreline_Loreline.loadLocale(locale, script._internal, file_path, handle_file, callback)
end

--- Print a parsed script back into Loreline source code.
-- @param script Script A parsed Script from `parse()`.
-- @param indent string The indentation string (default: two spaces).
-- @param newline string The newline string (default: "\n").
-- @return string The printed source code.
function M.print(script, indent, newline)
    indent = indent or "  "
    newline = newline or "\n"
    return __loreline_Loreline.print(script._internal, indent, newline)
end

--- Ticks pending wait() timers. Call this from your game loop every frame.
-- The first call enables non-blocking deferred mode for wait();
-- before this is called, wait() falls back to blocking sleep (correct for CLI tools).
-- @param delta number Time elapsed since last frame in seconds.
function M.update(delta)
    __loreline_Timer.update(delta)
end

-- Export types for introspection
M.Node = Node
M.Script = Script
M.Interpreter = Interpreter

return M
