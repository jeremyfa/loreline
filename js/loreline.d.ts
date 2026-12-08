
/**
 * Handler function for loading file imports
 * @param path The path of the file to load
 * @param callback Function to call with the loaded file content
 */
export type ImportsFileHandler = (path: string, callback: (data: string) => void) => void;

/**
 * Handler function for import errors
 * @param error The error that occurred during import
 */
export type ImportsErrorHandler = (error: Error) => void;

/**
 * List of tokens produced by the lexer.
 */
export type Tokens = Array<any>;

/**
 * Opaque type for saved game data.
 */
export type SaveData = any;

/**
 * Opaque type for a translations map.
 * Obtained from `Loreline.loadLocale()` and passed to `InterpreterOptions.translations`.
 */
export type Translations = any;

/**
 * Represents an error in the Loreline system.
 */
export interface Error {
    /**
     * The error message describing what went wrong.
     */
    message: string;

    /**
     * The position in the source code where the error occurred.
     */
    pos: Position;

    /**
     * The call stack of this error
     */
    stack: Array<any>;

    /**
     * The English template the message was made from, when tools can show it
     * in another language. The message itself is always in English.
     */
    template?: string | null;

    /**
     * The parameters of the template, by name.
     */
    params?: any;

    /**
     * Converts the error to a human-readable string.
     * @return Formatted error message with position
     */
    toString(): string;
}

/**
 * The texts the Loreline tools show, in English or in other languages. Errors
 * keep their English message for games; a tool can show them in French by
 * loading `loreline-fr.js` and asking `errorText` for French.
 *
 * ```ts
 * import { I18n } from './loreline.js';
 * import fr from './loreline-fr.js';
 * I18n.registerObject('fr', fr);
 * const text = I18n.errorText(error, 'fr');
 * ```
 */
export class I18n {
    /** The language of the texts: `en` or `fr`. */
    static locale: string;

    /** Adds the translations of a table, `{ english: translated }`, for a language. */
    static registerObject(locale: string, table: { [english: string]: string }): void;

    /** The message of an error in a language, from its template, or its English message. */
    static errorText(error: Error, locale?: string): string;

    /** A template in a language, its `{name}` parameters filled. */
    static format(template: string, params?: any, locale?: string): string;

    /** The language for a language tag: `fr-CA` gives `fr`, anything not French gives `en`. */
    static fromTag(tag: string | null): string;
}

/**
 * Represents a position within source code, tracking line number, column, and offset information.
 * Used throughout the compiler to pinpoint locations of tokens, nodes, and error messages.
 */
export interface Position {
    /**
     * The line number in the source code, starting from 1.
     */
    line: number;

    /**
     * The column in the source code, starting from 1, in UTF-16 units, those
     * of a JavaScript string: a character above U+FFFF counts for two.
     */
    column: number;

    /**
     * The offset from the start of the source code, in UTF-16 units: an index
     * into the source as a JavaScript string.
     */
    offset: number;

    /**
     * The length of the source text span this position represents.
     * A value of 0 indicates a point position rather than a span.
     */
    length: number;

    /**
     * Converts the position to a human-readable string.
     * @return Formatted position string
     */
    toString(): string;
}

/**
 * Represents a choice option presented to the player.
 */
export interface ChoiceOption {
    /**
     * The text of the choice option.
     */
    text: string;

    /**
     * Any tags associated with the choice text.
     */
    tags: Array<TextTag>;

    /**
     * Whether this choice option is currently enabled.
     */
    enabled: boolean;
}

/**
 * Represents a tag in text content, which can be used for styling or other purposes.
 */
export interface TextTag {
    /**
     * Whether this is a closing tag.
     */
    closing: boolean;

    /**
     * The value or name of the tag.
     */
    value: string;

    /**
     * Where the tag appears in the text, in characters (Unicode code points)
     * from its start, the same on every target. A JavaScript string counts
     * UTF-16 units instead, where a character above U+FFFF, such as most emoji,
     * takes two: split the text with `[...text]` to index it in characters, for
     * example `[...text].slice(0, tag.offset).join('')` for the text before the tag.
     */
    offset: number;
}

/**
 * Handler type for text output with callback.
 * This is called when the script needs to display text to the user.
 *
 * @param interpreter The interpreter instance
 * @param character The character speaking (null for narrator text)
 * @param text The text content to display
 * @param tags Any tags in the text
 * @param callback Function to call when the text has been displayed
 */
export type DialogueHandler = (interpreter: Interpreter, character: string | null, text: string, tags: Array<TextTag>, callback: () => void) => void;

/**
 * Handler type for choice presentation with callback.
 * This is called when the script needs to present choices to the user.
 *
 * @param interpreter The interpreter instance
 * @param options The available choice options
 * @param callback Function to call with the index of the selected option
 */
export type ChoiceHandler = (interpreter: Interpreter, options: Array<ChoiceOption>, callback: (index: number) => void) => void;

/**
 * Handler type to be called when the execution finishes.
 *
 * @param interpreter The interpreter instance
 */
export type FinishHandler = (interpreter: Interpreter) => void;

/**
 * Options used to configure the Loreline interpreter behavior
 */
export interface InterpreterOptions {
    /**
     * Optional map of additional functions to make available to the script
     */
    functions?: FunctionsMap;

    /**
     * Tells whether access is strict or not. If set to true,
     * trying to read or write an undefined variable will throw an error.
     */
    strictAccess?: boolean;

    /**
     * A custom instantiator for the objects that hold fields.
     */
    customCreateFields?: (interpreter: Interpreter, type: string, node: Node) => any;

    /**
     * Optional translations map for localization, as `Loreline.loadLocale()` returns it.
     */
    translations?: Translations;

    /**
     * If set to true, the interpreter prepares its caches when it is created,
     * before the script starts, like `Interpreter.prepareCaches()`.
     */
    prepareCaches?: boolean;

    /**
     * Tells whether the objects that hold fields may hold names the script
     * doesn't declare for them, like a state of a beat that answers for a
     * name declared in the root state only. Set it to true when the host
     * provides such objects.
     *
     * When false (the default), the script alone tells where a name can live,
     * and the interpreter takes shortcuts from it to run faster. When true,
     * every scope is asked for every name, which is slower on large when
     * blocks and gives the same result otherwise.
     */
    dynamicFields?: boolean;
}

/**
 * Map of function names to their implementations
 */
export type FunctionsMap = Record<string, Function>;

/**
 * The main public API for the Loreline runtime.
 * Provides easy access to the core functionality for parsing and running Loreline scripts.
 */
export class Loreline {
    /**
     * Parses the given text input and creates an executable `Script` instance from it.
     *
     * This is the first step in working with a Loreline script. The returned
     * `Script` object can then be passed to methods `play()` or `resume()`.
     *
     * @param input The Loreline script content as a string (`.lor` format)
     * @param filePath Optional file path of the input being parsed. If provided, requires `handleFile` as well.
     * @param handleFile Optional file handler used to read imports. If it is asynchronous, `parse()` returns null and you should use the `callback` argument instead.
     * @param callback If provided, will be called with the resulting script as argument. Mostly useful when reading file imports asynchronously
     * @returns The parsed script as an AST `Script` instance (if loaded synchronously)
     * @throws If the script contains syntax errors or other parsing issues
     */
    static parse(input: string, filePath?: string, handleFile?: ImportsFileHandler, callback?: (script: Script) => void): Script | null;

    /**
     * Starts playing a Loreline script from the beginning or a specific beat.
     *
     * This function takes care of initializing the interpreter and starting execution
     * immediately. You'll need to provide handlers for dialogues, choices, and
     * script completion.
     *
     * @param script The parsed script (result from `parse()`)
     * @param handleDialogue Function called when dialogue text should be displayed
     * @param handleChoice Function called when the player needs to make a choice
     * @param handleFinish Function called when script execution completes
     * @param beatName Optional name of a specific beat to start from (defaults to first beat)
     * @param options Additional options
     * @returns The interpreter instance that is running the script
     */
    static play(
        script: Script,
        handleDialogue: DialogueHandler,
        handleChoice: ChoiceHandler,
        handleFinish: FinishHandler,
        beatName?: string,
        options?: InterpreterOptions
    ): Interpreter;

    /**
     * Resumes a Loreline script from a saved state.
     *
     * This allows you to continue a story from the exact point where it was saved,
     * restoring all state variables, choices, and player progress.
     *
     * @param script The parsed script (result from `parse()`)
     * @param handleDialogue Function called when dialogue text should be displayed
     * @param handleChoice Function called when the player needs to make a choice
     * @param handleFinish Function called when script execution completes
     * @param saveData The saved game data (typically from `interpreter.save()`)
     * @param beatName Optional beat name to override where to resume from
     * @param options Optional interpreter options
     * @returns The interpreter instance that is running the script
     */
    static resume(
        script: Script,
        handleDialogue: DialogueHandler,
        handleChoice: ChoiceHandler,
        handleFinish: FinishHandler,
        saveData: SaveData,
        beatName?: string,
        options?: InterpreterOptions
    ): Interpreter;

    /**
     * Extracts the translations of a parsed translation file, by their `#id`.
     *
     * To play a story in a language, use `loadLocale()` instead: the interpreter
     * looks translations up by file, which this map doesn't hold.
     *
     * @param script The parsed translation script (result from `parse()` on a `.XX.lor` file)
     * @returns The translations of the file, by `#id`
     */
    static extractTranslations(script: Script): Translations;

    /**
     * Loads translations for a specific locale, walking the script's full import tree.
     *
     * For each file involved in the script (root + transitively imported), the
     * corresponding translation file is looked up by inserting `.<locale>` before
     * the extension (e.g. `characters.lor` -> `characters.fr.lor`). Missing translation
     * files are silently skipped. The returned map can be passed as
     * `InterpreterOptions.translations` to `play()` or `resume()`.
     *
     * @param locale The locale code (e.g. `"fr"`)
     * @param script The parsed source script (must have been parsed with a file path,
     *               or `filePath` must be provided)
     * @param filePath Optional override for where to look for translation files
     *                 (defaults to `script.filePath`). Can be a `.lor`/`.lor.txt` file
     *                 path or a directory.
     * @param handleFile File handler used to read translation files
     * @param callback Called with the merged translations map. Required if `handleFile` is asynchronous.
     * @returns The merged translations map (synchronously when `handleFile` is sync)
     */
    static loadLocale(
        locale: string,
        script: Script,
        filePath?: string | null,
        handleFile?: ImportsFileHandler,
        callback?: (translations: Translations) => void
    ): Translations | null;

    /**
     * Enables or disables runtime support for an alternative translation file format.
     *
     * By default only `.<locale>.lor` files are tried by `loadLocale`. Call
     * this to opt in to additional formats:
     * - `"po"`:    GNU gettext PO (`.po`)
     * - `"xliff"`: XLIFF 1.2 / 2.x (`.xliff`, `.xlf`)
     * - `"csv"`:   CSV / TSV (`.csv`, `.tsv`)
     *
     * Unknown names are accepted silently (forward-compat for future formats).
     *
     * @param name The format identifier (see above)
     * @param enabled True to enable the format, false to disable
     */
    static translationFormat(name: string, enabled: boolean): void;

    /**
     * Returns the error from the most recent failed `parse()` or `loadLocale()`
     * call, or `null` on success.
     *
     * In async mode (callback supplied) the callback fires with `null` on
     * failure and this method tells you what went wrong. In sync mode the
     * call throws, and this method returns the same error so it can be
     * inspected after the catch.
     *
     * Not thread-safe: read immediately after the call returns.
     */
    static lastError(): Error | null;

    /**
     * The names of the functions a script declares without a body, imports
     * included. The app running the story must provide them in the `functions`
     * option: calling one it doesn't provide is an error. A tool that plays
     * scripts on their own, such as a preview, can provide stand-ins for these.
     *
     * @param script The parsed script (result from `parse()`)
     */
    static externalFunctions(script: Script): string[];

    /**
     * Prints a parsed script back into Loreline source code.
     *
     * @param script The parsed script (result from `parse()`)
     * @param indent The indentation string to use (defaults to two spaces)
     * @param newline The newline string to use (defaults to "\n")
     * @returns The printed source code as a string
     */
    static print(script: Script, indent?: string, newline?: string): string;
}

export class Interpreter {
    /**
     * Creates a new Loreline script interpreter.
     *
     * @param script The parsed script to execute
     * @param handleDialogue Function to call when displaying dialogue text
     * @param handleChoice Function to call when presenting choices
     * @param handleFinish Function to call when execution finishes
     * @param options Additional options
     */
    constructor(
        script: Script,
        handleDialogue: DialogueHandler,
        handleChoice: ChoiceHandler,
        handleFinish: FinishHandler,
        options?: InterpreterOptions
    );

    /**
     * Starts script execution from the beginning or a specific beat.
     *
     * @param beatName Optional name of the beat to start from. If null, execution starts from
     *                 the first beat or a beat named "_" if it exists.
     * @throws RuntimeError If the specified beat doesn't exist or if no beats are found in the script
     */
    start(beatName?: string): void;

    /**
     * Saves the current state of the interpreter.
     * This includes all state variables, character states, and execution stack,
     * allowing execution to be resumed later from the exact same point.
     *
     * @return A SaveData object containing the serialized state
     */
    save(): SaveData;

    /**
     * Restores the interpreter state from a SaveData object.
     * This allows resuming execution from a previously saved state.
     * Live child interpreters are disposed, and saved children can then be
     * continued with `resumeSpawn()`.
     *
     * @param saveData The SaveData object containing the serialized state
     * @throws RuntimeError If the save data version is incompatible, or if called on a child interpreter
     */
    restore(saveData: SaveData): void;

    /**
     * Resumes execution after restoring state.
     * This should be called after restore() to continue execution.
     */
    resume(): void;

    /**
     * Key of this interpreter when it was spawned from another one, null for a root interpreter.
     */
    readonly key: string | null;

    /**
     * Whether this interpreter is a root interpreter (not spawned from another one).
     */
    isRoot(): boolean;

    /**
     * Spawns a new child interpreter that shares everything with this one (script, state,
     * characters, functions) except the playhead. The child is not started: call `start()`
     * on it. Any live child using the same key is disposed first, and a restored flow still
     * pending for that key is discarded (use `resumeSpawn()` to continue it instead).
     *
     * Calling `save()` on any interpreter of the family saves the shared state and every playhead.
     *
     * A function stored as a value in shared state stays bound to the interpreter that
     * read it: calling it from another interpreter reads the playhead of the first one.
     * Call functions by name instead of storing them in shared state.
     *
     * @param key Identifies the child, notably to resume it after a restore
     * @param handleDialogue Dialogue handler of the child (defaults to the one of this interpreter)
     * @param handleChoice Choice handler of the child (defaults to the one of this interpreter)
     * @param handleFinish Finish handler of the child (defaults to the one of this interpreter)
     * @returns The child interpreter
     */
    spawn(key: string, handleDialogue?: DialogueHandler | null, handleChoice?: ChoiceHandler | null, handleFinish?: FinishHandler | null): Interpreter;

    /**
     * Rebuilds a child interpreter from the flow saved under the given key, after `restore()`
     * was called on the root interpreter (or after `Loreline.resume()`). The child is not
     * resumed yet: call `resume()` on it.
     *
     * @param key The key the child had when it was saved (see `resumableSpawnKeys()`)
     * @param handleDialogue Dialogue handler of the child (defaults to the one of this interpreter)
     * @param handleChoice Choice handler of the child (defaults to the one of this interpreter)
     * @param handleFinish Finish handler of the child (defaults to the one of this interpreter)
     * @returns The restored child interpreter
     * @throws RuntimeError If no restored flow is pending for this key
     */
    resumeSpawn(key: string, handleDialogue?: DialogueHandler | null, handleChoice?: ChoiceHandler | null, handleFinish?: FinishHandler | null): Interpreter;

    /**
     * Keys of the child interpreters read by the last restore that were not
     * resumed with `resumeSpawn()` (nor replaced with `spawn()`) yet.
     */
    resumableSpawnKeys(): Array<string>;

    /**
     * Reseeds the random generator shared by this interpreter, its root and every child.
     * The generator is part of save data, so a restored game draws the same random values
     * as it would have without the save. Call this after a restore to break that on purpose.
     *
     * @param seed The seed of the new sequence. Without one, a seed is taken from the clock.
     */
    seedRandom(seed?: number | null): void;

    /**
     * Builds now what the interpreter would otherwise build the first time it needs it,
     * so that the cost is paid at a chosen moment, like a loading screen, rather than
     * during play: for now, what each `when` block needs to pick a rule, which takes a
     * moment on blocks of thousands of rules. Optional, it never changes what the script
     * plays, and a second call only builds what is missing. Interpreters spawned from
     * this one share these caches. See also the `prepareCaches` option.
     */
    prepareCaches(): void;

    /**
     * Stops a child interpreter for good: its playhead is cleared, it is not part of
     * saves anymore, and callbacks it handed out become no-ops.
     *
     * @throws RuntimeError If called on a root interpreter
     */
    dispose(): void;

    /**
     * Gets a character by name.
     *
     * @param name The name of the character to get
     * @return The character's fields or null if the character doesn't exist
     */
    getCharacter(name: string): any;

    /**
     * Gets a specific field of a character.
     *
     * Container values (key-value objects and arrays) are plain JS objects
     * and arrays: field accessors and custom functions exchange idiomatic
     * JS values in both directions.
     *
     * @param character The name of the character
     * @param name The name of the field to get
     * @return The field value or null if the character or field doesn't exist
     */
    getCharacterField(character: string, name: string): any;

    /**
     * Sets a specific field of a character.
     *
     * @param character The name of the character
     * @param name The name of the field to set
     * @param value The value to set
     */
    setCharacterField(character: string, name: string, value: any): void;

    /**
     * Gets a state field by name, resolving from the current scope outward.
     *
     * @param name The name of the field to get
     * @return The field value or null if not found
     */
    getStateField(name: string): any;

    /**
     * Sets a state field by name, resolving from the current scope outward.
     *
     * @param name The name of the field to set
     * @param value The value to set
     */
    setStateField(name: string, value: any): void;

    /**
     * Gets a field from the top-level state directly.
     *
     * @param name The name of the field to get
     * @return The field value or null if not found
     */
    getTopLevelStateField(name: string): any;

    /**
     * Sets a field on the top-level state directly.
     *
     * @param name The name of the field to set
     * @param value The value to set
     */
    setTopLevelStateField(name: string, value: any): void;

    /**
     * Returns the current node being executed.
     * During a dialogue callback, this returns the dialogue statement node.
     * During a choice callback, this returns the choice statement node.
     *
     * @return The current node or null if no node is being executed
     */
    currentNode(): Node | null;

    /**
     * Returns the file path of the file containing the current node.
     * Resolves through import chains relative to the given root file path.
     *
     * @param rootPath The file path of the root/main script
     * @return The file path of the file containing the current node, or rootPath if in the root file
     */
    currentNodeFilePath(rootPath: string): string;
}

/**
 * An object that stores an Int64 as two numbers, `high` and `low`.
 */
export interface Int64 {
    /**
     * High value of the Int64
     */
    high: number;

    /**
     * Low value of the Int64
     */
    low: number;
}

/**
 * Represents a unique identifier for a node within the AST.
 * Uses a structured ID system with section, branch, block, and node components.
 */
export interface NodeId {
    /**
     * Converts the NodeId to a string representation.
     * @returns String in the format "section.branch.block.node"
     */
    toString(): string;

    /**
     * Converts the NodeId to its Int64 representation.
     * @returns The Int64 value of this NodeId
     */
    toInt64(): Int64;
}

/**
 * Base class for all AST nodes. Contains position information and basic JSON conversion.
 */
export class Node {
    /**
     * A unique identifier for this node within the AST, used to distinguish
     * it from other nodes in the script.
     */
    id: NodeId;

    /**
     * Source code position where this node appears.
     */
    pos: Position;

    /**
     * Returns the type of this node.
     * @return String representation of node type
     */
    type(): string;

    /**
     * Converts the node to a JSON representation.
     * @return Object containing node type and position
     */
    toJson(): any;

    /**
     * Reconstructs a Node from a JSON representation.
     * @param json The JSON object (as returned by node.toJson())
     * @return The reconstructed Node
     */
    static fromJson(json: any): Node;

    /**
     * Traverses all child nodes of this node.
     * @param handleNode Function to call for each child node
     */
    each(handleNode: (node: Node, parent: Node) => void): void;
}

/**
 * Represents the root node of a Loreline script AST.
 */
export class Script extends Node {
    /**
     * Array of top-level declarations in the script.
     */
    body:Array<Node>;

    /**
     * The file path this script was parsed from.
     * May be null if the script was parsed without a file path.
     */
    filePath: string | null;

    /**
     * Gets a field of the story's metadata block, as written in the script.
     *
     * @param name The name of the field to get
     * @return The field value or null if not found
     */
    getMetadataField(name: string): any;

    /**
     * Reconstructs a Script from a JSON representation.
     * @param json The JSON object (as returned by script.toJson())
     * @return The reconstructed Script
     */
    static fromJson(json: any): Script;
}

/**
 * Base interface for objects that hold Loreline values.
 * It lets you map Loreline object fields to game-specific objects.
 */
export interface Fields {
    /**
     * Called when the object has been created from an interpreter
     */
    lorelineCreate(interpreter: Interpreter): void;

    /**
     * Gets the value associated with the given field key
     */
    lorelineGet(interpreter: Interpreter, key: string): any;

    /**
     * Sets the value associated with the given field key
     */
    lorelineSet(interpreter: Interpreter, key: string, value: any): void;

    /**
     * Check if a value exists for the given key
     */
    lorelineExists(interpreter: Interpreter, key: string): boolean;

    /**
     * Get all the fields of this object
     */
    lorelineFields(interpreter: Interpreter): string[];
}
