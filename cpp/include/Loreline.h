/*
 * Loreline: Native C++ API
 *
 * Public header for the Loreline interactive fiction runtime.
 * Link against libLoreline.dylib / libLoreline.so / Loreline.dll.
 *
 * All Loreline_String, Loreline_Array and Loreline_Object values are
 * ref-counted and auto-managed. Containers are deep-copy snapshots that
 * hold no runtime pointers: they are safe to keep and to pass across
 * threads by value, and mutating them never affects interpreter state
 * (pass them back through a setter to apply changes).
 * Beat values and beat references cross the boundary as their beat name
 * string, usable with the dynamic beat APIs; the captured scope chain
 * does not survive the trip.
 * Only Script and Interpreter handles require explicit release.
 */

#ifndef LORELINE_H
#define LORELINE_H

#include <stddef.h>

/* -- Visibility ----------------------------------------------------------- */

#if defined(_WIN32) || defined(__CYGWIN__)
  #ifdef BUILDING_LORELINE
    #ifdef __GNUC__
      #define LORELINE_PUBLIC __attribute__((dllexport))
    #else
      #define LORELINE_PUBLIC __declspec(dllexport)
    #endif
  #else
    #ifdef __GNUC__
      #define LORELINE_PUBLIC __attribute__((dllimport))
    #else
      #define LORELINE_PUBLIC __declspec(dllimport)
    #endif
  #endif
  #define LORELINE_HIDDEN
#else
  #if __GNUC__ >= 4
    #define LORELINE_PUBLIC __attribute__((visibility("default")))
    #define LORELINE_HIDDEN __attribute__((visibility("hidden")))
  #else
    #define LORELINE_PUBLIC
    #define LORELINE_HIDDEN
  #endif
#endif

/* -- Loreline_String (ref-counted) ---------------------------------------- */

struct Loreline_StringData;

class LORELINE_PUBLIC Loreline_String {
    Loreline_StringData* ptr;
public:
    Loreline_String();
    Loreline_String(const char* s);
    Loreline_String(const char* s, size_t len);
    Loreline_String(const Loreline_String& o);
    Loreline_String(Loreline_String&& o);
    ~Loreline_String();
    Loreline_String& operator=(const Loreline_String& o);
    Loreline_String& operator=(Loreline_String&& o);

    const char* c_str() const;
    size_t length() const;
    bool isNull() const;
    operator bool() const;
};

/* -- Opaque handle types -------------------------------------------------- */

typedef struct Loreline_Script Loreline_Script;
typedef struct Loreline_Interpreter Loreline_Interpreter;
typedef struct Loreline_Translations Loreline_Translations;
typedef struct Loreline_InterpreterOptions Loreline_InterpreterOptions;
typedef struct Loreline_AsyncResolve Loreline_AsyncResolve;

/* Opaque file-load request token. Passed to the host's Loreline_FileHandler;
 * the host calls Loreline_provideFile(request, content), sync or async, to
 * deliver the file content (or NULL for "not found"). The token is consumed
 * by Loreline_provideFile, which must be called exactly once per request. */
typedef struct Loreline_FileRequest Loreline_FileRequest;

/* -- Continuations -------------------------------------------------------- */

/* Hands control back to an interpreter waiting on a dialogue or choice. May be
 * called at any point while the interpreter is alive, from a UI event or after
 * an arbitrary delay. Calling with nothing pending is a no-op. */
LORELINE_PUBLIC void Loreline_advance(Loreline_Interpreter* interp);
LORELINE_PUBLIC void Loreline_select(Loreline_Interpreter* interp, int index);

/* The `advance` and `select` continuations handed to the dialogue and choice
 * handlers. Each one is bound to the interpreter that produced it, so a host
 * may store it and answer whenever it wants, and several interpreters can run
 * side by side without their continuations getting mixed up. Copyable and
 * cheap: it is just the handle.
 *
 *   void onDialogue(..., Loreline_Advance advance, void* userData) {
 *       advance();               // now
 *       // or keep `advance` around and call it from a button handler
 *   }
 *
 * Holding one does NOT keep its interpreter alive: it carries the handle, not
 * ownership. Do not call it after Loreline_releaseInterpreter. Bindings that
 * wrap it in a reference-counted callable (the Godot addon, for one) do give it
 * ownership, so there holding the callable is enough to keep the run alive, and
 * dropping it without calling lets the run be collected. */
struct Loreline_Advance {
    Loreline_Interpreter* interpreter;
    void operator()() const { Loreline_advance(interpreter); }
};

struct Loreline_Select {
    Loreline_Interpreter* interpreter;
    void operator()(int index) const { Loreline_select(interpreter, index); }
};

/* -- Value type (tagged union for state and character fields) ------------- */

enum Loreline_ValueType {
    Loreline_Null = 0,
    Loreline_Int,
    Loreline_Float,
    Loreline_Bool,
    Loreline_StringValue,
    Loreline_ArrayValue,
    Loreline_ObjectValue
};

struct LORELINE_PUBLIC Loreline_Value;

/* Ref-counted array of values, auto-managed like Loreline_String.
 *
 * Containers crossing the API are DEEP-COPY SNAPSHOTS: a value returned
 * by a getter is fully owned by the host and safe to keep or pass across
 * threads; mutating it never affects interpreter state. To apply changes,
 * pass the container back through a setter (which copies it in). */
struct Loreline_ArrayData;

class LORELINE_PUBLIC Loreline_Array {
    Loreline_ArrayData* ptr;
    friend struct Loreline_Value;
public:
    Loreline_Array();
    Loreline_Array(const Loreline_Array& o);
    Loreline_Array(Loreline_Array&& o);
    ~Loreline_Array();
    Loreline_Array& operator=(const Loreline_Array& o);
    Loreline_Array& operator=(Loreline_Array&& o);

    /* Creates a new, empty array (host-side, to build setter values) */
    static Loreline_Array create();

    int length() const;
    Loreline_Value get(int index) const;
    void set(int index, Loreline_Value value);
    void push(Loreline_Value value);
    bool isNull() const;
    operator bool() const;
};

/* Ref-counted string-keyed object, auto-managed like Loreline_String.
 * Entries keep insertion order; key lookup is a linear scan, intended
 * for the typical field counts of story state. Same deep-copy snapshot
 * semantics as Loreline_Array. */
struct Loreline_ObjectData;

class LORELINE_PUBLIC Loreline_Object {
    Loreline_ObjectData* ptr;
    friend struct Loreline_Value;
public:
    Loreline_Object();
    Loreline_Object(const Loreline_Object& o);
    Loreline_Object(Loreline_Object&& o);
    ~Loreline_Object();
    Loreline_Object& operator=(const Loreline_Object& o);
    Loreline_Object& operator=(Loreline_Object&& o);

    /* Creates a new, empty object (host-side, to build setter values) */
    static Loreline_Object create();

    int count() const;
    Loreline_String keyAt(int index) const;
    Loreline_Value get(const char* key) const;
    void set(const char* key, Loreline_Value value);
    bool exists(const char* key) const;
    void remove(const char* key);
    bool isNull() const;
    operator bool() const;
};

struct LORELINE_PUBLIC Loreline_Value {
    Loreline_ValueType type;
    union {
        int intValue;
        double floatValue;
        bool boolValue;
    };
    Loreline_String stringValue;
    Loreline_Array arrayValue;
    Loreline_Object objectValue;

    static Loreline_Value null_val();
    static Loreline_Value from_int(int v);
    static Loreline_Value from_float(double v);
    static Loreline_Value from_bool(bool v);
    static Loreline_Value from_string(Loreline_String v);
    static Loreline_Value from_array(Loreline_Array v);
    static Loreline_Value from_object(Loreline_Object v);
};

/* -- Node info ------------------------------------------------------------ */

struct Loreline_Node {
    Loreline_String type;
    /* 1-based */
    int line;
    /* 1-based. `column`, `offset` and `length` count UTF-16 units of the source,
     * the units of the runtime's strings: a character above U+FFFF counts for
     * two, and the other characters for one. Not bytes of the UTF-8 source:
     * see Loreline_TextTag.offset, which counts characters instead. */
    int column;
    int offset;
    int length;
};

/* -- Data structs --------------------------------------------------------- */

struct Loreline_TextTag {
    Loreline_String value;
    /* Where the tag appears in the text, in characters (Unicode code points)
     * from its start, the same on every target. Characters, not bytes: the
     * text is UTF-8, where a character takes one to four bytes. To find the
     * byte where the tag goes, skip `offset` characters, each starting with a
     * byte that isn't a continuation byte (10xxxxxx). */
    int offset;
    bool closing;
};

struct Loreline_ChoiceOption {
    Loreline_String text;
    const Loreline_TextTag* tags;
    int tagCount;
    bool enabled;
};

/* -- Callback typedefs ---------------------------------------------------- */

typedef void (*Loreline_DialogueHandler)(
    Loreline_Interpreter* interpreter,
    Loreline_String character,
    Loreline_String text,
    const Loreline_TextTag* tags,
    int tagCount,
    Loreline_Advance advance,
    void* userData
);

typedef void (*Loreline_ChoiceHandler)(
    Loreline_Interpreter* interpreter,
    const Loreline_ChoiceOption* options,
    int optionCount,
    Loreline_Select select,
    void* userData
);

typedef void (*Loreline_FinishHandler)(
    Loreline_Interpreter* interpreter,
    void* userData
);

/* File handler is async-capable: the host receives an opaque request token and
 * MUST call Loreline_provideFile(request, content) exactly once, either
 * synchronously inside the handler or later from any thread. Pass NULL content to signal
 * "file not found". */
typedef void (*Loreline_FileHandler)(
    Loreline_String path,
    Loreline_FileRequest* request,
    void* userData
);

/* Sync custom function: called on the host thread, must return immediately. */
typedef Loreline_Value (*Loreline_CustomFunction)(
    Loreline_Interpreter* interp,
    const Loreline_Value* args,
    int argCount,
    void* userData
);

/* Async custom function: called on the host thread, provides result later via resolve handle.
 * Only works in statement context (not expressions/interpolation). */
typedef void (*Loreline_AsyncCustomFunction)(
    Loreline_Interpreter* interp,
    const Loreline_Value* args,
    int argCount,
    Loreline_AsyncResolve* resolve,
    void* userData
);

/* Opaque host-provided retainer. The host decides what this points at; the
 * Loreline wrapper only passes it between retain and release calls. */
typedef struct Loreline_Retainer Loreline_Retainer;

/* Called whenever the wrapper needs to keep the interpreter's `userData`
 * alive: once when the host hands control back to Loreline (play/resume/
 * start/advance/select/resolveAsync), covering the run up to the next
 * callback delivery, and once per queued callback dispatch, covering the
 * handler invocation itself. Host implementations typically bump a refcount
 * on whatever object backs `userData` and return a handle encoding how to
 * release it. Return NULL if no retention is needed; release will then also
 * be called with NULL. With these hooks provided, an interpreter stays alive
 * exactly as long as the host keeps a reference to it or a callback is owed
 * to the host, and is released naturally once neither is true. */
typedef Loreline_Retainer *(*Loreline_UserDataRetain)(void *userData);

/* Called when the corresponding retain window closes (after a handler has
 * run, after an exception escapes it, or when a run completes or is aborted).
 * Host decrements whatever retain bumped. Safe with NULL. */
typedef void (*Loreline_UserDataRelease)(Loreline_Retainer *retainer);


/* -- Core functions ------------------------------------------------------- */

/* Lifecycle */
LORELINE_PUBLIC void Loreline_init(void);
LORELINE_PUBLIC void Loreline_dispose(void);
LORELINE_PUBLIC void Loreline_gc(void);

/* Update: call from the host's main loop.
 * Flushes pending callbacks and runs periodic GC. */
LORELINE_PUBLIC void Loreline_update(double delta);

/* Threading: creates a dedicated internal thread for Loreline.
 * When active, incoming calls route to the internal thread;
 * callbacks are dispatched on the caller's thread via Loreline_update(). */
LORELINE_PUBLIC void Loreline_createThread(void);

/* File handler: deliver content (or NULL for "not found") to a request token.
 * Must be called exactly once per token. Safe to call from any thread. */
LORELINE_PUBLIC void Loreline_provideFile(
    Loreline_FileRequest* request,
    Loreline_String content
);

/* Synchronous parsing: blocks until parsing + all imports complete.
 * Returns NULL on parse error. Works before or after Loreline_update() has been called.
 * The file handler must call Loreline_provideFile() before returning (or from another
 * thread): a handler that waits for the host loop to answer later would block forever. */
LORELINE_PUBLIC Loreline_Script* Loreline_parse(
    Loreline_String input,
    Loreline_String filePath,
    Loreline_FileHandler fileHandler,
    void* fileHandlerData
);

/* Async parsing: returns immediately. Completion fires (on the host's update
 * tick if Loreline_update is being called, otherwise inline) with the resulting
 * Loreline_Script* (or NULL on parse error). The host owns the script and must
 * call Loreline_releaseScript when done. */
typedef void (*Loreline_ParseCompletionCallback)(
    Loreline_Script* script,
    void* userData
);

LORELINE_PUBLIC void Loreline_parseAsync(
    Loreline_String input,
    Loreline_String filePath,
    Loreline_FileHandler fileHandler,
    void* fileHandlerData,
    Loreline_ParseCompletionCallback completionHandler,
    void* completionHandlerData
);

/* Translations: those of a parsed translation file, by #id. To play a story in a
 * language, use Loreline_loadLocale() instead: the interpreter looks translations up
 * by file, which this map doesn't hold. */
LORELINE_PUBLIC Loreline_Translations* Loreline_extractTranslations(Loreline_Script* script);

/* A field of the story's metadata block, like its title, author or IFID, read from the
 * parsed script: no interpreter needed. Values have the same types as state fields, and
 * the value is null when the block doesn't give the field. */
LORELINE_PUBLIC Loreline_Value Loreline_getMetadataField(Loreline_Script* script, Loreline_String field);
LORELINE_PUBLIC void Loreline_releaseTranslations(Loreline_Translations* translations);

/* Translations: load all .<locale>.lor files from the script's import tree.
 * For each file involved in the script (root + transitively imported), looks up
 * the corresponding translation file by inserting `.<locale>` before the extension
 * (e.g. `characters.lor` -> `characters.fr.lor`). Missing translation files are
 * silently skipped. Pass the result to `Loreline_optionsSetTranslations`.
 *
 * `filePath` may be NULL: it defaults to the path the `script` was parsed from.
 * Can also be a directory path to look up translation files in another folder.
 *
 * Synchronous: blocks until all translation files have been loaded. Same file handler
 * rule as Loreline_parse(). */
LORELINE_PUBLIC Loreline_Translations* Loreline_loadLocale(
    Loreline_String locale,
    Loreline_Script* script,
    Loreline_String filePath,
    Loreline_FileHandler fileHandler,
    void* fileHandlerData
);

/* Translations: async variant of Loreline_loadLocale. Returns immediately;
 * completion fires with the resulting handle (or NULL on error). */
typedef void (*Loreline_LoadLocaleCallback)(
    Loreline_Translations* translations,
    void* userData
);

LORELINE_PUBLIC void Loreline_loadLocaleAsync(
    Loreline_String locale,
    Loreline_Script* script,
    Loreline_String filePath,
    Loreline_FileHandler fileHandler,
    void* fileHandlerData,
    Loreline_LoadLocaleCallback completionHandler,
    void* completionHandlerData
);

/* Enables or disables runtime support for an alternative translation file format.
 *
 * By default, only `.<locale>.lor` files are tried by Loreline_loadLocale.
 * Call this to opt in to additional formats:
 *   - "po":    GNU gettext PO (.po)
 *   - "xliff": XLIFF 1.2 / 2.x (.xliff, .xlf)
 *   - "csv":   CSV / TSV (.csv, .tsv)
 *
 * Unknown names are accepted silently (forward-compat). */
LORELINE_PUBLIC void Loreline_translationFormat(
    Loreline_String name,
    bool enabled
);

/* Returns the error message left by the most recent Loreline_parse() or
 * Loreline_loadLocale() call, or an empty string if that call succeeded.
 *
 * Useful with the callback variants: the callback fires with a null
 * script/translations to signal failure, and this function tells you what
 * went wrong. Without a callback, errors typically surface as exceptions on
 * supported targets. This function still holds the same error, so it can be
 * read after the exception is handled.
 *
 * Not thread-safe: read immediately after the call returns. */
LORELINE_PUBLIC Loreline_String Loreline_lastError(void);

/* Interpreter options: configure custom functions, strict access, translations */
LORELINE_PUBLIC Loreline_InterpreterOptions* Loreline_createOptions(void);
LORELINE_PUBLIC void Loreline_releaseOptions(Loreline_InterpreterOptions* options);
LORELINE_PUBLIC void Loreline_optionsSetStrictAccess(
    Loreline_InterpreterOptions* options, bool strict);
/* With prepare true, Loreline_play() and Loreline_resume() prepare the caches of the
 * interpreter before the script starts, like Loreline_prepareCaches(). */
LORELINE_PUBLIC void Loreline_optionsSetPrepareCaches(
    Loreline_InterpreterOptions* options, bool prepare);
/* With dynamic true, the objects that hold fields may hold names the script doesn't
 * declare for them. When false (the default), the script alone tells where a name can
 * live, and the interpreter takes shortcuts from it to run faster. */
LORELINE_PUBLIC void Loreline_optionsSetDynamicFields(
    Loreline_InterpreterOptions* options, bool dynamic);
LORELINE_PUBLIC void Loreline_optionsSetTranslations(
    Loreline_InterpreterOptions* options, Loreline_Translations* translations);
LORELINE_PUBLIC void Loreline_optionsAddFunction(
    Loreline_InterpreterOptions* options,
    Loreline_String name,
    Loreline_CustomFunction fn,
    void* userData);
LORELINE_PUBLIC void Loreline_optionsAddAsyncFunction(
    Loreline_InterpreterOptions* options,
    Loreline_String name,
    Loreline_AsyncCustomFunction fn,
    void* userData);
/* Resolves an async custom function call. Can be called from any thread. */
LORELINE_PUBLIC void Loreline_resolveAsync(
    Loreline_AsyncResolve* resolve,
    Loreline_Value result);

/* Cancels an async custom function call without resuming the interpreter.
 * Releases the resolve handle and its internal GC root on the done closure,
 * but does not invoke the closure. Use when the host drops the resolve
 * handle without resolving (e.g. the GDScript Callable was released before
 * resolve.call() fired). The Haxe-side Async state is cleaned up naturally
 * when the interpreter itself is released. */
LORELINE_PUBLIC void Loreline_cancelAsync(
    Loreline_AsyncResolve* resolve);

/* Playback. The parameters after the handlers are optional, except the save
 * data of Loreline_resume(). */
LORELINE_PUBLIC Loreline_Interpreter* Loreline_play(
    Loreline_Script* script,
    Loreline_DialogueHandler onDialogue,
    Loreline_ChoiceHandler onChoice,
    Loreline_FinishHandler onFinish,
    Loreline_String beatName = Loreline_String(),
    Loreline_InterpreterOptions* options = NULL,
    void* userData = NULL,
    Loreline_UserDataRetain retain = NULL,
    Loreline_UserDataRelease release = NULL
);

LORELINE_PUBLIC Loreline_Interpreter* Loreline_resume(
    Loreline_Script* script,
    Loreline_DialogueHandler onDialogue,
    Loreline_ChoiceHandler onChoice,
    Loreline_FinishHandler onFinish,
    Loreline_String saveData,
    Loreline_String beatName = Loreline_String(),
    Loreline_InterpreterOptions* options = NULL,
    void* userData = NULL,
    Loreline_UserDataRetain retain = NULL,
    Loreline_UserDataRelease release = NULL
);

/* Interpreter methods */
LORELINE_PUBLIC void Loreline_start(Loreline_Interpreter* interp, Loreline_String beatName);
LORELINE_PUBLIC Loreline_String Loreline_save(Loreline_Interpreter* interp);
LORELINE_PUBLIC void Loreline_restore(Loreline_Interpreter* interp, Loreline_String saveData);

/* Child interpreters.
 *
 * Loreline_spawn creates a child interpreter that shares everything with `parent`
 * (script, state, characters, custom functions) except the playhead. The child is not
 * started: call Loreline_start() on it. Any live child using the same key is disposed
 * first, and a restored flow still pending for that key is discarded. NULL handlers
 * reuse the ones of the parent. userData, retain and release belong to the child only.
 * The returned handle must be released with Loreline_releaseInterpreter() like any other.
 * Returns NULL on error (no key, or parent not ready).
 *
 * Loreline_save() on any interpreter of the family saves the shared state and every
 * playhead. After Loreline_restore() on the root interpreter (or Loreline_resume()),
 * Loreline_resumableSpawnKeyCount()/Loreline_resumableSpawnKey() list the saved children,
 * and Loreline_resumeSpawn() rebuilds one of them and resumes it right away (like
 * Loreline_resume()). Returns NULL if no saved child is pending for that key.
 *
 * Loreline_disposeInterpreter() stops a child for good: its playhead is cleared, it is not part of
 * saves anymore, and its pending advance/select become no-ops. It does not free the
 * handle (still call Loreline_releaseInterpreter()). It has no effect on a root. */
LORELINE_PUBLIC Loreline_Interpreter* Loreline_spawn(
    Loreline_Interpreter* parent,
    Loreline_String key,
    Loreline_DialogueHandler onDialogue = NULL,
    Loreline_ChoiceHandler onChoice = NULL,
    Loreline_FinishHandler onFinish = NULL,
    void* userData = NULL,
    Loreline_UserDataRetain retain = NULL,
    Loreline_UserDataRelease release = NULL
);
LORELINE_PUBLIC Loreline_Interpreter* Loreline_resumeSpawn(
    Loreline_Interpreter* parent,
    Loreline_String key,
    Loreline_DialogueHandler onDialogue = NULL,
    Loreline_ChoiceHandler onChoice = NULL,
    Loreline_FinishHandler onFinish = NULL,
    void* userData = NULL,
    Loreline_UserDataRetain retain = NULL,
    Loreline_UserDataRelease release = NULL
);
/* userData given to Loreline_play/resume/spawn/resumeSpawn for this interpreter. A custom
 * function called from a child receives the child handle (with the userData registered
 * with the function), so this lets the host find its own object for that interpreter. */
LORELINE_PUBLIC void* Loreline_interpreterUserData(Loreline_Interpreter* interp);
LORELINE_PUBLIC int Loreline_resumableSpawnKeyCount(Loreline_Interpreter* interp);
LORELINE_PUBLIC Loreline_String Loreline_resumableSpawnKey(Loreline_Interpreter* interp, int index);
/* Key given to Loreline_spawn(), or a null string for a root interpreter */
LORELINE_PUBLIC Loreline_String Loreline_interpreterKey(Loreline_Interpreter* interp);
LORELINE_PUBLIC bool Loreline_isRoot(Loreline_Interpreter* interp);
LORELINE_PUBLIC void Loreline_disposeInterpreter(Loreline_Interpreter* interp);

/* Reseeds the random generator shared by this interpreter, its root and every child.
 * With hasSeed false, the seed is taken from the clock. The generator is part of save
 * data, so a restored game draws the same random values as it would have without the
 * save: call this after Loreline_restore() or Loreline_resume() to break that on purpose. */
LORELINE_PUBLIC void Loreline_seedRandom(Loreline_Interpreter* interp, bool hasSeed, double seed);

/* Builds now what the interpreter would otherwise build the first time it needs it, so
 * that the cost is paid at a chosen moment, like a loading screen, rather than during
 * play: for now, what each `when` block needs to pick a rule, which takes a moment on
 * blocks of thousands of rules. Optional, it never changes what the script plays, and a
 * second call only builds what is missing. Interpreters spawned from this one share
 * these caches. See also Loreline_optionsSetPrepareCaches(). */
LORELINE_PUBLIC void Loreline_prepareCaches(Loreline_Interpreter* interp);

/* Character access */
LORELINE_PUBLIC Loreline_Value Loreline_getCharacterField(
    Loreline_Interpreter* interp, Loreline_String character, Loreline_String field);
LORELINE_PUBLIC void Loreline_setCharacterField(
    Loreline_Interpreter* interp, Loreline_String character, Loreline_String field, Loreline_Value value);

/* State field access (scope-aware) */
LORELINE_PUBLIC Loreline_Value Loreline_getStateField(
    Loreline_Interpreter* interp, Loreline_String field);
LORELINE_PUBLIC void Loreline_setStateField(
    Loreline_Interpreter* interp, Loreline_String field, Loreline_Value value);

/* Top-level state field access */
LORELINE_PUBLIC Loreline_Value Loreline_getTopLevelStateField(
    Loreline_Interpreter* interp, Loreline_String field);
LORELINE_PUBLIC void Loreline_setTopLevelStateField(
    Loreline_Interpreter* interp, Loreline_String field, Loreline_Value value);

/* Current node: returns info about the node being executed.
 * Returns a Loreline_Node with type set to null if no node is current. */
LORELINE_PUBLIC Loreline_Node Loreline_currentNode(Loreline_Interpreter* interp);

/* Utility */
LORELINE_PUBLIC Loreline_String Loreline_printScript(Loreline_Script* script);
LORELINE_PUBLIC Loreline_String Loreline_scriptToJson(Loreline_Script* script, bool pretty);
LORELINE_PUBLIC Loreline_Script* Loreline_scriptFromJson(Loreline_String json);

/* Resource release: only needed for Script and Interpreter handles.
 * Strings and Values are auto-managed via ref counting. */
LORELINE_PUBLIC void Loreline_releaseScript(Loreline_Script* script);
LORELINE_PUBLIC void Loreline_releaseInterpreter(Loreline_Interpreter* interp);

#endif /* LORELINE_H */
