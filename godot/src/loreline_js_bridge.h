#pragma once

#ifdef LORELINE_USE_JS

// JavaScript bridge code injected after loreline.min.js to provide
// an object-store and helper functions for the GDExtension to call.
//
// Events (dialogue, choice, finished) are queued and polled by C++
// after each eval() call, since we can't call back into C++ from JS.
static const char LORELINE_JS_BRIDGE[] = R"LORELINE_BRIDGE(
(function() {
    // Object store: maps integer IDs to JS objects (scripts, interpreters)
    var _nextId = 1;
    var _store = {};

    function _storeObj(obj) {
        var id = _nextId++;
        _store[id] = obj;
        return id;
    }

    function _getObj(id) {
        return _store[id];
    }

    function _releaseObj(id) {
        delete _store[id];
    }

    // Pending advance/select callbacks per interpreter ID
    var _pendingAdvance = {};
    var _pendingSelect = {};

    // Pending done callbacks for async custom function calls
    var _pendingFunctionDone = {};

    // Pending file provide callbacks for async parse (requestId -> provide fn)
    var _pendingFileProvides = {};
    var _nextFileRequestId = 1;

    // Event queue: C++ polls this after play/advance/select/start/restore calls
    var _eventQueue = [];

    // Handlers of the interpreter stored under interpId: events are queued
    // for C++ to poll, continuations kept until advance()/select()
    function _makeHandlers(interpId) {
        return {
            dialogue: function(interpreter, character, text, tags, advance) {
                _pendingAdvance[interpId] = advance;
                _pendingSelect[interpId] = null;
                var tagsArr = [];
                if (tags) {
                    for (var i = 0; i < tags.length; i++) {
                        tagsArr.push({
                            value: tags[i].value || "",
                            offset: tags[i].offset || 0,
                            closing: !!tags[i].closing
                        });
                    }
                }
                _eventQueue.push({
                    type: "dialogue",
                    interpId: interpId,
                    character: character || "",
                    text: text || "",
                    tags: tagsArr
                });
            },
            choice: function(interpreter, options, select) {
                _pendingSelect[interpId] = select;
                _pendingAdvance[interpId] = null;
                var optsArr = [];
                for (var i = 0; i < options.length; i++) {
                    var opt = options[i];
                    var optTags = [];
                    if (opt.tags) {
                        for (var j = 0; j < opt.tags.length; j++) {
                            optTags.push({
                                value: opt.tags[j].value || "",
                                offset: opt.tags[j].offset || 0,
                                closing: !!opt.tags[j].closing
                            });
                        }
                    }
                    optsArr.push({
                        text: opt.text || "",
                        enabled: opt.enabled !== false,
                        tags: optTags
                    });
                }
                _eventQueue.push({
                    type: "choice",
                    interpId: interpId,
                    options: optsArr
                });
            },
            finish: function(interpreter) {
                _pendingAdvance[interpId] = null;
                _pendingSelect[interpId] = null;
                _eventQueue.push({
                    type: "finished",
                    interpId: interpId
                });
            }
        };
    }

    // The interpreter id of a runtime interpreter: a spawned child calling a custom
    // function registered by its parent must reach its own host-side wrapper
    function _interpIdOf(interpreter, fallbackId) {
        return (interpreter && interpreter.__lorelineId) || fallbackId;
    }

    // Serializes runtime values to JSON for the eval boundary. Beat and
    // character references cross as marker objects, the same shape used in
    // save data, so they can be handed back and restored to live references;
    // stringifying them raw would recurse into interpreter internals
    // (captured scopes, AST nodes).
    function _lorStringify(value) {
        return JSON.stringify(value === undefined ? null : value, function(key, v) {
            if (v != null && typeof v === "object" && loreline.RuntimeBeatRef) {
                var beatName = loreline.RuntimeBeatRef.beatNameOf(v);
                if (beatName != null) return { type: "$beatRef", name: beatName };
            }
            if (v != null && typeof v === "object" && loreline.RuntimeCharacterRef) {
                // Character references cross as marker objects, the same
                // shape used in save data, so they can be handed back
                var characterName = loreline.RuntimeCharacterRef.characterNameOf(v);
                if (characterName != null) return { type: "$characterRef", name: characterName };
            }
            return v;
        });
    }

    window._lorelineBridge = {
        // --- Runtime ---
        update: function(delta) {
            Loreline.update(delta);
        },

        // --- Event queue ---
        pollEvents: function() {
            if (_eventQueue.length === 0) return "";
            var events = _lorStringify(_eventQueue);
            _eventQueue = [];
            return events;
        },

        // --- Parse (supports async file loading) ---
        // fileContextId is a C++-side id used to route file_request events
        // and the eventual parse_complete event back to the right per-call
        // file context. Threaded through events so C++ can free its context
        // when parsing finishes (success, error, or otherwise).
        parse: function(source, filePath, fileCallback, fileContextId) {
            try {
                var handleFile = null;
                if (filePath) {
                    handleFile = function(path, provide) {
                        // 1. Check overrides from C++
                        if (fileCallback) {
                            var content = fileCallback(path);
                            if (content !== null && content !== undefined) {
                                provide(content);
                                return;
                            }
                        }
                        // 2. Queue file_request for C++ to handle.
                        var reqId = _nextFileRequestId++;
                        _pendingFileProvides[reqId] = provide;
                        _eventQueue.push({
                            type: "file_request",
                            requestId: reqId,
                            fileContextId: fileContextId,
                            path: path
                        });
                        // provide() will be called later by provideFile()
                    };
                }
                // Use async parse with callback: if handleFile defers provide(),
                // parse() returns null and callback fires when all imports resolve
                var syncResult = Loreline.parse(source, filePath || null, handleFile, function(script) {
                    _eventQueue.push({
                        type: "parse_complete",
                        scriptId: script ? _storeObj(script) : 0,
                        fileContextId: fileContextId
                    });
                });
                if (syncResult) {
                    // Synchronous completion (no imports or all overrides hit)
                    return _storeObj(syncResult);
                }
                // Async: file requests are pending, C++ will poll and provideFile
                return -1;
            } catch (e) {
                console.error("Loreline parse error:", e);
                return 0;
            }
        },

        // Provide file content for an async parse file_request
        provideFile: function(requestId, content) {
            var fn = _pendingFileProvides[requestId];
            if (fn) {
                delete _pendingFileProvides[requestId];
                fn(content);
            }
        },

        // --- Script ---
        releaseScript: function(scriptId) {
            _releaseObj(scriptId);
        },

        extractTranslations: function(scriptId) {
            var script = _getObj(scriptId);
            if (!script) return 0;
            var translations = Loreline.extractTranslations(script);
            if (!translations) return 0;
            return _storeObj(translations);
        },

        // --- Load translations for a locale (supports async file loading) ---
        loadLocale: function(scriptId, locale, filePath, fileCallback, fileContextId) {
            try {
                var script = _getObj(scriptId);
                if (!script) return 0;
                var handleFile = function(path, provide) {
                    if (fileCallback) {
                        var content = fileCallback(path);
                        if (content !== null && content !== undefined) {
                            provide(content);
                            return;
                        }
                    }
                    var reqId = _nextFileRequestId++;
                    _pendingFileProvides[reqId] = provide;
                    _eventQueue.push({
                        type: "file_request",
                        requestId: reqId,
                        fileContextId: fileContextId,
                        path: path
                    });
                };
                var syncResult = Loreline.loadLocale(
                    locale, script, filePath || null, handleFile,
                    function(translations) {
                        _eventQueue.push({
                            type: "load_locale_complete",
                            translationsId: translations ? _storeObj(translations) : 0,
                            fileContextId: fileContextId
                        });
                    }
                );
                if (syncResult) {
                    return _storeObj(syncResult);
                }
                return -1; // async
            } catch (e) {
                console.error("Loreline loadLocale error:", e);
                return 0;
            }
        },

        releaseTranslations: function(translationsId) {
            _releaseObj(translationsId);
        },

        // --- Translation formats (PO, XLIFF, CSV...) ---
        // Enable/disable runtime support for an alternate translation file format.
        // Names: "po", "xliff", "csv". Unknown names accepted silently.
        translationFormat: function(name, enabled) {
            Loreline.translationFormat(name, enabled);
        },

        provideFunctionDone: function(callId) {
            var entry = _pendingFunctionDone[callId];
            if (entry) {
                delete _pendingFunctionDone[callId];
                entry.done();
            }
        },

        cancelFunctionDone: function(callId) {
            // Drop the pending done closure without firing it. The Haxe-side
            // Async state remains paused until the interpreter is released,
            // at which point GC collects the orphaned closure.
            delete _pendingFunctionDone[callId];
        },

        // Reserves the id of an interpreter before play/resume creates it, so the
        // C++ side can register its wrapper and host functions first: play runs
        // the story synchronously and may call a host function right away.
        reserveId: function() {
            return _nextId++;
        },

        play: function(scriptId, beatName, optionsJson, reservedId) {
            var script = _getObj(scriptId);
            if (!script) return 0;
            // Pre-allocate ID so callbacks use the correct interpId
            // (Loreline.play fires the first callback synchronously)
            var interpId = reservedId || _nextId++;

            // Build options if provided
            var playOptions = null;
            if (optionsJson) {
                try {
                    var parsed = JSON.parse(optionsJson);
                    playOptions = {};
                    if (parsed.strictAccess) playOptions.strictAccess = true;
                    if (parsed.prepareCaches) playOptions.prepareCaches = true;
                    if (parsed.dynamicFields) playOptions.dynamicFields = true;
                    if (parsed.translationsId) {
                        playOptions.translations = _getObj(parsed.translationsId);
                    }
                    if (parsed.functions && parsed.functions.length > 0) {
                        if (!playOptions.functions) playOptions.functions = {};
                        for (var fi = 0; fi < parsed.functions.length; fi++) {
                            var fname = parsed.functions[fi];
                            playOptions.functions[fname] = (function(n, iid) {
                                return function(interpreter, args) {
                                    var argsArr = [];
                                    if (args) {
                                        for (var ai = 0; ai < args.length; ai++) {
                                            argsArr.push(args[ai]);
                                        }
                                    }
                                    // _lorelineCallHost is installed by the C++ runtime
                                    // (module-scope eval); Module is not visible from
                                    // this global-context script.
                                    var callHost = window._lorelineCallHost;
                                    var resultJson = callHost
                                        ? callHost(_interpIdOf(interpreter, iid), n, _lorStringify(argsArr))
                                        : "null";
                                    return JSON.parse(resultJson);
                                };
                            })(fname, interpId);
                        }
                    }
                    if (parsed.asyncFunctions && parsed.asyncFunctions.length > 0) {
                        if (!playOptions.functions) playOptions.functions = {};
                        for (var fi = 0; fi < parsed.asyncFunctions.length; fi++) {
                            var fname = parsed.asyncFunctions[fi];
                            playOptions.functions[fname] = (function(n, iid) {
                                return function(interpreter, args) {
                                    return new loreline.Async(function(done) {
                                        var callId = _nextFileRequestId++;
                                        // Tag the done closure with the interpId so releaseInterpreter
                                        // can sweep any entries left dangling when the wrapper dies.
                                        _pendingFunctionDone[callId] = { done: done, interpId: _interpIdOf(interpreter, iid) };
                                        var argsArr = [];
                                        if (args) {
                                            for (var ai = 0; ai < args.length; ai++) {
                                                argsArr.push(args[ai]);
                                            }
                                        }
                                        _eventQueue.push({
                                            type: "async_function_call",
                                            interpId: _interpIdOf(interpreter, iid),
                                            callId: callId,
                                            name: n,
                                            args: argsArr
                                        });
                                    });
                                };
                            })(fname, interpId);
                        }
                    }
                } catch(e) {}
            }

            var handlers = _makeHandlers(interpId);
            var interp = Loreline.play(
                script,
                handlers.dialogue,
                handlers.choice,
                handlers.finish,
                beatName || null,
                playOptions
            );

            if (!interp) {
                // Clean up pre-allocated ID
                delete _store[interpId];
                return 0;
            }
            interp.__lorelineId = interpId;
            _store[interpId] = interp;
            return interpId;
        },

        resume: function(scriptId, saveData, beatName, optionsJson, reservedId) {
            var script = _getObj(scriptId);
            if (!script) return 0;
            // saveData arrives as a JSON string from the C++ side. Loreline.resume
            // expects a parsed SaveData object (same shape as interp.restore takes).
            var parsedSaveData;
            try {
                parsedSaveData = JSON.parse(saveData);
            } catch (e) {
                console.error("Loreline resume: malformed save data JSON:", e);
                return 0;
            }
            // Pre-allocate ID so callbacks use the correct interpId
            var interpId = reservedId || _nextId++;

            // Build options if provided
            var resumeOptions = null;
            if (optionsJson) {
                try {
                    var parsed = JSON.parse(optionsJson);
                    resumeOptions = {};
                    if (parsed.strictAccess) resumeOptions.strictAccess = true;
                    if (parsed.prepareCaches) resumeOptions.prepareCaches = true;
                    if (parsed.dynamicFields) resumeOptions.dynamicFields = true;
                    if (parsed.translationsId) {
                        resumeOptions.translations = _getObj(parsed.translationsId);
                    }
                    if (parsed.functions && parsed.functions.length > 0) {
                        if (!resumeOptions.functions) resumeOptions.functions = {};
                        for (var fi = 0; fi < parsed.functions.length; fi++) {
                            var fname = parsed.functions[fi];
                            resumeOptions.functions[fname] = (function(n, iid) {
                                return function(interpreter, args) {
                                    var argsArr = [];
                                    if (args) {
                                        for (var ai = 0; ai < args.length; ai++) {
                                            argsArr.push(args[ai]);
                                        }
                                    }
                                    // See note in play: _lorelineCallHost comes from
                                    // the C++ runtime's module-scope install.
                                    var callHost = window._lorelineCallHost;
                                    var resultJson = callHost
                                        ? callHost(_interpIdOf(interpreter, iid), n, _lorStringify(argsArr))
                                        : "null";
                                    return JSON.parse(resultJson);
                                };
                            })(fname, interpId);
                        }
                    }
                    if (parsed.asyncFunctions && parsed.asyncFunctions.length > 0) {
                        if (!resumeOptions.functions) resumeOptions.functions = {};
                        for (var fi = 0; fi < parsed.asyncFunctions.length; fi++) {
                            var fname = parsed.asyncFunctions[fi];
                            resumeOptions.functions[fname] = (function(n, iid) {
                                return function(interpreter, args) {
                                    return new loreline.Async(function(done) {
                                        var callId = _nextFileRequestId++;
                                        // Tag with interpId; see note in play:.
                                        _pendingFunctionDone[callId] = { done: done, interpId: _interpIdOf(interpreter, iid) };
                                        var argsArr = [];
                                        if (args) {
                                            for (var ai = 0; ai < args.length; ai++) {
                                                argsArr.push(args[ai]);
                                            }
                                        }
                                        _eventQueue.push({
                                            type: "async_function_call",
                                            interpId: _interpIdOf(interpreter, iid),
                                            callId: callId,
                                            name: n,
                                            args: argsArr
                                        });
                                    });
                                };
                            })(fname, interpId);
                        }
                    }
                } catch(e) {}
            }

            var handlers = _makeHandlers(interpId);
            var interp = Loreline.resume(
                script,
                handlers.dialogue,
                handlers.choice,
                handlers.finish,
                parsedSaveData,
                beatName || null,
                resumeOptions
            );

            if (!interp) {
                delete _store[interpId];
                return 0;
            }
            interp.__lorelineId = interpId;
            _store[interpId] = interp;
            return interpId;
        },

        printScript: function(scriptId) {
            var script = _getObj(scriptId);
            if (!script) return "";
            return Loreline.print(script);
        },

        getMetadataField: function(scriptId, field) {
            var script = _getObj(scriptId);
            if (!script) return 'null';
            return _lorStringify(script.getMetadataField(field));
        },

        scriptToJson: function(scriptId, pretty) {
            var script = _getObj(scriptId);
            if (!script) return "";
            var json = script.toJson();
            return pretty ? JSON.stringify(json, null, 2) : JSON.stringify(json);
        },

        scriptFromJson: function(jsonStr) {
            try {
                var json = JSON.parse(jsonStr);
                var script = Script.fromJson(json);
                if (!script) return 0;
                return _storeObj(script);
            } catch (e) {
                console.error("Loreline fromJson error:", e);
                return 0;
            }
        },

        // --- Interpreter ---
        releaseInterpreter: function(interpId) {
            delete _pendingAdvance[interpId];
            delete _pendingSelect[interpId];
            // Sweep any still-pending async-done closures tied to this interpId.
            // Without this, Haxe `done` closures would remain rooted in
            // _pendingFunctionDone and keep the Haxe interpreter from being GC'd.
            for (var callId in _pendingFunctionDone) {
                if (_pendingFunctionDone[callId].interpId === interpId) {
                    delete _pendingFunctionDone[callId];
                }
            }
            _releaseObj(interpId);
        },

        // Spawns (or, with resume, rebuilds from the last restore) a child of the
        // interpreter parentId. Returns the child id, or 0 on error.
        spawn: function(parentId, key, resume) {
            var parent = _getObj(parentId);
            if (!parent) return 0;
            var interpId = _nextId++;
            var handlers = _makeHandlers(interpId);
            var child;
            try {
                child = resume
                    ? parent.resumeSpawn(key, handlers.dialogue, handlers.choice, handlers.finish)
                    : parent.spawn(key, handlers.dialogue, handlers.choice, handlers.finish);
            } catch (e) {
                console.error("Loreline " + (resume ? "resumeSpawn" : "spawn") + " error:", e);
                return 0;
            }
            if (!child) return 0;
            child.__lorelineId = interpId;
            _store[interpId] = child;
            if (resume) {
                try {
                    child.resume();
                } catch (e) {
                    console.error("Loreline resumeSpawn error:", e);
                }
            }
            return interpId;
        },

        resumableSpawnKeys: function(interpId) {
            var interp = _getObj(interpId);
            if (!interp) return "[]";
            return JSON.stringify(interp.resumableSpawnKeys());
        },

        interpreterKey: function(interpId) {
            var interp = _getObj(interpId);
            return (interp && interp.key) || "";
        },

        isRoot: function(interpId) {
            var interp = _getObj(interpId);
            return !!(interp && interp.isRoot());
        },

        disposeInterpreter: function(interpId) {
            var interp = _getObj(interpId);
            if (!interp) return;
            try {
                interp.dispose();
            } catch (e) {
                console.error("Loreline dispose error:", e);
            }
            _pendingAdvance[interpId] = null;
            _pendingSelect[interpId] = null;
        },

        advance: function(interpId) {
            var fn = _pendingAdvance[interpId];
            if (fn) {
                _pendingAdvance[interpId] = null;
                fn();
            }
        },

        select: function(interpId, index) {
            var fn = _pendingSelect[interpId];
            if (fn) {
                _pendingSelect[interpId] = null;
                fn(index);
            }
        },

        start: function(interpId, beatName) {
            var interp = _getObj(interpId);
            if (interp) {
                interp.start(beatName || null);
            }
        },

        save: function(interpId) {
            var interp = _getObj(interpId);
            if (!interp) return "";
            return JSON.stringify(interp.save());
        },

        restore: function(interpId, jsonStr) {
            var interp = _getObj(interpId);
            if (interp) {
                interp.restore(JSON.parse(jsonStr));
            }
        },

        // Field values cross the eval boundary as JSON strings so that
        // containers (arrays, objects) survive; the C++ side parses them.
        getCharacterField: function(interpId, character, field) {
            var interp = _getObj(interpId);
            if (!interp) return 'null';
            var value = interp.getCharacterField(character, field);
            return _lorStringify(value);
        },

        setCharacterField: function(interpId, character, field, value) {
            var interp = _getObj(interpId);
            if (interp) {
                interp.setCharacterField(character, field, value);
            }
        },

        getStateField: function(interpId, field) {
            var interp = _getObj(interpId);
            if (!interp) return 'null';
            var value = interp.getStateField(field);
            return _lorStringify(value);
        },

        setStateField: function(interpId, field, value) {
            var interp = _getObj(interpId);
            if (interp) {
                interp.setStateField(field, value);
            }
        },

        getTopLevelStateField: function(interpId, field) {
            var interp = _getObj(interpId);
            if (!interp) return 'null';
            var value = interp.getTopLevelStateField(field);
            return _lorStringify(value);
        },

        seedRandom: function(interpId, seed) {
            var interp = _getObj(interpId);
            if (interp) {
                interp.seedRandom(seed);
            }
        },

        prepareCaches: function(interpId) {
            var interp = _getObj(interpId);
            if (interp) {
                interp.prepareCaches();
            }
        },

        setTopLevelStateField: function(interpId, field, value) {
            var interp = _getObj(interpId);
            if (interp) {
                interp.setTopLevelStateField(field, value);
            }
        },

        currentNode: function(interpId) {
            var interp = _getObj(interpId);
            if (!interp) return null;
            var scope = interp.get_currentScope ? interp.get_currentScope() : null;
            if (!scope || !scope.node) return null;
            var node = scope.node;
            var pos = node.pos;
            return JSON.stringify({
                type: node.type ? node.type() : "",
                line: pos ? pos.line : 0,
                column: pos ? pos.column : 0,
                offset: pos ? pos.offset : 0,
                length: pos ? pos.length : 0
            });
        }
    };
})();
)LORELINE_BRIDGE";

#endif // LORELINE_USE_JS
