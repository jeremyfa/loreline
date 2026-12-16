package loreline;

import loreline.i18n.I18n;

import Type.ValueType;
import haxe.ds.StringMap;
import loreline.Arrays;
import loreline.AstUtils;
import loreline.Lens;
import loreline.Lexer;
import loreline.Node;
import loreline.Objects;
import loreline.SaveData;

using StringTools;
using loreline.TextUnits;
using loreline.TextUnitsVector;


/**
 * A state during the execution of a Loreline script.
 * States hold field values that can be accessed and modified during script execution.
 */
class RuntimeState {

    /**
     * If set to a value > 0, this state is temporary and linked to a scope.
     * Every time we enter a new block node, we enter a new scope identified by a unique integer value.
     * When exiting that scope, the related temporary states are destroyed.
     */
    public var scope:Int = -1;

    /**
     * Fields of this state. Contains the actual data being stored.
     */
    public var fields(default, null):Any;

    /**
     * Original field values, as they are initially declared in the script,
     * as long as they are not dependent on other state values.
     * Used for comparison when serializing to avoid storing unchanged values.
     */
    public var originalFields(default, null):Any;

    /**
     * Creates a new runtime state with optional initial field values.
     *
     * @param fields Initial field values, or null to create empty fields
     * @param originalFields Original field values for comparison, or null to create empty original fields
     */
    public function new(interpreter:Interpreter, node:Node, fields:Any, originalFields:Any) {
        if (fields != null) {
            this.fields = fields;
        }
        else {
            clear(interpreter, node);
        }

        if (originalFields != null) {
            this.originalFields = originalFields;
        }
        else {
            createOriginalFields();
        }
    }

    /**
     * Clears all fields in this state.
     */
    public function clear(interpreter:Interpreter, node:Node):Void {
        this.fields = Objects.createFields(interpreter, null, node);
    }

    /**
     * Creates empty original fields.
     */
    function createOriginalFields():Void {
        this.originalFields = Objects.createFields();
    }

}

/**
 * Runtime state variant specifically used for character states.
 * Characters are special entities in Loreline scripts that can have their own fields
 * and can be referenced in dialogue statements.
 */
class RuntimeCharacter extends RuntimeState {

    /**
     * Lazily created reference identifying this character as a value.
     */
    public var characterRef:RuntimeCharacterRef = null;

    /**
     * Creates a new character runtime state with optional initial field values.
     */
    public function new(interpreter:Interpreter, node:AstNode, fields:Any, originalFields:Any) {
        super(interpreter, node, fields, originalFields);
    }

}

/**
 * Represents different ways to access runtime values in a Loreline script.
 * This is used internally by the interpreter to resolve variable accesses,
 * array accesses, character references, and function calls.
 */
enum RuntimeAccess {

    /**
     * Represents access to a field of an object.
     *
     * @param pos Position in the source code where this access occurs
     * @param obj The object being accessed
     * @param name The name of the field to access
     */
    FieldAccess(pos:Position, obj:Any, name:String);

    /**
     * Represents access to an array element by index.
     *
     * @param pos Position in the source code where this access occurs
     * @param array The array being accessed
     * @param index The index into the array
     */
    ArrayAccess(pos:Position, array:Any, index:Int);

    /**
     * Represents access to a character by name.
     *
     * @param pos Position in the source code where this access occurs
     * @param name The name of the character to access
     */
    CharacterAccess(pos:Position, name:String);

    /**
     * Represents access to a built-in or user-defined function.
     *
     * @param pos Position in the source code where this access occurs
     * @param name The name of the function to access
     */
    FunctionAccess(pos:Position, name:String);

    /**
     * Represents a beat reference resolved by name.
     *
     * @param pos Position in the source code where this access occurs
     * @param beat The beat declaration node
     */
    BeatAccess(pos:Position, ref:RuntimeBeatRef);

    /**
     * Represents the metadata block of the story, read with `metadata`.
     * It can be read, never written.
     *
     * @param pos Position in the source code where this access occurs
     */
    MetadataAccess(pos:Position);

}

/**
 * Represents a scope in the execution stack of a Loreline script.
 * Every time we enter a new block node, we enter a new scope identified with a unique integer value.
 * When exiting that scope, its temporary states are destroyed.
 */
@:structInit
class RuntimeScope {

    /**
     * The scope id, a unique integer value in the stack.
     */
    public var id:Int = -1;

    /**
     * The parent beat where this scope is located.
     * Can be either a top level beat or a nested beat.
     */
    public var beat:NBeatDecl;

    /**
     * The node where this scope is attached.
     */
    public var node:AstNode;

    /**
     * The nested beat declarations, if any, found in this scope.
     */
    public var beats:Array<NBeatDecl> = null;

    /**
     * The temporary state associated with this scope, if any.
     */
    public var state:RuntimeState = null;

    /**
     * If applicable, the node this scope's "reading head" is at.
     * This is used to track the current execution position within the scope.
     */
    public var head:AstNode = null;

    /**
     * If this scope was created from an insertion, this is the insertion runtime data.
     */
    public var insertion:RuntimeInsertion = null;

    /**
     * If this scope runs a beat invoked through a beat reference, this is
     * the scope chain captured when the reference was created (closure).
     * Name resolution inside this scope walks this chain instead of the
     * scopes below it in the stack, then jumps to top-level.
     */
    public var captured:Array<RuntimeScope> = null;

    /**
     * If this scope runs an item of a shuffle alternative, the order in which the
     * items of that alternative are played (item indexes). Kept on the scope so
     * that a restore can play the remaining items in the same order.
     */
    public var shuffle:Array<Int> = null;

    /**
     * Finds a nested beat declaration with the given name in this scope, if any.
     *
     * @param name The name of the beat to find
     * @return The beat declaration if found, null otherwise
     */
    public function beatByName(name:String):Null<NBeatDecl> {
        if (beats == null) return null;
        for (i in 0...beats.length) {
            final beat = beats[i];
            if (beat.name == name) {
                return beat;
            }
        }
        return null;
    }

}

/**
 * A first-class beat reference: the beat plus the scope chain captured
 * where the reference was created (from root up to and including the
 * beat's declaring scope; empty for top-level beats). Produced whenever
 * an expression reads an identifier that resolves to a beat.
 */
#if js
@:expose
#end
class RuntimeBeatRef {

    /**
     * The referenced beat declaration.
     */
    public var beat(default, null):NBeatDecl;

    /**
     * The captured scope chain (closure). Empty for top-level beats.
     */
    public var stack(default, null):Array<RuntimeScope>;

    public function new(beat:NBeatDecl, stack:Array<RuntimeScope>) {
        this.beat = beat;
        this.stack = stack;
    }

    /**
     * Returns the underlying beat if the given runtime value is a beat
     * declaration or a beat reference, null otherwise.
     */
    public static function beatOf(value:Any):Null<NBeatDecl> {
        if (value is NBeatDecl) {
            return cast value;
        }
        if (value is RuntimeBeatRef) {
            final ref:RuntimeBeatRef = cast value;
            return ref.beat;
        }
        return null;
    }

    /**
     * Returns the name of the beat if the given runtime value is a beat
     * declaration or a beat reference, null otherwise. Used by host
     * bindings, where beat values cross the boundary as their name.
     */
    public static function beatNameOf(value:Any):Null<String> {
        final beat = beatOf(value);
        return beat != null ? beat.name : null;
    }

}

/**
 * A character used as a runtime value: keeps the character identity
 * (its declared name) attached to its fields, so that a character passed
 * around (beat arguments, assignments) still behaves like the character
 * itself. Mirrors how beats are passed around as RuntimeBeatRef values.
 */
#if js
@:expose
#end
class RuntimeCharacterRef {

    /**
     * The character's declared identifier (e.g. "sarah").
     */
    public var name(default, null):String;

    /**
     * The character runtime state this reference points to.
     */
    final character:RuntimeCharacter;

    /**
     * The character's fields, always read live from the character state
     * so the reference survives save/restore field replacement.
     */
    public var fields(get, never):Any;
    function get_fields():Any {
        return character.fields;
    }

    public function new(name:String, character:RuntimeCharacter) {
        this.name = name;
        this.character = character;
    }

    /**
     * Returns the character reference if the given runtime value is one,
     * null otherwise.
     */
    public static function characterOf(value:Any):Null<RuntimeCharacterRef> {
        if (value is RuntimeCharacterRef) {
            return cast value;
        }
        return null;
    }

    /**
     * Returns the character's declared name if the given runtime value is a
     * character reference, null otherwise. Used by host bindings.
     */
    public static function characterNameOf(value:Any):Null<String> {
        final ref = characterOf(value);
        return ref != null ? ref.name : null;
    }

    /**
     * Unwraps a character reference to its fields; any other value is
     * returned unchanged. Used wherever field data is expected.
     */
    public static function fieldsOf(value:Any):Any {
        final ref = characterOf(value);
        return ref != null ? ref.fields : value;
    }

}

/**
 * Data that needs to be held with a scope when
 * a beat is inserted within a choice
 */
class RuntimeInsertion {

    /**
     * The insertion id, a unique integer value among all insertions.
     */
    public var id:Int;

    /**
     * The original node causing that insertion
     */
    public var origin:NInsertion;

    /**
     * The inserted choice options, or `null` if nothing is inserted yet
     */
    public var options:Array<ChoiceOption> = null;

    /**
     * The call stack of this insertion, which is used to resume
     * the execution at the correct location when one of its options is selected
     */
    public var stack:Array<RuntimeScope> = [];

    /**
     * Snapshot of choice options collected for the parent choice BEFORE
     * this insertion started evaluation. Used for save/restore during Phase 1
     * so that Phase 1 can continue without re-running earlier insertions.
     */
    public var parentPartialOptions:Array<ChoiceOption> = null;

    /**
     * The next option index in the parent choice after this insertion.
     * Used together with parentPartialOptions to continue Phase 1 from
     * the correct position after restoring.
     */
    public var parentNextOptionIndex:Int = 0;

    /**
     * What this insertion collects: the options of the first choice of the
     * inserted beat, or the rules of its first when block. A block only
     * collects for an insertion of its own kind, and runs normally otherwise.
     */
    public var kind:InsertionKind = Choice;

    /**
     * The collected when rules, or `null` if nothing is collected yet.
     */
    public var rules:Array<WhenCandidate> = null;

    /**
     * Rules collected for the parent when block BEFORE this insertion started,
     * and the next rule index after it: like parentPartialOptions and
     * parentNextOptionIndex, for a save made while the inserted beat runs.
     */
    public var parentPartialRules:Array<WhenCandidate> = null;
    public var parentNextRuleIndex:Int = 0;

    /**
     * Set when the parent when block uses `first` and has no eligible rule yet:
     * the collection then stops at the first eligible rule.
     */
    public var whenFirst:Bool = false;

    /**
     * For an insertion in a when block: whether the block collecting the rules
     * uses the default strategy, so that runs of pure rules can be visited by
     * decreasing criteria count (see collectSalientRun).
     */
    public var whenSalient:Bool = false;

    public function new(id:Int, origin:NInsertion) {
        this.id = id;
        this.origin = origin;
    }

    /**
     * Whether the choice options or the when rules of this insertion are collected.
     */
    public function isCollected():Bool {
        return options != null || rules != null;
    }

}

/**
 * What an insertion collects from the inserted beat.
 */
enum abstract InsertionKind(Int) {
    var Choice = 0;
    var When = 1;
}

/**
 * A rule a when block can play: one of its own, or one brought by an insertion,
 * with whether it is eligible.
 */
/**
 * A clause `name is "text"` a condition requires, with the text evaluated.
 */
@:structInit
class WhenIndexText {
    public var name:String;
    public var text:String;
}

/**
 * A run of when rules grouped by a fact, see Interpreter.runIndexOf.
 */
@:structInit
class WhenRunIndex {
    /** The fact compared with a text */
    public var fact:String;
    /** The rules comparing the fact with each text, in score order */
    public var groups:Map<String, Array<Int>>;
    /** The rules without a clause on the fact, in score order */
    public var ungrouped:Array<Int>;
}

/**
 * What the collection of a when block needs, see Interpreter.whenBlockInfoOf.
 */
@:structInit
class WhenBlockInfo {
    /** The criteria count of each rule */
    public var scores:Array<Int>;
    /** The clauses isKnownFalse checks for the condition of each rule, or null */
    public var clauses:Array<Null<Array<WhenIndexText>>>;
    /** The runs of plain rules, by start index */
    public var runs:Array<Null<WhenSalientRun>>;
}

/**
 * A run of plain rules of a when block, with its grouping by a fact.
 */
@:structInit
class WhenSalientRun {
    /** Index after the last rule of the run */
    public var end:Int;
    /** Whether every condition of the run is pure */
    public var pure:Bool;
    /** The indices of the run by decreasing criteria count, written order within a count */
    public var byScore:Array<Int>;
    /** The grouping of the run by a fact, if any */
    public var index:Null<WhenRunIndex>;
}

typedef WhenCandidate = {
    /** The rule */
    var rule:NWhenRule;
    /** Whether its condition was true when the rules were collected (and it is not a consumed rule played once) */
    var eligible:Bool;
    /** The insertion that brought it, null for a rule of the block itself */
    var ?insertion:RuntimeInsertion;
}

/**
 * Represents a tag in text content, which can be used for styling or other purposes.
 */
@:structInit
#if (loreline_cs_api && !macro)
@:struct
#end
class TextTag {
    /**
     * Whether this is a closing tag.
     */
    public var closing:Bool;

    /**
     * The value or name of the tag.
     */
    public var value:String;

    /**
     * Where the tag appears in the text, in characters from its start. A
     * character is a Unicode code point: an accented letter, a Chinese
     * character or an emoji counts as one, the same on every target. An emoji
     * made of several code points, such as a family or a flag, counts each of
     * them.
     *
     * Haxe strings don't use the same units on every target: UTF-16 units on
     * JS, C#, Java and C++, UTF-8 bytes on Lua, characters elsewhere. Where
     * they aren't characters, the offset is an index in the text only while
     * the text before the tag is ASCII. This is the one offset counted in
     * characters (`Chars.count`): positions in the source count units.
     */
    public var offset:Int;
}

/**
 * Represents a choice option presented to the player.
 */
@:structInit
#if (loreline_cs_api && !macro)
@:struct
#end
class ChoiceOption {
    /**
     * The text of the choice option.
     */
    public var text:String;

    /**
     * Any tags associated with the choice text.
     */
    public var tags:Array<TextTag>;

    /**
     * Whether this choice option is currently enabled.
     */
    public var enabled:Bool;

    /**
     * The related choice option node, only used internally
     */
    @:allow(loreline.Interpreter)
    private var node:NChoiceOption;

    /**
     * The related insertion of this option.
     * Needed to be able to resume execution if that choice option is chosen.
     */
    @:allow(loreline.Interpreter)
    private var insertion:RuntimeInsertion;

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
typedef DialogueHandler = (interpreter:Interpreter, character:String, text:String, tags:Array<TextTag>, callback:()->Void)->Void;

/**
 * Handler type for choice presentation with callback.
 * This is called when the script needs to present choices to the user.
 *
 * @param interpreter The interpreter instance
 * @param options The available choice options
 * @param callback Function to call with the index of the selected option
 */
typedef ChoiceHandler = (interpreter:Interpreter, options:Array<ChoiceOption>, callback:(index:Int)->Void)->Void;

/**
 * Handler type to be called when the execution finishes.
 *
 * @param interpreter The interpreter instance
 */
typedef FinishHandler = (interpreter:Interpreter)->Void;

/**
 * Runtime error that can occur during script execution.
 */
class RuntimeError extends Error {

    /** A runtime error from a text the tools can show in another language, see `Error.of` */
    public static function of(text:loreline.i18n.I18nText, ?pos:Position):RuntimeError {
        final error = new RuntimeError(text.toString(), pos);
        @:privateAccess error.keep(text);
        return error;
    }

    /** The same error at another position, with its template kept */
    public static function at(error:Error, ?pos:Position):RuntimeError {
        final moved = new RuntimeError(error.message, pos);
        moved.template = error.template;
        moved.params = error.params;
        return moved;
    }

}

/**
 * Helper class for managing the next evaluation step.
 * Used to control whether the next step should be executed synchronously or asynchronously.
 */
class EvalNext {
    /**
     * Whether the next step should be executed synchronously.
     */
    public var sync:Bool = true;

    /**
     * The callback to execute for the next step.
     */
    public var cb:()->Void = null;

    /**
     * Creates a new EvalNext instance.
     */
    public function new() {}
}

#if loreline_functions_map_dynamic_access
typedef FunctionsMap = haxe.DynamicAccess<Any>;
#else
typedef FunctionsMap = haxe.ds.Map<String,Any>;
#end

#if loreline_typedef_options
typedef InterpreterOptions = {
#else
@:structInit class InterpreterOptions {
#end

    #if ((loreline_cs_api || loreline_jvm_api || loreline_py_api || loreline_lua_api || loreline_php_api || loreline_gdscript_api) && !macro)
    /**
     * When using Loreline outside of Haxe, the interpreter can be wrapped by
     * an object more tailored for the host platform. This is that wrapper object.
     */
    #if loreline_typedef_options @:optional #end
    public var wrapper:Any #if !loreline_typedef_options = null #end;
    #end

    /**
     * Optional map of additional functions to make available to the script
     */
    #if loreline_typedef_options @:optional #end
    public var functions:FunctionsMap #if !loreline_typedef_options = null #end;

    /**
     * Tells whether access is strict or not. If set to true,
     * trying to read or write an undefined variable will throw an error.
     */
    #if loreline_typedef_options @:optional #end
    public var strictAccess:Bool #if !loreline_typedef_options = false #end;

    /**
     * A custom instantiator for the objects that hold fields.
     */
    #if loreline_typedef_options @:optional #end
    public var customCreateFields:(interpreter:Interpreter, type:String, node:Node)->Any #if !loreline_typedef_options = null #end;

    /**
     * Optional translations, as `Loreline.loadLocale()` returns them.
     */
    #if loreline_typedef_options @:optional #end
    public var translations:Map<String, NStringLiteral> #if !loreline_typedef_options = null #end;

    /**
     * Optional custom string literal processors to add alongside the built-in plural pipe processor.
     * Each processor receives an NStringLiteral and returns a (possibly transformed) NStringLiteral.
     */
    #if loreline_typedef_options @:optional #end
    public var stringLiteralProcessors:Array<(str:NStringLiteral) -> NStringLiteral> #if !loreline_typedef_options = null #end;

    /**
     * If set to true, the interpreter prepares its caches when it is created,
     * before the script starts, see Interpreter.prepareCaches.
     */
    #if loreline_typedef_options @:optional #end
    public var prepareCaches:Bool #if !loreline_typedef_options = false #end;

    /**
     * Tells whether the objects that hold fields may hold names the script
     * doesn't declare for them, like a state of a beat that answers for a
     * name declared in the root state only. Set it to true when the host
     * provides such objects, whatever the way (`customCreateFields`, a value
     * set from the host...).
     *
     * When false (the default), the script alone tells where a name can live,
     * and the interpreter takes shortcuts from it to run faster: a name no
     * scope declares is read in the root state directly, and the rules of a
     * when block that cannot apply are skipped without being evaluated. When
     * true, every scope is asked for every name, which is slower on large
     * when blocks and gives the same result otherwise.
     */
    #if loreline_typedef_options @:optional #end
    public var dynamicFields:Bool #if !loreline_typedef_options = false #end;

}

/**
 * A dialogue as it was displayed to the host, kept until the host advances.
 */
private typedef PendingDialogue = {
    var node:AstNode;
    var character:Null<String>;
    var text:String;
    var tags:Array<TextTag>;
}

/**
 * A lorscript function declared in the script, parsed once and kept so that
 * every interpreter sharing the context can bind its own closure from it.
 */
private typedef ScriptFunction = {
    var name:String;
    var ast:loreline.lorscript.Expr;
}

/**
 * Everything a root interpreter shares with the child interpreters spawned from it:
 * the script, the persistent state, the characters and the function definitions.
 * Only the playhead (execution stack, pending callbacks and choice context) is
 * owned by each interpreter.
 *
 * Function tables are not shared as is: each interpreter binds its own closures
 * from the definitions kept here, so that built-ins and host functions always
 * receive the interpreter that is actually running.
 */
@:allow(loreline.Interpreter)
@:allow(loreline.Functions)
@:allow(loreline.lorscript.Interp)
class InterpreterContext {

    /**
     * The script being executed.
     */
    final script:Script;

    /**
     * The lens instance allowing to get more information about the AST.
     */
    final lens:Lens;

    /**
     * Optional translations map (localization key -> translated string literal).
     */
    var translations:Null<Map<String, NStringLiteral>>;

    /** Whether the text of a line is being evaluated, in `lineLanguage` */
    var inLine:Bool = false;

    /** The language of the line being evaluated, null when unknown */
    var lineLanguage:Null<String> = null;

    /** The `language` of the script's metadata, once read */
    var sourceLanguage:Null<String> = null;

    var sourceLanguageRead:Bool = false;

    /**
     * Processors that transform string literals before evaluation.
     */
    var stringLiteralProcessors:Array<(str:NStringLiteral) -> NStringLiteral> = [];

    /**
     * Whether the host added string literal processors. The built-in one (plural
     * pipes) leaves a literal made only of raw text unchanged, a host one may
     * make it depend on the moment, so the texts are only cached without any.
     */
    var userStringProcessors:Bool = false;

    /**
     * Text of the string literals made only of raw text, once evaluated: they
     * evaluate to the same text every time. Keyed by node rather than by id, as
     * the literals of a translation file have ids of their own.
     */
    final constantStrings:haxe.ds.ObjectMap<NStringLiteral, String> = new haxe.ds.ObjectMap();

    /**
     * The indexable clauses of conditions with the text of their literal (see
     * Lens.indexClausesOf), by condition. Per context, as the texts come from
     * the string literal processors.
     */
    final whenIndexTexts:NodeIdMap<Array<WhenIndexText>> = new NodeIdMap();

    /** See Interpreter.whenBlockInfoOf, by when block. */
    final whenBlocks:NodeIdMap<WhenBlockInfo> = new NodeIdMap();


    /**
     * Tells whether access is strict or not.
     */
    final strictAccess:Bool;

    /**
     * Whether fields objects may hold names the script doesn't declare for
     * them, see InterpreterOptions.dynamicFields.
     */
    final dynamicFields:Bool;

    /**
     * The custom instantiator of fields objects given in the root interpreter options.
     * Default value for spawned children that don't bring their own.
     */
    final customCreateFields:(interpreter:Interpreter, type:String, node:Node)->Any;

    /**
     * The top level state. Created by the root interpreter once the context exists,
     * because creating fields may need an interpreter (custom fields, host wrapper).
     */
    var topLevelState:RuntimeState = null;

    /**
     * Top level characters, by name.
     */
    final topLevelCharacters:Map<String, RuntimeCharacter> = new Map();

    /**
     * Top level beats, by name.
     */
    final topLevelBeats:Map<String, NBeatDecl> = new Map();

    /**
     * Persistent states associated to a specific node id (beat states, visit counts...).
     */
    final nodeStates:NodeIdMap<RuntimeState> = new NodeIdMap();

    /**
     * Random generator used by built-ins and alternatives. Shared so that
     * `seed_random` affects every interpreter of the context.
     */
    var random:Random = null;

    /**
     * Functions provided by the host, as given in the interpreter options.
     */
    final hostFunctions:Null<FunctionsMap>;

    /**
     * Functions declared in the script, in declaration order, already parsed.
     */
    final scriptFunctions:Array<ScriptFunction> = [];

    /**
     * Names of the functions declared without a body that the host didn't
     * provide, in declaration order. Calling one is an error.
     */
    final missingExternalFunctions:Array<String> = [];

    /**
     * The next insertion id to assign when creating a new insertion.
     * Shared by all interpreters so that ids stay unique in save data.
     */
    var nextInsertionId:Int = 1;

    /**
     * The interpreter that created this context.
     */
    var root:Interpreter = null;

    /**
     * Live child interpreters spawned from this context, in spawn order.
     * A child leaves this list when it finishes or is disposed.
     */
    final children:Array<Interpreter> = [];

    /**
     * Child flows read from save data and not resumed yet, by key.
     */
    var pendingRestoredFlows:Map<String, SaveDataFlow> = null;

    /**
     * Keys of pending restored flows, in saved order.
     */
    var pendingRestoredKeys:Array<String> = null;

    /**
     * Saved insertions and restore cache kept while some restored flows are still pending,
     * so that their choice options and insertions can be rebuilt when they are resumed.
     */
    var pendingSavedInsertions:Dynamic<SaveDataInsertion> = null;
    var pendingInsertionsCache:Map<Int, RuntimeInsertion> = null;

    function childByKey(key:String):Null<Interpreter> {

        for (child in children) {
            if (child.key == key) return child;
        }
        return null;

    }

    function removePendingFlow(key:String):Null<SaveDataFlow> {

        if (pendingRestoredFlows == null) return null;
        final flow = pendingRestoredFlows.get(key);
        if (flow == null) return null;

        pendingRestoredFlows.remove(key);
        pendingRestoredKeys.remove(key);
        if (pendingRestoredKeys.length == 0) {
            clearPendingFlows();
        }
        return flow;

    }

    function clearPendingFlows():Void {

        pendingRestoredFlows = null;
        pendingRestoredKeys = null;
        pendingSavedInsertions = null;
        pendingInsertionsCache = null;

    }

    function new(script:Script, options:Null<InterpreterOptions>) {

        this.script = script;
        this.lens = new Lens(script);
        this.strictAccess = options?.strictAccess ?? false;
        this.dynamicFields = options?.dynamicFields ?? false;
        this.translations = options?.translations;
        this.hostFunctions = options?.functions;
        this.customCreateFields = options?.customCreateFields;

    }

}

/**
 * Main interpreter class for Loreline scripts.
 * This class is responsible for executing a parsed Loreline script,
 * managing the runtime state, and interacting with the host application
 * through handler functions.
 */
@:allow(loreline.lorscript.Interp)
#if js
@:expose
#end
@:keep class Interpreter {

    /**
     * Data shared with every interpreter spawned from the same root:
     * script, persistent state, characters and function definitions.
     */
    final context:InterpreterContext;

    /**
     * Key of this interpreter when it was spawned from another one, null for a root interpreter.
     */
    public var key(default,null):String = null;

    /**
     * Whether this interpreter is the root of its context (not spawned from another interpreter).
     */
    public function isRoot():Bool {
        return context.root == this;
    }

    /**
     * Set once a child interpreter has been disposed (explicitly, by a restore,
     * or by spawning another child with the same key). It can't run anymore.
     */
    var disposed:Bool = false;

    /**
     * Set when the root interpreter reached the end of its execution, so that a save taken
     * while children are still running doesn't restart the root on resume.
     */
    var finished:Bool = false;

    /**
     * The script being executed.
     */
    var script(get,never):Script;
    inline function get_script():Script return context.script;

    /**
     * Optional translations map (localization key -> translated string literal).
     * When set, evaluateString() substitutes tagged text with translated versions.
     * Shared by all interpreters of the same context.
     */
    public var translations(get,set):Null<Map<String, NStringLiteral>>;
    inline function get_translations():Null<Map<String, NStringLiteral>> return context.translations;
    inline function set_translations(translations:Null<Map<String, NStringLiteral>>):Null<Map<String, NStringLiteral>> return context.translations = translations;

    /**
     * User-defined dialogue handler,
     * which takes care of displaying the dialogues.
     */
    final handleDialogue:DialogueHandler;

    /**
     * User-defined choice handler,
     * which takes care of displaying the choices and
     * providing a response to the interpreter.
     */
    final handleChoice:ChoiceHandler;

    /**
     * User-defined finish handler,
     * which is called when the current execution has finished.
     */
    final handleFinish:FinishHandler;

    /**
     * The top level state, which is shared across the whole script execution.
     */
    var topLevelState(get,never):RuntimeState;
    inline function get_topLevelState():RuntimeState return context.topLevelState;

    /**
     * Top level characters can be referenced and their state
     * can also be modified from anywhere in the script.
     */
    var topLevelCharacters(get,never):Map<String, RuntimeCharacter>;
    inline function get_topLevelCharacters():Map<String, RuntimeCharacter> return context.topLevelCharacters;

    /**
     * All the top level beats available, by beat name (their identifier in the script).
     */
    var topLevelBeats(get,never):Map<String, NBeatDecl>;
    inline function get_topLevelBeats():Map<String, NBeatDecl> return context.topLevelBeats;

    /**
     * States associated to a specific node id. These are persistent, like the top level state,
     * but are only available from where they have been declared and the sub-scopes.
     * If some state fields already existed in a parent scope, the parent ones will be shadowed by the child ones.
     */
    var nodeStates(get,never):NodeIdMap<RuntimeState>;
    inline function get_nodeStates():NodeIdMap<RuntimeState> return context.nodeStates;

    /**
     * Top level functions available by default in this script, bound to this interpreter.
     */
    final topLevelFunctions:Map<String, Any> = new Map();

    final stringHelpers:Map<String, Any> = new Map();
    final arrayHelpers:Map<String, Any> = new Map();
    final mapHelpers:Map<String, Any> = new Map();
    final beatHelpers:Map<String, Any> = new Map();

    /**
     * Built-in functions instance, giving access to RNG for alternative blocks.
     */
    var builtins:Functions;

    /**
     * Pluggable processors that transform string literals before evaluation.
     * Each processor receives an NStringLiteral and returns a (possibly transformed) NStringLiteral.
     * Shared by all interpreters of the same context.
     */
    public var stringLiteralProcessors(get,set):Array<(str:NStringLiteral) -> NStringLiteral>;
    inline function get_stringLiteralProcessors():Array<(str:NStringLiteral) -> NStringLiteral> return context.stringLiteralProcessors;
    function set_stringLiteralProcessors(processors:Array<(str:NStringLiteral) -> NStringLiteral>):Array<(str:NStringLiteral) -> NStringLiteral> {
        // Processors set by the host: the constant texts no longer hold
        context.userStringProcessors = true;
        context.constantStrings.clear();
        context.whenIndexTexts.clear();
        context.whenBlocks.clear();
        return context.stringLiteralProcessors = processors;
    }

    /**
     * The current execution stack, which consists of scopes added on top of one another.
     * Each scope can have its own local beats and temporary states.
     */
    final stack:Array<RuntimeScope> = [];

    /**
     * The lens instance allowing to get more information about the AST.
     */
    var lens(get,never):Lens;
    inline function get_lens():Lens return context.lens;

    /**
     * Tells whether access is strict or not. If set to true,
     * trying to read or write an undefined variable will throw an error.
     */
    var strictAccess(get,never):Bool;
    inline function get_strictAccess():Bool return context.strictAccess;

    /**
     * Whether fields objects may hold names the script doesn't declare for
     * them, see InterpreterOptions.dynamicFields. Shared by every interpreter
     * of a context, like the caches that depend on it.
     */
    var dynamicFields(get,never):Bool;
    inline function get_dynamicFields():Bool return context.dynamicFields;

    /**
     * Current scope associated with current execution state.
     */
    var currentScope(get,never):RuntimeScope;
    function get_currentScope():RuntimeScope {
        return stack.length > 0 ? stack[stack.length - 1] : null;
    }

    /**
     * Current insertion associated with current scope or a parent scope, with current execution state.
     */
    var currentInsertion(get,never):RuntimeInsertion;
    function get_currentInsertion():RuntimeInsertion {
        return insertionAtOrBelow(stack.length - 1);
    }

    /**
     * Nearest insertion carried by a scope at or below the given stack level.
     */
    function insertionAtOrBelow(scopeLevel:Int):RuntimeInsertion {
        var i = scopeLevel;
        while (i >= 0) {
            final scope = stack[i];
            if (scope.insertion != null) {
                return scope.insertion;
            }
            i--;
        }
        return null;
    }

    function removeCurrentInsertion() {
        var i = stack.length - 1;
        while (i >= 0) {
            final scope = stack[i];
            if (scope.insertion != null) {
                scope.insertion = null;
                break;
            }
            i--;
        }
    }

    /**
     * The next scope id to assign when pushing a new scope.
     * Every time we reset the stack, this counter is also reset.
     */
    var nextScopeId:Int = 1;

    /**
     * The next insertion id to assign when creating a new insertion.
     * Lives in the context so that ids stay unique across interpreters.
     */
    var nextInsertionId(get,set):Int;
    inline function get_nextInsertionId():Int return context.nextInsertionId;
    inline function set_nextInsertionId(nextInsertionId:Int):Int return context.nextInsertionId = nextInsertionId;

    /**
     * List of pending callbacks that should be run synchronously.
     */
    var syncCallbacks:Array<()->Void> = [];

    /**
     * Internal flag to know if we are currently flushing sync callbacks
     * (to prevent unexpected recursive flushes).
     */
    var flushing:Bool = false;

    /**
     * Keep track of which callback is the one that would trigger finish.
     */
    var finishTrigger:EvalNext = null;

    /**
     * When loading saved data and failing to restore a full stack of scope,
     * this contains the beat to resume as fallback.
     * That beat will always be a top level beat.
     */
    var beatToResume:NBeatDecl = null;

    /**
     * When a choice with insertions is waiting for user input, this holds
     * the collected options. Persisted in save data so that on restore,
     * insertion bodies are not re-evaluated (which would cause side effects
     * to run twice).
     */
    var pendingChoiceOptions:Array<ChoiceOption> = null;

    /**
     * The dialogue waiting for the host to advance, as it was displayed. Persisted in
     * save data so that a restore re-presents exactly that dialogue, without evaluating
     * it again (its interpolations may have side effects).
     */
    var pendingDialogue:PendingDialogue = null;

    /**
     * During choice option evaluation and within the chosen option's body,
     * tracks the evaluated option texts in original order.
     */
    var _choiceEvalTexts:Array<String> = [];

    /**
     * During choice option evaluation and within the chosen option's body,
     * tracks whether each evaluated option was enabled (parallel to _choiceEvalTexts).
     */
    var _choiceEvalEnabled:Array<Bool> = [];

    /**
     * A custom instantiator for the objects that hold fields. Bound per interpreter like the
     * function tables: binding adapters capture the wrapper of their interpreter.
     */
    var customCreateFields:(interpreter:Interpreter, type:String, node:Node)->Any;

    #if ((loreline_cs_api || loreline_jvm_api || loreline_py_api || loreline_lua_api || loreline_php_api || loreline_gdscript_api) && !macro)
    /**
     * When using Loreline outside of Haxe, the interpreter can be wrapped by
     * an object more tailored for the host platform. This is that wrapper object.
     */
    var wrapper:Any = null;
    #end

    /**
     * Creates a new Loreline script interpreter.
     *
     * @param script The parsed script to execute
     * @param handleDialogue Function to call when displaying dialogue text
     * @param handleChoice Function to call when presenting choices
     * @param handleFinish Function to call when execution finishes
     * @param options Additional options
     * @param parentContext Internal: context of an existing interpreter to share, when spawning a child
     */
    public function new(script:Script, handleDialogue:DialogueHandler, handleChoice:ChoiceHandler, handleFinish:FinishHandler, ?options:InterpreterOptions, ?parentContext:InterpreterContext) {

        this.handleDialogue = handleDialogue;
        this.handleChoice = handleChoice;
        this.handleFinish = handleFinish;

        #if ((loreline_cs_api || loreline_jvm_api || loreline_py_api || loreline_lua_api || loreline_php_api || loreline_gdscript_api) && !macro)
        this.wrapper = options?.wrapper;
        #end

        if (parentContext != null) {
            // Child interpreter: everything is already initialized in the shared context,
            // only bind this interpreter's own function tables. A binding may pass its own
            // function adapters (bound to the child wrapper) in the options.
            this.context = parentContext;
            this.customCreateFields = options?.customCreateFields ?? context.customCreateFields;
            bindFunctions(options?.functions ?? context.hostFunctions);
            return;
        }

        this.context = new InterpreterContext(script, options);
        context.root = this;
        this.customCreateFields = context.customCreateFields;

        context.topLevelState = new RuntimeState(this, script, null, null);

        // Build default function
        bindFunctions(context.hostFunctions);
        initializeStringLiteralProcessors(options?.stringLiteralProcessors);

        // Init top level declarations
        for (decl in script) {
            switch Type.getClass(decl) {

                // State
                case NStateDecl:
                    initializeTopLevelState(cast decl);

                // Character
                case NCharacterDecl:
                    initializeTopLevelCharacter(cast decl);

                // Beat
                case NBeatDecl:
                    initializeTopLevelBeat(cast decl);

                // Function
                case NFunctionDecl:
                    initializeTopLevelFunction(cast decl);

                case _:
            }
        }

        // In the permissive "default unnamed beat" situation (top-level dialogues/choices
        // wrapped in a beat named "_"), infer a character for every dialogue speaker so that
        // e.g. `barista.name := Alex` works even without an explicit `character barista {}`.
        inferImplicitCharactersFromRootBeat();

        if (options?.prepareCaches == true) {
            prepareCaches();
        }

    }

    /**
     * Builds now what the interpreter would otherwise build the first time it
     * needs it, so that the cost is paid at a chosen moment, like a loading
     * screen, rather than during play. For now, what each `when` block of the
     * script and its imports needs to pick a rule: the criteria count of each
     * rule, and the grouping of long runs of rules by a fact, which takes a
     * moment on blocks of thousands of rules.
     *
     * Optional: without it, each cache is built on first use. It changes when
     * that cost is paid, never what the script plays. Calling it again only
     * builds what is missing. The interpreters spawned from this one share its
     * caches. Setting `stringLiteralProcessors` empties them, and they can be
     * prepared again. The `prepareCaches` option does the same as a call right
     * after the creation of the interpreter, before the script starts.
     */
    public function prepareCaches():Void {
        lens.prepareCaches();
        for (when in lens.getWhenStatements()) {
            whenBlockInfoOf(when);
        }
    }

    /**
     * Registers an implicit (empty) character for every dialogue speaker mentioned inside the
     * default unnamed beat ("_"), unless a top-level character or state field already uses that
     * name. Runs after explicit declarations are initialized so it never overrides them.
     */
    function inferImplicitCharactersFromRootBeat() {

        for (beat in lens.getDefaultBeats()) {

            for (name in lens.getDialogueSpeakers(beat)) {
                // State fields win over characters in resolveAccess, so skip those collisions
                // too (the inferred character would be unreachable anyway).
                if (topLevelCharacters.exists(name)) continue;
                if (Objects.fieldExists(this, topLevelState.fields, name)) continue;

                // Empty fields => parity with an explicit `character <name> {}`. The decl node
                // id is irrelevant (characters are keyed by name and the node isn't retained),
                // so a placeholder id is fine.
                initializeTopLevelCharacter(new NCharacterDecl(NodeId.UNDEFINED, beat.pos, name, beat.pos, []));
            }
        }

    }

    /**
     * Starts script execution from the beginning or a specific beat.
     *
     * @param beatName Optional name of the beat to start from. If null, execution starts from
     *                 the first beat or a beat named "_" if it exists.
     * @throws RuntimeError If the specified beat doesn't exist or if no beats are found in the script
     */
    public function start(?beatName:String) {

        attachBeforeRun();

        // Start execution
        var resolvedBeat:NBeatDecl = null;
        if (beatName != null) {
            resolvedBeat = topLevelBeats.get(beatName);
            if (resolvedBeat == null) {
                throw RuntimeError.of(I18n.text('Beat {name} not found', {name: beatName}), script.pos);
            }
        }
        else {
            // Look for default beat in root file first (not flattened imports)
            for (node in script.body) {
                if (node is NBeatDecl) {
                    final beat:NBeatDecl = cast node;
                    if (beat.name == "_") {
                        resolvedBeat = beat;
                        break;
                    }
                    if (resolvedBeat == null) {
                        resolvedBeat = beat;
                    }
                }
            }

            // Fall back to flattened script (includes imports) if root has no beats
            if (resolvedBeat == null) {
                for (decl in script) {
                    if (decl is NBeatDecl) {
                        final beat:NBeatDecl = cast decl;
                        if (beat.name == "_") {
                            resolvedBeat = beat;
                            break;
                        }
                        if (resolvedBeat == null) {
                            resolvedBeat = beat;
                        }
                    }
                }
            }

            if (resolvedBeat == null) {
                throw RuntimeError.of(I18n.text('No beats found in script'), script.pos);
            }
        }
        transitionToBeat(resolvedBeat);
        flush();

    }

    /**
     * Saves the current state of the interpreter.
     * This includes all state variables, character states, and execution stack,
     * allowing execution to be resumed later from the exact same point.
     *
     * @return A SaveData object containing the serialized state
     */
    /**
     * Insertions map of the save() currently in progress, so that value
     * serialization (beat references with captured scopes) can link
     * insertions correctly. Null outside of save().
     */
    var _saveInsertions:Dynamic<SaveDataInsertion> = null;

    /**
     * Scopes currently being serialized, used to break cycles when a beat
     * reference stored in a scope's state captures that same scope.
     */
    final _serializingScopes:Array<RuntimeScope> = [];

    /**
     * Saved insertions and restore cache of the restore() currently in
     * progress, so that value restoration (beat references with captured
     * scopes) can rebuild scope chains. Null outside of restore().
     */
    var _restoreSavedInsertions:Dynamic<SaveDataInsertion> = null;
    var _restoreInsertionsCache:Map<Int, RuntimeInsertion> = null;

    /**
     * Reseeds the random generator of the whole context (this interpreter, its root
     * and every child). The generator is saved with the rest of the state, so a
     * restored game draws the same random values as it would have without the save.
     * Call this after a restore to break that on purpose.
     *
     * @param seed The seed of the new sequence. Without one, a seed is taken from the clock.
     */
    public function seedRandom(?seed:Float):Void {

        context.random = new Random(seed);

    }

    public function save():SaveData {

        // Saving is a property of the whole context: from any interpreter,
        // the result contains the shared state and every playhead
        if (!isRoot()) {
            return context.root.save();
        }

        final insertions:Dynamic<SaveDataInsertion> = {};
        _saveInsertions = insertions;

        final result:SaveData = {
            version: 1,
            stack: [
                for (scope in stack) serializeScope(scope, insertions)
            ],
            state: serializeState(topLevelState),
            characters: serializeCharacters(),
            nodeStates: serializeNodeStates()
        };

        // Random values continue the same sequence after a restore
        if (context.random != null) {
            result.random = context.random.seed;
        }

        // Save pending choice options (from choices with insertions awaiting user input).
        // Must be serialized before the insertions length check, since serializing
        // options may populate the insertions map.
        final pendingOptions = serializePendingChoiceOptions(this, insertions);
        if (pendingOptions != null) {
            result.pendingChoiceOptions = pendingOptions;
        }
        final pendingDialogueData = serializePendingDialogue(this);
        if (pendingDialogueData != null) {
            result.pendingDialogue = pendingDialogueData;
        }

        // Save choice evaluation context if inside a choice option body
        final choiceEvalContext = serializeChoiceEvalContext(this);
        if (choiceEvalContext != null) {
            result.choiceEvalContext = choiceEvalContext;
        }

        // Save the playhead of every live child (a child that was spawned
        // but not started yet has nothing to resume)
        final children:Array<SaveDataFlow> = [];
        for (child in context.children) {
            if (child.stack.length == 0) continue;
            final flow:SaveDataFlow = {
                key: child.key,
                stack: [
                    for (scope in child.stack) serializeScope(scope, insertions)
                ]
            };
            final childPendingOptions = serializePendingChoiceOptions(child, insertions);
            if (childPendingOptions != null) {
                flow.pendingChoiceOptions = childPendingOptions;
            }
            final childPendingDialogue = serializePendingDialogue(child);
            if (childPendingDialogue != null) {
                flow.pendingDialogue = childPendingDialogue;
            }
            final childChoiceEvalContext = serializeChoiceEvalContext(child);
            if (childChoiceEvalContext != null) {
                flow.choiceEvalContext = childChoiceEvalContext;
            }
            children.push(flow);
        }
        if (children.length > 0) {
            result.children = children;
            // Without children, a finished root restarts on resume like it always did
            if (finished && stack.length == 0) {
                result.finished = true;
            }
        }

        if (Reflect.fields(insertions).length > 0) {
            result.insertions = insertions;
        }

        _saveInsertions = null;

        return result;

    }

    function serializePendingChoiceOptions(flow:Interpreter, insertions:Dynamic<SaveDataInsertion>):Null<Array<SaveDataChoiceOption>> {

        if (flow.pendingChoiceOptions == null) return null;
        return [
            for (opt in flow.pendingChoiceOptions) serializeChoiceOption(opt, insertions)
        ];

    }

    function serializePendingDialogue(flow:Interpreter):Null<SaveDataDialogue> {

        final pending = flow.pendingDialogue;
        if (pending == null) return null;
        final result:SaveDataDialogue = {
            node: serializeNodeReference(pending.node),
            text: pending.text
        };
        if (pending.character != null) {
            result.character = pending.character;
        }
        if (pending.tags != null && pending.tags.length > 0) {
            result.tags = [for (tag in pending.tags) serializeTextTag(tag)];
        }
        return result;

    }

    function serializeChoiceEvalContext(flow:Interpreter):Null<Array<SaveDataChoiceOption>> {

        if (flow._choiceEvalTexts.length == 0) return null;
        return [
            for (i in 0...flow._choiceEvalTexts.length) {
                final entry:SaveDataChoiceOption = { text: flow._choiceEvalTexts[i] };
                if (!flow._choiceEvalEnabled[i]) entry.disabled = true;
                entry;
            }
        ];

    }

    /**
     * Restores the interpreter state from a SaveData object.
     * This allows resuming execution from a previously saved state.
     * Live child interpreters are disposed. Children found in the save data
     * can then be continued with `resumeSpawn()` (see `resumableSpawnKeys()`).
     *
     * @param saveData The SaveData object containing the serialized state
     * @throws RuntimeError If the save data version is incompatible, or if called on a child interpreter
     */
    public function restore(saveData:SaveData):Void {

        // Restoring rewrites the shared state, which only makes sense for the whole context
        if (!isRoot()) {
            throw new RuntimeError("restore() can only be called on a root interpreter", script.pos);
        }

        // Verify version compatibility
        if (saveData.version != 1) {
            throw RuntimeError.of(I18n.text('Unsupported save version: {version}', {version: saveData.version}), script.pos);
        }

        // Current children belong to the state being replaced
        for (child in context.children.copy()) {
            child.dispose();
        }
        context.clearPendingFlows();

        // Clear current state
        nodeStates.clear();
        finished = (saveData.finished == true);

        // New insertions must not reuse the id of a saved one: a child restored
        // later would bring it back, and both would collide in the next save
        nextInsertionId = 1;
        if (saveData.insertions != null) {
            for (idStr in Reflect.fields(saveData.insertions)) {
                final id = Std.parseInt(idStr);
                if (id != null && id >= nextInsertionId) {
                    nextInsertionId = id + 1;
                }
            }
        }

        // Restore context for beat reference values (captured scope chains)
        final restoredInsertions = new Map<Int, RuntimeInsertion>();
        _restoreSavedInsertions = saveData.insertions;
        _restoreInsertionsCache = restoredInsertions;

        // Restore top level state
        restoreState(topLevelState, saveData.state);

        // Restore character states
        restoreCharacters(saveData.characters);

        // Restore node states
        restoreNodeStates(saveData.nodeStates);

        // Restore the random generator. Older saves don't have it: the current
        // generator is kept, as it always was.
        final savedRandom:Null<Float> = saveData.random;
        if (savedRandom != null) {
            context.random = new Random(savedRandom);
        }

        // Restore the playhead of this interpreter
        restoreFlow(saveData.stack, saveData.pendingChoiceOptions, saveData.pendingDialogue, saveData.choiceEvalContext, saveData.insertions, restoredInsertions);

        // Keep children flows until the host resumes them with resumeSpawn(). They share
        // the insertions cache so that insertions referenced from several places stay one object.
        if (saveData.children != null && saveData.children.length > 0) {
            context.pendingRestoredFlows = new Map();
            context.pendingRestoredKeys = [];
            for (flow in saveData.children) {
                if (flow.key == null || context.pendingRestoredFlows.exists(flow.key)) continue;
                context.pendingRestoredFlows.set(flow.key, flow);
                context.pendingRestoredKeys.push(flow.key);
            }
            context.pendingSavedInsertions = saveData.insertions;
            context.pendingInsertionsCache = restoredInsertions;
        }

        _restoreSavedInsertions = null;
        _restoreInsertionsCache = null;

    }

    /**
     * Restores the playhead of this interpreter (stack, pending choice options and
     * choice evaluation context) from saved data. The shared state is not touched.
     */
    function restoreFlow(
        savedStack:Array<SaveDataScope>,
        savedPendingChoiceOptions:Null<Array<SaveDataChoiceOption>>,
        savedPendingDialogue:Null<SaveDataDialogue>,
        savedChoiceEvalContext:Null<Array<SaveDataChoiceOption>>,
        savedInsertions:Dynamic<SaveDataInsertion>,
        restoredInsertions:Map<Int, RuntimeInsertion>
    ):Void {

        stack.resize(0);
        nextScopeId = 1;
        pendingChoiceOptions = null;
        pendingDialogue = null;
        _choiceEvalTexts.resize(0);
        _choiceEvalEnabled.resize(0);

        final prevSavedInsertions = _restoreSavedInsertions;
        final prevInsertionsCache = _restoreInsertionsCache;
        _restoreSavedInsertions = savedInsertions;
        _restoreInsertionsCache = restoredInsertions;

        // Restore scope stack (share restoredInsertions map for pending options)
        if (!restoreStack(savedStack, savedInsertions, restoredInsertions)) {
            // If failed to restore stack, simply resolve last known top level beat as fallback
            beatToResume = restoreBeatToResume(savedStack);
        }

        // Restore pending choice options (from choices with insertions awaiting user input)
        if (savedPendingChoiceOptions != null) {
            pendingChoiceOptions = [];
            for (savedOpt in savedPendingChoiceOptions) {
                final opt = restoreChoiceOption(savedOpt, savedInsertions, restoredInsertions);
                if (opt != null) pendingChoiceOptions.push(opt);
            }
        }

        // Restore the pending dialogue, as it was displayed. Dropped if its node doesn't
        // resolve anymore (the script changed): the node is then evaluated again.
        if (savedPendingDialogue != null && savedPendingDialogue.node != null) {
            final node = lens.getNodeById(NodeId.fromString(savedPendingDialogue.node.id));
            if (node != null && node.type() == savedPendingDialogue.node.type) {
                pendingDialogue = {
                    node: cast node,
                    character: savedPendingDialogue.character,
                    text: savedPendingDialogue.text,
                    tags: savedPendingDialogue.tags != null ? [for (t in savedPendingDialogue.tags) ({
                        closing: t.closing == true,
                        value: t.value,
                        offset: t.offset
                    } : TextTag)] : []
                };
            }
        }

        // Restore choice evaluation context (from save inside a choice option body)
        if (savedChoiceEvalContext != null) {
            for (entry in savedChoiceEvalContext) {
                _choiceEvalTexts.push(entry.text);
                _choiceEvalEnabled.push(entry.disabled != true);
            }
        }

        _restoreSavedInsertions = prevSavedInsertions;
        _restoreInsertionsCache = prevInsertionsCache;

    }

    /**
     * Resumes execution after restoring state.
     * This should be called after restore() to continue execution.
     */
    public function resume() {

        // A root interpreter saved after it finished (while children were still running)
        // stays finished instead of starting over
        if (stack.length == 0 && finished && isRoot()) {
            finish();
            return;
        }

        // If there is no stack, simply start
        if (stack.length == 0) {
            start();
            return;
        }

        attachBeforeRun();

        // Prepare to continue execution
        final done = wrapNext(finish);

        // We now consider that finishing this
        // execution chain is the finish trigger
        finishTrigger = done;

        // Resume from the top scope
        resumeNode(stack[0].node, 0, done.cb);
        done.sync = false;

        // Process any pending operations
        flush();

    }

    function resumeFromLevel(scopeLevel:Int, next:()->Void) {

        // Prepare to continue execution
        final done = wrapNext(next);

        // Resume from the specified scope level
        resumeNode(stack[scopeLevel].node, scopeLevel, done.cb);
        done.sync = false;

    }

    /**
     * Spawns a new child interpreter that shares everything with this one (script, state,
     * characters, functions) except the playhead. The child is not started: call `start()`
     * on it. Any live child using the same key is disposed first, and a restored flow still
     * pending for that key is discarded (use `resumeSpawn()` to continue it instead).
     *
     * A function stored as a value in shared state stays bound to the interpreter that
     * read it: calling it from another interpreter reads the playhead of the first one.
     * Call functions by name instead of storing them in shared state.
     *
     * @param key Identifies the child, notably to resume it after a restore
     * @param handleDialogue Dialogue handler of the child, or null to reuse the one of this interpreter
     * @param handleChoice Choice handler of the child, or null to reuse the one of this interpreter
     * @param handleFinish Finish handler of the child, or null to reuse the one of this interpreter
     * @param options Only used by bindings, to pass a wrapper and function adapters bound to the child
     * @return The child interpreter
     */
    public function spawn(key:String, ?handleDialogue:DialogueHandler, ?handleChoice:ChoiceHandler, ?handleFinish:FinishHandler, ?options:InterpreterOptions):Interpreter {

        checkSpawnKey(key);

        final existing = context.childByKey(key);
        if (existing != null) {
            existing.dispose();
        }
        context.removePendingFlow(key);

        return createChild(key, handleDialogue, handleChoice, handleFinish, options);

    }

    /**
     * Rebuilds a child interpreter from the flow saved under the given key, after
     * `restore()` was called on the root interpreter. The child is not resumed yet:
     * call `resume()` on it.
     *
     * @param key The key the child had when it was saved (see `resumableSpawnKeys()`)
     * @param handleDialogue Dialogue handler of the child, or null to reuse the one of this interpreter
     * @param handleChoice Choice handler of the child, or null to reuse the one of this interpreter
     * @param handleFinish Finish handler of the child, or null to reuse the one of this interpreter
     * @param options Only used by bindings, to pass a wrapper and function adapters bound to the child
     * @return The restored child interpreter
     * @throws RuntimeError If no restored flow is pending for this key
     */
    public function resumeSpawn(key:String, ?handleDialogue:DialogueHandler, ?handleChoice:ChoiceHandler, ?handleFinish:FinishHandler, ?options:InterpreterOptions):Interpreter {

        checkSpawnKey(key);

        // Grab these before removing the flow, as removing the last one clears them
        final savedInsertions = context.pendingSavedInsertions;
        final insertionsCache = context.pendingInsertionsCache;

        final flow = context.removePendingFlow(key);
        if (flow == null) {
            throw new RuntimeError('No saved interpreter to resume with key: $key', script.pos);
        }

        final existing = context.childByKey(key);
        if (existing != null) {
            existing.dispose();
        }

        final child = createChild(key, handleDialogue, handleChoice, handleFinish, options);
        child.restoreFlow(flow.stack, flow.pendingChoiceOptions, flow.pendingDialogue, flow.choiceEvalContext, savedInsertions, insertionsCache);
        return child;

    }

    /**
     * Keys of the child interpreters read by the last `restore()` that were not
     * resumed with `resumeSpawn()` (nor replaced with `spawn()`) yet.
     */
    public function resumableSpawnKeys():Array<String> {

        return context.pendingRestoredKeys != null ? context.pendingRestoredKeys.copy() : [];

    }

    /**
     * Stops a child interpreter for good: its playhead is cleared, it is not part of
     * saves anymore, and callbacks it handed to the host become no-ops.
     *
     * @throws RuntimeError If called on a root interpreter
     */
    public function dispose():Void {

        if (isRoot()) {
            throw new RuntimeError('Cannot dispose a root interpreter', script.pos);
        }
        if (disposed) return;

        disposed = true;
        stack.resize(0);
        syncCallbacks = [];
        finishTrigger = null;
        beatToResume = null;
        pendingChoiceOptions = null;
        pendingDialogue = null;
        _choiceEvalTexts.resize(0);
        _choiceEvalEnabled.resize(0);
        context.children.remove(this);

    }

    function checkSpawnKey(key:String):Void {

        if (key == null || key.length == 0) {
            throw new RuntimeError('A key is required to spawn an interpreter', script.pos);
        }

    }

    function createChild(key:String, handleDialogue:DialogueHandler, handleChoice:ChoiceHandler, handleFinish:FinishHandler, options:InterpreterOptions):Interpreter {

        final child = new Interpreter(
            script,
            handleDialogue ?? this.handleDialogue,
            handleChoice ?? this.handleChoice,
            handleFinish ?? this.handleFinish,
            options,
            context
        );
        child.key = key;
        context.children.push(child);
        return child;

    }

    /**
     * Called before a child interpreter runs again (start or resume): puts it back in
     * the live children if it had finished. A disposed interpreter can't run anymore.
     */
    function attachBeforeRun():Void {

        if (disposed) {
            throw new RuntimeError('Cannot run a disposed interpreter (key: $key)', script.pos);
        }
        if (isRoot()) {
            finished = false;
            return;
        }
        if (context.children.indexOf(this) == -1) {
            final other = context.childByKey(key);
            if (other != null) {
                throw new RuntimeError('Another interpreter is already running with key: $key', script.pos);
            }
            context.children.push(this);
        }

    }

    /**
     * Gets a character by name.
     *
     * @param name The name of the character to get
     * @return The character's fields or null if the character doesn't exist
     */
    public function getCharacter(name:String):Any {

        return topLevelCharacters.get(name)?.fields;

    }

    /**
     * Gets a specific field of a character.
     *
     * @param character The name of the character
     * @param name The name of the field to get
     * @return The field value or null if the character or field doesn't exist
     */
    public function getCharacterField(character:String, name:String):Any {

        final fields = topLevelCharacters.get(character)?.fields;
        if (fields != null) {
            return hostValueOf(Objects.getField(this, fields, name));
        }
        return null;

    }

    /**
     * Sets a specific field on a character.
     *
     * @param character The name of the character
     * @param name The name of the field to set
     * @param value The value of the field to set
     */
    public function setCharacterField(character:String, name:String, value:Any):Void {

        final fields = topLevelCharacters.get(character).fields;
        Objects.setField(this, fields, name, hostValueToRuntime(value));

    }

    /**
     * Gets a state field by name, resolving from the current scope outward.
     * Walks the execution stack from innermost scope to outermost, then falls back
     * to the top-level state.
     *
     * @param name The name of the field to get
     * @return The field value or null if the field doesn't exist in any scope
     */
    /**
     * Walks scopes for name resolution, innermost to outermost, starting at
     * `startIndex` (-1 for the innermost scope). When a scope carries a
     * captured chain (the closure boundary of a beat invoked through a beat
     * reference), the walk diverts into that chain (innermost to outermost,
     * recursively) and then STOPS, skipping the scopes below the boundary:
     * resolution inside a ref-invoked beat is lexical, not dynamic.
     * `visit` returns true to stop the walk.
     */
    function eachResolutionScope(startIndex:Int, visit:(scope:RuntimeScope)->Bool):Void {

        walkResolutionScopes(stack, startIndex == -1 ? stack.length - 1 : startIndex, visit);

    }

    function walkResolutionScopes(scopes:Array<RuntimeScope>, startIndex:Int, visit:(scope:RuntimeScope)->Bool):Void {

        var i = startIndex;
        while (i >= 0) {
            final scope = scopes[i];
            if (visit(scope)) return;
            if (scope.captured != null) {
                // Closure boundary: continue into the captured chain, then stop
                walkResolutionScopes(scope.captured, scope.captured.length - 1, visit);
                return;
            }
            i--;
        }

    }

    /**
     * Converts a runtime value to its host-facing form: character and beat
     * references cross the boundary as plain marker objects (the same shape
     * used in save data), so hosts can recognize them and hand them back.
     */
    function hostValueOf(value:Any):Any {

        final asCharacter = RuntimeCharacterRef.characterOf(value);
        if (asCharacter != null) {
            final marker:SaveDataCharacterRef = {
                type: "$characterRef",
                name: asCharacter.name
            };
            return (marker:Any);
        }

        final asBeat = RuntimeBeatRef.beatOf(value);
        if (asBeat != null) {
            // Chainless: a captured scope chain is not representable host-side
            final marker:SaveDataBeatRef = {
                type: "$beatRef",
                beat: serializeBeatReference(asBeat)
            };
            return (marker:Any);
        }

        return value;

    }

    /**
     * Maximum container nesting walked when converting host values, so a
     * cyclic structure handed by a host cannot recurse forever. Matches
     * LINC_VALUE_MAX_DEPTH used by the C API converters.
     */
    static final HOST_VALUE_MAX_DEPTH:Int = 64;

    /**
     * Converts a host-provided value back to its runtime form: marker
     * objects produced by hostValueOf() (or equivalent host-side data)
     * are resolved back to live character and beat references, including
     * markers nested inside arrays and fields objects (converted in place,
     * preserving container aliasing). Values that are not markers are
     * returned unchanged, and a marker that cannot be resolved stays
     * plain data.
     */
    function hostValueToRuntime(value:Any):Any {

        return hostValueToRuntimeDepth(value, 0);

    }

    function hostValueToRuntimeDepth(value:Any, depth:Int):Any {

        if (value == null || value is String || value is Float || value is Int || value is Bool) return value;
        if (depth >= HOST_VALUE_MAX_DEPTH) return value;

        // Already-live references are in runtime form: never walk their
        // internals (that would Reflect into character bags and AST nodes)
        if (RuntimeCharacterRef.characterOf(value) != null) return value;
        if (RuntimeBeatRef.beatOf(value) != null) return value;

        if (Arrays.isArray(value)) {
            final len = Arrays.arrayLength(value);
            for (i in 0...len) {
                final item:Any = Arrays.arrayGet(value, i);
                final converted:Any = hostValueToRuntimeDepth(item, depth + 1);
                if (converted != item) {
                    Arrays.arraySet(value, i, converted);
                }
            }
            return value;
        }

        if (Objects.isFields(value)) {
            final markerTypeValue:Any = Objects.getField(this, value, "type");
            if (markerTypeValue != null && (markerTypeValue is String)) {
                final markerType:String = markerTypeValue;
                if (markerType == "$characterRef") {
                    final name:Any = Objects.getField(this, value, "name");
                    if (name != null && (name is String) && topLevelCharacters.exists(name)) {
                        final character = topLevelCharacters.get(name);
                        if (character.characterRef == null) {
                            character.characterRef = new RuntimeCharacterRef(name, character);
                        }
                        return character.characterRef;
                    }
                }
                else if (markerType == "$beatRef") {
                    var path:Any = null;
                    final beatData:Any = Objects.getField(this, value, "beat");
                    if (beatData != null && Objects.isFields(beatData)) {
                        path = Objects.getField(this, beatData, "path");
                    }
                    if (path == null) {
                        // Also accept a name-only beat marker from simpler hosts
                        path = Objects.getField(this, value, "name");
                    }
                    if (path != null && (path is String)) {
                        final beat = lens.findBeatByPathFromNode(path, script);
                        if (beat != null) {
                            return new RuntimeBeatRef(beat, []);
                        }
                    }
                }
            }

            // Not a resolvable marker: walk fields so nested markers are
            // resolved too. Only write back entries that actually changed.
            final keys = Objects.getFields(this, value);
            for (key in keys) {
                final item:Any = Objects.getField(this, value, key);
                final converted:Any = hostValueToRuntimeDepth(item, depth + 1);
                if (converted != item) {
                    Objects.setField(this, value, key, converted);
                }
            }
        }

        return value;

    }

    public function getStateField(name:String):Any {

        // Character and beat references cross to hosts as marker objects
        return hostValueOf(getStateFieldRaw(name));

    }

    /**
     * Same as getStateField() but without unwrapping character references.
     */
    function getStateFieldRaw(name:String):Any {

        var found = false;
        var result:Any = null;
        eachResolutionScope(-1, scope -> {

            // Check temporary state
            if (scope.state != null) {
                if (Objects.fieldExists(this, scope.state.fields, name)) {
                    result = Objects.getField(this, scope.state.fields, name);
                    found = true;
                    return true;
                }
            }

            // Check node state
            if (scope.node != null) {
                final stateInNode = nodeStates.get(scope.node.id);
                if (stateInNode != null) {
                    if (Objects.fieldExists(this, stateInNode.fields, name)) {
                        result = Objects.getField(this, stateInNode.fields, name);
                        found = true;
                        return true;
                    }
                }
            }

            return false;
        });
        if (found) return result;

        // Fall back to top-level state
        if (Objects.fieldExists(this, topLevelState.fields, name)) {
            return Objects.getField(this, topLevelState.fields, name);
        }

        return null;

    }

    /**
     * Sets a state field by name, resolving from the current scope outward.
     * Walks the execution stack from innermost scope to outermost to find the field,
     * then falls back to the top-level state if not found anywhere.
     *
     * @param name The name of the field to set
     * @param value The value to set
     */
    public function setStateField(name:String, value:Any):Void {

        value = hostValueToRuntime(value);

        var done = false;
        eachResolutionScope(-1, scope -> {

            // Check temporary state
            if (scope.state != null) {
                if (Objects.fieldExists(this, scope.state.fields, name)) {
                    Objects.setField(this, scope.state.fields, name, value);
                    done = true;
                    return true;
                }
            }

            // Check node state
            if (scope.node != null) {
                final stateInNode = nodeStates.get(scope.node.id);
                if (stateInNode != null) {
                    if (Objects.fieldExists(this, stateInNode.fields, name)) {
                        Objects.setField(this, stateInNode.fields, name, value);
                        done = true;
                        return true;
                    }
                }
            }

            return false;
        });
        if (done) return;

        // Fall back to top-level state
        Objects.setField(this, topLevelState.fields, name, value);

    }

    /**
     * Gets a field from the top-level state directly.
     *
     * @param name The name of the field to get
     * @return The field value or null if the field doesn't exist
     */
    public function getTopLevelStateField(name:String):Any {

        return hostValueOf(Objects.getField(this, topLevelState.fields, name));

    }

    /**
     * Sets a field on the top-level state directly.
     *
     * @param name The name of the field to set
     * @param value The value to set
     */
    public function setTopLevelStateField(name:String, value:Any):Void {

        Objects.setField(this, topLevelState.fields, name, hostValueToRuntime(value));

    }

    /**
     * Returns the current node being executed.
     * During a dialogue callback, this returns the dialogue statement node.
     * During a choice callback, this returns the choice statement node.
     * Its `pos` counts units of the target, see `loreline.Position`.
     *
     * @return The current AST node or null if no node is being executed
     */
    public function currentNode():AstNode {

        final scope = currentScope;
        if (scope == null) return null;
        return scope.head != null ? scope.head : cast scope.node;

    }

    /**
     * Returns the file path of the file containing the current node.
     * Uses the Lens to walk up through import statements and resolve
     * the path relative to the given root file path.
     */
    public function currentNodeFilePath(rootPath:String):String {
        final node = currentNode();
        if (node == null || rootPath == null) return rootPath;
        return lens.getNodeFilePath(cast node, rootPath);
    }

    /**
     * Serializes a scope to save data.
     *
     * @param scope The scope to serialize
     * @return The serialized scope data
     */
    function serializeScope(scope:RuntimeScope, insertions:Dynamic<SaveDataInsertion>):SaveDataScope {

        final result:SaveDataScope = {
            id: scope.id
        };

        // Track scopes being serialized to break cycles when a beat
        // reference stored in a scope's state captures that same scope
        _serializingScopes.push(scope);

        if (scope.beat != null) {
            result.beat = serializeBeatReference(scope.beat);
        }

        if (scope.node != null) {
            result.node = serializeNodeReference(scope.node);
        }

        if (scope.state != null) {
            result.state = serializeState(scope.state);
        }

        if (scope.beats != null) {
            result.beats = [for (beat in scope.beats) serializeBeatReference(beat)];
        }

        if (scope.head != null) {
            result.head = serializeNodeReference(scope.head);
        }

        if (scope.insertion != null) {
            result.insertion = serializeInsertion(scope.insertion, insertions);
        }

        if (scope.captured != null) {
            result.captured = [for (captured in scope.captured) serializeScope(captured, insertions)];
        }

        if (scope.shuffle != null) {
            result.shuffle = scope.shuffle.copy();
        }

        _serializingScopes.pop();

        return result;

    }

    function serializeInsertion(insertion:RuntimeInsertion, insertions:Dynamic<SaveDataInsertion>) {

        final key:String = Std.string(insertion.id);

        var serialized:SaveDataInsertion = Reflect.field(insertions, key);

        if (serialized == null) {
            serialized = {};

            // Cache BEFORE recursing to break circular references
            // (options may reference this same insertion)
            Reflect.setField(insertions, key, serialized);

            if (insertion.options != null) {
                serialized.options = [for (opt in insertion.options) serializeChoiceOption(opt, insertions)];
            }

            if (insertion.origin != null) {
                serialized.origin = serializeNodeReference(insertion.origin);
            }

            if (insertion.stack != null) {
                serialized.stack = [for (scope in insertion.stack) serializeScope(scope, insertions)];
            }

            if (insertion.parentPartialOptions != null) {
                serialized.parentPartialOptions = [for (opt in insertion.parentPartialOptions) serializeChoiceOption(opt, insertions)];
                serialized.parentNextOptionIndex = insertion.parentNextOptionIndex;
            }

            // When rules (insertions in when blocks)
            if (insertion.kind == When) {
                serialized.kind = "when";
            }
            if (insertion.rules != null) {
                serialized.rules = [for (candidate in insertion.rules) serializeWhenCandidate(candidate, insertions)];
            }
            if (insertion.parentPartialRules != null) {
                serialized.parentPartialRules = [for (candidate in insertion.parentPartialRules) serializeWhenCandidate(candidate, insertions)];
                serialized.parentNextRuleIndex = insertion.parentNextRuleIndex;
            }
            if (insertion.whenFirst) {
                serialized.whenFirst = true;
            }
            if (insertion.whenSalient) {
                serialized.whenSalient = true;
            }
        }

        return insertion.id;

    }

    function serializeWhenCandidate(candidate:WhenCandidate, insertions:Dynamic<SaveDataInsertion>):SaveDataWhenRule {

        final result:SaveDataWhenRule = {
            node: serializeNodeReference(candidate.rule)
        };
        if (candidate.eligible) {
            result.eligible = true;
        }
        if (candidate.insertion != null) {
            result.insertion = serializeInsertion(candidate.insertion, insertions);
        }
        return result;

    }

    function serializeChoiceOption(option:ChoiceOption, insertions:Dynamic<SaveDataInsertion>) {

        final result:SaveDataChoiceOption = {
            text: option.text
        };

        if (!option.enabled) {
            result.disabled = true;
        }

        if (option.tags != null) {
            result.tags = [for (tag in option.tags) serializeTextTag(tag)];
        }

        if (option.node != null) {
            result.node = serializeNodeReference(option.node);
        }

        if (option.insertion != null) {
            result.insertion = serializeInsertion(option.insertion, insertions);
        }

        return result;

    }

    function serializeTextTag(tag:TextTag) {

        final result:SaveDataTextTag = {
            value: tag.value,
            offset: tag.offset
        };

        if (tag.closing) {
            result.closing = true;
        }

        return result;

    }

    /**
     * Serializes a state to save data.
     *
     * @param state The state to serialize
     * @return The serialized state data
     */
    function serializeState(state:RuntimeState):SaveDataState {

        return serializeFields(state.fields, state.originalFields);

    }

    /**
     * Serializes all top-level characters to save data.
     *
     * @return Object mapping character names to their serialized states
     */
    function serializeCharacters():Dynamic<SaveDataCharacter> {

        final result:Dynamic<SaveDataCharacter> = {};
        for (name => character in topLevelCharacters) {
            final serialized = serializeCharacter(character);
            if (Reflect.fields(serialized.fields).length > 0) {
                Reflect.setField(result, name, serialized);
            }
        }
        return result;

    }

    /**
     * Serializes all node states to save data.
     *
     * @return Object mapping node IDs to their serialized states
     */
    function serializeNodeStates():Dynamic<SaveDataState> {

        final result:Dynamic<SaveDataState> = {};
        // In id order: the order of the map depends on its hash, and the fields of
        // the saved object keep the order they are set in on some targets (JS)
        final ids:Array<NodeId> = [for (id in nodeStates.keys()) id];
        ids.sort(compareNodeIds);
        for (id in ids) {
            final state = nodeStates.get(id);
            final serialized = serializeState(state);
            // A state declared in the script is kept even when nothing changed: the
            // restore rebuilds it from its declaration (see restoreNodeStates), and
            // without the entry the state would not exist at all after the restore
            final declared = Objects.getFields(this, state.originalFields).length > 0;
            if (declared || Reflect.fields(serialized.fields).length > 0) {
                Reflect.setField(result, id.toString(), serialized);
            }
        }
        return result;

    }

    static function compareNodeIds(a:NodeId, b:NodeId):Int {
        if (a.section != b.section) return a.section - b.section;
        if (a.branch != b.branch) return a.branch - b.branch;
        if (a.block != b.block) return a.block - b.block;
        return a.node - b.node;
    }

    /**
     * Serializes a beat reference for save data.
     *
     * @param beat The beat to reference
     * @return The serialized beat reference
     */
    function serializeBeatReference(beat:NBeatDecl):SaveDataBeat {

        var path = beat.name;
        var parentBeat = beat;

        do {
            parentBeat = lens.getFirstParentOfType(parentBeat, NBeatDecl);
            if (parentBeat != null) {
                path = parentBeat.name + '.' + path;
            }
        }
        while (parentBeat != null);

        return {
            id: beat.id.toString(),
            path: path
        };

    }

    /**
     * Serializes a node reference for save data.
     *
     * @param node The node to reference
     * @return The serialized node reference
     */
    function serializeNodeReference(node:AstNode):SaveDataNode {

        return {
            id: node.id.toString(),
            type: node.type()
        };

    }

    /**
     * Serializes a character for save data.
     *
     * @param character The character to serialize
     * @return The serialized character data
     */
    function serializeCharacter(character:RuntimeCharacter):SaveDataCharacter {

        return serializeFields(character.fields, character.originalFields);

    }

    /**
     * Serializes fields for save data.
     * Only fields that have changed from their original values are included.
     *
     * @param fields The fields to serialize
     * @param originalFields The original field values for comparison
     * @return The serialized fields data
     */
    function serializeFields(fields:Any, ?originalFields:Any):SaveDataFields {

        var type:String = null;
        final result:Dynamic = {};

        if (fields is Fields) {
            final cls = Type.getClass(fields);
            if (cls != null)
                type = Type.getClassName(cls);
            final fieldMap:Fields = cast fields;
            for (key in fieldMap.lorelineFields(this)) {
                Reflect.setField(result, key, serializeValue(fieldMap.lorelineGet(this, key)));
            }
        }
        else if (fields is StringMap) {
            final map:StringMap<Any> = cast fields;
            for (key in map.keys()) {
                final value = map.get(key);
                if (originalFields == null || !Objects.fieldExists(this, originalFields, key) || !Equal.equal(this, Objects.getField(this, originalFields, key), value)) {
                    Reflect.setField(result, key, serializeValue(value));
                }
            }
        }
        #if (loreline_cs_api && !macro)
        else if (Objects.isCsDict(fields)) {
            type = null;
            final keys = Objects.getCsDictKeys(fields);
            for (key in keys) {
                Reflect.setField(result, key, serializeValue(Objects.getCsDictField(fields, key)));
            }
        }
        #elseif (loreline_jvm_api && !macro)
        else if (Objects.isJavaMap(fields)) {
            type = null;
            final keys = Objects.getJavaMapKeys(fields);
            for (key in keys) {
                Reflect.setField(result, key, serializeValue(Objects.getJavaMapField(fields, key)));
            }
        }
        #elseif (js && loreline_use_js_types && !macro)
        else if (Type.getClass(fields) == null) {
            // Plain JS object fields (js types mode): same diffing as StringMap
            for (key in Reflect.fields(fields)) {
                final value:Any = Reflect.field(fields, key);
                if (originalFields == null || !Objects.fieldExists(this, originalFields, key) || !Equal.equal(this, Objects.getField(this, originalFields, key), value)) {
                    Reflect.setField(result, key, serializeValue(value));
                }
            }
        }
        #end
        else {
            final cls = Type.getClass(fields);
            if (cls != null)
                type = Type.getClassName(cls);
            for (field in Reflect.fields(fields)) {
                final value = Reflect.getProperty(fields, field);
                if (originalFields == null || !Objects.fieldExists(this, originalFields, field) || !Equal.equal(this, Objects.getField(this, originalFields, field), value)) {
                    Reflect.setField(result, field, serializeValue(value));
                }
            }
        }

        if (type != null) {
            return {
                type: type,
                fields: result
            };
        }
        else {
            return {
                fields: result
            };
        }

    }

    /**
     * Serializes a value for save data.
     * Handles recursive serialization of objects and arrays.
     *
     * @param value The value to serialize
     * @return The serialized value
     */
    function serializeValue(value:Any) {

        if (value == null) {
            return null;
        }

        // Handle basic types that can be directly serialized
        if (Std.isOfType(value, String) ||
            Std.isOfType(value, Float) ||
            Std.isOfType(value, Int) ||
            Std.isOfType(value, Bool)) {
            return value;
        }

        // Handle arrays
        if (Arrays.isArray(value)) {
            final arr = [];
            final len = Arrays.arrayLength(value);

            for (i in 0...len) {
                arr.push(serializeValue(Arrays.arrayGet(value, i)));
            }

            return arr;
        }

        // Handle beat values and beat references: serialize as a marked
        // beat reference object, with the captured chain when present
        final asBeat = RuntimeBeatRef.beatOf(value);
        if (asBeat != null) {
            final serializedRef:SaveDataBeatRef = {
                type: "$beatRef",
                beat: serializeBeatReference(asBeat)
            };
            if (value is RuntimeBeatRef) {
                final ref:RuntimeBeatRef = cast value;
                if (ref.stack.length > 0) {
                    // Break cycles: when the chain contains a scope currently
                    // being serialized, degrade to a chainless reference
                    var cyclic = false;
                    for (captured in ref.stack) {
                        if (_serializingScopes.indexOf(captured) != -1) {
                            cyclic = true;
                            break;
                        }
                    }
                    if (!cyclic) {
                        final insertions:Dynamic<SaveDataInsertion> = _saveInsertions != null ? _saveInsertions : {};
                        serializedRef.stack = [for (captured in ref.stack) serializeScope(captured, insertions)];
                    }
                }
            }
            return (serializedRef:Any);
        }

        // Handle character references: serialize as a marked name-only
        // reference; character fields are already saved separately by name
        final asCharacter = RuntimeCharacterRef.characterOf(value);
        if (asCharacter != null) {
            final serializedCharacterRef:SaveDataCharacterRef = {
                type: "$characterRef",
                name: asCharacter.name
            };
            return (serializedCharacterRef:Any);
        }

        // Handle objects/maps recursively
        return serializeFields(value);

    }

    /**
     * Core function that resumes execution from a given scope.
     * Works by recreating the execution flow as if we had been running from the beginning.
     *
     * @param node The node to resume from
     * @param scopeLevel The scope level to resume at
     * @param next Callback to call when the node execution completes
     * @throws RuntimeError If resuming from the node is not supported
     */
    function resumeNode(node:AstNode, scopeLevel:Int, next:()->Void):Void {

        // Resolve last level
        final lastLevel = stack.length - 1;

        // Is last node?
        final isLastNode = (scopeLevel >= stack.length);

        // Depending on the type of node, decide what to do
        if (!isLastNode) {
            switch Type.getClass(node) {

                case NBeatDecl:
                    resumeBeatRun(cast node, scopeLevel, next);
                case NChoiceOption:
                    resumeChoiceOption(cast node, scopeLevel, next);
                case NChoiceStatement:
                    resumeChoice(cast node, scopeLevel, next);
                case NIfStatement:
                    resumeIf(cast node, scopeLevel, next);
                case NAlternative:
                    resumeAlternative(cast node, scopeLevel, next);
                case NWhenStatement:
                    resumeWhen(cast node, scopeLevel, next);
                case NCall if (isBeatCall(node, scopeLevel)):
                    resumeCall(cast node, scopeLevel, next);
                case NBeatCall:
                    resumeBeatCall(cast node, scopeLevel, next);

                case _:
                    throw new RuntimeError('Resume execution not supported from node within stack: ${Type.getClassName(Type.getClass(node))}', node.pos);
            }
        }
        else {
            switch Type.getClass(node) {

                case NCall if (!isBeatCall(node)):
                    evalCall(cast node, next);
                case NBeatCall:
                    evalBeatCall(cast node, next);
                case NChoiceStatement:
                    evalChoice(cast node, next);
                case NTextStatement:
                    evalText(cast node, next);
                case NDialogueStatement:
                    evalDialogue(cast node, next);
                case NAlternative:
                    evalAlternative(cast node, next);

                case _:
                    throw new RuntimeError('Resume execution not supported from last node: ${Type.getClassName(Type.getClass(node))}', node.pos);
            }
        }

    }

    /**
     * Resumes execution of a node body.
     *
     * @param node The node containing the body
     * @param scopeLevel The scope level to resume at
     * @param body The body to execute
     * @param next Callback to call when the body execution completes
     * @throws RuntimeError If resuming the body is not possible
     */
    function resumeNodeBody(node:AstNode, scopeLevel:Int, body:Array<AstNode>, next:()->Void) {

        // Step in scope
        final currentScope = stack[scopeLevel];

        // If no head, then this should be the bottom of the stack
        var index = 0;
        var resumeIndex = -1;
        if (currentScope.head == null && scopeLevel < stack.length - 1) {
            throw new RuntimeError('Cannot resume through a body with a no-headed scope that is not at the bottom of the stack', node.pos);
        }

        // Ensure head is within this beat body, if any
        if (currentScope.head != null) {
            index = body.indexOf(currentScope.head);
            resumeIndex = index;
            if (index == -1) {
                throw new RuntimeError('Failed to resolve head in scope when resuming through body', node.pos);
            }
        }

        // Capture the insertion context for the early-exit check below.
        // This mirrors the same check in evalNodeBody: if we are inside an
        // insertion body and its choice has already collected options, stop
        // evaluating further body nodes. Unlike evalNodeBody (whose own scope
        // is the stack top at capture time), we are resuming at scopeLevel
        // while the restored stack still holds deeper scopes above it, so we
        // must ignore those and capture the insertion enclosing THIS body.
        final currentInsertion = insertionAtOrBelow(scopeLevel);

        // Then iterate through each child node in the body
        var moveNext:()->Void = null;
        moveNext = () -> {

            if (currentInsertion != null && currentInsertion.isCollected()) {
                // Insertion's choice has collected options, stop body evaluation.
                // Same early-exit as evalNodeBody uses.
                pop();
                next();
            }
            // Check if we are in the resuming index
            else if (index != -1 && index == resumeIndex) {

                // That's the one
                final childNode = body[index];
                index++;
                final done = wrapNext(moveNext);
                resumeNode(childNode, scopeLevel + 1, done.cb);
                done.sync = false;

            }
            // Or check if we still have a node to evaluate
            else if (index < body.length) {

                // Yes, do it. The head goes to the scope currently at this level, not
                // to currentScope: picking an option that comes from an insertion
                // replaces the stack with the insertion stack, whose scopes are
                // distinct objects after a restore (same levels, restored separately).
                // Writing to the captured scope would leave the stack with a stale
                // head, and a save taken here would resume at the wrong place.
                final childNode = body[index];
                stack[scopeLevel].head = childNode;
                index++;
                final done = wrapNext(moveNext);
                evalNode(childNode, done.cb);
                done.sync = false;

            }
            else {

                // We are done, pop node scope
                // and finish that node body evaluation
                pop();
                next();
            }

        }

        // Start evaluating the body
        moveNext();

    }

    /**
     * Resumes execution of a beat.
     *
     * @param beat The beat to resume
     * @param scopeLevel The scope level to resume at
     * @param next Callback to call when the beat execution completes
     */
    function resumeBeatRun(beat:NBeatDecl, scopeLevel:Int, next:()->Void) {

        resumeNodeBody(beat, scopeLevel, beat.body, next);

    }

    /**
     * Resumes execution of a choice option.
     *
     * @param option The choice option to resume
     * @param scopeLevel The scope level to resume at
     * @param next Callback to call when the option execution completes
     */
    function resumeChoiceOption(option:NChoiceOption, scopeLevel:Int, next:()->Void) {

        resumeNodeBody(option, scopeLevel, option.body, next);

    }

    /**
     * Resumes execution of a choice
     */
    function resumeChoice(choice:NChoiceStatement, scopeLevel:Int, next:()->Void) {

        // Step in scope
        final currentScope = stack[scopeLevel];

        if (currentScope.head == null) {
            evalChoice(choice, next);
        }
        else if (currentScope.head is NChoiceOption) {
            // Only the scope pushed by choiceCallback when picking an option that
            // comes from an insertion has an option as head. Nothing else pops it:
            // pop it once the option body is done, so that the epilogues run with
            // their own beat scope on top of the stack.
            final option:NChoiceOption = cast currentScope.head;
            final popThenNext = () -> {
                pop();
                next();
            };
            if (scopeLevel + 1 < stack.length) {
                // Deeper scopes exist from restore, resume into them.
                // This skips already-executed nodes in the option body.
                resumeNodeBody(option, scopeLevel + 1, option.body, popThenNext);
            } else {
                // No deeper scopes, fresh entry into option body
                // (normal insertion pick, not a save/restore scenario)
                evalNodeBody(currentScope.beat, option, option.body, popThenNext);
            }
        }
        else if (currentScope.insertion != null && currentScope.insertion.kind == Choice) {
            // Save happened during insertion evaluation (Phase 1 of choice).
            // Resume into the insertion body instead of re-evaluating the
            // entire choice, to avoid re-running side effects.
            final insertionNode = currentScope.node;
            final insertion = currentScope.insertion;

            if (insertionNode is NBeatDecl) {
                final beat:NBeatDecl = cast insertionNode;

                // This choice's Phase 1 is only the root one if no enclosing
                // scope carries an insertion (the scope AT scopeLevel holds
                // this choice's own insertion and doesn't count). Compute it
                // now: the stack unwinds by the time the callback below runs.
                var isRootPhase1 = true;
                for (i in 0...scopeLevel) {
                    if (stack[i].insertion != null) {
                        isRootPhase1 = false;
                        break;
                    }
                }

                resumeNodeBody(beat, scopeLevel, beat.body, () -> {
                    // After insertion body completes:
                    // 1. Start with partial options from before this insertion
                    final options:Array<ChoiceOption> = insertion.parentPartialOptions != null
                        ? insertion.parentPartialOptions : [];

                    // 2. Add this insertion's collected options
                    if (insertion.options != null) {
                        for (opt in insertion.options) options.push(opt);
                    }

                    // 3. Continue Phase 1 from the next option index, then Phase 2
                    final nextIndex = insertion.parentNextOptionIndex;
                    final parentBeat = currentScope.beat;

                    final optionsDone = wrapNext(() -> presentChoice(choice, options, next));
                    // Resuming this choice's Phase 1 with a pre-filled result.
                    evalChoiceOptionsAndInsertions(parentBeat, choice, options, optionsDone.cb, nextIndex, isRootPhase1);
                    optionsDone.sync = false;
                });
            } else {
                // Fallback for unexpected node types
                while (stack.length > scopeLevel) pop();
                evalChoice(choice, next);
            }
        }
        else if (currentScope.node is NChoiceOption) {
            // Inside a choice option body that contains a nested choice
            final option:NChoiceOption = cast currentScope.node;
            resumeNodeBody(option, scopeLevel, option.body, next);
        }
        else if (currentScope.node is NBeatDecl) {
            // Inside a beat body (e.g., from a nested insertion context)
            final beat:NBeatDecl = cast currentScope.node;
            resumeNodeBody(beat, scopeLevel, beat.body, next);
        }
        else {
            throw new RuntimeError('Choice head is not a choice option', currentScope.head.pos);
        }

    }

    /**
     * Resumes execution of an if statement.
     *
     * @param ifStmt The if statement to resume
     * @param scopeLevel The scope level to resume at
     * @param next Callback to call when the if statement execution completes
     * @throws RuntimeError If resuming the if statement is not possible
     */
    function resumeIf(ifStmt:NIfStatement, scopeLevel:Int, next:()->Void) {

        // Step in scope
        final currentScope = stack[scopeLevel];

        // Ensure there is a head
        if (currentScope.head == null) {
            throw new RuntimeError('Failed to resolve head in scope when resuming through condition', ifStmt.pos);
        }

        // Check if scope head is part of then or else branch
        final isTrue = ifStmt.thenBranch.body.indexOf(currentScope.head) != -1;

        // Resolve the branch from that
        final branch = isTrue ? ifStmt.thenBranch : ifStmt.elseBranch;

        if (branch != null && branch.body.length > 0) {
            resumeNodeBody(branch, scopeLevel, branch.body, next);
        }
        else {
            throw new RuntimeError('Failed to resume condition: invalid scope', ifStmt.pos);
        }

    }

    /**
     * Resumes execution of a when block, inside the rule that was playing. The
     * history was recorded when the rule started, so nothing is selected again.
     *
     * @param when The when statement to resume
     * @param scopeLevel The scope level to resume at
     * @param next Callback to call when execution completes
     */
    function resumeWhen(when:NWhenStatement, scopeLevel:Int, next:()->Void) {

        final currentScope = stack[scopeLevel];

        if (currentScope.head is NWhenRule) {
            // Only the scope pushed to play a rule brought by an insertion has a rule
            // as head. Pop it once the rule body is done, so that the epilogues run
            // with their own beat scope on top of the stack.
            final rule:NWhenRule = cast currentScope.head;
            final popThenNext = () -> {
                pop();
                next();
            };
            if (scopeLevel + 1 < stack.length) {
                // Deeper scopes from a restore: the rule was already recorded as played
                resumeNodeBody(rule, scopeLevel + 1, rule.body, popThenNext);
            }
            else {
                recordWhenRulePlayed(rule);
                evalNodeBody(currentScope.beat, rule, rule.body, popThenNext);
            }
            return;
        }

        if (currentScope.insertion != null && currentScope.insertion.kind == When && currentScope.node is NBeatDecl) {
            // Saved while an inserted beat was running, before its when block handed
            // its rules: resume that beat, then go on collecting from where it was
            final insertion = currentScope.insertion;
            final beat:NBeatDecl = cast currentScope.node;
            // The stack unwinds by the time the callback runs: find the owner now
            final owner = collectingWhenInsertion(scopeLevel - 1);
            resumeNodeBody(beat, scopeLevel, beat.body, () -> {
                final candidates:Array<WhenCandidate> = insertion.parentPartialRules != null ? insertion.parentPartialRules : [];
                if (insertion.rules != null) {
                    for (candidate in insertion.rules) candidates.push(candidate);
                }
                final stopAtFirst = owner != null ? owner.whenFirst : when.strategy == 'first';
                final salient = owner != null ? owner.whenSalient : when.strategy == null;
                final done = wrapNext(() -> finishWhenCollection(when, candidates, owner, next));
                collectWhenRules(when, candidates, insertion.parentNextRuleIndex, stopAtFirst, salient, owner, done.cb);
                done.sync = false;
            });
            return;
        }

        if (currentScope.node is NBeatDecl) {
            // The scope of a beat inserted by one of the rules: on the way to a rule
            // brought by a cascade of insertions, or back from it. Go on with that beat.
            final beat:NBeatDecl = cast currentScope.node;
            resumeNodeBody(beat, scopeLevel, beat.body, next);
            return;
        }

        if (currentScope.head == null) {
            throw new RuntimeError('Failed to resolve head when resuming when block', when.pos);
        }

        for (rule in when.rules) {
            if (rule.body.indexOf(currentScope.head) != -1) {
                resumeNodeBody(rule, scopeLevel, rule.body, next);
                return;
            }
        }

        throw new RuntimeError('Failed to resume when block: head not found in any rule', when.pos);

    }

    /**
     * Resumes execution of an alternative block.
     *
     * @param alt The alternative node to resume
     * @param scopeLevel The scope level to resume at
     * @param next Callback to call when execution completes
     */
    function resumeAlternative(alt:NAlternative, scopeLevel:Int, next:()->Void) {

        final currentScope = stack[scopeLevel];

        if (currentScope.head == null) {
            throw new RuntimeError('Failed to resolve head when resuming alternative', alt.pos);
        }

        // Find which item block contains the head
        for (i in 0...alt.items.length) {
            final item = alt.items[i];
            if (item.body.indexOf(currentScope.head) != -1) {
                // A shuffle continues with the items not played yet, in the saved order
                final order = currentScope.shuffle;
                final position = order != null ? order.indexOf(i) : -1;
                if (alt.mode == Shuffle && position != -1) {
                    resumeNodeBody(item, scopeLevel, item.body, () -> {
                        evalShuffledItems(alt, order, position + 1, next);
                    });
                }
                else {
                    resumeNodeBody(item, scopeLevel, item.body, next);
                }
                return;
            }
        }

        throw new RuntimeError('Failed to resume alternative: head not found in any item', alt.pos);

    }

    /**
     * Resumes execution of a beat call.
     *
     * @param call The call node to resume
     * @param scopeLevel The scope level to resume at
     * @param next Callback to call when the call execution completes
     * @throws RuntimeError If resuming the call is not possible
     */
    function resumeCall(call:NCall, scopeLevel:Int, next:()->Void) {

        // If target is a simple identifier, it might be a nested beat call
        // (resolved lexically from the call's position, like evalCall)
        final resolvedRef = resolveBeatRefFromCall(call);
        if (resolvedRef != null) {
            resumeBeatRun(resolvedRef.beat, scopeLevel, next);
            return;
        }

        throw new RuntimeError('Cannot resume through a function call that is not at the bottom of the stack', call.pos);

    }

    /**
     * Resumes execution through a dynamic beat call statement (beat(expr)).
     * The restored child scope already knows which beat it was running
     * (restored by node id), so no expression re-evaluation is needed.
     *
     * @param call The beat call node to resume
     * @param scopeLevel The scope level to resume at
     * @param next Callback to call when the call execution completes
     */
    function resumeBeatCall(call:NBeatCall, scopeLevel:Int, next:()->Void) {

        if (scopeLevel >= 0 && scopeLevel < stack.length && stack[scopeLevel].node is NBeatDecl) {
            resumeBeatRun(cast stack[scopeLevel].node, scopeLevel, next);
            return;
        }

        throw new RuntimeError('Cannot resume through a beat call that is not at the bottom of the stack', call.pos);

    }

    /**
     * Restores the execution stack from saved data.
     *
     * @param savedStack The saved stack data
     * @param savedInsertions The saved insertions map (keyed by insertion ID)
     * @return True if the stack was restored successfully, false otherwise
     */
    function restoreStack(savedStack:Array<SaveDataScope>, ?savedInsertions:Dynamic<SaveDataInsertion>, ?restoredInsertions:Map<Int, RuntimeInsertion>):Bool {

        final result:Array<RuntimeScope> = [];
        if (restoredInsertions == null) restoredInsertions = new Map<Int, RuntimeInsertion>();

        var i = savedStack.length - 1;
        while (i >= 0) {
            final scope = restoreScopeItem(savedStack[i], savedInsertions, restoredInsertions);
            if (scope == null) return false;
            result.push(scope);
            i--;
        }

        // Add the items in the actual stack (reverse order, push() assigns IDs)
        i = result.length - 1;
        while (i >= 0) {
            push(result[i]);
            i--;
        }

        return true;

    }

    /**
     * Restores a single scope from saved data, including its insertion reference.
     * Used by both restoreStack() (for the main stack) and restoreInsertion() (for insertion stacks).
     *
     * @param savedScope The saved scope data
     * @param savedInsertions The saved insertions map
     * @param restoredInsertions Cache of already-restored insertions (for circular reference handling)
     * @return The restored scope, or null if restoration failed
     */
    function restoreScopeItem(
        savedScope:SaveDataScope,
        savedInsertions:Dynamic<SaveDataInsertion>,
        restoredInsertions:Map<Int, RuntimeInsertion>
    ):RuntimeScope {

        final beat = restoreBeat(savedScope.beat);
        if (beat == null) return null;

        final savedBeatId = NodeId.fromString(savedScope.beat.id);

        final savedNode = savedScope.node;
        final node:AstNode = if (savedNode != null) {
            restoreNode(savedNode, savedBeatId, beat);
        } else {
            null;
        }
        if (savedNode != null && node == null) return null;

        final beats:Array<NBeatDecl> = [];
        if (savedScope.beats != null) {
            for (savedBeat in savedScope.beats) {
                final beatInScope = restoreBeat(savedBeat);
                if (beatInScope == null) return null;
                beats.push(beatInScope);
            }
        }

        final savedState = savedScope.state;
        final state:RuntimeState = savedState != null ? restoreState(null, savedScope.state) : null;

        final savedHead = savedScope.head;
        final head:AstNode = if (savedHead != null) {
            restoreNode(savedHead, savedBeatId, beat);
        } else {
            null;
        }
        if (savedHead != null && head == null) return null;

        // Restore insertion reference
        var insertion:RuntimeInsertion = null;
        if (savedScope.insertion != null && savedInsertions != null) {
            insertion = restoreInsertion(savedScope.insertion, savedInsertions, restoredInsertions);
        }

        // Restore captured scope chain (closure of a ref-invoked beat)
        var captured:Array<RuntimeScope> = null;
        if (savedScope.captured != null) {
            captured = [];
            for (savedCaptured in savedScope.captured) {
                final capturedScope = restoreScopeItem(savedCaptured, savedInsertions, restoredInsertions);
                if (capturedScope == null) return null;
                captured.push(capturedScope);
            }
        }

        // Restore the order of a running shuffle alternative. It is dropped if it
        // doesn't match the alternative anymore (script changed since the save):
        // only the current item then finishes, like with saves made before it was stored.
        var shuffle:Array<Int> = null;
        if (savedScope.shuffle != null && node is NBlock) {
            shuffle = restoreShuffleOrder(savedScope.shuffle, cast node);
        }

        return ({
            beat: beat,
            node: node,
            state: state,
            beats: beats,
            head: head,
            insertion: insertion,
            captured: captured,
            shuffle: shuffle
        } : RuntimeScope);

    }

    /**
     * Restores a RuntimeInsertion from serialized data.
     * Uses a cache to handle circular references (insertion.stack contains scopes that reference the same insertion).
     *
     * @param insertionId The insertion ID to restore
     * @param savedInsertions The saved insertions map
     * @param restoredInsertions Cache of already-restored insertions
     * @return The restored insertion, or null if not found
     */
    function restoreInsertion(
        insertionId:Int,
        savedInsertions:Dynamic<SaveDataInsertion>,
        restoredInsertions:Map<Int, RuntimeInsertion>
    ):RuntimeInsertion {

        // Check cache first (handles circular references and deduplication)
        if (restoredInsertions.exists(insertionId)) {
            return restoredInsertions.get(insertionId);
        }

        final key:String = Std.string(insertionId);
        final saved:SaveDataInsertion = Reflect.field(savedInsertions, key);
        if (saved == null) return null;

        // Resolve origin NInsertion node (may be null if script was modified)
        var origin:NInsertion = null;
        if (saved.origin != null) {
            final nodeId = NodeId.fromString(saved.origin.id);
            final node = lens.getNodeById(nodeId);
            if (node != null && node.type() == saved.origin.type) {
                origin = cast node;
            }
        }

        // Create and cache BEFORE restoring stack/options (breaks circular refs)
        final insertion = new RuntimeInsertion(insertionId, origin);
        restoredInsertions.set(insertionId, insertion);

        // Update nextInsertionId to avoid collisions with future insertions
        if (insertionId >= nextInsertionId) {
            nextInsertionId = insertionId + 1;
        }

        // Restore choice options
        if (saved.options != null) {
            insertion.options = [];
            for (savedOpt in saved.options) {
                final opt = restoreChoiceOption(savedOpt, savedInsertions, restoredInsertions);
                if (opt != null) insertion.options.push(opt);
            }
        }

        // Restore the insertion's own stack (NOT pushed via push(), matching runtime behavior)
        if (saved.stack != null) {
            insertion.stack = [];
            for (savedScope in saved.stack) {
                final scope = restoreScopeItem(savedScope, savedInsertions, restoredInsertions);
                if (scope != null) insertion.stack.push(scope);
            }
        }

        // Restore partial Phase 1 state (for save/restore during insertion evaluation)
        if (saved.parentPartialOptions != null) {
            insertion.parentPartialOptions = [];
            for (savedOpt in saved.parentPartialOptions) {
                final opt = restoreChoiceOption(savedOpt, savedInsertions, restoredInsertions);
                if (opt != null) insertion.parentPartialOptions.push(opt);
            }
            insertion.parentNextOptionIndex = saved.parentNextOptionIndex != null ? saved.parentNextOptionIndex : 0;
        }

        // When rules (insertions in when blocks)
        if (saved.kind == "when") {
            insertion.kind = When;
        }
        if (saved.rules != null) {
            insertion.rules = restoreWhenCandidates(saved.rules, savedInsertions, restoredInsertions);
        }
        if (saved.parentPartialRules != null) {
            insertion.parentPartialRules = restoreWhenCandidates(saved.parentPartialRules, savedInsertions, restoredInsertions);
            insertion.parentNextRuleIndex = saved.parentNextRuleIndex != null ? saved.parentNextRuleIndex : 0;
        }
        insertion.whenFirst = saved.whenFirst == true;
        insertion.whenSalient = saved.whenSalient == true;

        return insertion;

    }

    /**
     * Restores collected when rules. A rule that can't be found anymore (the script
     * changed since the save) is left out.
     */
    function restoreWhenCandidates(
        saved:Array<SaveDataWhenRule>,
        savedInsertions:Dynamic<SaveDataInsertion>,
        restoredInsertions:Map<Int, RuntimeInsertion>
    ):Array<WhenCandidate> {

        final result:Array<WhenCandidate> = [];
        for (savedRule in saved) {
            final node = savedRule.node != null ? lens.getNodeById(NodeId.fromString(savedRule.node.id)) : null;
            if (node == null || node.type() != savedRule.node.type || !(node is NWhenRule)) continue;
            result.push({
                rule: cast node,
                eligible: savedRule.eligible == true,
                insertion: savedRule.insertion != null ? restoreInsertion(savedRule.insertion, savedInsertions, restoredInsertions) : null
            });
        }
        return result;

    }

    /**
     * Restores a ChoiceOption from serialized data.
     *
     * @param saved The saved choice option data
     * @param savedInsertions The saved insertions map
     * @param restoredInsertions Cache of already-restored insertions
     * @return The restored choice option, or null if node resolution failed
     */
    function restoreChoiceOption(
        saved:SaveDataChoiceOption,
        savedInsertions:Dynamic<SaveDataInsertion>,
        restoredInsertions:Map<Int, RuntimeInsertion>
    ):ChoiceOption {

        // Resolve the NChoiceOption AST node
        var node:NChoiceOption = null;
        if (saved.node != null) {
            final nodeId = NodeId.fromString(saved.node.id);
            final astNode = lens.getNodeById(nodeId);
            if (astNode != null && astNode.type() == saved.node.type) {
                node = cast astNode;
            }
        }

        // Restore text tags
        var tags:Array<TextTag> = null;
        if (saved.tags != null) {
            tags = [for (t in saved.tags) ({
                closing: t.closing == true,
                value: t.value,
                offset: t.offset
            } : TextTag)];
        }

        // Restore linked insertion
        var insertion:RuntimeInsertion = null;
        if (saved.insertion != null && savedInsertions != null) {
            insertion = restoreInsertion(saved.insertion, savedInsertions, restoredInsertions);
        }

        return ({
            text: saved.text,
            tags: tags,
            enabled: saved.disabled != true,
            node: node,
            insertion: insertion
        } : ChoiceOption);

    }

    /**
     * Finds the top-level beat to resume from if stack restoration fails.
     *
     * @param savedStack The saved stack data
     * @return The beat to resume from, or null if none can be found
     */
    function restoreBeatToResume(savedStack:Array<SaveDataScope>):NBeatDecl {

        var beat:NBeatDecl = null;

        if (savedStack.length > 0) {
            final savedScope = savedStack[0];
            beat = restoreBeat(savedScope.beat);

            // Ensure we get the top level beat from what has been resolved
            if (beat != null) {
                var parentBeat = beat;
                do {
                    parentBeat = lens.getFirstParentOfType(parentBeat, NBeatDecl);
                    if (parentBeat != null) {
                        beat = parentBeat;
                    }
                }
                while (parentBeat != null);
            }
        }

        return beat;

    }

    /**
     * Restores a node from a saved reference.
     *
     * @param savedNode The saved node reference
     * @param savedBeatId The ID of the beat in the saved data
     * @param beat The restored beat
     * @return The restored node, or null if it couldn't be found
     */
    function restoreNode(savedNode:SaveDataNode, savedBeatId:NodeId, beat:NBeatDecl):AstNode {

        // Resolve beat id offset, if any
        final sectionOffset = beat.id.section - savedBeatId.section;

        // Get node id
        var nodeId = NodeId.fromString(savedNode.id);

        // Check if that node id is actually the same as the beat id
        if (nodeId == savedBeatId) {
            // If so, return the resolved beat!
            return beat;
        }

        // From offset, find a the up to date target node id
        nodeId.section += sectionOffset;

        // Try resolve the node from that
        final node = lens.getNodeById(nodeId);
        if (node != null && node.type() == savedNode.type) {
            return cast node;
        }

        return null;

    }

    /**
     * Restores a beat from a saved reference.
     *
     * @param beatRef The saved beat reference
     * @return The restored beat, or null if it couldn't be found
     */
    function restoreBeat(beatRef:SaveDataBeat):NBeatDecl {

        return lens.findBeatByPathFromNode(beatRef.path, script);

    }

    /**
     * Restores a state from saved data.
     *
     * @param state The state to restore into, or null to create a new one
     * @param data The saved state data
     * @return The restored state
     */
    function restoreState(state:RuntimeState, data:SaveDataState):RuntimeState {

        final fields = restoreFields(state?.fields ?? null, data);

        if (state == null) {
            state = new RuntimeState(this, null, fields, null);
        }

        return state;

    }

    /**
     * Restores characters from saved data.
     *
     * @param data The saved character data
     */
    function restoreCharacters(data:Dynamic<SaveDataCharacter>):Void {

        for (name in Reflect.fields(data)) {
            final characterData:SaveDataCharacter = Reflect.field(data, name);
            if (topLevelCharacters.exists(name)) {
                restoreCharacter(topLevelCharacters.get(name), characterData);
            }
            else {
                // Character no longer exists in script, create it?
                final newCharacter = restoreCharacter(null, characterData);
                topLevelCharacters.set(name, newCharacter);
            }
        }

    }

    /**
     * Restores node states from saved data.
     *
     * @param data The saved node state data
     */
    function restoreNodeStates(data:Dynamic<SaveDataState>):Void {

        // Only changed fields are saved (like the top level state). The top level state is
        // initialized before the restore applies its changes, a node state is not: rebuild
        // it from the persistent state declarations of its node first, then apply changes.
        final declarationsByNode:Map<String, Array<NStateDecl>> = new Map();
        for (decl in lens.getNodesOfType(NStateDecl, true)) {
            if (decl.temporary) continue;
            final parent = lens.getParentNode(decl);
            if (parent == null || !(parent is AstNode)) continue;
            final key = (cast parent:AstNode).id.toString();
            if (!declarationsByNode.exists(key)) declarationsByNode.set(key, []);
            declarationsByNode.get(key).push(decl);
        }

        for (idStr in Reflect.fields(data)) {
            final id = NodeId.fromString(idStr);
            final stateData:SaveDataState = Reflect.field(data, idStr);

            final declarations = declarationsByNode.get(idStr);
            var nodeState:RuntimeState = null;
            if (declarations != null) {
                // Same fields type as the saved one (custom fields objects keep their type)
                final fields:Any = stateData?.type != null ? Objects.createFields(this, stateData.type, declarations[0]) : null;
                nodeState = new RuntimeState(this, declarations[0], fields, null);
                for (decl in declarations) {
                    for (field in decl.fields) {
                        if (isOriginalScriptExpression(field.value)) {
                            final value = evaluateExpression(field.value);
                            Objects.setField(this, nodeState.fields, field.name, value);
                            Objects.setField(this, nodeState.originalFields, field.name, snapshotOriginalValue(value));
                        }
                    }
                }
                restoreState(nodeState, stateData);
            }
            else {
                nodeState = restoreState(null, stateData);
            }
            nodeStates.set(id, nodeState);
        }

    }

    /**
     * Restores a character from saved data.
     *
     * @param character The character to restore into, or null to create a new one
     * @param data The saved character data
     * @return The restored character
     */
    function restoreCharacter(character:RuntimeCharacter, data:SaveDataCharacter):RuntimeCharacter {

        final fields = restoreFields(character?.fields ?? null, data);

        if (character == null) {
            character = new RuntimeCharacter(this, null, fields, null);
        }

        return character;

    }

    /**
     * Restores fields from saved data.
     *
     * @param target The target object to restore into, or null to create a new one
     * @param savedFields The saved field data
     * @return The object with restored fields
     */
    function restoreFields(target:Any, savedFields:SaveDataFields):Any {
        if (savedFields == null || savedFields.fields == null) return target;

        if (target == null) {
            target = Objects.createFields(this, savedFields.type);
        }

        final data = savedFields.fields;

        if (Objects.isFields(target)) {
            for (key in Reflect.fields(data)) {
                Objects.setField(this, target, key, restoreValue(Reflect.field(data, key)));
            }
        }
        else {
            // For plain objects
            for (field in Reflect.fields(data)) {
                Reflect.setField(target, field, restoreValue(Reflect.field(data, field)));
            }
        }

        return target;
    }

    /**
     * Restores a value from its saved form.
     * Handles recursive restoration of objects and arrays.
     *
     * @param value The saved value
     * @return The restored value
     */
    function restoreValue(value:Any):Any {
        if (value == null) {
            return null;
        }

        // Handle primitive types
        if (Std.isOfType(value, String) ||
            Std.isOfType(value, Float) ||
            Std.isOfType(value, Int) ||
            Std.isOfType(value, Bool)) {
            return value;
        }

        // Handle arrays
        if (Arrays.isArray(value)) {
            final len = Arrays.arrayLength(value);
            final arr = Arrays.createArray();
            for (i in 0...len) {
                Arrays.arrayPush(arr, restoreValue(Arrays.arrayGet(value, i)));
            }
            return arr;
        }

        // Handle beat references (marked with type == "$beatRef")
        if (Reflect.field(value, "type") == "$beatRef") {
            final savedRef:SaveDataBeatRef = cast value;
            final beat = restoreBeat(savedRef.beat);
            if (beat == null) return null;
            var chain:Array<RuntimeScope> = [];
            if (savedRef.stack != null) {
                final savedInsertions:Dynamic<SaveDataInsertion> = _restoreSavedInsertions != null ? _restoreSavedInsertions : {};
                final cache = _restoreInsertionsCache != null ? _restoreInsertionsCache : new Map<Int, RuntimeInsertion>();
                for (savedScope in savedRef.stack) {
                    final scope = restoreScopeItem(savedScope, savedInsertions, cache);
                    if (scope == null) {
                        // Captured scope could not be restored:
                        // degrade to a chainless reference
                        chain = [];
                        break;
                    }
                    chain.push(scope);
                }
            }
            return new RuntimeBeatRef(beat, chain);
        }

        // Handle character references (marked with type == "$characterRef")
        if (Reflect.field(value, "type") == "$characterRef") {
            final savedCharacterRef:SaveDataCharacterRef = cast value;
            final character = topLevelCharacters.get(savedCharacterRef.name);
            if (character == null) return null;
            if (character.characterRef == null) {
                character.characterRef = new RuntimeCharacterRef(savedCharacterRef.name, character);
            }
            return character.characterRef;
        }

        return restoreFields(null, value);
    }

    /**
     * Initializes top-level functions available to the script.
     * This includes built-in functions and any user-provided functions.
     *
     * @param functions Optional map of additional functions to make available
     */
    function bindFunctions(functions:FunctionsMap) {

        this.builtins = new Functions(this);
        builtins.bindAll(topLevelFunctions);

        if (functions != null) {
            // FunctionsMap is a DynamicAccess (bindings that pass an anon object:
            // JS object, Lua table, Python _hx_AnonObject) or a StringMap (bindings
            // that build a Haxe map: JVM/C#/C++/CLI). The `loreline_functions_map_dynamic_access`
            // define picks the matching type per build, so this single loop compiles
            // to the right iteration on every target.
            for (key => func in functions) {
                registerTopLevelFunction(key, func);
            }
        }

        // Helpers only come from built-ins and host functions: on the root interpreter,
        // script functions are declared after this point, so they never become helpers
        refreshFunctionHelpers();

        // Functions declared in the script that were already parsed by the root
        // interpreter (a child gets its own closures, bound to itself)
        for (func in context.scriptFunctions) {
            bindScriptFunction(func);
        }

        // Functions declared without a body that the host doesn't provide
        for (name in context.missingExternalFunctions) {
            if (!topLevelFunctions.exists(name)) {
                topLevelFunctions.set(name, missingExternalFunction(name));
            }
        }

    }

    /**
     * Rebuilds the string/array/map/beat helper tables from the top level functions.
     */
    function refreshFunctionHelpers() {

        for (key => func in topLevelFunctions) {
            if (StringTools.startsWith(key, "string_"))
                stringHelpers.set(key.substr(7), func);
            else if (StringTools.startsWith(key, "array_"))
                arrayHelpers.set(key.substr(6), func);
            else if (StringTools.startsWith(key, "map_"))
                mapHelpers.set(key.substr(4), func);
            else if (StringTools.startsWith(key, "beat_"))
                beatHelpers.set(key.substr(5), func);
        }

    }

    /**
     * Executes a parsed script function declaration with a lorscript interpreter
     * bound to this interpreter, and registers the resulting closure.
     */
    function bindScriptFunction(func:ScriptFunction) {

        final interp = new loreline.lorscript.Interp(this);
        final value:Dynamic = interp.execute(func.ast);
        topLevelFunctions.set(func.name, value);

    }

    /**
     * Registers a single host-provided function under `key`.
     *
     * Host functions registered via the public API are documented to receive
     * `(interpreter, args)`. The core calls functions with the script arguments
     * spread positionally (like built-ins), so on bindings without a native
     * adapter we wrap each one to re-collect those into an array and prepend the
     * interpreter. Bindings with their own adapter (JVM/C#/C++) don't set the
     * `loreline_auto_wrap_functions` define and store the function as-is.
     */
    function registerTopLevelFunction(key:String, func:Any) {
        #if loreline_auto_wrap_functions
        final userFunc = func;
        topLevelFunctions.set(key, VarArgs.make(args -> {
            // Character and beat references cross to hosts as marker objects
            final hostArgs = [for (arg in args) hostValueOf(arg)];
            return Reflect.callMethod(null, userFunc, [this, hostArgs]);
        }));
        #else
        topLevelFunctions.set(key, func);
        #end
    }

    function initializeStringLiteralProcessors(processors:Array<(str:NStringLiteral) -> NStringLiteral>) {
        // Register the built-in plural pipe processor
        stringLiteralProcessors.push(str -> pluralPipeProcess(str));
        // Add any user-provided processors
        if (processors != null) {
            for (p in processors) {
                stringLiteralProcessors.push(p);
                context.userStringProcessors = true;
            }
        }
    }

    /**
     * The function that stands for a function declared without a body when the
     * host doesn't provide it: calling it is an error, at the position of the
     * call (see callFunctionValue).
     */
    static function missingExternalFunction(name:String):Any {
        return VarArgs.make(args -> {
            throw RuntimeError.of(I18n.text('{name}() is declared without a body, so the app running the story must provide it', {name: name}));
        });
    }

    function initializeTopLevelFunction(func:NFunctionDecl) {

        if (func.name != null) {
            if (func.external) {
                // Provided by the host, or an error when called
                if (!topLevelFunctions.exists(func.name)) {
                    context.missingExternalFunctions.push(func.name);
                    topLevelFunctions.set(func.name, missingExternalFunction(func.name));
                    refreshFunctionHelpers();
                }
            }
            else {
                final codeToLorscript = new CodeToLorscript();
                try {
                    final expr = codeToLorscript.process(func.code);
                    #if loreline_debug_functions
                    final offsets = @:privateAccess codeToLorscript.posOffsets;
                    trace('\n'+func.code);
                    trace('\n'+expr);
                    trace(offsets.length + ' / ' + expr.uLength());
                    trace(offsets.join(" "));
                    var chars = [];
                    var origChars = [];
                    for (i in 0...expr.uLength()) {
                        chars.push(expr.uCharAt(i).replace("\n", " "));
                        origChars.push(func.code.uCharAt(i - offsets[i]).replace("\n", " "));
                    }
                    trace(origChars.join(" "));
                    trace(chars.join(" "));
                    #end
                    final parser = new loreline.lorscript.Parser();
                    parser.allowJSON = true;
                    parser.allowTypes = true;
                    final scriptFunction:ScriptFunction = {
                        name: func.name,
                        ast: parser.parseString(expr)
                    };
                    context.scriptFunctions.push(scriptFunction);
                    bindScriptFunction(scriptFunction);
                }
                catch (e:Any) {
                    #if loreline_debug_functions
                    trace(codeToLorscript.output.toString());
                    #end
                    throw RuntimeError.of(I18n.text('Failed to parse function code: {error}', {error: e}), func.pos);
                }
            }
        }
        else {
            throw RuntimeError.of(I18n.text('A function outside a beat must have a name'), func.pos);
        }

    }

    /**
     * Wraps a callback function to control whether it executes synchronously or asynchronously.
     * This is crucial for managing the execution flow of the script.
     *
     * @param cb The callback to wrap
     * @return An EvalNext object controlling the callback's execution
     */
    function wrapNext(cb:()->Void):EvalNext {

        final wrapped = new EvalNext();

        wrapped.sync = true;

        wrapped.cb = () -> {
            // Callbacks handed out before a dispose must not move the playhead anymore
            if (disposed) return;
            if (wrapped.sync) {
                if (syncCallbacks == null) {
                    syncCallbacks = [];
                }
                syncCallbacks.push(wrapped.cb);
            }
            else {
                cb();
                flush();
                wrapped.cb = null;
                if (finishTrigger == wrapped) {
                    finish();
                }
            }
        };

        return wrapped;

    }

    /**
     * Flushes all pending synchronous callbacks.
     * This ensures that all pending operations are completed before continuing.
     */
    function flush() {

        if (flushing) return;
        flushing = true;

        try {
            if (syncCallbacks != null) {
                while (syncCallbacks.length > 0) {

                    // Flush next synchronous callback to execute,
                    // and allow to stack new callbacks that may
                    // be triggered from that parent callback
                    var cb = syncCallbacks.shift();
                    var prevSyncCallbacks = syncCallbacks;
                    syncCallbacks = null;

                    cb();

                    // If new callbacks were added during execution,
                    // they get prepended to the existing queue
                    if (syncCallbacks != null) {
                        var i = syncCallbacks.length - 1;
                        while (i >= 0) {
                            prevSyncCallbacks.unshift(syncCallbacks[i]);
                            i--;
                        }
                    }
                    syncCallbacks = prevSyncCallbacks;
                }
            }
        }
        catch (e:Any) {
            flushing = false;
            throw e;
        }

        flushing = false;

    }

    /**
     * Pops the top scope from the execution stack.
     *
     * @return True if a scope was popped, false if the stack was already empty
     */
    function pop():Bool {

        if (stack.length > 0) {
            stack.pop();
            return true;
        }

        return false;

    }

    /**
     * Pushes a new scope onto the execution stack.
     *
     * @param scope The scope to push
     */
    function push(scope:RuntimeScope):Void {

        scope.id = nextScopeId++;
        stack.push(scope);

    }

    /**
     * Initializes a top-level state declaration.
     * Evaluates all fields and stores their values.
     *
     * @param state The state declaration to initialize
     * @throws RuntimeError If the state is marked as temporary
     */
    function initializeTopLevelState(state:NStateDecl) {

        // Top level states cannot be temporary
        if (state.temporary) {
            throw RuntimeError.of(I18n.text('new state can only be used inside a beat'), state.pos);
        }

        // Evaluate state values
        for (field in state.fields) {
            final evaluated = evaluateExpression(field.value);
            Objects.setField(this, topLevelState.fields, field.name, evaluated);
            if (isOriginalScriptExpression(field.value)) {
                Objects.setField(this, topLevelState.originalFields, field.name, snapshotOriginalValue(evaluated));
            }
        }

    }

    /**
     * Initializes a top-level beat declaration.
     * Registers the beat in the top-level beats map.
     *
     * @param beat The beat declaration to initialize
     * @throws RuntimeError If a beat with the same name already exists
     */
    function initializeTopLevelBeat(beat:NBeatDecl) {

        // Look for duplicate entries
        if (topLevelBeats.exists(beat.name)) {
            throw RuntimeError.of(I18n.text('Duplicate top level beat: {name}', {name: beat.name}), beat.pos);
        }

        // Create new beat entry in mapping
        topLevelBeats.set(beat.name, beat);

    }

    /**
     * Initializes a top-level character declaration.
     * Creates a new character state and evaluates all fields.
     *
     * @param character The character declaration to initialize
     * @throws RuntimeError If a character with the same name already exists
     */
    function initializeTopLevelCharacter(character:NCharacterDecl) {

        // Look for duplicate entries
        if (topLevelCharacters.exists(character.name)) {
            throw RuntimeError.of(I18n.text('Duplicate top level character: {name}', {name: character.name}), character.pos);
        }

        // Create new character state
        final characterState = new RuntimeCharacter(this, character, null, null);
        topLevelCharacters.set(character.name, characterState);

        // Evaluate character values
        for (field in character.fields) {
            final evaluated = evaluateExpression(field.value);
            Objects.setField(this, characterState.fields, field.name, evaluated);
            if (isOriginalScriptExpression(field.value)) {
                Objects.setField(this, characterState.originalFields, field.name, snapshotOriginalValue(evaluated));
            }
        }

    }

    /**
     * Initializes a state declaration within a scope.
     * Evaluates all fields and stores their values.
     *
     * @param state The state declaration to initialize
     * @param scope The scope in which to initialize the state
     */
    function initializeState(state:NStateDecl, scope:RuntimeScope) {

        var runtimeState:RuntimeState = null;
        if (state.temporary) {
            if (scope.state == null) {
                scope.state = new RuntimeState(this, state, null, null);
            }
            runtimeState = scope.state;
        }
        else {
            runtimeState = nodeStates.get(scope.node.id);
            if (runtimeState == null) {
                runtimeState = new RuntimeState(this, state, null, null);
                nodeStates.set(scope.node.id, runtimeState);
            }
        }

        // Evaluate state values
        for (field in state.fields) {
            if (!Objects.fieldExists(this, runtimeState.fields, field.name)) {
                final evaluated = evaluateExpression(field.value);
                Objects.setField(this, runtimeState.fields, field.name, evaluated);
                if (!state.temporary && isOriginalScriptExpression(field.value)) {
                    Objects.setField(this, runtimeState.originalFields, field.name, snapshotOriginalValue(evaluated));
                }
            }
        }

    }

    /**
     * Evaluates transition/insertion/call arguments in the caller scope and
     * checks arity against the target beat's declared parameters.
     * Returns the evaluated values, or null when there are no arguments.
     *
     * @param beat The target beat
     * @param args The argument expressions, if any
     * @param pos Position used to report arity errors
     */
    function evaluateBeatArgs(beat:NBeatDecl, args:Null<Array<NExpr>>, pos:Position):Null<Array<Any>> {

        if (args == null || args.length == 0) return null;

        final numParams = beat.params != null ? beat.params.length : 0;
        if (numParams == 0) {
            throw RuntimeError.of(I18n.text('Beat {name} takes no arguments, got {count}', {name: beat.name, count: args.length}), pos);
        }
        if (args.length > numParams) {
            throw RuntimeError.of(I18n.text('Beat {name} expects at most {args}, got {count}', {name: beat.name, args: I18n.count(numParams, '{n} argument', '{n} arguments'), count: args.length}), pos);
        }

        return [for (arg in args) evaluateExpression(arg)];

    }

    /**
     * Seeds beat parameters as beat-scoped temporary state on the given scope.
     * Missing arguments get their default value (evaluated now, in the new
     * scope, so defaults can read outer state), or null.
     *
     * @param scope The freshly pushed scope of the beat being run
     * @param beat The beat being run
     * @param values Evaluated argument values, or null
     */
    function seedBeatParams(scope:RuntimeScope, beat:NBeatDecl, values:Null<Array<Any>>):Void {

        final params = beat.params;
        if (params == null || params.length == 0) return;

        if (scope.state == null) {
            scope.state = new RuntimeState(this, beat, null, null);
        }

        for (i in 0...params.length) {
            final param = params[i];
            var value:Any = null;
            if (values != null && i < values.length) {
                value = values[i];
            }
            else if (param.defaultValue != null) {
                value = evaluateExpression(param.defaultValue);
            }
            Objects.setField(this, scope.state.fields, param.name, value);
        }

    }

    /**
     * Finishes script execution and calls the finish handler.
     */
    function finish():Void {

        finishTrigger = null;

        if (isRoot()) {
            finished = true;
        }
        else {
            // A finished child is not part of saves anymore
            context.children.remove(this);
        }

        if (handleFinish != null) {
            handleFinish(this);
        }

    }

    /**
     * Transitions to a new beat, clearing the current execution stack.
     *
     * @param beat The beat to transition to
     */
    function transitionToBeat(beat:NBeatDecl, ?argValues:Array<Any>, ?capturedChain:Array<RuntimeScope>) {

        // Clear stack and temporary states
        // (arguments, if any, were evaluated by the caller before this)
        while (pop()) {};

        // Reset scope id (the insertion id is not reset: it is shared
        // with the other interpreters of the context, which may still use theirs)
        nextScopeId = 1;

        // Clear pending choice options and dialogue
        pendingChoiceOptions = null;
        pendingDialogue = null;
        _choiceEvalTexts.resize(0);
        _choiceEvalEnabled.resize(0);

        // Run beat
        final done = wrapNext(finish);

        // We now consider that finishing this beat
        // execution chain is the finish trigger
        finishTrigger = done;

        evalBeatRun(beat, done.cb, argValues, capturedChain);
        done.sync = false;

    }

    /**
     * Evaluates a node, dispatching to the appropriate handler based on node type.
     *
     * @param node The node to evaluate
     * @param next Callback to call when evaluation completes
     * @throws RuntimeError If the node type is not supported
     */
    function evalNode(node:AstNode, next:()->Void) {

        switch Type.getClass(node) {

            case NBeatDecl:
                evalBeatDecl(cast node, next);
            case NStateDecl:
                evalStateDecl(cast node, next);
            case NTextStatement:
                evalText(cast node, next);
            case NDialogueStatement:
                evalDialogue(cast node, next);
            case NChoiceStatement:
                evalChoice(cast node, next);
            case NChoiceOption:
                evalChoiceOption(cast node, next);
            case NWhenStatement:
                evalWhen(cast node, next);
            case NIfStatement:
                evalIf(cast node, next);
            case NAlternative:
                evalAlternative(cast node, next);
            case NAssign:
                evalAssignment(cast node, next);
            case NCall:
                evalCall(cast node, next);
            case NBeatCall:
                evalBeatCall(cast node, next);

            case NTransition:
                // When evaluating transition, we discard the
                // `next` callback because we are starting a new stack
                evalTransition(cast node);

            // TODO NInsertion

            case _:
                throw new RuntimeError('Unsupported node type: ${Type.getClassName(Type.getClass(node))}', node.pos);
        }

    }

    /**
     * Evaluates a beat declaration.
     * Adds the beat to the current scope so it can be referenced by other nodes.
     *
     * @param beat The beat declaration to evaluate
     * @param next Callback to call when evaluation completes
     * @throws RuntimeError If a beat with the same name already exists in the current scope
     */
    function evalBeatDecl(beat:NBeatDecl, next:()->Void) {

        // Add beat to current scope.
        // It will be available as long as we don't leave that scope

        if (currentScope.beats == null) {
            currentScope.beats = [];
        }
        else if (currentScope.beatByName(beat.name) != null) {
            throw RuntimeError.of(I18n.text('Duplicate beat with name: {name}', {name: beat.name}), beat.pos);
        }

        currentScope.beats.push(beat);

        next();

    }

    /**
     * Evaluates a node body by creating a new scope and executing each node in sequence.
     *
     * @param beat The parent beat
     * @param node The node containing the body
     * @param body The body to execute
     * @param insertion If any, the insertion related to this evaluation
     * @param next Callback to call when execution completes
     */
    function evalNodeBody(beat:NBeatDecl, node:AstNode, body:Array<AstNode>, ?insertion:RuntimeInsertion, ?argValues:Array<Any>, ?capturedChain:Array<RuntimeScope>, ?shuffle:Array<Int>, next:()->Void) {

        // Push new scope
        push({
            beat: beat,
            node: node,
            insertion: insertion,
            shuffle: shuffle
        });

        // When entering a beat body (node == beat), seed its declared
        // parameters as beat-scoped temporary state
        if (node == beat && beat != null && beat.params != null) {
            seedBeatParams(currentScope, beat, argValues);
        }

        // When entering a beat invoked through a beat reference, attach the
        // captured scope chain (closure) so name resolution inside the beat
        // walks that chain instead of the scopes below on the stack
        if (node == beat && beat != null && capturedChain != null && capturedChain.length > 0) {
            currentScope.captured = capturedChain;
        }

        // Then iterate through each child node in the body
        var index = 0;
        var moveNext:()->Void = null;
        final currentInsertion = this.currentInsertion;
        moveNext = () -> {

            if (currentInsertion != null && currentInsertion.isCollected()) {
                // At each iteration, check if we are within an insertion with completed choice options.
                // If that's the case, we should pause this stack execution for now and return
                pop();
                next();

            }
            else {
                // Check if we still have a node to evaluate
                if (index < body.length) {

                    // Yes, do it
                    final childNode = body[index];
                    currentScope.head = childNode;
                    index++;

                    final done = wrapNext(moveNext);
                    evalNode(childNode, done.cb);
                    done.sync = false;

                }
                else {

                    // We are done, pop node scope
                    // and finish that node body evaluation
                    pop();
                    next();
                }
            }

        }

        // Start evaluating the body
        moveNext();

    }

    /**
     * Evaluates a beat by executing its body.
     *
     * @param beat The beat to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalBeatRun(beat:NBeatDecl, next:()->Void, ?argValues:Array<Any>, ?capturedChain:Array<RuntimeScope>) {

        incrementBeatVisitCount(beat);
        evalNodeBody(beat, beat, beat.body, null, argValues, capturedChain, next);

    }

    /**
     * Evaluates a state declaration.
     * Initializes the state fields with their evaluated values.
     *
     * @param state The state declaration to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalStateDecl(state:NStateDecl, next:()->Void) {

        // This will initialize the state if it's temporary
        // or the first time we encounter it, if it is a persistent one
        initializeState(
            state,
            currentScope
        );

        next();

    }

    /**
     * Evaluates a text statement by evaluating the content and calling the dialogue handler.
     *
     * @param text The text statement to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalText(text:NTextStatement, next:()->Void) {

        // Restored at this text: re-present it as it was displayed
        if (presentRestoredDialogue(text, next)) return;

        // Check trailing condition
        if (text.condition != null && !evaluateCondition(text.condition)) {
            next();
            return;
        }

        // Check for translation via hash comment
        final str = getTranslatedString(text, text.content);

        // Evaluate the content
        final content = evaluateLine(str, str != text.content);

        // Then call the user-defined dialogue handler.
        // The execution will be "paused" until the callback
        // is called, either synchronously or asynchronously
        presentDialogue(text, null, content.text, content.tags, next);

    }

    /**
     * Evaluates a dialogue statement by evaluating the content and calling the dialogue handler.
     *
     * @param dialogue The dialogue statement to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalDialogue(dialogue:NDialogueStatement, next:()->Void) {

        // Restored at this dialogue: re-present it as it was displayed
        if (presentRestoredDialogue(dialogue, next)) return;

        // Check trailing condition
        if (dialogue.condition != null && !evaluateCondition(dialogue.condition)) {
            next();
            return;
        }

        // Check for translation via hash comment
        final str = getTranslatedString(dialogue, dialogue.content);

        // Evaluate the content
        final content = evaluateLine(str, str != dialogue.content);

        // Resolve the speaker: when the identifier is a scope value holding
        // a character reference (e.g. a beat param), use that character's
        // declared name; otherwise keep the raw identifier as before.
        var speaker = dialogue.character;
        final speakerValue = getStateFieldRaw(speaker);
        final speakerRef = RuntimeCharacterRef.characterOf(speakerValue);
        if (speakerRef != null) {
            speaker = speakerRef.name;
        }

        // Then call the user-defined dialogue handler.
        // The execution will be "paused" until the callback
        // is called, either synchronously or asynchronously
        presentDialogue(dialogue, speaker, content.text, content.tags, next);

    }

    /**
     * Hands a rendered dialogue to the host, and keeps it as the pending dialogue
     * until the host advances, so that a save taken meanwhile stores it as displayed.
     */
    function presentDialogue(node:AstNode, character:Null<String>, text:String, tags:Array<TextTag>, next:()->Void) {

        final pending:PendingDialogue = {
            node: node,
            character: character,
            text: text,
            tags: tags
        };
        pendingDialogue = pending;
        handleDialogue(this, character, text, tags, () -> {
            if (pendingDialogue == pending) {
                pendingDialogue = null;
            }
            next();
        });

    }

    /**
     * When the restore resumes at the node of the saved pending dialogue, re-presents
     * that dialogue as it was displayed instead of evaluating the node again (same text,
     * no side effect run twice, no condition checked again).
     *
     * @return true if the restored dialogue was presented
     */
    function presentRestoredDialogue(node:AstNode, next:()->Void):Bool {

        final restored = pendingDialogue;
        if (restored == null || restored.node != node) return false;
        presentDialogue(node, restored.character, restored.text, restored.tags, next);
        return true;

    }

    /**
     * Evaluates a choice statement by evaluating the options and calling the choice handler.
     *
     * @param choice The choice statement to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalChoice(choice:NChoiceStatement, next:()->Void) {

        // If we have restored pending choice options (from a save at a choice
        // with insertions), skip Phase 1 and go directly to Phase 2.
        // This avoids re-executing insertion bodies whose side effects are
        // already reflected in the restored state.
        final restoredOptions = this.pendingChoiceOptions;
        if (restoredOptions != null && restoredOptionsMatch(choice, restoredOptions)) {
            this.pendingChoiceOptions = null;
            // Populate choice eval context from restored options
            _choiceEvalTexts.resize(0);
            _choiceEvalEnabled.resize(0);
            for (opt in restoredOptions) {
                _choiceEvalTexts.push(opt.text);
                _choiceEvalEnabled.push(opt.enabled);
            }
            presentChoice(choice, restoredOptions, next);
            return;
        }

        // Restored options that don't belong to this choice (the script changed since
        // the save) are dropped: the choice is evaluated again instead
        this.pendingChoiceOptions = null;

        // Phase 1: collect options from direct text and insertions
        final options:Array<ChoiceOption> = [];
        final optionsDone = wrapNext(() -> {
            // Phase 2: present options
            presentChoice(choice, options, next);
        });

        // Nested insertion runs (reached via evalInsertion) have an insertion
        // scope on the stack; only the real top-level choice resets the
        // _choiceEval* buffers, while every run pushes its own options.
        evalChoiceOptionsAndInsertions(currentScope.beat, choice, options, optionsDone.cb, null, currentInsertion == null);
        optionsDone.sync = false;

    }

    /**
     * Phase 2 of choice evaluation: present collected options to the user
     * and handle their selection.
     *
     * @param choice The AST choice statement node
     * @param options The collected choice options
     * @param next Callback to call when evaluation completes
     */
    /**
     * Whether restored pending options can be presented for this choice: every option
     * must still resolve to its node, and options of this choice (not coming from an
     * insertion) must be options of this very choice.
     */
    function restoredOptionsMatch(choice:NChoiceStatement, options:Array<ChoiceOption>):Bool {

        for (option in options) {
            if (option.node == null) return false;
            if (option.insertion == null && choice.options.indexOf(option.node) == -1) return false;
        }
        return true;

    }

    function presentChoice(choice:NChoiceStatement, options:Array<ChoiceOption>, next:()->Void) {

        // If we are within an insertion waiting for a choice block,
        // then we reached that choice block and should collect options
        final currentInsertion = this.currentInsertion;
        if (currentInsertion != null && currentInsertion.kind == Choice && currentInsertion.options == null) {
            // Copy the current stack so that we can restore it later
            currentInsertion.stack = [].concat(stack);

            // Fill in options
            currentInsertion.options = options;

            // No need to continue here, we won't display that choice
            // because instead we are collection the options for a parent one.
            next();
            return;
        }

        // Store the options as displayed, for save/restore: a restore re-presents them
        // as they were, without evaluating conditions, texts or insertion bodies again
        this.pendingChoiceOptions = options;

        // Then call the user-defined choice handler.
        // The execution will be "paused" until the callback
        // is called, either synchronously or asynchronously
        var index:Int = -1;
        final clearChoiceEval = () -> {
            _choiceEvalTexts.resize(0);
            _choiceEvalEnabled.resize(0);
        };
        var choiceCallback = wrapNext(() -> {
            // Clear pending options now that a choice has been made
            this.pendingChoiceOptions = null;

            if (index >= 0 && index < options.length) {
                // Mark once-only options as chosen
                final option = options[index];
                if (option.node.once) {
                    setChoiceOptionChosen(option.node);
                }

                // Wrap next to clear choice eval context after body executes
                final wrappedNext = () -> {
                    clearChoiceEval();
                    next();
                };

                // Evaluate the chosen option
                if (option.insertion != null) {
                    final scopeLevel = stack.length;
                    while (stack.length > 0) stack.pop();
                    for (scope in option.insertion.stack) {

                        // Need to remove the insertion data now, as we are just back
                        // to normal execution flow now!
                        if (scope.insertion != null) {
                            scope.insertion = null;
                        }

                        stack.push(scope);
                    }
                    final lastScope = stack[stack.length-1];
                    push({
                        beat: lastScope.beat,
                        node: cast lens.getParentNode(option.node),
                        head: option.node
                    });
                    resumeFromLevel(scopeLevel, wrappedNext);
                }
                else {
                    evalChoiceOption(option.node, wrappedNext);
                }
            }
            else {
                // Choice is invalid. In that situation, we suppose
                // the choice was cancelable and just continue evaluation
                clearChoiceEval();
                next();
            }
        });
        handleChoice(this, options, function(index_:Int) {
            index = index_;
            choiceCallback.cb();
        });
        choiceCallback.sync = false;

    }

    function evalChoiceOptionsAndInsertions(beat:NBeatDecl, choice:NChoiceStatement, result:Array<ChoiceOption>, next:()->Void, ?startIndex:Int, isChoiceRoot:Bool = true) {

        // Get options
        final options = choice.options;

        // The _choiceEval* introspection buffers that choices()/choices_all()/
        // choices_disabled() read follow one invariant: every plain-text option
        // is pushed exactly once, at the moment it is evaluated, at any nesting
        // level; merge loops never push. Phase 1 evaluation is depth-first in
        // exact display order, so buffer order matches display order and reads
        // from within a nested insertion see the full prefix collected so far.
        // Only the root resets the buffers at Phase 1 start. Seed from options
        // collected so far (empty on a fresh choice, pre-filled on a restore).
        if (isChoiceRoot) {
            _choiceEvalTexts.resize(0);
            _choiceEvalEnabled.resize(0);
            for (opt in result) {
                _choiceEvalTexts.push(opt.text);
                _choiceEvalEnabled.push(opt.enabled);
            }
        }

        // Then iterate through each child node in the body
        var index = startIndex != null ? startIndex : 0;
        var moveNext:()->Void = null;
        var insertion:RuntimeInsertion = null;
        moveNext = () -> {

            // Look for collection options in previous step (from an insertion)
            if (insertion != null && insertion.options != null) {
                for (i in 0...insertion.options.length) {
                    final opt = insertion.options[i];
                    // No _choiceEval* push here: these options were already
                    // pushed when they were evaluated inside the nested run.
                    result.push(opt);
                }
                insertion = null;
            }

            // Check if we still have an option to evaluate
            if (index < options.length) {

                // Yes, do it
                final option = options[index];
                index++;

                // Once-only options that have been chosen are kept in the list but disabled,
                // NOT removed. This preserves stable indices for the host application and
                // is consistent with how conditional options (e.g. "Option if false") work.
                final onceDisabled = option.once && isChoiceOptionChosen(option);
                final enabled = !onceDisabled && (option.condition == null || evaluateCondition(option.condition));
                if (option.text != null) {
                    final done = wrapNext(moveNext);
                    final str = getTranslatedString(option, option.text);
                    final content = evaluateLine(str, str != option.text);
                    // An option only comes from an insertion that collects choice options:
                    // a choice reached in a beat inserted in a when block is presented as is
                    final owner = currentInsertion;
                    result.push({
                        text: content.text,
                        tags: content.tags,
                        enabled: enabled,
                        node: option,
                        insertion: owner != null && owner.kind == Choice ? owner : null
                    });
                    _choiceEvalTexts.push(content.text);
                    _choiceEvalEnabled.push(enabled);
                    done.cb();
                    done.sync = false;
                }
                else if (option.insertion != null) {
                    final done = wrapNext(moveNext);
                    if (!enabled) {
                        // Condition is false, skip this insertion entirely
                        done.cb();
                    } else {
                        insertion = new RuntimeInsertion(nextInsertionId++, option.insertion);
                        // Save partial Phase 1 state on the insertion for save/restore.
                        // If save happens during this insertion's body evaluation,
                        // these allow Phase 1 to continue from the right point on restore.
                        insertion.parentPartialOptions = [].concat(result);
                        insertion.parentNextOptionIndex = index;
                        evalInsertion(insertion, done.cb);
                    }
                    done.sync = false;
                }
                else {
                    throw RuntimeError.of(I18n.text('Invalid choice option'), option.pos);
                }

            }
            else {

                // We are done, finish that evaluation
                next();
            }

        }

        // Start evaluating the body
        moveNext();

    }

    function evalInsertion(insertion:RuntimeInsertion, next:()->Void) {

        final origin = insertion.origin;
        var resolvedRef:RuntimeBeatRef = null;

        if (origin.targetExpr != null) {
            // Dynamic target: + beat(expr, args...)
            final value:Any = evaluateExpression(origin.targetExpr);
            resolvedRef = resolveDynamicBeatTarget(value, origin);
        }
        else {
            final beatName = origin.target;

            // Resolve lexically from the insertion's position
            resolvedRef = resolveBeatRefFromNode(beatName, origin);

            // If still nothing found, not good...
            if (resolvedRef == null) {
                throw beatNotFoundError(beatName, origin);
            }
        }

        // Evaluate arguments at splice time, in the caller scope
        final resolvedBeat = resolvedRef.beat;
        final argValues = evaluateBeatArgs(resolvedBeat, origin.args, origin.pos);

        evalNodeBody(resolvedBeat, resolvedBeat, resolvedBeat.body, insertion, argValues, resolvedRef.stack.length > 0 ? resolvedRef.stack : null, next);

    }

    /**
     * Evaluates a dynamic beat call statement: beat(expr, args...).
     * Runs the resolved beat as a stack-preserving call, carrying the
     * captured scope chain when the target is a beat reference.
     *
     * @param call The beat call node to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalBeatCall(call:NBeatCall, next:()->Void) {

        final value:Any = evaluateExpression(call.targetExpr);
        final resolvedRef = resolveDynamicBeatTarget(value, call);

        // Evaluate arguments in the caller scope
        final argValues = evaluateBeatArgs(resolvedRef.beat, call.args, call.pos);

        evalBeatRun(resolvedRef.beat, next, argValues, resolvedRef.stack.length > 0 ? resolvedRef.stack : null);

    }

    /**
     * Evaluates a choice option by executing its body.
     *
     * @param option The choice option to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalChoiceOption(option:NChoiceOption, next:()->Void) {

        // Evaluate child nodes of this choice option.
        // Child nodes will be evaluated in a child scope associated
        // with this options node
        evalNodeBody(currentScope.beat, option, option.body, next);

    }

    /**
     * Evaluates an if statement by evaluating the condition and executing the appropriate branch.
     *
     * @param ifStmt The if statement to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalIf(ifStmt:NIfStatement, next:()->Void) {

        final isTrue = evaluateCondition(ifStmt.condition);

        final branch = isTrue ? ifStmt.thenBranch : ifStmt.elseBranch;

        if (branch != null && branch.body.length > 0) {
            evalNodeBody(currentScope.beat, branch, branch.body, next);
        }
        else {
            next();
        }

    }

    /**
     * Evaluates an alternative block (sequence, cycle, once, pick, shuffle).
     *
     * @param alt The alternative node to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalAlternative(alt:NAlternative, next:()->Void) {

        if (alt.items.length == 0) {
            next();
            return;
        }

        switch (alt.mode) {
            case Sequence:
                final visitCount = getAlternativeVisitCount(alt);
                final idx = visitCount < alt.items.length ? visitCount : alt.items.length - 1;
                setAlternativeVisitCount(alt, visitCount + 1);
                final item = alt.items[idx];
                evalNodeBody(currentScope.beat, item, item.body, next);

            case Cycle:
                final visitCount = getAlternativeVisitCount(alt);
                final idx = visitCount % alt.items.length;
                setAlternativeVisitCount(alt, visitCount + 1);
                final item = alt.items[idx];
                evalNodeBody(currentScope.beat, item, item.body, next);

            case Once:
                final visitCount = getAlternativeVisitCount(alt);
                if (visitCount >= alt.items.length) {
                    next();
                    return;
                }
                setAlternativeVisitCount(alt, visitCount + 1);
                final item = alt.items[visitCount];
                evalNodeBody(currentScope.beat, item, item.body, next);

            case Pick:
                final idx = builtins.randomInt(0, alt.items.length - 1);
                final item = alt.items[idx];
                evalNodeBody(currentScope.beat, item, item.body, next);

            case Shuffle:
                // Build shuffled index array
                final indices:Array<Int> = [for (i in 0...alt.items.length) i];
                // Fisher-Yates shuffle
                var i = indices.length - 1;
                while (i > 0) {
                    final j = builtins.randomInt(0, i);
                    final tmp = indices[i];
                    indices[i] = indices[j];
                    indices[j] = tmp;
                    i--;
                }
                // Execute items in shuffled order sequentially
                evalShuffledItems(alt, indices, 0, next);
        }

    }

    /**
     * Executes alternative items in shuffled order, one at a time.
     * Each item scope carries the order, see `RuntimeScope.shuffle`.
     */
    function evalShuffledItems(alt:NAlternative, indices:Array<Int>, idx:Int, next:()->Void) {
        if (idx >= indices.length) {
            next();
            return;
        }
        final item = alt.items[indices[idx]];
        evalNodeBody(currentScope.beat, item, item.body, null, null, null, indices, () -> {
            evalShuffledItems(alt, indices, idx + 1, next);
        });
    }

    /**
     * Checks a saved shuffle order against the alternative the item belongs to:
     * it must hold each item index exactly once.
     *
     * @return The order, or null if it doesn't fit the alternative
     */
    function restoreShuffleOrder(saved:Array<Int>, item:NBlock):Null<Array<Int>> {
        final alt = Std.downcast(lens.getParentNode(item), NAlternative);
        if (alt == null || alt.mode != Shuffle || saved.length != alt.items.length) return null;
        final order:Array<Int> = [];
        for (i in 0...saved.length) {
            final index:Int = saved[i];
            if (index < 0 || index >= saved.length || order.indexOf(index) != -1) return null;
            order.push(index);
        }
        return order;
    }

    /**
     * Gets the visit count for a beat from nodeStates.
     */
    function getBeatVisitCount(beat:NBeatDecl):Int {
        final state = nodeStates.get(beat.id);
        if (state == null) return 0;
        final count:Any = Objects.getField(this, state.fields, "_visitCount");
        if (count == null) return 0;
        return count;
    }

    /**
     * Increments the visit count for a beat in nodeStates.
     */
    function incrementBeatVisitCount(beat:NBeatDecl):Void {
        var state = nodeStates.get(beat.id);
        if (state == null) {
            state = new RuntimeState(this, beat, null, null);
            nodeStates.set(beat.id, state);
        }
        final count:Int = cast(Objects.getField(this, state.fields, "_visitCount") ?? 0);
        Objects.setField(this, state.fields, "_visitCount", count + 1);
    }

    /**
     * Evaluates a when block: selects one of its eligible rules with the strategy of
     * the block, then plays it. If no rule is eligible, nothing is played.
     *
     * A rule is eligible when its condition is true (`always` always is), and, for a
     * rule played once (`- `), when it was not played yet. The conditions of the
     * rules are evaluated, in order, whatever rule wins, so that their side effects
     * don't depend on the selection. `when first` stops at the first true one.
     *
     * An insertion (`+ Beat if cond`) brings the rules of the first when block of
     * that beat: the beat runs up to that block, which hands its rules (and the
     * stack at that point) to this one instead of playing. Every strategy then
     * sees the rules of both, in the order of the insertions.
     *
     * @param when The when statement to evaluate
     * @param next Callback to call when execution completes
     */
    function evalWhen(when:NWhenStatement, next:()->Void) {

        // Reached while an insertion collects when rules for a parent block
        final owner = collectingWhenInsertion(stack.length - 1);

        final stopAtFirst = owner != null ? owner.whenFirst : when.strategy == 'first';
        final salient = owner != null ? owner.whenSalient : when.strategy == null;
        final candidates:Array<WhenCandidate> = [];
        final done = wrapNext(() -> finishWhenCollection(when, candidates, owner, next));
        collectWhenRules(when, candidates, 0, stopAtFirst, salient, owner, done.cb);
        done.sync = false;

    }

    /**
     * The insertion collecting when rules at or below the given stack level, if any:
     * a when block reached there hands its rules to it instead of playing.
     */
    function collectingWhenInsertion(scopeLevel:Int):Null<RuntimeInsertion> {
        final insertion = insertionAtOrBelow(scopeLevel);
        return insertion != null && insertion.kind == When && !insertion.isCollected() ? insertion : null;
    }

    /**
     * Once the rules of a when block are collected: hands them to the insertion
     * collecting them, if any, otherwise selects one and plays it.
     */
    function finishWhenCollection(when:NWhenStatement, candidates:Array<WhenCandidate>, owner:Null<RuntimeInsertion>, next:()->Void) {

        if (owner != null) {
            owner.stack = [].concat(stack);
            owner.rules = candidates;
            next();
            return;
        }

        final chosen = chooseWhenCandidate(when, candidates);
        if (chosen == null) {
            next();
        }
        else if (chosen.insertion == null) {
            playWhenRule(chosen.rule, next);
        }
        else {
            playInsertedWhenRule(chosen, next);
        }

    }

    /**
     * Collects the rules a when block can play, from `startIndex`: its own rules,
     * with whether they are eligible, and the rules brought by its insertions.
     *
     * @param result The collected rules, filled in order
     * @param stopAtFirst Stop at the first eligible rule (`when first`)
     * @param owner The insertion this block collects for, if any: its own rules then come from it
     */
    function collectWhenRules(when:NWhenStatement, result:Array<WhenCandidate>, startIndex:Int, stopAtFirst:Bool, salient:Bool, owner:Null<RuntimeInsertion>, next:()->Void) {

        var index = startIndex;
        var insertion:RuntimeInsertion = null;
        // Whether an eligible rule was collected, for `first`. The result may
        // already hold rules, after a restore
        var anyEligible = stopAtFirst && hasEligibleCandidate(result);
        final info = whenBlockInfoOf(when);
        // The facts read by the index, emptied at each step: the prologue of an
        // inserted beat may change them between two steps
        final facts = new Map<String, Null<String>>();
        var moveNext:()->Void = null;
        moveNext = () -> {

            // Rules brought by the insertion evaluated in the previous step
            if (insertion != null && insertion.rules != null) {
                for (candidate in insertion.rules) {
                    result.push(candidate);
                    if (candidate.eligible) anyEligible = true;
                }
            }
            insertion = null;

            // Plain rules are evaluated in a row: nothing can pause while a
            // condition is evaluated, so they need no step of their own
            facts.clear();
            while (index < when.rules.length) {
                if (stopAtFirst && anyEligible) {
                    next();
                    return;
                }
                final rule = when.rules[index];
                if (rule.insertion != null) break;
                if (salient && !stopAtFirst) {
                    final run = salientRunAt(when, info, index);
                    if (run.pure) {
                        // The default strategy: the run is visited by decreasing
                        // criteria count, see collectSalientRun
                        if (collectSalientRun(when, info, run, result, owner, facts)) anyEligible = true;
                        index = run.end;
                        continue;
                    }
                }
                final clauses = info.clauses[index];
                index++;
                final consumed = rule.once && isWhenRuleConsumed(rule);
                final eligible = !consumed && (rule.condition == null || (!isKnownFalse(clauses, facts) && evaluateCondition(rule.condition)));
                if (eligible) anyEligible = true;
                result.push({ rule: rule, eligible: eligible, insertion: owner });
            }

            if (index >= when.rules.length || (stopAtFirst && anyEligible)) {
                next();
                return;
            }

            // An insertion rule: the inserted beat runs until its when block,
            // which may take several steps
            final rule = when.rules[index];
            final clauses = info.clauses[index];
            index++;
            final done = wrapNext(moveNext);

            // The condition of an insertion only decides whether its rules come in.
            // It is evaluated here, in the scope of this block.
            if (rule.insertionCondition == null || (!isKnownFalse(clauses, facts) && evaluateCondition(rule.insertionCondition))) {
                insertion = new RuntimeInsertion(nextInsertionId++, rule.insertion);
                insertion.kind = When;
                insertion.whenFirst = stopAtFirst;
                insertion.whenSalient = salient;
                // For a save made while the inserted beat runs
                insertion.parentPartialRules = [].concat(result);
                insertion.parentNextRuleIndex = index;
                evalInsertion(insertion, done.cb);
            }
            else {
                done.cb();
            }
            done.sync = false;

        }

        moveNext();

    }

    /**
     * What the collection of a when block needs, computed once per context so
     * that a collection makes a single lookup: the criteria count of each rule,
     * the clauses isKnownFalse checks for each condition (or insertion
     * condition), and the runs of plain rules by their start index.
     */
    function whenBlockInfoOf(when:NWhenStatement):WhenBlockInfo {
        final cached = context.whenBlocks.get(when.id);
        if (cached != null) return cached;
        final count = when.rules.length;
        final indexable = !dynamicFields && !context.userStringProcessors;
        final info:WhenBlockInfo = {
            scores: [for (rule in when.rules) lens.whenRuleScore(rule)],
            clauses: [for (rule in when.rules) indexable ? knownFalseClausesOf(rule.insertion != null ? rule.insertionCondition : rule.condition) : null],
            runs: [for (_ in 0...count) null]
        };
        var i = 0;
        while (i < count) {
            if (when.rules[i].insertion != null) {
                i++;
                continue;
            }
            final run = salientRunFrom(when, info, i, indexable);
            info.runs[i] = run;
            i = run.end;
        }
        context.whenBlocks.set(when.id, info);
        return info;
    }

    /**
     * The run of plain rules starting at `index`. A collection resumed after a
     * restore may start in the middle of a run: that run is then computed from
     * there.
     */
    function salientRunAt(when:NWhenStatement, info:WhenBlockInfo, index:Int):WhenSalientRun {
        final run = info.runs[index];
        if (run != null) return run;
        final indexable = !dynamicFields && !context.userStringProcessors;
        final partial = salientRunFrom(when, info, index, indexable);
        info.runs[index] = partial;
        return partial;
    }

    function salientRunFrom(when:NWhenStatement, info:WhenBlockInfo, start:Int, indexable:Bool):WhenSalientRun {
        final run = lens.whenRun(when, start);
        return {
            end: run.end,
            pure: run.pure,
            byScore: run.byScore,
            index: indexable ? runIndexOf(when, info, run) : null
        };
    }

    /**
     * Collects a run of pure rules for the default strategy, by decreasing
     * criteria count: once a rule of a count is eligible, the rules of a lower
     * count are not evaluated, as they cannot win against it, in this block or
     * in the block collecting it. The rules of the same count are all evaluated,
     * since the history and the written order settle their ties.
     * When the run is grouped by a fact (see runIndexOf), only the group of the
     * current value and the rules that don't look at that fact are visited: the
     * other rules require another value, so they are false.
     * Only the eligible rules are pushed, in written order: the default strategy
     * never looks at the others. Returns whether a rule of the run is eligible.
     */
    function collectSalientRun(when:NWhenStatement, info:WhenBlockInfo, run:WhenSalientRun, result:Array<WhenCandidate>, owner:Null<RuntimeInsertion>, facts:Map<String, Null<String>>):Bool {
        // The rules to visit, as one or two lists in score order
        var first:Array<Int> = run.byScore;
        var second:Null<Array<Int>> = null;
        final index = run.index;
        if (index != null) {
            final key = indexKeyOf(index.fact, facts);
            if (key != null) {
                final group = index.groups.get(key);
                first = group != null ? group : NO_RULES;
                second = index.ungrouped;
            }
        }

        final scores = info.scores;
        var eligible:Null<Array<Int>> = null;
        var bestScore = -1;
        var a = 0;
        var b = 0;
        while (true) {
            // The next rule of the merged lists: highest score, then written order
            var i = -1;
            if (a < first.length) {
                i = first[a];
                if (second != null && b < second.length) {
                    final j = second[b];
                    if (scores[j] > scores[i] || (scores[j] == scores[i] && j < i)) {
                        i = j;
                        b++;
                    }
                    else {
                        a++;
                    }
                }
                else {
                    a++;
                }
            }
            else if (second != null && b < second.length) {
                i = second[b];
                b++;
            }
            else {
                break;
            }
            final score = scores[i];
            if (score < bestScore) break;
            final rule = when.rules[i];
            if (rule.once && isWhenRuleConsumed(rule)) continue;
            if (rule.condition != null && (isKnownFalse(info.clauses[i], facts) || !evaluateCondition(rule.condition))) continue;
            if (eligible == null) eligible = [];
            eligible.push(i);
            if (score > bestScore) bestScore = score;
        }
        if (eligible == null) return false;
        if (eligible.length > 1) eligible.sort((x, y) -> x - y);
        for (i in eligible) {
            result.push({ rule: when.rules[i], eligible: true, insertion: owner });
        }
        return true;
    }

    static final NO_RULES:Array<Int> = [];

    /** The number of rules from which a run is grouped by a fact, see runIndexOf. */
    static inline final MIN_INDEXED_RUN = 16;

    /**
     * How a run of rules is grouped by a fact: the fact compared with the most
     * distinct texts, the rules of each text in score order, and the rules
     * without a clause on that fact. Null when the run is short (faster to walk
     * whole than to merge with its groups) or has no such fact.
     */
    function runIndexOf(when:NWhenStatement, info:WhenBlockInfo, run:WhenRun):Null<WhenRunIndex> {
        if (run.end - run.start < MIN_INDEXED_RUN) return null;

        // The fact with the most distinct texts
        final texts = new Map<String, Map<String, Bool>>();
        for (i in run.byScore) {
            final condition = when.rules[i].condition;
            if (condition == null) continue;
            for (clause in indexTextsOf(condition)) {
                var values = texts.get(clause.name);
                if (values == null) {
                    values = new Map();
                    texts.set(clause.name, values);
                }
                values.set(clause.text, true);
            }
        }
        var fact:Null<String> = null;
        var factCount = 1;
        for (name => values in texts) {
            var count = 0;
            for (_ in values) count++;
            if (count > factCount || (count == factCount && fact != null && name < fact)) {
                fact = name;
                factCount = count;
            }
        }
        if (fact == null) return null;

        final groups = new Map<String, Array<Int>>();
        final ungrouped:Array<Int> = [];
        for (i in run.byScore) {
            final condition = when.rules[i].condition;
            var text:Null<String> = null;
            if (condition != null && lens.isPureCondition(condition)) {
                for (clause in indexTextsOf(condition)) {
                    if (clause.name == fact) {
                        text = clause.text;
                        break;
                    }
                }
            }
            if (text == null) {
                ungrouped.push(i);
            }
            else {
                var group = groups.get(text);
                if (group == null) {
                    group = [];
                    groups.set(text, group);
                }
                group.push(i);
            }
        }
        return {fact: fact, groups: groups, ungrouped: ungrouped};
    }

    /**
     * Whether a pure condition is false without evaluating it: one of the
     * clauses `x is "text"` it requires compares a fact holding another string
     * (see Lens.indexClausesOf). `clauses` comes from knownFalseClausesOf, null
     * when the check can't pay off. `facts` caches the facts read in a step.
     */
    function isKnownFalse(clauses:Null<Array<WhenIndexText>>, facts:Map<String, Null<String>>):Bool {
        if (clauses == null) return false;
        for (clause in clauses) {
            final key = indexKeyOf(clause.name, facts);
            if (key != null && key != clause.text) return true;
        }
        return false;
    }

    /**
     * The clauses isKnownFalse checks for a condition, or null when checking
     * them can't pay off: no condition, not pure, no such clause, or a single
     * clause, which evaluates as fast as it would be checked.
     */
    function knownFalseClausesOf(condition:Null<NExpr>):Null<Array<WhenIndexText>> {
        if (condition == null) return null;
        if (!lens.isPureCondition(condition) || AstUtils.conditionClauseCount(condition) <= 1) return null;
        final texts = indexTextsOf(condition);
        return texts.length > 0 ? texts : null;
    }

    /**
     * The string a fact compares as, for the index: itself for a string, its
     * name for a beat or a character reference. Null when the fact cannot be
     * indexed at this moment: not a root field, or another kind of value, whose
     * equality with a string is left to the evaluation.
     */
    function indexKeyOf(name:String, facts:Map<String, Null<String>>):Null<String> {
        // A fact already read in this run, null included
        if (facts.exists(name)) return facts.get(name);
        var key:Null<String> = null;
        if (isRootOnlyField(name)) {
            final value:Any = Objects.getField(this, topLevelState.fields, name);
            if (value is String) {
                key = value;
            }
            else {
                final beat = RuntimeBeatRef.beatOf(value);
                if (beat != null) {
                    key = beat.name;
                }
                else {
                    final character = RuntimeCharacterRef.characterOf(value);
                    if (character != null) key = character.name;
                }
            }
        }
        facts.set(name, key);
        return key;
    }

    /**
     * The indexable clauses of a condition with their texts, computed once per
     * context (see WhenIndexText).
     */
    function indexTextsOf(condition:NExpr):Array<WhenIndexText> {
        final cached = context.whenIndexTexts.get(condition.id);
        if (cached != null) return cached;
        final texts = [for (clause in lens.indexClausesOf(condition)) ({name: clause.name, text: evaluateString(clause.literal).text} : WhenIndexText)];
        context.whenIndexTexts.set(condition.id, texts);
        return texts;
    }

    static function hasEligibleCandidate(candidates:Array<WhenCandidate>):Bool {
        for (candidate in candidates) {
            if (candidate.eligible) return true;
        }
        return false;
    }

    /**
     * Selects the rule to play with the strategy of the block.
     *
     * @return The chosen rule, or null for none
     */
    function chooseWhenCandidate(when:NWhenStatement, candidates:Array<WhenCandidate>):Null<WhenCandidate> {

        final strategy = when.strategy;

        // `first` and `pick` come first, any other name is a lorscript or host function
        if (strategy != null && strategy != 'first' && strategy != 'pick') {
            final customStrategy:Any = topLevelFunctions.get(strategy);
            if (customStrategy == null || !Reflect.isFunction(customStrategy)) {
                throw RuntimeError.of(I18n.text('Unknown when strategy: {strategy}', {strategy: strategy}), when.strategyPos ?? when.pos);
            }
            return customStrategyCandidate(when, candidates, customStrategy);
        }

        return switch strategy {
            case 'first':
                var first:WhenCandidate = null;
                for (candidate in candidates) {
                    if (candidate.eligible) {
                        first = candidate;
                        break;
                    }
                }
                first;
            case 'pick':
                final eligible = [for (candidate in candidates) if (candidate.eligible) candidate];
                eligible.length == 0 ? null : eligible[builtins.randomInt(0, eligible.length - 1)];
            case _:
                mostSalientCandidate(candidates);
        }

    }

    /**
     * The default strategy: the rule with the most criteria (see AstUtils.whenRuleScore),
     * then the one played least recently (never played first), then the first one
     * in order. A rule outranked by another eligible one is left out (see
     * isOutranked): with thresholds, the strictest one that applies plays.
     */
    function mostSalientCandidate(candidates:Array<WhenCandidate>):Null<WhenCandidate> {
        var best:WhenCandidate = null;
        var bestScore = 0;
        var bestLastPlayed = 0;
        var anyOutrankers = false;
        for (candidate in candidates) {
            if (!candidate.eligible) continue;
            if (!anyOutrankers && lens.whenRuleShape(candidate.rule) != null) anyOutrankers = true;
            final score = lens.whenRuleScore(candidate.rule);
            final lastPlayed = getWhenRuleLastPlayed(candidate.rule);
            if (best == null || score > bestScore || (score == bestScore && lastPlayed < bestLastPlayed)) {
                best = candidate;
                bestScore = score;
                bestLastPlayed = lastPlayed;
            }
        }
        // Most blocks have no thresholds. Otherwise the choice is made again
        // among the rules with the most criteria that nothing outranks: there
        // is always one, as a rule is only outranked by a rule with as many
        // criteria, and rules never outrank each other in a circle.
        if (best == null || !anyOutrankers) return best;
        final topScore = bestScore;
        best = null;
        for (candidate in candidates) {
            if (!candidate.eligible || lens.whenRuleScore(candidate.rule) != topScore) continue;
            if (isOutranked(candidate, candidates)) continue;
            final lastPlayed = getWhenRuleLastPlayed(candidate.rule);
            if (best == null || lastPlayed < bestLastPlayed) {
                best = candidate;
                bestLastPlayed = lastPlayed;
            }
        }
        return best;
    }

    /**
     * Whether an eligible rule is outranked: another eligible rule requires
     * the same things with stricter thresholds (see Lens.whenOutrankers).
     * `gold > 10` is outranked by `gold > 100` when both are true.
     *
     * Between rules of the same block, collected together, this only depends
     * on how they are written. Between rules of different blocks, brought
     * together by insertions, the same name may be another variable: a local
     * state of an inserted beat hides a fact of the same name. Such rules only
     * compare when every name they read is the same variable for both, where
     * each rule was collected (see sameVariables).
     */
    function isOutranked(candidate:WhenCandidate, candidates:Array<WhenCandidate>):Bool {
        if (!candidate.eligible) return false;
        final shape = lens.whenRuleShape(candidate.rule);
        if (shape == null) return false;
        final outrankers = lens.whenRuleOutrankers(candidate.rule);
        for (other in candidates) {
            if (!other.eligible || other == candidate) continue;
            if (other.insertion == candidate.insertion) {
                // The same block
                if (outrankers != null && outrankers.contains(other.rule)) return true;
            }
            else {
                final otherShape = lens.whenRuleShape(other.rule);
                if (otherShape != null && otherShape.key == shape.key && Lens.shapeOutranks(otherShape, shape) && sameVariables(dynamicFields ? shape.names : shape.scopedNames, candidate, other)) return true;
            }
        }
        return false;
    }

    /**
     * Whether names are the same variables for two rules collected by
     * different blocks: each name is looked up in the scopes its rule was
     * collected in, and must be found in the same place. `null` when the
     * conditions only read names no scope can hold, which are then the same
     * for every rule. With the `dynamicFields` option, the names are all the
     * names of the conditions, as any scope may then hold any of them.
     */
    function sameVariables(names:Null<Array<String>>, a:WhenCandidate, b:WhenCandidate):Bool {
        if (names == null) return true;
        final scopesA = a.insertion != null ? a.insertion.stack : stack;
        final scopesB = b.insertion != null ? b.insertion.stack : stack;
        if (scopesA == null || scopesB == null) return false;
        for (name in names) {
            locateName(name, scopesA);
            final scopeId = locatedScopeId;
            final node = locatedNode;
            locateName(name, scopesB);
            if (scopeId != locatedScopeId || node != locatedNode) return false;
        }
        return true;
    }

    /** Where locateName found a name: the id of the scope whose temporary state holds it, or -1 */
    var locatedScopeId:Int = -1;

    /** Where locateName found a name: the node whose state holds it, or null */
    var locatedNode:Null<AstNode> = null;

    /**
     * Finds which state holds a name for the given scopes, the way
     * resolveAccess does: the temporary state of a scope (`locatedScopeId`),
     * the state of a node (`locatedNode`), or neither when the name is not
     * held by a scope, and then means the same thing everywhere.
     */
    function locateName(name:String, scopes:Array<RuntimeScope>):Void {
        locatedScopeId = -1;
        locatedNode = null;
        walkResolutionScopes(scopes, scopes.length - 1, scope -> {
            if (scope.state != null && Objects.fieldExists(this, scope.state.fields, name)) {
                locatedScopeId = scope.id;
                return true;
            }
            if (scope.node != null) {
                final stateInNode = nodeStates.get(scope.node.id);
                if (stateInNode != null && Objects.fieldExists(this, stateInNode.fields, name)) {
                    locatedNode = scope.node;
                    return true;
                }
            }
            return false;
        });
    }

    /**
     * Asks a custom strategy (a lorscript or host function) which rule to play.
     * It receives one record per rule, in order (rules brought by insertions
     * included), and returns the index of the rule to play, or -1 to play nothing.
     * The interpreter keeps the history: the function only chooses. It is called
     * even when no rule is eligible, so that it sees every call.
     *
     * Each record has `index`, `eligible` (condition true, and not a rule played
     * once that was already played), `criteria` (how many criteria the rule
     * requires, see AstUtils.whenRuleScore), `played` (how many times it was
     * played), `lastPlayed` (the value of the play counter shared by all when
     * blocks when it was last played, -1 if never), `ephemeral` (a rule played
     * once) and `outranked` (another eligible rule requires the same things with
     * stricter thresholds, see isOutranked: the default strategy leaves such a
     * rule out).
     *
     * @return The rule to play, or null for none
     * @throws RuntimeError If the function returns something else than -1 or the index of a rule
     */
    function customStrategyCandidate(when:NWhenStatement, candidates:Array<WhenCandidate>, strategy:Any):Null<WhenCandidate> {
        // Plain containers, not made by customCreateFields: they only live for this call
        final records = Arrays.createArray();
        for (i in 0...candidates.length) {
            final candidate = candidates[i];
            final record = Objects.createFields();
            Objects.setField(this, record, "index", i);
            Objects.setField(this, record, "eligible", candidate.eligible);
            Objects.setField(this, record, "criteria", lens.whenRuleScore(candidate.rule));
            Objects.setField(this, record, "played", getNodeStateInt(candidate.rule, "_played"));
            Objects.setField(this, record, "lastPlayed", getWhenRuleLastPlayed(candidate.rule));
            Objects.setField(this, record, "ephemeral", candidate.rule.once);
            Objects.setField(this, record, "outranked", isOutranked(candidate, candidates));
            Arrays.arrayPush(records, record);
        }

        final pos = when.strategyPos ?? when.pos;
        final result:Any = callFunctionValue(strategy, [records], pos, null);

        // Numbers may come back as Int or Float depending on the target and the host
        final index:Null<Int> = if (result is Int) {
            (result:Int);
        }
        else if (result is Float && Math.ffloor((result:Float)) == (result:Float)) {
            Std.int((result:Float));
        }
        else {
            null;
        }
        if (index == -1) return null;
        if (index == null || index < 0 || index >= candidates.length) {
            throw RuntimeError.of(I18n.text('Strategy {strategy} returned {value}, expected -1 or the index of a rule', {strategy: when.strategy, value: valueToString(result)}), pos);
        }
        // The strategy has the last word: it may return a rule that is not eligible
        return candidates[index];
    }

    /**
     * Plays a rule of a when block: records it in the history, then runs its body.
     */
    function playWhenRule(rule:NWhenRule, next:()->Void) {
        recordWhenRulePlayed(rule);
        evalNodeBody(currentScope.beat, rule, rule.body, next);
    }

    /**
     * Records that a rule is played: how many times, and when, with a play counter
     * shared by all when blocks, so that rules of different blocks (brought by
     * insertions) compare in the same terms.
     */
    function recordWhenRulePlayed(rule:NWhenRule) {
        final scriptState = nodeStateOf(script);
        final tick = intFieldOf(scriptState, "_whenTick") + 1;
        Objects.setField(this, scriptState.fields, "_whenTick", tick);
        final ruleState = nodeStateOf(rule);
        Objects.setField(this, ruleState.fields, "_played", intFieldOf(ruleState, "_played") + 1);
        Objects.setField(this, ruleState.fields, "_lastPlayed", tick);
    }

    /**
     * The persistent state of a node, created on first use.
     */
    function nodeStateOf(node:AstNode):RuntimeState {
        var state = nodeStates.get(node.id);
        if (state == null) {
            state = new RuntimeState(this, node, null, null);
            nodeStates.set(node.id, state);
        }
        return state;
    }

    /**
     * An integer field of a node state, 0 when absent.
     */
    function intFieldOf(state:RuntimeState, field:String):Int {
        final value:Any = Objects.getField(this, state.fields, field);
        if (value == null) return 0;
        return Std.int((value:Float));
    }

    /**
     * Plays a rule brought by an insertion: back to the stack captured where the
     * inserted beat reached its when block, then the rule, the rest of the inserted
     * beat and the rest of this block's beat, like an option from an insertion.
     */
    function playInsertedWhenRule(candidate:WhenCandidate, next:()->Void) {
        final insertion = candidate.insertion;
        final scopeLevel = stack.length;
        while (stack.length > 0) stack.pop();
        for (scope in insertion.stack) {
            // Back to the normal execution flow
            if (scope.insertion != null) {
                scope.insertion = null;
            }
            stack.push(scope);
        }
        final lastScope = stack[stack.length - 1];
        push({
            beat: lastScope.beat,
            node: cast lens.getParentNode(candidate.rule),
            head: candidate.rule
        });
        resumeFromLevel(scopeLevel, next);
    }

    /**
     * Whether a rule played once was already played.
     */
    function isWhenRuleConsumed(rule:NWhenRule):Bool {
        return getNodeStateInt(rule, "_played") > 0;
    }

    /**
     * When a rule was last played, as the value of the play counter shared by all
     * when blocks (see recordWhenRulePlayed), or -1 if never.
     */
    function getWhenRuleLastPlayed(rule:NWhenRule):Int {
        final state = nodeStates.get(rule.id);
        if (state == null) return -1;
        final value:Any = Objects.getField(this, state.fields, "_lastPlayed");
        if (value == null) return -1;
        return Std.int((value:Float));
    }

    /**
     * An integer field of the persistent state of a node, 0 if it isn't set.
     */
    function getNodeStateInt(node:AstNode, field:String):Int {
        final state = nodeStates.get(node.id);
        if (state == null) return 0;
        final value:Any = Objects.getField(this, state.fields, field);
        if (value == null) return 0;
        return Std.int((value:Float));
    }

    /**
     * Sets a field of the persistent state of a node, creating the state if needed.
     */
    function setNodeStateField(node:AstNode, field:String, value:Any) {
        Objects.setField(this, nodeStateOf(node).fields, field, value);
    }

    /**
     * Gets the visit count for an alternative block from nodeStates.
     */
    function getAlternativeVisitCount(alt:NAlternative):Int {
        final state = nodeStates.get(alt.id);
        if (state == null) return 0;
        final count:Any = Objects.getField(this, state.fields, "_visitCount");
        if (count == null) return 0;
        return count;
    }

    /**
     * Sets the visit count for an alternative block in nodeStates.
     */
    function setAlternativeVisitCount(alt:NAlternative, count:Int) {
        var state = nodeStates.get(alt.id);
        if (state == null) {
            state = new RuntimeState(this, alt, null, null);
            nodeStates.set(alt.id, state);
        }
        Objects.setField(this, state.fields, "_visitCount", count);
    }

    /**
     * Returns whether a once-only choice option has already been chosen.
     */
    function isChoiceOptionChosen(option:NChoiceOption):Bool {
        final state = nodeStates.get(option.id);
        if (state == null) return false;
        final chosen:Any = Objects.getField(this, state.fields, "_chosen");
        if (chosen == null) return false;
        return chosen;
    }

    /**
     * Marks a once-only choice option as chosen in nodeStates.
     */
    function setChoiceOptionChosen(option:NChoiceOption) {
        var state = nodeStates.get(option.id);
        if (state == null) {
            state = new RuntimeState(this, option, null, null);
            nodeStates.set(option.id, state);
        }
        Objects.setField(this, state.fields, "_chosen", true);
    }

    /**
     * Evaluates an assignment by resolving the target, evaluating the value, and applying the assignment.
     *
     * @param assign The assignment to evaluate
     * @param next Callback to call when evaluation completes
     * @throws RuntimeError If the assignment operator is invalid
     */
    function evalAssignment(assign:NAssign, next:()->Void) {

        final target = resolveAssignmentTarget(assign.target);
        final value = evaluateExpression(assign.value);

        final currentValue = switch (assign.op) {
            case OpAssign | OpUnquotedAssign: value;
            case OpPlusAssign: performOperation(OpPlus, readAccess(target), value, assign.pos);
            case OpMinusAssign: performOperation(OpMinus, readAccess(target), value, assign.pos);
            case OpMultiplyAssign: performOperation(OpMultiply, readAccess(target), value, assign.pos);
            case OpDivideAssign: performOperation(OpDivide, readAccess(target), value, assign.pos);
            case _: throw RuntimeError.of(I18n.text('Invalid assignment operator'), assign.pos);
        }

        writeAccess(target, currentValue);

        next();

    }

    /**
     * Determines whether an expression is an "original script expression" - meaning it only
     * depends on values directly present in the script and not on runtime state.
     *
     * Original script expressions can be evaluated at parse time and safely stored as
     * default values, as they don't depend on dynamic context like variables or
     * function calls that might change during runtime.
     *
     * @param expr The expression to check
     * @return True if the expression only depends on literal values in the script
     */
    /**
     * Deep copy of a declared value, kept in `originalFields` to find what changed at
     * save time. It must not be the value itself: containers (arrays, objects) are
     * changed in place by `items[0] = x` or `menu.price = y`, and an aliased original
     * would change along, making the change look like the declared value.
     * Uses default containers: this copy is only compared, never exposed.
     */
    function snapshotOriginalValue(value:Any):Any {

        if (value == null || value is String || value is Float || value is Int || value is Bool) return value;
        if (RuntimeCharacterRef.characterOf(value) != null || RuntimeBeatRef.beatOf(value) != null) return value;

        if (Arrays.isArray(value)) {
            final copy:Any = Arrays.createArray();
            for (i in 0...Arrays.arrayLength(value)) {
                Arrays.arrayPush(copy, snapshotOriginalValue(Arrays.arrayGet(value, i)));
            }
            return copy;
        }

        if (Objects.isFields(value)) {
            final copy:Any = Objects.createFields();
            for (key in Objects.getFields(this, value)) {
                Objects.setField(this, copy, key, snapshotOriginalValue(Objects.getField(this, value, key)));
            }
            return copy;
        }

        return value;

    }

    function isOriginalScriptExpression(expr:NExpr):Bool {

        // Check expression type
        switch Type.getClass(expr) {
            // Literals are pure expressions
            case NLiteral:
                final lit:NLiteral = cast expr;
                switch (lit.literalType) {
                    // Simple literals are always pure
                    case Number, Boolean, Null:
                        return true;

                    // For arrays, check each element recursively
                    case Array:
                        final arr:Array<Dynamic> = cast lit.value;
                        for (elem in arr) {
                            if (elem is NExpr && !isOriginalScriptExpression(cast elem)) {
                                return false;
                            }
                        }
                        return true;

                    // For objects, check each field value recursively
                    case Object(_):
                        final fields:Array<NObjectField> = cast lit.value;
                        for (field in fields) {
                            if (!isOriginalScriptExpression(field.value)) {
                                return false;
                            }
                        }
                        return true;
                }

            // String literals are pure if they don't contain interpolations
            case NStringLiteral:
                final str:NStringLiteral = cast expr;
                for (part in str.parts) {
                    switch (part.partType) {
                        case Raw(_):
                            // Raw text is fine
                            continue;
                        case Expr(_):
                            // Interpolated expressions make this impure
                            return false;
                        case Tag(_, content):
                            // Tags need to be checked recursively
                            if (!isOriginalScriptExpression(content)) {
                                return false;
                            }
                    }
                }
                return true;

            // Binary operations are pure if both operands are pure
            case NBinary:
                final bin:NBinary = cast expr;
                return isOriginalScriptExpression(bin.left) && isOriginalScriptExpression(bin.right);

            // Unary operations are pure if the operand is pure
            case NUnary:
                final un:NUnary = cast expr;
                return isOriginalScriptExpression(un.operand);

            // All the following expression types depend on external state or functions
            case NAccess, NArrayAccess, NCall:
                return false;
        }

        // Any other expression type is considered impure
        return false;

    }

    /**
     * Determines if a node is a beat call.
     * A beat call is a special function call that executes a beat instead of a normal function.
     *
     * @param node The node to check
     * @param scopeLevel Optional scope level to search in (defaults to current scope)
     * @return True if the node is a beat call
     */
    function isBeatCall(node:AstNode, scopeLevel:Int = -1):Bool {

        if (node is NCall) {
            return resolveBeatRefFromCall(cast node) != null;
        }

        return false;

    }

    /**
     * Returns true if the call is the dynamic `call(target, args...)` special
     * form: a bare `call` identifier that isn't shadowed by any script binding.
     */
    function isDynamicCallForm(call:NCall):Bool {

        if (call.target is NAccess) {
            final access:NAccess = cast call.target;
            if (access.target == null && access.name == "call") {
                return !resolvesExistingBinding("call");
            }
        }

        return false;

    }

    /**
     * Resolves a beat by name against the RUNTIME scope walk (registered
     * nested beats first, then top-level beats). Only used as fallback for
     * node-less contexts (function code, engine helpers); node-anchored
     * resolution goes through resolveBeatRefFromNode (lexical).
     */
    public function resolveBeatByName(name:String, scopeLevel:Int = -1):Null<NBeatDecl> {
        var result:NBeatDecl = null;
        eachResolutionScope(scopeLevel, scope -> {
            final b = scope.beatByName(name);
            if (b != null) {
                result = b;
                return true;
            }
            return false;
        });
        if (result != null) return result;
        return topLevelBeats.get(name);
    }

    /**
     * Resolves a beat by name like resolveBeatByName, but also builds the
     * scope chain to capture for a beat reference: the resolution path from
     * the root up to and including the declaring scope (empty for top-level
     * beats). Used to create RuntimeBeatRef values.
     */
    public function resolveBeatRefByName(name:String):Null<RuntimeBeatRef> {

        var result:RuntimeBeatRef = null;

        function walk(scopes:Array<RuntimeScope>, startIndex:Int):Void {
            var i = startIndex;
            while (i >= 0) {
                final scope = scopes[i];
                final b = scope.beatByName(name);
                if (b != null) {
                    result = new RuntimeBeatRef(b, scopes.slice(0, i + 1));
                    return;
                }
                if (scope.captured != null) {
                    // Closure boundary: continue into the captured chain, then stop
                    walk(scope.captured, scope.captured.length - 1);
                    return;
                }
                i--;
            }
        }

        walk(stack, stack.length - 1);
        if (result != null) return result;

        final topLevel = topLevelBeats.get(name);
        if (topLevel != null) {
            return new RuntimeBeatRef(topLevel, []);
        }

        return null;

    }

    /**
     * Resolves a beat by name from the given node's LEXICAL position, using
     * the same resolution as the editor (Lens): innermost enclosing beat
     * outward, order-independent, nested beats shadowing outer and top-level
     * ones. When the resolved beat's declaring scope is live on the stack,
     * the returned reference captures that scope chain (like beat references
     * do), so the beat keeps its lexical context when invoked.
     *
     * Falls back to the runtime scope walk only when no node is available
     * (function code and engine helpers).
     *
     * @param name The beat name to resolve
     * @param node The node used as lexical anchor (null in node-less contexts)
     */
    public function resolveBeatRefFromNode(name:String, node:Node):Null<RuntimeBeatRef> {

        if (node == null) {
            // Node-less contexts (function code, helpers): runtime walk
            return resolveBeatRefByName(name);
        }

        final lexical = lens.findBeatByNameFromNode(name, node);
        if (lexical == null) {
            return null;
        }

        return new RuntimeBeatRef(lexical, captureChainForBeat(lexical));

    }

    /**
     * Builds the scope chain to capture for a lexically resolved beat: the
     * live scopes from root up to and including the beat's declaring scope,
     * honoring closure boundaries. Returns an empty array when the beat is
     * top-level or its declaring scope is not live (chainless).
     */
    function captureChainForBeat(beat:NBeatDecl):Array<RuntimeScope> {

        final parentBeat = lens.getFirstParentOfType(beat, NBeatDecl);
        if (parentBeat == null) {
            // Top-level beat, nothing to capture
            return [];
        }

        var result:Array<RuntimeScope> = null;

        function walk(scopes:Array<RuntimeScope>, startIndex:Int):Void {
            var i = startIndex;
            var parentMatch = -1;
            while (i >= 0) {
                final scope = scopes[i];
                // Prefer the scope where the beat is registered
                if (scope.beats != null && scope.beats.indexOf(beat) != -1) {
                    result = scopes.slice(0, i + 1);
                    return;
                }
                // Remember the innermost scope of the lexical parent beat,
                // in case the declaration line has not registered yet
                if (parentMatch == -1 && scope.beat == parentBeat) {
                    parentMatch = i;
                }
                if (scope.captured != null) {
                    // Closure boundary: continue into the captured chain, then stop
                    walk(scope.captured, scope.captured.length - 1);
                    if (result == null && parentMatch != -1) {
                        result = scopes.slice(0, parentMatch + 1);
                    }
                    return;
                }
                i--;
            }
            if (result == null && parentMatch != -1) {
                result = scopes.slice(0, parentMatch + 1);
            }
        }

        walk(stack, stack.length - 1);

        return result != null ? result : [];

    }

    /**
     * Resolves a runtime value to a beat reference, for dynamic targets like
     * `beat(expr)`, `-> beat(expr)` and `+ beat(expr)`.
     * Accepts a beat reference (keeps its captured chain), a beat value
     * (wrapped without capture), or a string resolved lexically from the
     * node's position (capturing the declaring chain when it is live,
     * exactly like static name resolution).
     *
     * @param value The evaluated target value
     * @param node Node used as lexical anchor and to report errors
     */
    function resolveDynamicBeatTarget(value:Any, node:AstNode):RuntimeBeatRef {

        if (value is RuntimeBeatRef) {
            return cast value;
        }

        if (value is NBeatDecl) {
            return new RuntimeBeatRef(cast value, []);
        }

        if (value is String) {
            final name:String = value;
            final resolved = resolveBeatRefFromNode(name, node);
            if (resolved == null) {
                throw beatNotFoundError(name, node);
            }
            return resolved;
        }

        throw RuntimeError.of(I18n.text('Invalid dynamic beat target: {value}', {value: valueToString(value)}), node.pos);

    }

    /**
     * Builds the error for an unresolved beat name. When the name exists
     * somewhere else in the script (another scope), the error teaches the
     * beat-reference workflow instead of just failing.
     */
    function beatNotFoundError(name:String, node:AstNode):RuntimeError {

        final pos = node != null ? node.pos : script.pos;

        for (decl in lens.getNodesOfType(NBeatDecl, true)) {
            if (decl.name == name) {
                return RuntimeError.of(I18n.text("Beat {name} can't be reached from here. Store a reference (ref = {name}) where it is visible to use it elsewhere.", {name: name}), pos);
            }
        }

        return RuntimeError.of(I18n.text('Beat {name} not found', {name: name}), pos);

    }

    /**
     * Resolves a call node to a beat reference if the call's target is a
     * bare identifier naming a beat (lexical resolution from the call's
     * position). This allows handling beat calls differently from regular
     * function calls.
     *
     * @param call The call node to resolve
     * @return The beat reference if found, null otherwise
     */
    function resolveBeatRefFromCall(call:NCall):Null<RuntimeBeatRef> {

        // If target is a simple identifier, it might be a nested beat call
        if (call.target is NAccess) {
            final access:NAccess = cast call.target;
            if (access.target == null) {
                return resolveBeatRefFromNode(access.name, access);
            }
        }

        return null;

    }

    /**
     * Evaluates a call node.
     * If the call references a beat, it executes the beat.
     * Otherwise, it evaluates it as a regular function call.
     *
     * @param call The call node to evaluate
     * @param next Callback to call when evaluation completes
     */
    function evalCall(call:NCall, next:()->Void) {

        final resolvedRef = resolveBeatRefFromCall(call);

        // If beat found, evaluate it
        if (resolvedRef != null) {
            // Evaluate call arguments in the caller scope and pass them
            // as beat parameters
            final argValues = evaluateBeatArgs(resolvedRef.beat, call.args, call.pos);
            evalBeatRun(resolvedRef.beat, next, argValues, resolvedRef.stack.length > 0 ? resolvedRef.stack : null);
            return;
        }

        // In other situations, try a regular function call
        evaluateFunctionCall(call, next);

    }

    /**
     * Evaluates a transition node.
     * Transitions cause execution to jump to a different beat,
     * clearing the current execution stack.
     *
     * @param transition The transition node to evaluate
     */
    function evalTransition(transition:NTransition) {

        var resolvedRef:RuntimeBeatRef = null;

        if (transition.targetExpr != null) {
            // Dynamic target: -> beat(expr, args...)
            final value:Any = evaluateExpression(transition.targetExpr);
            if (value is String && (value:String) == ".") {
                // Dynamic end of stream, mirrors -> .
                if (transition.args != null && transition.args.length > 0) {
                    throw RuntimeError.of(I18n.text('Cannot pass arguments when ending the script'), transition.pos);
                }
                finish();
                return;
            }
            resolvedRef = resolveDynamicBeatTarget(value, transition);
        }
        else {
            final beatName = transition.target;
            if (beatName == ".") {
                finish();
                return;
            }

            // Resolve lexically from the transition's position
            resolvedRef = resolveBeatRefFromNode(beatName, transition);

            // If still nothing found, not good...
            if (resolvedRef == null) {
                throw beatNotFoundError(beatName, transition);
            }
        }

        // Evaluate arguments in the caller scope, before the stack is cleared
        final argValues = evaluateBeatArgs(resolvedRef.beat, transition.args, transition.pos);

        // Beat found, let's go!
        transitionToBeat(resolvedRef.beat, argValues, resolvedRef.stack.length > 0 ? resolvedRef.stack : null);

    }

    /**
     * If translations are available, checks for a hash comment on the node and returns
     * the translated string literal if found. Otherwise returns the original string.
     *
     * Walks the import ancestor chain from the node's own file up to root,
     * trying each scoped key in turn. A translation defined in an ancestor's
     * `.<lang>.lor` file applies to descendants that don't translate the same
     * key themselves. Siblings (non-ancestor files) never share translations.
     */
    /**
     * Evaluates the text of a line in its language: the translation's when the
     * line is translated, the script's otherwise. `plural()` follows it.
     */
    function evaluateLine(str:NStringLiteral, translated:Bool):{text:String, tags:Array<TextTag>} {
        final wasInLine = context.inLine;
        final previousLanguage = context.lineLanguage;
        context.inLine = true;
        context.lineLanguage = translated ? translationLocale() : sourceLanguage();
        final content = try {
            evaluateString(str);
        }
        catch (e:Dynamic) {
            context.inLine = wasInLine;
            context.lineLanguage = previousLanguage;
            throw e;
        }
        context.inLine = wasInLine;
        context.lineLanguage = previousLanguage;
        if (str.quotes == DoubleQuotes) {
            // Double quotes around a displayed line are part of what it shows.
            // Backticks are the delimiter that shows nothing.
            final tags:Array<TextTag> = [for (tag in content.tags) {
                closing: tag.closing,
                value: tag.value,
                offset: tag.offset + 1
            }];
            return {text: '"' + content.text + '"', tags: tags};
        }
        return content;
    }

    /**
     * The language `plural()` follows: the one of the line being evaluated, or
     * out of a line, the translation's, else the script's. Null when unknown.
     */
    @:allow(loreline.Functions)
    function pluralLanguage():Null<String> {
        if (context.inLine) return context.lineLanguage;
        return translationLocale() ?? sourceLanguage();
    }

    /** The language of the translations, as `Loreline.loadLocale` keeps it */
    function translationLocale():Null<String> {
        final literal = context.translations?.get(Loreline.TRANSLATIONS_LOCALE);
        if (literal == null || literal.parts.length != 1) return null;
        return switch literal.parts[0].partType {
            case Raw(text): text;
            case _: null;
        }
    }

    /** The `language` of the script's metadata, only the played file's */
    function sourceLanguage():Null<String> {
        if (!context.sourceLanguageRead) {
            final language:Any = script.getMetadataField('language');
            context.sourceLanguage = language is String ? language : null;
            context.sourceLanguageRead = true;
        }
        return context.sourceLanguage;
    }

    function getTranslatedString(node:AstNode, str:NStringLiteral):NStringLiteral {
        if (translations != null) {
            final id = findHashCommentId(node, str);
            if (id != null && script.filePath != null) {
                for (relPath in lens.getNodeAncestorFilePaths(node)) {
                    final scoped = translations.get(relPath + '#' + id);
                    if (scoped != null) {
                        return scoped;
                    }
                }
            }
        }
        return str;
    }

    function findHashCommentId(node:AstNode, str:NStringLiteral):Null<String> {
        return AstUtils.findHashComment(node, str);
    }

    /**
     * Evaluates a string literal into text with tags.
     * This handles interpolation and tag processing.
     *
     * @param str The string literal to evaluate
     * @return Object containing the evaluated text and any tags
     */
    function evaluateString(str:NStringLiteral):{text:String, tags:Array<TextTag>} {
        // A literal made only of raw text gives the same text every time: it is
        // evaluated once per context, unless a host processor could change it
        final original = str;
        final constant = !context.userStringProcessors && isRawOnlyString(str);
        if (constant) {
            final cached = context.constantStrings.get(original);
            if (cached != null) return {text: cached, tags: []};
        }

        // Run string literal processors (e.g. plural pipe syntax)
        for (i in 0...stringLiteralProcessors.length) {
            str = stringLiteralProcessors[i](str);
        }

        final buf = new loreline.TextUnits.TextUnitsBuf();
        final tags:Array<TextTag> = [];
        var offset = 0;

        final numParts = str.parts.length;

        var keepWhitespace = (str.quotes != Unquoted);

        var trailingTextPartIndex = -1;
        if (!keepWhitespace) {
            var n = numParts - 1;
            while (n >= 0) {
                final part = str.parts[n];
                switch part.partType {
                    case Raw(_):
                        // This is the trailing text part
                        trailingTextPartIndex = n;
                        break;
                    case Expr(_):
                        break; // No trailing text part
                    case Tag(_, _):
                        n--;
                }
            }
        }

        for (i in 0...numParts) {
            final part = str.parts[i];

            switch (part.partType) {
                case Raw(text):
                    text = prepareRawText(text, str.quotes, !keepWhitespace, i == trailingTextPartIndex);
                    if (text.uLength() > 0) keepWhitespace = true;
                    // Tags count the characters shown, not the units of the target
                    final shown = unescapeRawText(text);
                    buf.add(shown);
                    offset += Chars.count(shown);

                case Expr(expr):
                    keepWhitespace = true;
                    // Character values print their name via valueToString,
                    // whether referenced directly or through a variable/param
                    final value = evaluateExpression(expr);
                    final text = valueToString(value);
                    offset += Chars.count(text);
                    buf.add(text);

                case Tag(closing, expr):
                    final tagValue = evaluateString(expr).text;
                    tags.push({
                        closing: closing,
                        value: tagValue,
                        offset: offset
                    });
            }
        }

        final text = buf.toString();
        if (constant) {
            context.constantStrings.set(original, text);
        }
        return {
            text: text,
            tags: tags
        };

    }

    /**
     * Whether a string literal holds raw text only: no interpolation, no tag.
     */
    static function isRawOnlyString(str:NStringLiteral):Bool {
        for (part in str.parts) {
            switch part.partType {
                case Raw(_):
                case _: return false;
            }
        }
        return true;
    }

    /**
     * Processes plural pipe syntax in string literal parts.
     * Transforms `word1|word2` and `(text1|text2)` patterns in Raw parts preceded by Expr parts
     * into synthetic NCall nodes that invoke the plural() function.
     */
    function pluralPipeProcess(str:NStringLiteral):NStringLiteral {
        var changed = false;
        var newParts:Array<NStringPart> = null;

        for (i in 0...str.parts.length) {
            final part = str.parts[i];
            switch (part.partType) {
                case Raw(text):
                    if (rawTextHasUnescapedPipe(text)) {
                        // The count: the interpolation before, one in a tag included
                        final countExpr = PluralPipes.countExpr(str.parts, i);
                        if (countExpr != null) {
                            if (!changed) {
                                // Copy parts up to this point
                                newParts = [for (j in 0...i) str.parts[j]];
                                changed = true;
                            }
                            // Transform this Raw part, adding new parts to newParts
                            transformPipeRaw(text, countExpr, part.pos, newParts);
                            continue;
                        }
                    }

                case _:
            }

            if (changed) {
                newParts.push(part);
            }
        }

        if (!changed) return str;

        return new NStringLiteral(str.id, str.pos, str.quotes, newParts);
    }

    function rawTextHasUnescapedPipe(text:String):Bool {
        final len = text.uLength();
        var i = 0;
        while (i < len) {
            final c = text.uCharCodeAt(i);
            if (c == "\\".code) {
                i += 2;
                continue;
            }
            if (c == "|".code) return true;
            i++;
        }
        return false;
    }

    function transformPipeRaw(text:String, countExpr:NExpr, pos:Position, parts:Array<NStringPart>):Void {
        var segStart = 0;
        for (pipe in PluralPipes.scan(text)) {
            // Emit text before the plural
            if (pipe.start > segStart) {
                parts.push(new NStringPart(NodeId.UNDEFINED, pos, Raw(text.uSubstring(segStart, pipe.start))));
            }
            parts.push(new NStringPart(NodeId.UNDEFINED, pos, Expr(makePluralCall(countExpr, pipe.forms, pipe.thresholds, pos))));
            segStart = pipe.end;
        }
        // Emit remaining text
        final len = text.uLength();
        if (segStart < len) {
            parts.push(new NStringPart(NodeId.UNDEFINED, pos, Raw(text.uSubstring(segStart, len))));
        }
    }

    /** `plural(count, forms...)`, each threshold a number before its form */
    function makePluralCall(countExpr:NExpr, forms:Array<String>, thresholds:Array<Null<Int>>, pos:Position):NCall {
        final target = new NAccess(NodeId.UNDEFINED, pos, null, "plural");
        final args:Array<NExpr> = [countExpr];
        for (i in 0...forms.length) {
            final threshold = thresholds[i];
            if (threshold != null) {
                args.push(new NLiteral(NodeId.UNDEFINED, pos, threshold, Number));
            }
            args.push(new NStringLiteral(NodeId.UNDEFINED, pos, DoubleQuotes,
                [new NStringPart(NodeId.UNDEFINED, pos, Raw(forms[i]))]));
        }
        return new NCall(NodeId.UNDEFINED, pos, target, args);
    }

    /**
     * The text of a raw part of a string, before its escapes are read: trimmed
     * at its start and end when asked, and, in an unquoted string, without its
     * comments and the indentation of its continuation lines.
     */
    static function prepareRawText(text:String, quotes:Quotes, trimStart:Bool, trimEnd:Bool):String {
        if (trimStart) text = text.ltrim();
        if (trimEnd) text = text.rtrim();
        if (quotes == Unquoted) {
            text = stripStringComments(text);
            text = stripStringIndent(text);
        }
        return text;
    }

    /**
     * The text a raw part of a string shows: `\n`, `\r` and `\t` read as
     * such, any other escaped character as itself, `$$` as `$` and `##` as `#`.
     */
    static function unescapeRawText(text:String):String {
        #if (neko || php)
        final chars = TextUnits.toCodes(text);
        #else
        final chars = text;
        #end
        final len = chars.uLength();
        final buf = new loreline.TextUnits.TextUnitsBuf();
        var prevIsDollar:Bool = false;
        var prevIsHash:Bool = false;
        var escaped:Bool = false;
        for (i in 0...len) {
            final c = chars.uCharCodeAt(i);
            if (escaped) {
                if (c == "n".code) {
                    buf.addChar("\n".code);
                }
                else if (c == "r".code) {
                    buf.addChar("\r".code);
                }
                else if (c == "t".code) {
                    buf.addChar("\t".code);
                }
                else {
                    buf.addChar(c);
                }
                escaped = false;
                prevIsDollar = false;
                prevIsHash = false;
            }
            else if (c == "\\".code) {
                escaped = true;
                prevIsDollar = false;
                prevIsHash = false;
            }
            else if (c == "$".code) {
                if (prevIsDollar) {
                    buf.addChar(c);
                    prevIsDollar = false;
                }
                else {
                    prevIsDollar = true;
                }
                prevIsHash = false;
            }
            else if (c == "#".code) {
                if (prevIsHash) {
                    // ## -> single #
                    buf.addChar(c);
                    prevIsHash = false;
                }
                else {
                    prevIsHash = true;
                }
                prevIsDollar = false;
            }
            else {
                if (prevIsHash) {
                    buf.addChar("#".code);
                    prevIsHash = false;
                }
                buf.addChar(c);
            }
        }
        // Flush trailing single #
        if (prevIsHash) {
            buf.addChar("#".code);
        }
        return buf.toString();
    }

    /**
     * The text of a string made of raw text only, as the script shows it, read
     * without running the story: used for the metadata of a story.
     */
    public static function constantText(str:NStringLiteral):String {
        final buf = new StringBuf();
        var keepWhitespace = str.quotes != Unquoted;
        var trailing = -1;
        if (!keepWhitespace) {
            for (i in 0...str.parts.length) {
                switch str.parts[i].partType {
                    case Raw(_): trailing = i;
                    case _:
                }
            }
        }
        for (i in 0...str.parts.length) {
            switch str.parts[i].partType {
                case Raw(text):
                    text = prepareRawText(text, str.quotes, !keepWhitespace, i == trailing);
                    if (text.uLength() > 0) keepWhitespace = true;
                    buf.add(unescapeRawText(text));
                case _:
            }
        }
        return buf.toString();
    }

    static function stripStringIndent(content:String):String {
        if (content.indexOf("\n") == -1) return content;

        final lines = content.split("\n");
        var minIndent:Int = -1;

        // Compute minimum indent across continuation lines. The first line never
        // counts: it either had its leading whitespace stripped by ltrim() already,
        // or the part starts mid-line (right after an interpolation or a tag), where
        // leading spaces are text and not indentation at all.
        for (i in 1...lines.length) {
            final line = lines[i];
            if (line.uLength() == 0) continue;
            var indent = 0;
            while (indent < line.uLength()) {
                final c = line.uCharCodeAt(indent);
                if (c != " ".code && c != "\t".code) break;
                indent++;
            }
            // Whitespace-only lines count as well: a line holding nothing but the
            // indentation that precedes an interpolation is still real indentation
            // (see test/Expressions-TernaryLineStart.lor). A line with content and
            // no indentation gives minIndent = 0, which strips nothing.
            if (minIndent == -1 || indent < minIndent) {
                minIndent = indent;
            }
        }

        // Strip minIndent from continuation lines only (not the first line)
        if (minIndent > 0) {
            for (i in 1...lines.length) {
                if (lines[i].uLength() > 0) {
                    lines[i] = lines[i].uSubstring(minIndent);
                }
            }
            content = lines.join("\n");
        }

        return content;
    }

    static function stripStringComments(content:String):String {

        #if (neko || php)
        final chars = TextUnits.toCodes(content);
        #else
        final chars = content;
        #end
        final result = new TextUnitsBuf();
        final len:Int = chars.uLength();
        var i:Int = 0;

        while (i < len) {
            final c = chars.uCharCodeAt(i);

            // Check for line comment
            if (c == "/".code && i + 1 < len && chars.uCharCodeAt(i + 1) == "/".code) {
                // Skip to the end of line or end of string
                while (i < len && chars.uCharCodeAt(i) != "\n".code) {
                    i++;
                }
                continue;
            }

            // Check for multiline comment
            if (c == "/".code && i + 1 < len && chars.uCharCodeAt(i + 1) == "*".code) {
                // Remember if we had a space before the comment
                final hadSpaceBefore = (i > 0 && chars.uCharCodeAt(i - 1) == " ".code);

                // Skip the opening /*
                i += 2;

                // Find the end of multiline comment
                while (i + 1 < len && !(chars.uCharCodeAt(i) == "*".code && chars.uCharCodeAt(i + 1) == "/".code)) {
                    i++;
                }

                // Skip the closing */
                i += 2;

                // Check if there's a space after the comment
                final hasSpaceAfter = (i < len && chars.uCharCodeAt(i) == " ".code);

                // If we had a space before and there's a space after, skip the space after
                // to avoid having double spaces
                if (hadSpaceBefore && hasSpaceAfter) {
                    i++;
                }

                // Add a single space in place of the comment if there wasn't one before
                // and there isn't one after
                if (!hadSpaceBefore && !hasSpaceAfter && i < len) {
                    result.addChar(" ".code);
                }

                continue;
            }

            // Normal character, add to result
            result.addChar(c);
            i++;
        }

        return result.toString();

    }

    /**
     * Evaluates a condition expression for an if statement or choice option.
     * Converts the result to a boolean with the truthiness of Values.
     *
     * @param expr The condition expression to evaluate
     * @return True if the condition evaluates to a truthy value
     */
    function evaluateCondition(expr:NExpr):Bool {

        return Values.isTruthy(evaluateExpression(expr));

    }

    /**
     * Invokes an already-resolved function value with evaluated arguments.
     * Handles async results and wraps errors, exactly like standalone
     * function calls always did.
     *
     * @param fn The function value to invoke
     * @param args Evaluated argument values
     * @param pos Position used to report errors
     * @param next Optional callback for asynchronous execution
     * @return The result of the function call
     */
    function callFunctionValue(fn:Any, args:Array<Any>, pos:Position, next:()->Void):Any {
        try {
            var result:Any = VarArgs.call(null, fn, args);
            if (result != null && !(result is Async)) {
                // Hosts may return reference markers; resolve them back
                result = hostValueToRuntime(result);
            }
            if (result != null && result is Async) {
                if (next == null) {
                    throw RuntimeError.of(I18n.text('Cannot call async function in expression'), pos);
                }
                else {
                    final asyncResult:Async = cast result;
                    asyncResult.func(next);
                }
            }
            else if (next != null) {
                next();
            }
            return result;
        }
        catch (e:Dynamic) {
            if (e is loreline.lorscript.Expr.Error) {
                final lorscriptErr:loreline.lorscript.Expr.Error = cast e;
                throw RuntimeError.of(I18n.text('Error in function: {error}', {error: lorscriptErr.e}), pos);
            }
            if (e is RuntimeError && (cast e:RuntimeError).pos == null) {
                // An error of a built-in function about its arguments: its
                // message as it is, at the position of the call
                throw RuntimeError.at(cast e, pos);
            }
            throw RuntimeError.of(I18n.text('Error when calling function: {error}', {error: e}), pos);
            return null;
        }
    }

    /**
     * Returns true if the given bare identifier resolves to any existing
     * binding: scope temporary state, node state, top level state field,
     * character, function or beat. Unlike resolveAccess(), this never
     * auto-creates anything and never throws.
     */
    function resolvesExistingBinding(name:String):Bool {

        var found = false;
        eachResolutionScope(-1, scope -> {
            if (scope.state != null && Objects.fieldExists(this, scope.state.fields, name)) {
                found = true;
                return true;
            }
            if (scope.node != null) {
                final stateInNode = nodeStates.get(scope.node.id);
                if (stateInNode != null && Objects.fieldExists(this, stateInNode.fields, name)) {
                    found = true;
                    return true;
                }
            }
            return false;
        });
        if (found) return true;

        if (Objects.fieldExists(this, topLevelState.fields, name)) return true;
        if (topLevelCharacters.exists(name)) return true;
        if (topLevelFunctions.exists(name)) return true;
        if (resolveBeatByName(name) != null) return true;

        return false;

    }

    /**
     * Evaluates the call(target, args...) special form: the first argument
     * resolves to a FUNCTION (a function value, or a string naming one),
     * called with the remaining arguments. Beats are rejected with a hint
     * to use beat(...) instead.
     *
     * @param call The call node (target is the bare `call` identifier)
     * @param next Optional callback for asynchronous execution
     * @return The function result
     */
    function evaluateDynamicCall(call:NCall, next:()->Void):Any {

        if (call.args.length == 0) {
            throw RuntimeError.of(I18n.text('call() requires a target argument'), call.pos);
        }

        final targetValue:Any = evaluateExpression(call.args[0]);

        if (RuntimeBeatRef.beatOf(targetValue) != null) {
            throw RuntimeError.of(I18n.text('call() can only call functions. Use beat(...) to call a beat.'), call.pos);
        }

        var fn:Any = null;

        if (Reflect.isFunction(targetValue)) {
            fn = targetValue;
        }
        else if (targetValue is String) {
            final name:String = targetValue;
            if (resolveBeatByName(name) != null) {
                throw RuntimeError.of(I18n.text('call() can only call functions. Use beat(...) to call a beat.'), call.pos);
            }
            if (topLevelFunctions.exists(name)) {
                fn = topLevelFunctions.get(name);
            }
        }

        if (fn != null) {
            final values = [for (i in 1...call.args.length) (evaluateExpression(call.args[i]):Any)];
            return callFunctionValue(fn, values, call.pos, next);
        }

        throw RuntimeError.of(I18n.text('call() target is not a function: {value}', {value: valueToString(targetValue)}), call.pos);

    }

    /**
     * Evaluates a function call in an expression context.
     * If next is provided, the function may execute asynchronously.
     * If next is null, the function must execute synchronously.
     *
     * @param call The function call node to evaluate
     * @param next Optional callback for asynchronous execution
     * @return The result of the function call
     * @throws RuntimeError if an async function is called in an expression context without a next callback
     */
    function evaluateFunctionCall(call:NCall, next:()->Void):Any {

        // If target is a simple identifier, it might be a nested beat call
        if (call.target is NAccess) {
            final access:NAccess = cast call.target;
            if (access.target == null) {
                // Dynamic call special form: call(target, args...), only when
                // the script doesn't define its own binding named `call`
                if (access.name == "call" && !resolvesExistingBinding("call")) {
                    return evaluateDynamicCall(call, next);
                }

                // Handle standalone function calls
                final target = evaluateExpression(call.target);
                if (target != null) {
                    if (Reflect.isFunction(target)) {
                        final args = [for (arg in call.args) evaluateExpression(arg)];
                        return callFunctionValue(target, args, call.pos, next);
                    }
                }

            }
            else {
                // Handle method calls (obj.method())
                final obj = RuntimeCharacterRef.fieldsOf(evaluateExpression(access.target));
                var helper:Any = null;

                final objBeat = RuntimeBeatRef.beatOf(obj);
                if (obj is String) {
                    helper = Objects.getStringHelper(this, access.name);
                } else if (Arrays.isArray(obj)) {
                    helper = Objects.getArrayHelper(this, access.name);
                } else if (objBeat != null) {
                    helper = Objects.getBeatHelper(this, access.name);
                } else if (Objects.isFields(obj)) {
                    helper = Objects.getMapHelper(this, access.name);
                }

                if (helper != null && Reflect.isFunction(helper)) {
                    final args = [for (arg in call.args) evaluateExpression(arg)];
                    // Beat helpers receive the plain beat, even when called on a reference
                    args.insert(0, objBeat != null ? (objBeat : Any) : obj);
                    final result:Any = VarArgs.call(null, helper, args);
                    if (result != null && result is Async) {
                        if (next == null) {
                            throw RuntimeError.of(I18n.text('Cannot call async function in expression'), call.pos);
                        }
                        else {
                            final asyncResult:Async = cast result;
                            asyncResult.func(next);
                        }
                    }
                    else if (next != null) {
                        next();
                    }
                    return result;
                } else if (helper == null && !((obj is String) || Arrays.isArray(obj) || Objects.isFields(obj))) {
                    final method = Reflect.getProperty(obj, access.name);
                    if (Reflect.isFunction(method)) {
                        final args = [for (arg in call.args) evaluateExpression(arg)];
                        final result:Any = Reflect.callMethod(obj, method, args);
                        if (result != null && result is Async) {
                            if (next == null) {
                                throw RuntimeError.of(I18n.text('Cannot call async function in expression'), call.pos);
                            }
                            else {
                                final asyncResult:Async = cast result;
                                asyncResult.func(next);
                            }
                        }
                        else if (next != null) {
                            next();
                        }
                        return result;
                    }
                }
            }
        }

        // If we get here, the call target was invalid
        throw RuntimeError.of(I18n.text('Invalid call target: {target}', {target: printLoreline(call.target) ?? Type.getClassName(Type.getClass(call.target))}), call.pos);

    }

    /**
     * Evaluates an array literal to a runtime array.
     * Each element is evaluated recursively.
     *
     * @param expr The array literal expression to evaluate
     * @return The resulting array
     */
    function evaluateArrayLiteral(expr:Array<Dynamic>):Any {

        return Arrays.fromValues([for (elem in expr) evaluateExpression(elem)]);

    }

    /**
     * Evaluates an object literal to a runtime object.
     * Each field value is evaluated recursively.
     *
     * @param expr The object literal expression to evaluate
     * @return The resulting object
     */
    function evaluateObjectLiteral(expr:Array<NObjectField>):Any {

        #if (loreline_jvm_api && loreline_use_jvm_types && !macro)
        final result = new java.util.LinkedHashMap();
        for (field in expr) {
            result.put(field.name, evaluateExpression(field.value));
        }
        return result;
        #elseif (loreline_cs_api && loreline_use_cs_types && !macro)
        cs.Syntax.code('System.Collections.Generic.Dictionary<string,object> result = new System.Collections.Generic.Dictionary<string,object>()');
        for (field in expr) {
            final val = evaluateExpression(field.value);
            cs.Syntax.code('result[{0}] = {1}', field.name, val);
        }
        return cs.Syntax.code('result');
        #elseif (loreline_gdscript_api && loreline_use_gd_types && !macro)
        // Native Godot Dictionary, consistent with Objects.createFields.
        final obj:Dynamic = untyped __gdscript__("{}");
        for (field in expr) {
            final val = evaluateExpression(field.value);
            untyped __gdscript__("{0}[{1}] = {2}", obj, field.name, val);
        }
        return obj;
        #elseif (js && loreline_use_js_types && !macro)
        // Plain JS object, consistent with Objects.createFields on this target.
        final obj:Dynamic = {};
        for (field in expr) {
            Reflect.setField(obj, field.name, evaluateExpression(field.value));
        }
        return obj;
        #else
        final obj = new Map<String, Any>();
        for (field in expr) {
            obj.set(field.name, evaluateExpression(field.value));
        }
        return obj;
        #end

    }

    /**
     * Evaluates an expression to its runtime value.
     * This is the core expression evaluation function that handles all expression types.
     *
     * @param expr The expression to evaluate
     * @return The runtime value of the expression
     * @throws RuntimeError if the expression can't be evaluated
     */
    function evaluateExpression(expr:NExpr):Any {

        return switch (Type.getClass(expr)) {

            case NLiteral:
                final lit:NLiteral = cast expr;
                switch (lit.literalType) {
                    case Number, Boolean, Null: lit.value;
                    case Array:
                        evaluateArrayLiteral(cast lit.value);
                    case Object(_):
                        evaluateObjectLiteral(cast lit.value);
                }

            case NStringLiteral:
                final str:NStringLiteral = cast expr;
                if (str.parts.length == 1 && str.quotes == Unquoted) {
                    switch str.parts[0].partType {
                        case Expr(expr):
                            // The literal is actually just an unquoted $... interpolation,
                            // so we can treat it as a normal expression in this context.
                            evaluateExpression(expr);
                        case _:
                            evaluateString(str).text;
                    }
                }
                else {
                    evaluateString(str).text;
                }

            case NAccess:
                final access:NAccess = cast expr;
                if (access.target == null && isRootOnlyField(access.name)) {
                    // No scope can hold this name: read the root state directly
                    Objects.getField(this, topLevelState.fields, access.name);
                }
                else {
                    final resolved = resolveAccess(access, access.target, access.name);
                    readAccess(resolved);
                }

            case NArrayAccess:
                final arrAccess:NArrayAccess = cast expr;
                final target = evaluateExpression(arrAccess.target);
                final index = evaluateExpression(arrAccess.index);

                if (Arrays.isArray(target) && (index is Float || index is Int)) {
                    final i:Int = Std.int(index);
                    if (i < 0 || i >= Arrays.arrayLength(target)) {
                        throw RuntimeError.of(I18n.text('Array index out of bounds: {index}', {index: i}), arrAccess.pos);
                    }
                    else {
                        Arrays.arrayGet(target, i);
                    }
                }
                else if (index is String) {
                    if (target == null) {
                        throw RuntimeError.of(I18n.text("Cannot access field '{field}' of null", {field: index}), arrAccess.pos);
                    }
                    Objects.getField(this, target, index);
                }
                else {
                    throw RuntimeError.of(I18n.text('Invalid array access'), arrAccess.pos);
                }

            case NBinary:
                final bin:NBinary = cast expr;
                switch bin.op {
                    case OpAnd(_) | OpOr(_):
                        // Short-circuit: the right side is only evaluated when the left
                        // one leaves the result open. Any value is read as a boolean
                        // with its truthiness, and the result is a boolean.
                        final left = Values.isTruthy(evaluateExpression(bin.left));
                        if (bin.op.match(OpAnd(_)) ? !left : left) {
                            left;
                        }
                        else {
                            Values.isTruthy(evaluateExpression(bin.right));
                        }
                    case _:
                        final left = evaluateExpression(bin.left);
                        final right = evaluateExpression(bin.right);
                        performOperation(bin.op, left, right, bin.pos);
                }

            case NUnary:
                final un:NUnary = cast expr;
                final operand:Any = evaluateExpression(un.operand);
                switch un.op {
                    // Type.typeof rather than `is Int`: on PHP and Lua, `is Int`
                    // fails on a decimal too large for an integer (1e20, INF)
                    case OpMinus if (Type.typeof(operand) == TInt): {
                        final v:Int = operand;
                        -v;
                    }
                    case OpMinus if (Type.typeof(operand) == TFloat): {
                        final v:Float = operand;
                        -v;
                    }
                    case OpMinus: {
                        // A text written as a number, or an error
                        try {
                            Values.negate(operand);
                        }
                        catch (e:RuntimeError) {
                            throw RuntimeError.at(e, un.pos);
                        }
                    }
                    case OpNot(_):
                        !Values.isTruthy(operand);
                    case _: throw RuntimeError.of(I18n.text('Invalid unary operation'), un.pos);
                }

            case NTernary:
                final ternary:NTernary = cast expr;
                final condValue = evaluateCondition(ternary.condition);
                condValue ? evaluateExpression(ternary.trueExpr) : evaluateExpression(ternary.falseExpr);

            case NCall:
                evaluateFunctionCall(cast expr, null);

            case _:
                throw new RuntimeError('Unsupported expression type: ${Type.getClassName(Type.getClass(expr))}', expr.pos);
        }

    }

    /**
     * Reads the value from a runtime access.
     * This handles field access, array access, character access, and function access.
     *
     * @param access The runtime access to read
     * @return The value at the access location
     * @throws RuntimeError if the access is invalid
     */
    function readAccess(access:RuntimeAccess):Any {

        return switch access {

            case FieldAccess(pos, obj, name):
                if (obj == null) {
                    throw RuntimeError.of(I18n.text("Cannot read field '{name}' of null", {name: name}), pos);
                }
                Objects.getField(this, obj, name);

            case ArrayAccess(pos, array, index):
                Arrays.arrayGet(array, index);

            case CharacterAccess(pos, name):
                if (topLevelCharacters.exists(name)) {
                    final character = topLevelCharacters.get(name);
                    if (character.characterRef == null) {
                        character.characterRef = new RuntimeCharacterRef(name, character);
                    }
                    character.characterRef;
                }
                else {
                    throw RuntimeError.of(I18n.text('Character not found: {name}', {name: name}), pos);
                }

            case FunctionAccess(pos, name):
                if (topLevelFunctions.exists(name)) {
                    topLevelFunctions.get(name);
                }
                else {
                    throw RuntimeError.of(I18n.text('Function not found: {name}', {name: name}), pos);
                }

            case BeatAccess(pos, ref):
                ref;

            case MetadataAccess(pos):
                // Made anew on each read, so that the script can't change it
                evaluateObjectLiteral(script.metadataBlock().fields);

        }

    }

    /**
     * Writes a value to a runtime access location.
     * This handles field access and array access.
     * Character and function access cannot be written to.
     *
     * @param access The runtime access to write to
     * @param value The value to write
     * @throws RuntimeError if the access is invalid or not writable
     */
    function writeAccess(access:RuntimeAccess, value:Any):Void {

        switch access {
            case FieldAccess(pos, obj, name):
                if (obj == null) {
                    throw RuntimeError.of(I18n.text("Cannot set field '{name}' of null", {name: name}), pos);
                }
                Objects.setField(this, obj, name, value);

            case ArrayAccess(pos, array, index):
                Arrays.arraySet(array, index, value);

            case CharacterAccess(pos, name):
                throw RuntimeError.of(I18n.text('Cannot overwrite character: {name}', {name: name}), pos);

            case FunctionAccess(pos, name):
                throw RuntimeError.of(I18n.text('Cannot overwrite function: {name}', {name: name}), pos);

            case BeatAccess(pos, ref):
                throw RuntimeError.of(I18n.text('Cannot overwrite beat: {name}', {name: ref.beat.name}), pos);

            case MetadataAccess(pos):
                throw metadataChangeError(pos);

        }

    }

    /**
     * Resolves an assignment target to a runtime access.
     * This is used to determine where to write a value in an assignment.
     *
     * @param target The target expression to resolve
     * @return The runtime access to write to
     * @throws RuntimeError if the target is not assignable
     */
    function resolveAssignmentTarget(target:NExpr):RuntimeAccess {

        return switch (Type.getClass(target)) {

            case NAccess:
                final access:NAccess = cast target;
                if (access.target != null && readsMetadata(access.target)) {
                    throw metadataChangeError(access.pos);
                }
                resolveAccess(access, access.target, access.name);

            case NArrayAccess:
                final arrAccess:NArrayAccess = cast target;
                if (readsMetadata(arrAccess.target)) {
                    throw metadataChangeError(arrAccess.pos);
                }
                final target = evaluateExpression(arrAccess.target);
                final index = evaluateExpression(arrAccess.index);

                if (Arrays.isArray(target) && (index is Float || index is Int)) {
                    final i:Int = Std.int(index);
                    ArrayAccess(arrAccess.pos, target, i);
                }
                else if (index is String) {
                    if (target == null) {
                        throw RuntimeError.of(I18n.text("Cannot access field '{field}' of null", {field: index}), arrAccess.pos);
                    }
                    FieldAccess(arrAccess.pos, target, index);
                }
                else {
                    throw RuntimeError.of(I18n.text('Invalid array access target'), arrAccess.pos);
                }

            case _:
                throw RuntimeError.of(I18n.text('Invalid assignment target'), target.pos);
        }

    }

    /**
     * Resolves an access expression to a runtime access.
     * This handles finding variables, character fields, and functions in the appropriate scopes.
     *
     * @param access The access expression to resolve
     * @param target Optional target object for field access
     * @param name The name to access
     * @return The resolved runtime access
     * @throws RuntimeError if the access cannot be resolved
     */
    /**
     * Whether a name is a field of the root state that no scope of the stack can
     * shadow (see Lens.isRootOnlyName). Never with the `dynamicFields` option:
     * the fields objects of the scopes may then answer for any name.
     */
    inline function isRootOnlyField(name:String):Bool {
        return !dynamicFields
            && lens.isRootOnlyName(name)
            && Objects.fieldExists(this, topLevelState.fields, name);
    }

    function resolveAccess(access:NAccess, ?target:NExpr, name:String):RuntimeAccess {

        if (target != null) {
            final evaluated = evaluateExpression(target);
            if (evaluated == null) {
                final targetName = if (Type.getClass(target) == NAccess) (cast target : NAccess).name else null;
                throw RuntimeError.of(
                    targetName != null
                        ? I18n.text("Cannot access field '{name}': '{target}' is null or doesn't exist", {name: name, target: targetName})
                        : I18n.text("Cannot access field '{name}' of null value", {name: name}),
                    target.pos
                );
            }
            return FieldAccess(target.pos, RuntimeCharacterRef.fieldsOf(evaluated), name);
        }

        // A name only the root state can hold: no scope to walk
        if (isRootOnlyField(name)) {
            return FieldAccess(
                access?.pos ?? currentScope?.node?.pos ?? script.pos,
                topLevelState.fields,
                name
            );
        }

        // Iterate through scopes to identify a matching state field or character name
        var scopeAccess:RuntimeAccess = null;
        eachResolutionScope(-1, scope -> {

            // Check temporary state
            if (scope.state != null) {
                if (Objects.fieldExists(this, scope.state.fields, name)) {
                    scopeAccess = FieldAccess(
                        access?.pos ?? currentScope?.node?.pos ?? script.pos,
                        scope.state.fields,
                        name
                    );
                    return true;
                }
            }

            if (scope.node != null) {

                // Check node state
                final stateInNode = nodeStates.get(scope.node.id);
                if (stateInNode != null) {
                    if (Objects.fieldExists(this, stateInNode.fields, name)) {
                        scopeAccess = FieldAccess(
                            access?.pos ?? currentScope?.node?.pos ?? script.pos,
                            stateInNode.fields,
                            name
                        );
                        return true;
                    }
                }
            }

            return false;
        });
        if (scopeAccess != null) return scopeAccess;

        // Look for state fields
        if (Objects.fieldExists(this, topLevelState.fields, name)) {
            return FieldAccess(
                access?.pos ?? currentScope?.node?.pos ?? script.pos,
                topLevelState.fields,
                name
            );
        }

        // Look for characters
        if (topLevelCharacters.exists(name)) {
            return CharacterAccess(
                access?.pos ?? currentScope?.node?.pos ?? script.pos,
                name
            );
        }

        // Look for functions
        if (topLevelFunctions.exists(name)) {
            return FunctionAccess(
                access?.pos ?? currentScope?.node?.pos ?? script.pos,
                name
            );
        }

        // Beat name fallback: identifier resolves to a beat reference (with
        // its captured scope chain) if it names a lexically reachable beat
        final beatRef = resolveBeatRefFromNode(name, access);
        if (beatRef != null) {
            return BeatAccess(
                access?.pos ?? currentScope?.node?.pos ?? script.pos,
                beatRef
            );
        }

        // The metadata of the story, unless a name of the script hides it
        if (name == 'metadata' && script.metadataBlock() != null) {
            return MetadataAccess(access?.pos ?? currentScope?.node?.pos ?? script.pos);
        }

        if (!strictAccess) {
            // When variable is not resolved, write to top level state
            return FieldAccess(
                access?.pos ?? currentScope?.node?.pos ?? script.pos,
                topLevelState.fields,
                name
            );
        }

        throw RuntimeError.of(I18n.text('Unknown name: {name}', {name: name}), access?.pos ?? currentScope?.node?.pos ?? script.pos);

    }

    /**
     * Whether an expression reads the story's metadata or something inside it,
     * like `metadata.credits` in `metadata.credits.music = …`.
     */
    function readsMetadata(expr:NExpr):Bool {
        var root:Null<NExpr> = expr;
        while (root != null) {
            if (root is NAccess) {
                final access:NAccess = cast root;
                if (access.target == null) {
                    return access.name == 'metadata'
                        && resolveAccess(access, null, access.name).match(MetadataAccess(_));
                }
                root = access.target;
            }
            else if (root is NArrayAccess) {
                root = (cast root:NArrayAccess).target;
            }
            else {
                return false;
            }
        }
        return false;
    }

    function metadataChangeError(pos:Position):RuntimeError {
        return RuntimeError.of(I18n.text("The story's metadata can't be changed by the script"), pos);
    }

    static inline function numberOf(value:Dynamic, type:ValueType):Float {
        return Values.numberOf(value, type);
    }

    /**
     * Helper for getting human-readable type names in errors
     *
     * @param t The type to get a name for
     * @return A human-readable name for the type
     */
    function getTypeName(t:ValueType):String {
        return switch t {
            case TNull: "Null";
            case TInt: "Int";
            case TFloat: "Float";
            case TBool: "Bool";
            case TObject: "Object";
            case TFunction: "Function";
            case TClass(c): Type.getClassName(c);
            case TEnum(e): Type.getEnumName(e);
            case TUnknown: "Unknown";

            #if haxe5
            case TInt64: "Int64";
            #end
        }
    }

    /**
     * Performs a binary operation on two values.
     * Handles arithmetic, comparison, and logical operations.
     *
     * @param op The operator to apply
     * @param left The left operand
     * @param right The right operand
     * @param pos The source position for error reporting
     * @return The result of the operation
     * @throws RuntimeError if the operation is invalid for the given types
     */
    /**
     * Values.arithmetic, its errors at the position of the operation.
     */
    function arithmetic(op:String, left:Any, right:Any, pos:Position):Any {
        try {
            return Values.arithmetic(op, left, right, this);
        }
        catch (e:RuntimeError) {
            throw RuntimeError.at(e, pos ?? currentScope?.node?.pos ?? script.pos);
        }
    }

    function performOperation(op:TokenType, left:Dynamic, right:Dynamic, pos:Position):Any {
        // Get precise runtime types
        final leftType = Type.typeof(left);
        final rightType = Type.typeof(right);

        return switch op {
            case OpPlus:
                switch [leftType, rightType] {
                    // Number + Number
                    case [TInt | TFloat, TInt | TFloat]:
                        numberOf(left, leftType) + numberOf(right, rightType);
                    // A text on either side joins, anything else is an error
                    case _:
                        arithmetic('+', left, right, pos);
                }

            case OpMinus | OpMultiply | OpDivide | OpModulo:
                switch [leftType, rightType] {
                    case [TInt | TFloat, TInt | TFloat]:
                        final leftNum = numberOf(left, leftType);
                        final rightNum = numberOf(right, rightType);
                        switch op {
                            case OpMinus: leftNum - rightNum;
                            case OpMultiply: leftNum * rightNum;
                            case OpDivide:
                                if (rightNum == 0) throw RuntimeError.of(I18n.text('Division by zero'), pos ?? currentScope?.node?.pos ?? script.pos);
                                leftNum / rightNum;
                            case OpModulo:
                                if (rightNum == 0) throw RuntimeError.of(I18n.text('Modulo by zero'), pos ?? currentScope?.node?.pos ?? script.pos);
                                leftNum % rightNum;
                            case _: throw "Unreachable";
                        }
                    // Texts written as numbers, or an error
                    case _:
                        arithmetic(switch op {
                            case OpMinus: '-';
                            case OpMultiply: '*';
                            case OpDivide: '/';
                            case _: '%';
                        }, left, right, pos);
                }

            case OpEquals(_) | OpNotEquals(_):
                // Any two values compare, with the equality of Values
                final result = if (left is String && right is String) {
                    (left : String) == (right : String);
                } else {
                    Values.equals(left, right);
                };
                switch op {
                    case OpEquals(_): result;
                    case OpNotEquals(_): !result;
                    case _: throw "Unreachable";
                }

            case OpGreater | OpGreaterEq | OpLess | OpLessEq:
                switch [leftType, rightType] {
                    case [TInt | TFloat, TInt | TFloat]:
                        final leftNum = numberOf(left, leftType);
                        final rightNum = numberOf(right, rightType);
                        switch op {
                            case OpGreater: leftNum > rightNum;
                            case OpGreaterEq: leftNum >= rightNum;
                            case OpLess: leftNum < rightNum;
                            case OpLessEq: leftNum <= rightNum;
                            case _: throw "Unreachable";
                        }
                    case _ if (Values.canCompare(left, right)):
                        // A number and a text written as a number
                        final order = Values.compare(left, right);
                        switch op {
                            case OpGreater: order > 0;
                            case OpGreaterEq: order >= 0;
                            case OpLess: order < 0;
                            case OpLessEq: order <= 0;
                            case _: throw "Unreachable";
                        }
                    case _:
                        throw RuntimeError.of(I18n.text('Cannot compare {a} and {b}', {a: Values.describeForError(left), b: Values.describeForError(right)}), pos ?? currentScope?.node?.pos ?? script.pos);
                }

            case OpAnd(_) | OpOr(_):
                switch op {
                    case OpAnd(_): Values.isTruthy(left) && Values.isTruthy(right);
                    case _: Values.isTruthy(left) || Values.isTruthy(right);
                }

            case _:
                throw RuntimeError.of(I18n.text('Invalid operation: {op}', {op: op}), pos ?? currentScope?.node?.pos ?? script.pos);
        }
    }

    /**
     * Converts a value to its string representation.
     * Used for string interpolation and output.
     *
     * @param value The value to convert to a string
     * @return The string representation of the value
     */
    function valueToString(value:Any):String {
        return Values.textOf(value, this);
    }

    function printLoreline(node:Node):String {

        try {
            final printer = new Printer();
            printer.enableComments = false;
            return printer.print(node).trim();
        }
        catch (e:Any) {
            return null;
        }

    }

    #if loreline_debug_interpreter
    public static dynamic function debug(message:String, ?pos:haxe.PosInfos) {
        trace(message);
    }
    #else
    macro static function debug(expr:haxe.macro.Expr) {
        return macro null;
    }
    #end

}