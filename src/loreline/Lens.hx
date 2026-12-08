package loreline;

import loreline.i18n.I18n;

import haxe.ds.Either;
import haxe.io.Path;
import loreline.Imports;
import loreline.AstUtils;
import loreline.Node;
import loreline.Position;

using StringTools;
using loreline.TextUnits;

/**
 * Something worth pointing out in a when block, for editors.
 */
typedef WhenWarning = {
    /** Where it is */
    var pos:Position;
    /** What to tell the writer */
    var message:String;
    /** Whether it is likely a mistake (a warning), or just good to know (information) */
    var isWarning:Bool;
    /** What it is about, for code that can't read the message, which may be translated */
    var ?kind:String;
}

/**
 * Something about a name that is likely a mistake, for editors.
 */
typedef NameWarning = {
    /** Where it is */
    var pos:Position;
    /** What to tell the writer */
    var message:String;
}

class Reference<T:Node> {

    public var target:T;

    public var origin:Node;

    public function new(target:T, origin:Node) {
        this.target = target;
        this.origin = origin;
    }

}

class FuncLorscript {

    public var func(default, null):NFunctionDecl;

    public var codeToLorscript(default, null):CodeToLorscript;

    public var lorscript(default, null):String = null;

    public var expr(default, null):loreline.lorscript.Expr = null;

    public var error(default, null):loreline.Error = null;

    public function new(func:NFunctionDecl) {

        this.func = func;

        this.codeToLorscript = new CodeToLorscript();

        try {
            this.lorscript = codeToLorscript.process(func.code);
        }
        catch (e:Any) {
            if (e is Error) {
                this.error = e;
                this.error.pos = func.pos.withOffset(
                    codeToLorscript.inputText,
                    this.error.pos.offset,
                    this.error.pos.length,
                    func.pos.offset
                );
            }
            this.lorscript = codeToLorscript.output.toString();
        }

        try {
            final parser = new loreline.lorscript.Parser();
            parser.resumeErrors = false;
            parser.allowJSON = true;
            parser.allowTypes = true;
            this.expr = parser.parseString(lorscript, func.name ?? '?');
        }
        catch (e:Any) {
            if (this.error == null) {
                if (e is loreline.lorscript.Expr.Error) {
                    final lorscriptError:loreline.lorscript.Expr.Error = cast e;
                    final text:Null<loreline.i18n.I18nText> = lorscriptError.text ?? errorText(lorscriptError.e);
                    this.error = new WrappedError(
                        lorscriptError,
                        text != null ? text.toString() : switch lorscriptError.e {
                            case ECustom(msg): msg;
                            case _: '';
                        },
                        codeToLorscript.toLorelinePos(func.pos, lorscriptError.pmin, lorscriptError.pmax)
                    );
                    if (text != null) {
                        this.error.template = text.template;
                        this.error.params = text.params;
                    }
                }
                else if (e is Error) {
                    this.error = cast e;
                    this.error.pos = func.pos.withOffset(
                        codeToLorscript.inputText,
                        this.error.pos.offset,
                        this.error.pos.length,
                        func.pos.offset
                    );
                }
            }

            try {
                final parser = new loreline.lorscript.Parser();
                parser.resumeErrors = true;
                parser.allowJSON = true;
                parser.allowTypes = true;
                this.expr = parser.parseString(lorscript, func.name ?? '?');
            }
            catch (e2) {}
        }

    }

    /**
     * The message the editors show for an error in function code, or null
     * for a custom one, which has its own text.
     */
    public static function errorText(e:loreline.lorscript.Expr.ErrorDef):Null<loreline.i18n.I18nText> {
        return switch e {
            case EInvalidChar(c): I18n.text("Invalid character: '{char}' ({code})", {char: StringTools.isEof(c) ? "EOF" : String.fromCharCode(c), code: c});
            case EUnexpected(s): I18n.text('Unexpected: {token}', {token: s});
            case EUnterminatedString: I18n.text('Unterminated string');
            case EUnterminatedComment: I18n.text('Unterminated multiline comment');
            case EInvalidPreprocessor(msg): I18n.text('Invalid preprocessor: {text}', {text: msg});
            case EUnknownVariable(v): I18n.text('Unknown variable: {name}', {name: v});
            case EInvalidIterator(v): I18n.text('Invalid iterator: {name}', {name: v});
            case EInvalidOp(op): I18n.text('Invalid operator: {op}', {op: op});
            case EInvalidAccess(f): I18n.text('Invalid access to field {field}', {field: f});
            case ECustom(msg): null;
        }
    }

}

@:structInit
class LorscriptCompletion {

    public var locals:OrderedStringMap<loreline.lorscript.Checker.TType> = null;

    public var completion:loreline.lorscript.Checker.Completion = null;

}

/**
 * Utility class for analyzing Loreline scripts without executing them.
 * Provides methods for finding nodes, variables, references, etc.
 */
/**
 * A clause `name is literal` a condition requires, see Lens.indexClausesOf.
 */
@:structInit
class WhenIndexClause {
    public var name:String;
    public var literal:NStringLiteral;
}

/**
 * A run of plain rules of a when block, see Lens.whenRun.
 */
@:structInit
class WhenRun {
    /** Index of the first rule of the run */
    public var start:Int;
    /** Index after the last rule of the run */
    public var end:Int;
    /** Whether every condition of the run is pure */
    public var pure:Bool;
    /** The indices of the run by decreasing criteria count, written order within a count */
    public var byScore:Array<Int>;
}

/**
 * The numbers a rule accepts for a value it compares with numbers, as an
 * interval: `gold > 10` accepts what is above 10, `gold > 10 and gold <= 50`
 * what is between 10 and 50, and `gold == 30` only 30. See
 * Lens.whenOutrankers.
 */
@:structInit
class WhenThreshold {
    /** The value compared, as written */
    public var value:String;
    /** Whether the interval has a lower bound */
    public var hasMin:Bool = false;
    /** The lower bound */
    public var min:Float = 0;
    /** Whether the lower bound itself is left out (`>`) */
    public var minExcluded:Bool = false;
    /** Whether the interval has an upper bound */
    public var hasMax:Bool = false;
    /** The upper bound */
    public var max:Float = 0;
    /** Whether the upper bound itself is left out (`<`) */
    public var maxExcluded:Bool = false;
}

/**
 * What whenOutrankers compares between the rules of a when block.
 */
@:structInit
class WhenRuleShape {
    /** The intervals of the rule, one per value compared with numbers, sorted by value */
    public var thresholds:Array<WhenThreshold>;
    /**
     * What two rules must share to compare: the criteria count, the clauses
     * that are not thresholds, and the values compared with numbers
     */
    public var key:String;
    /**
     * The names the condition reads that a scope may hold (see
     * Lens.isRootOnlyName), or null when there is none: two rules of
     * different blocks only compare when each of them is the same variable
     * for both
     */
    public var scopedNames:Null<Array<String>> = null;
    /**
     * Every name the condition reads, or null when there is none: what is
     * checked instead of `scopedNames` when the script doesn't tell which
     * names a scope may hold (see InterpreterOptions.dynamicFields)
     */
    public var names:Null<Array<String>> = null;
}

/**
 * The shape of a when rule, kept even when it has none.
 */
@:structInit
class WhenRuleShapeHolder {
    public var shape:Null<WhenRuleShape> = null;
}

/**
 * The outrankers of a when block or of a rule, kept even when there are none.
 */
@:structInit
class WhenOutrankers {
    /** For each rule of a block, the indices of the rules that outrank it */
    public var byIndex:Null<Array<Null<Array<Int>>>> = null;
    /** The rules that outrank a rule */
    public var rules:Null<Array<NWhenRule>> = null;
}

class Lens {
    /** The script being analyzed */
    final script:Script;

    /** Map of all nodes by their unique ID, built on first use, see buildNodeMaps */
    var nodesById:Null<NodeIdLookup<Node>> = null;

    /** Map of node IDs to their parent nodes */
    final parentNodes:NodeIdLookup<Node> = new NodeIdLookup();

    /** Map of node IDs to their child nodes, built on first use, see buildNodeMaps */
    var childNodes:Null<NodeIdLookup<Array<Node>>> = null;

    final lorscriptFunctions:NodeIdMap<FuncLorscript> = new NodeIdMap();

    /**
     * Results of findBeatByNameFromNode, by node then by name. The resolution is
     * lexical: it only depends on where the node is in the script, so a result
     * holds for the life of this lens. A miss is kept too, as a holder with a
     * null beat.
     */
    final beatsByNameFromNode:NodeIdLookup<Map<String, {beat:Null<NBeatDecl>}>> = new NodeIdLookup();

    /**
     * Criteria counts of when rules (AstUtils.whenRuleScore), computed once.
     */
    final whenRuleScores:NodeIdMap<Int> = new NodeIdMap();

    /**
     * The names a scope on the stack may hold, see isRootOnlyName. Built on
     * first use.
     */
    var scopedNames:Null<Map<String, Bool>> = null;

    /** Whether a condition is pure, see isPureCondition. */
    final pureConditions:NodeIdMap<Bool> = new NodeIdMap();

    /** The indexable clauses of conditions, see indexClausesOf. */
    final indexClauses:NodeIdMap<Array<WhenIndexClause>> = new NodeIdMap();

    /** The outrankers of the rules of when blocks, by block, see whenOutrankers. */
    final whenBlockOutrankers:NodeIdMap<WhenOutrankers> = new NodeIdMap();

    /** The shapes of when rules, by rule, see whenRuleShape. */
    final whenRuleShapes:NodeIdMap<WhenRuleShapeHolder> = new NodeIdMap();

    static final NO_SHAPE:WhenRuleShapeHolder = {};

    /** The outrankers of when rules, by rule, see whenRuleOutrankers. */
    final whenRuleOutrankersById:NodeIdMap<WhenOutrankers> = new NodeIdMap();

    static final NO_OUTRANKERS:WhenOutrankers = {};

    /** The runs of plain rules of when blocks, by block then start index, see whenRun. */
    final whenRuns:NodeIdMap<Map<Int, WhenRun>> = new NodeIdMap();

    /**
     * The top-level beats, characters and functions of the script and of the
     * files it imports, by name, the first met in the order of a walk of the
     * tree (see buildTopLevelDeclarations). Built on first use: looking one up by
     * walking the top level for each dialogue or transition costs as many
     * steps as there are beats, on every line of a large script.
     */
    var topLevelBeats:Null<Map<String, NBeatDecl>> = null;

    var topLevelCharacters:Null<Map<String, NCharacterDecl>> = null;

    var topLevelFunctions:Null<Map<String, NFunctionDecl>> = null;

    /** The when blocks of the script and its imports, see getWhenStatements. */
    final whenStatements:Array<NWhenStatement> = [];

    /** The beats named `_` outside imports, see getDefaultBeats. */
    final defaultBeats:Array<NBeatDecl> = [];

    /**
     * The states below the root or temporary, and the beats with parameters,
     * of the script and its imports: the nodes collectScopedNames reads.
     */
    final scopeNodes:Array<Node> = [];

    public function new(script:Script) {
        this.script = script;
        initialize();
    }

    /**
     * Initialize all the lookups and analysis data
     */
    function initialize() {
        // Only the parents are mapped here: the interpreter reads them all along.
        // The nodes by id and the children serve restores and editor tools, and
        // cost as much again on a large script: they are built on first use
        script.each((node, parent) -> {
            if (parent != null) {
                parentNodes.set(node.id, parent);
            }

            // Nodes some caches need, found here rather than by another walk
            if (node is NWhenStatement) {
                whenStatements.push(cast node);
            }
            else if (node is NStateDecl) {
                final state:NStateDecl = cast node;
                if (state.temporary || parent == null || !(parent is Script)) scopeNodes.push(node);
            }
            else if (node is NBeatDecl) {
                final beat:NBeatDecl = cast node;
                if (beat.params != null && beat.params.length > 0) scopeNodes.push(node);
                if (beat.name == '_' && !isImported(beat)) defaultBeats.push(beat);
            }
        });
    }

    /**
     * Whether a node comes from an imported script. Its parents are already
     * mapped when initialize visits it.
     */
    function isImported(node:Node):Bool {
        var current = parentNodes.get(node.id);
        while (current != null && !(current is Script)) {
            current = parentNodes.get(current.id);
        }
        return current != null && current != script;
    }

    /**
     * Builds the maps of the nodes by id and of their children.
     */
    function buildNodeMaps():Void {
        final byId = new NodeIdLookup<Node>();
        final children = new NodeIdLookup<Array<Node>>();
        script.each((node, parent) -> {
            byId.set(node.id, node);
            if (parent != null) {
                var list = children.get(parent.id);
                if (list == null) {
                    list = [];
                    children.set(parent.id, list);
                }
                list.push(node);
            }
        });
        nodesById = byId;
        childNodes = children;
    }

    /**
     * The when blocks of the script and its imports.
     */
    public function getWhenStatements():Array<NWhenStatement> {
        return whenStatements;
    }

    /**
     * The beats named `_` outside imports: the unnamed beat the parser wraps
     * top-level content in.
     */
    public function getDefaultBeats():Array<NBeatDecl> {
        return defaultBeats;
    }

    public function getNodeById(id:NodeId):Null<Node> {
        if (nodesById == null) buildNodeMaps();
        return nodesById.get(id);
    }

    /**
     * Gets the node at the given position
     * @param pos Position to check
     * @return Most specific node at that position, or null if none found
     */
    public function getNodeAtPosition(pos:Position):Null<Node> {
        var bestMatch:Null<Node> = null;

        script.eachExcludingImported((node, parent) -> {
            final nodePos = node.pos;
            if (nodePos.length > 0 &&
                nodePos.offset <= pos.offset &&
                nodePos.offset + nodePos.length >= pos.offset) {

                // The deepest node wins, in tree order. Except at a boundary,
                // where the node the cursor just left meets the raw text that
                // follows: right after `$name`, the name is what is meant, and
                // a raw part of a string never beats a node it touches
                final rawStartingHere = node is NStringPart && nodePos.offset == pos.offset
                    && switch (cast node:NStringPart).partType { case Raw(_): true; case _: false; };
                final bestEndsHere = bestMatch != null && bestMatch.pos.offset + bestMatch.pos.length == pos.offset;
                if (!(rawStartingHere && bestEndsHere)) {
                    bestMatch = node;
                }
            }
        });

        return bestMatch;
    }

    /**
     * Gets the closest node before or at the given position
     * @param pos Position to check
     * @return Most specific node at that position or before, or null if none found
     */
    public function getClosestNodeAtOrBeforePosition(pos:Position):Null<Node> {
        var bestMatch:Null<Node> = null;
        var bestDistance:Int = 999999999;

        script.eachExcludingImported((node, parent) -> {
            final nodePos = node.pos;
            final distance = pos.offset - nodePos.offset;
            if (distance >= 0 && distance < bestDistance) {
                bestDistance = distance;
                bestMatch = node;
            }
        });

        return bestMatch;
    }

    /**
     * Gets all nodes of a specific type
     * @param nodeType Class type to find
     * @return Array of matching nodes
     */
    public function getNodesOfType<T:Node>(nodeType:Class<T>, includeImported:Bool = false):Array<T> {
        final matches:Array<T> = [];
        traverse(script, (node, parent) -> {
            if (Std.isOfType(node, nodeType)) {
                matches.push(cast node);
            }
            return includeImported || node == script || !(node is NImportStatement || node is Script);
        });
        return matches;
    }

    /**
     * Collects the unique names of all characters that speak in a dialogue
     * anywhere within the given node's subtree (including dialogues nested in
     * choices, if branches, alternatives, etc.).
     * @param node Root of the subtree to scan
     * @return Unique speaker names, in first-seen order
     */
    public function getDialogueSpeakers(node:Node):Array<String> {
        final speakers:Array<String> = [];
        final seen = new Map<String, Bool>();
        traverse(node, (child, parent) -> {
            if (child is NDialogueStatement) {
                final dialogue:NDialogueStatement = cast child;
                if (dialogue.character != null && !seen.exists(dialogue.character)) {
                    seen.set(dialogue.character, true);
                    speakers.push(dialogue.character);
                }
            }
            return true;
        });
        return speakers;
    }

    /**
     * Gets the parent node of a given node
     * @param node Child node
     * @return Parent node or null if none found
     */
    public function getParentNode(node:Node):Null<Node> {
        return parentNodes.get(node.id);
    }

    /**
     * Gets the first parent node matching the given type
     * @param node Child node
     * @return Parent node or null if none found
     */
    public function getFirstParentOfType<T:Node>(node:Node, type:Class<T>):Null<T> {
        var current:Any = node;
        while (current != null) {
            current = getParentNode(current);
            if (current != null && Type.getClass(current) == type) {
                return current;
            }
        }
        return null;
    }

    /**
     * Returns the file path of the file containing the given node.
     * Walks up the parent chain through NImportStatement nodes to
     * resolve the full path. Returns rootPath if the node is in the root file.
     */
    public function getNodeFilePath(node:Node, rootPath:String):String {
        // Collect NImportStatements from innermost to outermost
        var importChain:Array<NImportStatement> = [];
        var current:Node = node;
        while (current != null) {
            final importStmt = getFirstParentOfType(current, NImportStatement);
            if (importStmt != null) {
                importChain.push(importStmt);
                current = cast importStmt;
            } else {
                break;
            }
        }

        if (importChain.length == 0) return rootPath;

        // Resolve paths from outermost to innermost
        var currentDir = Path.directory(rootPath);
        var ext = Imports.lorExtension(rootPath);
        var resolvedPath = rootPath;

        // Reverse: outermost first
        var i = importChain.length - 1;
        while (i >= 0) {
            final importStmt = importChain[i];
            final rawPath = switch importStmt.path.parts[0].partType {
                case Raw(text): text;
                case _: "";
            };
            resolvedPath = Imports.resolveImportPath(currentDir, rawPath, ext);
            currentDir = Path.directory(resolvedPath);
            i--;
        }

        return resolvedPath;
    }

    /**
     * Returns the chain of file paths from the node's own source file up to
     * the root script, with each Loreline extension stripped. Used by the
     * interpreter for hierarchical translation fallback through the import
     * ancestor chain.
     *
     * The order is most-specific first, root last:
     *   - node in root.lor                                -> ["."]
     *   - node in imports/foo.lor (imported by root)      -> ["imports/foo", "."]
     *   - node in imports/bar.lor (imported by foo.lor)   -> ["imports/bar", "imports/foo", "."]
     */
    public function getNodeAncestorFilePaths(node:Node):Array<String> {
        // Collect NImportStatements from innermost to outermost
        var importChain:Array<NImportStatement> = [];
        var current:Node = node;
        while (current != null) {
            final importStmt = getFirstParentOfType(current, NImportStatement);
            if (importStmt != null) {
                importChain.push(importStmt);
                current = cast importStmt;
            } else {
                break;
            }
        }

        final result:Array<String> = [];

        // Walk outermost -> innermost, building the chain incrementally.
        // Each step adds one more import resolution; we keep every intermediate
        // file path so callers can try them in fallback order.
        var resolved:String = null;
        var i = importChain.length - 1;
        while (i >= 0) {
            final importStmt = importChain[i];
            final importPath = switch importStmt.path.parts[0].partType {
                case Raw(text): text;
                case _: "";
            };
            if (resolved == null) {
                resolved = importPath;
            } else {
                resolved = Path.join([Path.directory(resolved), importPath]);
            }
            result.push(Imports.stripLorExtension(Path.normalize(resolved)));
            i--;
        }

        // We collected outermost -> innermost. Reverse so the node's own file
        // comes first.
        result.reverse();

        // Append root as the final fallback.
        result.push(".");

        return result;
    }

    /**
     * Returns the path of the node's source file relative to the root script,
     * with any Loreline extension (`.lor`/`.lor.txt`) stripped.
     * - Returns "." for nodes in the root script.
     * - Returns the import chain path joined and normalized for nodes in imported files
     *   (e.g. "imports/foo", "../bar").
     * Used by the interpreter to look up scoped translation keys.
     */
    public function getNodeRelativeFilePath(node:Node):String {
        // Collect NImportStatements from innermost to outermost
        var importChain:Array<NImportStatement> = null;
        var current:Node = node;
        while (current != null) {
            final importStmt = getFirstParentOfType(current, NImportStatement);
            if (importStmt != null) {
                if (importChain == null)
                    importChain = [];
                importChain.push(importStmt);
                current = cast importStmt;
            } else {
                break;
            }
        }

        if (importChain == null || importChain.length == 0) return ".";

        // Join the import path strings from outermost to innermost.
        // Each import path is relative to its parent's directory.
        var resolved:String = null;
        var i = importChain.length - 1;
        while (i >= 0) {
            final importStmt = importChain[i];
            final importPath = switch importStmt.path.parts[0].partType {
                case Raw(text): text;
                case _: "";
            };
            if (resolved == null) {
                resolved = importPath;
            } else {
                resolved = Path.join([Path.directory(resolved), importPath]);
            }
            i--;
        }
        return Imports.stripLorExtension(Path.normalize(resolved));
    }

    public function getImportedPaths(rootPath:String):Array<String> {

        final result:Array<String> = [];
        // The root is not one of its own imports, even when a file imports it back
        _getImportedPaths(rootPath, script, result, [Imports.rootImportPath(rootPath) => true]);
        return result;

    }

    function _getImportedPaths(rootPath:String, script:Script, result:Array<String>, used:Map<String,Bool>):Array<String> {

        final rootDir = Path.directory(rootPath);

        if (script == null) {
            script = this.script;
        }

        final ext = Imports.lorExtension(rootPath);

        for (node in script.body) {
            if (node is NImportStatement) {
                final importNode:NImportStatement = cast node;

                final rawPath:String = switch importNode.path.parts[0].partType {
                    case Raw(text): text;
                    case _: "";
                };
                final importPath = Imports.resolveImportPath(rootDir, rawPath, ext);

                if (!used.exists(importPath)) {
                    used.set(importPath, true);
                    result.push(importPath);

                    if (importNode.script != null) {
                        _getImportedPaths(importPath, importNode.script, result, used);
                    }
                }
            }
        }

        return result;

    }

    public function resolveArrayAccess(access:NArrayAccess):Null<Node> {
        // First resolve the target array
        var targetNode:Null<Node> = null;

        // If target is itself an access expression, resolve it recursively
        if (access.target is NAccess) {
            targetNode = resolveAccess(cast access.target);
        }
        // If target is array access, resolve it recursively
        else if (access.target is NArrayAccess) {
            targetNode = resolveArrayAccess(cast access.target);
        }

        // If we couldn't resolve the target, we can't resolve the array access
        if (targetNode == null) {
            return null;
        }

        // Check what kind of node we got for the target
        switch Type.getClass(targetNode) {
            case NLiteral:
                final literal:NLiteral = cast targetNode;
                // Only arrays can be indexed
                if (literal.literalType == Array) {
                    final elements:Array<Dynamic> = cast literal.value;
                    // Try to resolve static numeric indices only
                    if (access.index is NLiteral) {
                        final indexLit:NLiteral = cast access.index;
                        if (indexLit.literalType == Number) {
                            final index:Int = Std.int(indexLit.value);
                            if (index >= 0 && index < elements.length) {
                                // Get the element at the index if it's a node
                                final element = elements[index];
                                if (Std.isOfType(element, Node)) {
                                    return cast element;
                                }
                            }
                        }
                    }
                }

            case NObjectField:
                // If the target resolves to an object field,
                // check if that field's value is an array
                final field:NObjectField = cast targetNode;
                if (field.value is NLiteral) {
                    final literal:NLiteral = cast field.value;
                    if (literal.literalType == Array) {
                        final elements:Array<Dynamic> = cast literal.value;
                        // Try to resolve static numeric indices only
                        if (access.index is NLiteral) {
                            final indexLit:NLiteral = cast access.index;
                            if (indexLit.literalType == Number) {
                                final index:Int = Std.int(indexLit.value);
                                if (index >= 0 && index < elements.length) {
                                    // Get the element at the index if it's a node
                                    final element = elements[index];
                                    if (Std.isOfType(element, Node)) {
                                        return cast element;
                                    }
                                }
                            }
                        }
                    }
                }

            case _:
                // Other node types cannot be indexed
        }

        return null;
    }

    /**
     * Resolves an identifier access to its corresponding node in the AST.
     * Resolution follows the same priority order as the interpreter:
     * 1. State fields in current scope and parent beats
     * 2. Top-level state fields
     * 3. Top-level character declarations
     * 4. Beat declarations
     *
     * @param access The access expression to resolve
     * @return The referenced node if found, null otherwise
     */
    public function resolveAccess(access:NAccess):Null<Node> {
        // First handle field access (obj.field)
        if (access.target != null) {
            // Recursively resolve the target object
            var targetNode = if (access.target is NAccess) {
                resolveAccess(cast access.target);
            }
            // If target is array access, resolve it recursively
            else if (access.target is NArrayAccess) {
                resolveArrayAccess(cast access.target);
            }
            else {
                null;
            }

            if (targetNode != null) {

                if (targetNode is NObjectField) {
                    targetNode = (cast targetNode:NObjectField).value;
                }

                switch Type.getClass(targetNode) {
                    case NCharacterDecl:
                        // If target is a character, look for field in its fields
                        final characterDecl:NCharacterDecl = cast targetNode;
                        for (prop in characterDecl.fields) {
                            if (prop.name == access.name) {
                                return prop;
                            }
                        }
                    case NMetadataDecl:
                        // A field of the metadata block of the story
                        for (field in (cast targetNode:NMetadataDecl).fields) {
                            if (field.name == access.name) {
                                return field;
                            }
                        }
                    case NLiteral:
                        // If target is a literal, check if it is an object
                        final literal:NLiteral = cast targetNode;
                        switch literal.literalType {
                            case Object(style):
                                final fields:Array<NObjectField> = cast literal.value;
                                for (field in fields) {
                                    if (field.name == access.name) {
                                        return field;
                                    }
                                }
                            case _:
                        }
                    case _:
                }
            }

            return null;
        }

        // Handle direct identifier resolution
        final name = access.name;
        if (name == null) return null;

        // 1. Look for state fields in current scope and parent beats
        var currentBeat = getFirstParentOfType(access, NBeatDecl);
        while (currentBeat != null) {
            // Check for state declarations in this beat
            var result:Null<Node> = null;
            traverse(currentBeat, (node, parent) -> {
                if (result != null) return false;

                if (node is NStateDecl) {
                    final stateDecl:NStateDecl = cast node;
                    for (field in stateDecl.fields) {
                        if (field.name == name) {
                            result = field;
                            return false;
                        }
                    }
                }
                return true;
            });

            if (result != null) {
                return result;
            }

            // Move up to parent beat
            currentBeat = getFirstParentOfType(currentBeat, NBeatDecl);
        }

        // 2. Look for fields in top-level state declarations
        var stateField:Null<Node> = null;
        traverse(script, (node, parent) -> {
            if (stateField != null) return false;

            if (node is NStateDecl) {
                final stateDecl:NStateDecl = cast node;
                for (field in stateDecl.fields) {
                    if (field.name == name) {
                        stateField = field;
                        return false;
                    }
                }
            }
            return (node is NImportStatement || node is Script);
        });
        if (stateField != null) {
            return stateField;
        }

        // 3. Look for a top-level character declaration
        final characterDecl = findCharacterByNameFromNode(name, access);
        if (characterDecl != null) {
            return characterDecl;
        }

        // 4. Look for a beat declaration
        final beatDecl = findBeatByNameFromNode(name, access);
        if (beatDecl != null) {
            return beatDecl;
        }

        // 5. Look for a top-level function declaration
        final functionDecl = findFunctionByNameFromNode(name, access);
        if (functionDecl != null) {
            return functionDecl;
        }

        // 6. Finally, the metadata block of the story, when nothing above has its name
        if (name == 'metadata') {
            return script.metadataBlock();
        }

        // Nothing found
        return null;
    }

    /**
     * Finds and returns the beat declaration referenced by the given call.
     * This method searches through the beat declarations to find a match based on the call's fields.
     * @param call The call object containing the reference to search for
     * @return The referenced beat declaration if found, null otherwise
     */
    public function findBeatFromAccess(access:NAccess):Null<NBeatDecl> {

        if (access.target == null && access.name != null) {
            return findBeatByNameFromNode(access.name, access);
        }

        return null;

    }

    /**
     * Finds the beat parameter referenced by the given bare access, if any.
     * Walks the enclosing beats from innermost to outermost (matching the
     * runtime scope precedence) and returns the first parameter whose name
     * matches the access.
     * @param access The access to resolve
     * @return The matching parameter and its owning beat, or null
     */
    public function findBeatParamFromAccess(access:NAccess):Null<{param:NBeatParam, beat:NBeatDecl}> {

        if (access.target != null || access.name == null) return null;

        var parentBeat = getFirstParentOfType(access, NBeatDecl);
        while (parentBeat != null) {
            if (parentBeat.params != null) {
                for (param in parentBeat.params) {
                    if (param.name == access.name) {
                        return {param: param, beat: parentBeat};
                    }
                }
            }
            parentBeat = getFirstParentOfType(parentBeat, NBeatDecl);
        }

        return null;

    }

    /**
     * When the given node is (part of) an argument of a call, beat call,
     * transition or insertion, returns the owner node and the argument index.
     * Only expression chains that terminate directly in an args array count;
     * the call target itself is not an argument.
     * @param node The node to check (typically the hovered node)
     * @return The owner node and argument index, or null
     */
    public function findCallArgument(node:Node):Null<{owner:Node, index:Int}> {

        var child:Node = node;
        var parent:Node = getParentNode(child);

        while (parent != null) {

            switch Type.getClass(parent) {

                case NCall:
                    final call:NCall = cast parent;
                    if (call.args != null) {
                        final index = call.args.indexOf(cast child);
                        if (index != -1) return {owner: parent, index: index};
                    }
                    return null;

                case NBeatCall:
                    final beatCall:NBeatCall = cast parent;
                    if (beatCall.args != null) {
                        final index = beatCall.args.indexOf(cast child);
                        if (index != -1) return {owner: parent, index: index};
                    }
                    return null;

                case NTransition:
                    final transition:NTransition = cast parent;
                    if (transition.args != null) {
                        final index = transition.args.indexOf(cast child);
                        if (index != -1) return {owner: parent, index: index};
                    }
                    return null;

                case NInsertion:
                    final insertion:NInsertion = cast parent;
                    if (insertion.args != null) {
                        final index = insertion.args.indexOf(cast child);
                        if (index != -1) return {owner: parent, index: index};
                    }
                    return null;

                case _:
                    // Keep climbing only through expressions (an argument can
                    // be a nested expression); stop at statement boundaries
                    if (!(parent is NExpr)) return null;
            }

            child = parent;
            parent = getParentNode(child);
        }

        return null;

    }

    /**
     * Finds and returns the beat declaration referenced by the given transition.
     * This method searches through the beat declarations to find a match based on the transition's fields.
     * @param transition The transition object containing the reference to search for
     * @return The referenced beat declaration if found, null otherwise
     */
    public function findBeatFromTransition(transition:NTransition):Null<NBeatDecl> {

        // Dynamic targets cannot be resolved statically
        if (transition.targetExpr != null) return null;

        return findBeatByNameFromNode(transition.target, transition);

    }

    /**
     * Finds and returns the beat declaration referenced by the given insertion.
     * This method searches through the beat declarations to find a match based on the insertion's fields.
     * @param insertion The insertion object containing the reference to search for
     * @return The referenced beat declaration if found, null otherwise
     */
    public function findBeatFromInsertion(insertion:NInsertion):Null<NBeatDecl> {

        // Dynamic targets cannot be resolved statically
        if (insertion.targetExpr != null) return null;

        return findBeatByNameFromNode(insertion.target, insertion);

    }

    public function findBeatByPathFromNode(path:String, node:Node):Null<NBeatDecl> {

        final parts = path.split('.');

        var beat = findBeatByNameFromNode(parts[0], node);

        var i = 1;
        while (beat != null && i < parts.length) {
            final name = parts[i];
            var foundBeat = null;
            traverse(beat, (node, parent) -> {
                if (node is NBeatDecl) {
                    final beat:NBeatDecl = cast node;
                    if (beat.name == name) {
                        foundBeat = beat;
                    }
                    return false;
                }
                else {
                    return foundBeat == null;
                }
            });
            beat = foundBeat;
            i++;
        }

        return beat;

    }

    public function isTopLevelNode(node:Node):Bool {

        if (node is AstNode) {
            final astNode:AstNode = cast node;
            return script.body.indexOf(astNode) != -1;
        }

        return false;

    }

    public function findTopLevelBeatFromNode(node:Node):Null<NBeatDecl> {

        if (isTopLevelNode(node)) {
            if (node is NBeatDecl) {
                return cast node;
            }
            else {
                return null;
            }
        }
        else {
            var resolved = getFirstParentOfType(node, NBeatDecl);
            while (resolved != null && !isTopLevelNode(resolved)) {
                resolved = getFirstParentOfType(resolved, NBeatDecl);
            }
            if (resolved != null && resolved is NBeatDecl) {
                return cast resolved;
            }
        }

        return null;

    }

    /**
     * The criteria count of a when rule, see AstUtils.whenRuleScore. It only
     * depends on the condition, so it is computed once.
     */
    public function whenRuleScore(rule:NWhenRule):Int {
        final cached = whenRuleScores.get(rule.id);
        if (cached != null) return cached;
        final score = AstUtils.whenRuleScore(rule);
        whenRuleScores.set(rule.id, score);
        return score;
    }

    /**
     * Whether no scope of the stack can hold a field of that name, so that the
     * name can only refer to the root state (or to a character, a function or a
     * beat). The scopes hold the fields of the states declared below the root
     * and of the temporary states, in any file, the parameters of beats, and the
     * fields the interpreter keeps on nodes. Everything else lives in the root
     * state, whatever beat is running or inserted.
     */
    public function isRootOnlyName(name:String):Bool {
        if (scopedNames == null) scopedNames = collectScopedNames();
        return !scopedNames.exists(name);
    }

    /**
     * Builds now the lookups this lens would otherwise build on first use and
     * that need a walk of the whole script, see Interpreter.prepareCaches.
     */
    public function prepareCaches():Void {
        if (scopedNames == null) scopedNames = collectScopedNames();
    }

    function collectScopedNames():Map<String, Bool> {
        final names = new Map<String, Bool>();
        for (node in scopeNodes) {
            if (node is NStateDecl) {
                final state:NStateDecl = cast node;
                for (field in state.fields) {
                    names.set(field.name, true);
                }
            }
            else {
                final beat:NBeatDecl = cast node;
                for (param in beat.params) {
                    names.set(param.name, true);
                }
            }
        }
        for (internal in ['_whenTick', '_played', '_lastPlayed']) {
            names.set(internal, true);
        }
        return names;
    }

    /**
     * Whether evaluating a condition can have no effect besides its value: it
     * calls nothing and assigns nothing. Only such a condition may be left
     * unevaluated when its value is known or cannot matter.
     */
    public function isPureCondition(expr:NExpr):Bool {
        final cached = pureConditions.get(expr.id);
        if (cached != null) return cached;
        var pure = !(expr is NCall || expr is NAssign);
        if (pure) {
            // Through the nodes themselves rather than traverse: a condition is
            // small, and a lookup of its children per node costs more than
            // visiting all of them
            expr.each((node, parent) -> {
                if (node is NCall || node is NAssign) pure = false;
            });
        }
        pureConditions.set(expr.id, pure);
        return pure;
    }

    /**
     * The clauses `x is "text"` (or `"text" is x`) a condition requires: the
     * clauses joined by `and` at its top level that compare a name only the
     * root state can hold (see isRootOnlyName) with a literal made of raw
     * text. When the fact is a string that differs from the literal, the
     * condition is false whatever the rest says.
     */
    public function indexClausesOf(condition:NExpr):Array<WhenIndexClause> {
        final cached = indexClauses.get(condition.id);
        if (cached != null) return cached;
        final result:Array<WhenIndexClause> = [];
        collectIndexClauses(condition, result);
        indexClauses.set(condition.id, result);
        return result;
    }

    function collectIndexClauses(expr:NExpr, result:Array<WhenIndexClause>):Void {
        if (!(expr is NBinary)) return;
        final binary:NBinary = cast expr;
        switch binary.op {
            case OpAnd(_) if (expr.parens == 0):
                collectIndexClauses(binary.left, result);
                collectIndexClauses(binary.right, result);
            case OpEquals(_):
                var clause = indexClauseOf(binary.left, binary.right);
                if (clause == null) clause = indexClauseOf(binary.right, binary.left);
                if (clause != null) result.push(clause);
            case _:
        }
    }

    function indexClauseOf(nameExpr:NExpr, literalExpr:NExpr):Null<WhenIndexClause> {
        if (!(nameExpr is NAccess) || !(literalExpr is NStringLiteral)) return null;
        final access:NAccess = cast nameExpr;
        if (access.target != null || !isRootOnlyName(access.name)) return null;
        final literal:NStringLiteral = cast literalExpr;
        if (literal.parts.length == 0) return null;
        for (part in literal.parts) {
            switch part.partType {
                case Raw(_):
                case _: return null;
            }
        }
        return {name: access.name, literal: literal};
    }

    /**
     * The run of plain rules (no insertion) of a when block starting at `start`:
     * where it ends, whether every condition in it is pure, and its indices by
     * decreasing criteria count, in written order within a count.
     */
    public function whenRun(when:NWhenStatement, start:Int):WhenRun {
        var runs = whenRuns.get(when.id);
        if (runs == null) {
            runs = new Map();
            whenRuns.set(when.id, runs);
        }
        final cached = runs.get(start);
        if (cached != null) return cached;
        var end = start;
        var pure = true;
        while (end < when.rules.length && when.rules[end].insertion == null) {
            final condition = when.rules[end].condition;
            if (condition != null && !isPureCondition(condition)) pure = false;
            end++;
        }
        // A counting sort by decreasing criteria count, written order within a
        // count: the counts are small, and a comparison sort would cost much
        // more on runs of thousands of rules
        final scores = [for (i in start...end) whenRuleScore(when.rules[i])];
        var maxScore = 0;
        for (score in scores) {
            if (score > maxScore) maxScore = score;
        }
        final offsets = [for (_ in 0...maxScore + 2) 0];
        for (score in scores) {
            offsets[maxScore - score + 1]++;
        }
        for (k in 1...offsets.length) {
            offsets[k] += offsets[k - 1];
        }
        final byScore = [for (_ in start...end) 0];
        for (i in start...end) {
            final slot = maxScore - scores[i - start];
            byScore[offsets[slot]] = i;
            offsets[slot]++;
        }
        final run:WhenRun = {start: start, end: end, pure: pure, byScore: byScore};
        runs.set(start, run);
        return run;
    }

    /**
     * For each rule of a when block, the indices of the rules of the block that
     * outrank it, or null when none does. The whole result is null when no rule
     * of the block is outranked.
     *
     * A threshold is a clause that compares a value with a number
     * (`gold > 10`, `3 <= level`, `day == 7`). The thresholds of a rule on a
     * value tell which numbers the rule accepts for it, as an interval:
     * above 10 for `gold > 10`, between 10 and 50 for
     * `gold > 10 and gold < 50`, only 7 for `day == 7`.
     *
     * A rule outranks another one when both have as many criteria, the same
     * clauses besides their thresholds, thresholds on the same values, and
     * every interval of the first lies within the one of the second, one of
     * them at least being narrower: `gold > 100` outranks `gold > 10`,
     * `hp < 10` outranks `hp < 50`, `level > 3` outranks `level >= 3`, and
     * `day == 7` outranks `day > 3`. Intervals that only overlap don't
     * outrank each other. When both rules are eligible, the default strategy
     * only considers the one that outranks the other.
     *
     * Only pure conditions take part.
     *
     * This is what holds within a block, whatever runs. Rules of different
     * blocks, collected together through insertions, outrank each other the
     * same way when their names are the same variables, which only the
     * interpreter knows: see whenRuleShape and Interpreter.isOutranked.
     */
    public function whenOutrankers(when:NWhenStatement):Null<Array<Null<Array<Int>>>> {
        final cached = whenBlockOutrankers.get(when.id);
        if (cached != null) return cached.byIndex;

        // Rules that may compare, grouped by what they must share
        final count = when.rules.length;
        final shapes:Array<Null<WhenRuleShape>> = [for (_ in 0...count) null];
        final groups:Map<String, Array<Int>> = new Map();
        var anyGroup = false;
        for (i in 0...count) {
            final rule = when.rules[i];
            final shape = whenRuleShape(rule);
            if (shape == null) continue;
            shapes[i] = shape;
            final keyString = shape.key;
            final group = groups.get(keyString);
            if (group == null) {
                groups.set(keyString, [i]);
            }
            else {
                group.push(i);
                anyGroup = true;
            }
        }

        var result:Null<Array<Null<Array<Int>>>> = null;
        if (anyGroup) {
            for (group in groups) {
                if (group.length < 2) continue;
                for (i in group) {
                    for (j in group) {
                        if (i == j || !thresholdsOutrank(shapes[j].thresholds, shapes[i].thresholds)) continue;
                        if (result == null) result = [for (_ in 0...count) null];
                        if (result[i] == null) result[i] = [];
                        result[i].push(j);
                    }
                }
            }
            if (result != null) {
                for (list in result) {
                    if (list != null) list.sort((x, y) -> x - y);
                }
            }
        }

        whenBlockOutrankers.set(when.id, result != null ? {byIndex: result} : NO_OUTRANKERS);
        for (i in 0...count) {
            final list = result != null ? result[i] : null;
            whenRuleOutrankersById.set(when.rules[i].id, list != null ? {rules: [for (j in list) when.rules[j]]} : NO_OUTRANKERS);
        }
        return result;
    }

    /**
     * What a rule with thresholds compares with other rules, or null for a
     * rule that never outranks another one nor is outranked: an insertion, a
     * rule without threshold, or a condition that is not pure. See
     * whenOutrankers.
     *
     * Rules of the same block with the same key compare with thresholdsOutrank
     * alone, which whenOutrankers does once. Rules of different blocks may
     * read different variables under the same name: the interpreter also
     * checks the names of `scopedNames` where the rules were collected.
     */
    public function whenRuleShape(rule:NWhenRule):Null<WhenRuleShape> {
        final cached = whenRuleShapes.get(rule.id);
        if (cached != null) return cached.shape;
        final shape = computeWhenRuleShape(rule);
        whenRuleShapes.set(rule.id, shape != null ? {shape: shape} : NO_SHAPE);
        return shape;
    }

    function computeWhenRuleShape(rule:NWhenRule):Null<WhenRuleShape> {
        if (rule.insertion != null || rule.condition == null || !isPureCondition(rule.condition)) return null;
        final others:Array<NExpr> = [];
        final thresholds:Array<WhenThreshold> = [];
        for (clause in topLevelClauses(rule.condition)) {
            if (AstUtils.isLiteralTrue(clause)) continue;
            final threshold = thresholdOf(clause);
            if (threshold != null) {
                thresholds.push(threshold);
            }
            else {
                others.push(clause);
            }
        }
        // Most rules have no threshold: nothing is printed for them
        if (thresholds.length == 0) return null;
        // One interval per value: clauses on the same value narrow it down
        thresholds.sort((a, b) -> a.value == b.value ? 0 : (a.value < b.value ? -1 : 1));
        var k = 1;
        while (k < thresholds.length) {
            if (thresholds[k - 1].value == thresholds[k].value) {
                narrowThreshold(thresholds[k - 1], thresholds[k]);
                thresholds.splice(k, 1);
            }
            else {
                k++;
            }
        }
        final texts = [for (clause in others) printClause(clause)];
        texts.sort(Reflect.compare);
        final key = new StringBuf();
        key.add(whenRuleScore(rule));
        for (text in texts) {
            key.add('\n');
            key.add(text);
        }
        key.add('\n');
        for (threshold in thresholds) {
            key.add('\n');
            key.add(threshold.value);
        }
        // The names read anywhere in the condition, in `stats[slot].gold` as
        // well: `stats` and `slot`, not the field `gold`
        var all:Null<Array<String>> = null;
        var scoped:Null<Array<String>> = null;
        final condition = rule.condition;
        final visit = (node:Node) -> {
            if (node is NAccess) {
                final access:NAccess = cast node;
                if (access.target == null) {
                    if (all == null) all = [];
                    if (!all.contains(access.name)) all.push(access.name);
                    if (!isRootOnlyName(access.name)) {
                        if (scoped == null) scoped = [];
                        if (!scoped.contains(access.name)) scoped.push(access.name);
                    }
                }
            }
        };
        visit(condition);
        condition.each((node, parent) -> visit(node));
        if (all != null) all.sort(Reflect.compare);
        if (scoped != null) scoped.sort(Reflect.compare);
        return {thresholds: thresholds, key: key.toString(), scopedNames: scoped, names: all};
    }

    /**
     * Whether the thresholds of a rule make it outrank another rule with the
     * same key, see whenRuleShape.
     */
    public static function shapeOutranks(a:WhenRuleShape, b:WhenRuleShape):Bool {
        return thresholdsOutrank(a.thresholds, b.thresholds);
    }

    /**
     * The rules of its when block that outrank a rule, or null when none does,
     * see whenOutrankers.
     */
    public function whenRuleOutrankers(rule:NWhenRule):Null<Array<NWhenRule>> {
        var cached = whenRuleOutrankersById.get(rule.id);
        if (cached == null) {
            final when = getFirstParentOfType(rule, NWhenStatement);
            if (when == null) return null;
            whenOutrankers(when);
            cached = whenRuleOutrankersById.get(rule.id);
            if (cached == null) return null;
        }
        return cached.rules;
    }

    /** Narrows an interval down to what another interval on the same value accepts too. */
    static function narrowThreshold(into:WhenThreshold, other:WhenThreshold):Void {
        if (other.hasMin && (!into.hasMin || other.min > into.min || (other.min == into.min && other.minExcluded))) {
            into.hasMin = true;
            into.min = other.min;
            into.minExcluded = other.minExcluded;
        }
        if (other.hasMax && (!into.hasMax || other.max < into.max || (other.max == into.max && other.maxExcluded))) {
            into.hasMax = true;
            into.max = other.max;
            into.maxExcluded = other.maxExcluded;
        }
    }

    /**
     * Whether intervals on the same values, given in the same order, accept
     * nothing that the others refuse, one of them at least accepting less:
     * every number that satisfies the first rule satisfies the second one,
     * and not the other way round.
     */
    static function thresholdsOutrank(a:Array<WhenThreshold>, b:Array<WhenThreshold>):Bool {
        var narrower = false;
        for (k in 0...a.length) {
            final x = a[k];
            final y = b[k];
            if (y.hasMin) {
                if (!x.hasMin || x.min < y.min || (x.min == y.min && y.minExcluded && !x.minExcluded)) return false;
                if (x.min != y.min || x.minExcluded != y.minExcluded) narrower = true;
            }
            else if (x.hasMin) {
                narrower = true;
            }
            if (y.hasMax) {
                if (!x.hasMax || x.max > y.max || (x.max == y.max && y.maxExcluded && !x.maxExcluded)) return false;
                if (x.max != y.max || x.maxExcluded != y.maxExcluded) narrower = true;
            }
            else if (x.hasMax) {
                narrower = true;
            }
        }
        return narrower;
    }

    /**
     * For a clause that compares a value with a number (`gold > 10`,
     * `3 <= level`, `heat < -5`, `day == 7`, `day is 7`), the numbers it
     * accepts, otherwise null. `!=` is not such a clause: it leaves a number
     * out instead of telling how far a value must go.
     */
    static function thresholdOf(expr:NExpr):Null<WhenThreshold> {
        if (expr.parens != 0 || !(expr is NBinary)) return null;
        final binary:NBinary = cast expr;
        var equal = false;
        var greater = false;
        var excluded = false;
        switch binary.op {
            case OpGreater: greater = true; excluded = true;
            case OpGreaterEq: greater = true;
            case OpLess: excluded = true;
            case OpLessEq:
            case OpEquals(_): equal = true;
            case _: return null;
        }
        var number = numberLiteralOf(binary.right);
        var value = binary.left;
        // `gold > 10` holds a lower bound, and so does `10 < gold`
        var lower = greater;
        if (number == null) {
            number = numberLiteralOf(binary.left);
            value = binary.right;
            lower = !greater;
        }
        if (number == null || !(value is NAccess || value is NArrayAccess)) return null;
        final threshold:WhenThreshold = {value: printClause(value)};
        if (equal || lower) {
            threshold.hasMin = true;
            threshold.min = number;
            threshold.minExcluded = !equal && excluded;
        }
        if (equal || !lower) {
            threshold.hasMax = true;
            threshold.max = number;
            threshold.maxExcluded = !equal && excluded;
        }
        return threshold;
    }

    /** The value of a number literal, with a minus sign or not, otherwise null. */
    static function numberLiteralOf(expr:NExpr):Null<Float> {
        if (expr is NUnary) {
            final unary:NUnary = cast expr;
            switch unary.op {
                case OpMinus:
                    final operand = numberLiteralOf(unary.operand);
                    return operand != null ? -operand : null;
                case _:
                    return null;
            }
        }
        if (!isNumberLiteral(expr)) return null;
        final number = Std.parseFloat(Std.string((cast expr:NLiteral).value));
        return Math.isNaN(number) ? null : number;
    }

    public function findBeatByNameFromNode(name:String, node:Node):Null<NBeatDecl> {

        var byName = beatsByNameFromNode.get(node.id);
        if (byName == null) {
            byName = new Map();
            beatsByNameFromNode.set(node.id, byName);
        }
        final cached = byName.get(name);
        if (cached != null) return cached.beat;

        final result = searchBeatByNameFromNode(name, node);
        byName.set(name, {beat: result});
        return result;

    }

    /**
     * The search behind findBeatByNameFromNode: the beats declared in the
     * enclosing beats, innermost first, then the top-level ones.
     */
    function searchBeatByNameFromNode(name:String, node:Node):Null<NBeatDecl> {

        var result:Null<NBeatDecl> = null;

        // Look for beats inside other beats, in parent scopes
        var parentBeat = getFirstParentOfType(node, NBeatDecl);
        while (parentBeat != null) {
            traverse(parentBeat, (child, parent) -> {
                if (result != null || child == node) {
                    return false;
                }
                else if (child is NBeatDecl) {
                    final beatDecl:NBeatDecl = cast child;
                    if (beatDecl.name == name) {
                        result = beatDecl;
                    }
                    return false;
                }
                return true;
            });
            parentBeat = getFirstParentOfType(parentBeat, NBeatDecl);
        }

        // If nothing found, look at
        // top level beat declarations
        if (result == null && name != null) {
            if (topLevelBeats == null) buildTopLevelDeclarations();
            result = topLevelBeats.get(name);
        }
        else if (result == null) {
            traverse(script, (child, parent) -> {
                if (result == null && (child is NBeatDecl)) {
                    final beatDecl:NBeatDecl = cast child;
                    if (beatDecl.name == name) {
                        result = beatDecl;
                    }
                }
                return (child is NImportStatement || child is Script);
            });
        }

        return result;

    }

    /**
     * Fills topLevelBeats, topLevelCharacters and topLevelFunctions with one
     * walk, the walk the searches by name did each time: the children of the
     * script and of the imported scripts, in order, the first of a name kept.
     */
    function buildTopLevelDeclarations():Void {
        final beats = new Map<String, NBeatDecl>();
        final characters = new Map<String, NCharacterDecl>();
        final functions = new Map<String, NFunctionDecl>();
        traverse(script, (child, parent) -> {
            if (child is NBeatDecl) {
                final beatDecl:NBeatDecl = cast child;
                if (beatDecl.name != null && !beats.exists(beatDecl.name)) beats.set(beatDecl.name, beatDecl);
            }
            else if (child is NCharacterDecl) {
                final characterDecl:NCharacterDecl = cast child;
                if (characterDecl.name != null && !characters.exists(characterDecl.name)) characters.set(characterDecl.name, characterDecl);
            }
            else if (child is NFunctionDecl) {
                final functionDecl:NFunctionDecl = cast child;
                if (functionDecl.name != null && !functions.exists(functionDecl.name)) functions.set(functionDecl.name, functionDecl);
            }
            return (child is NImportStatement || child is Script);
        });
        topLevelBeats = beats;
        topLevelCharacters = characters;
        topLevelFunctions = functions;
    }

    /**
     * Finds and returns the character declaration referenced by the given dialogue statement.
     * This method searches through the character declarations to find a match based on the
     * dialogue's character name.
     *
     * @param dialogue The dialogue statement containing the character reference
     * @return The referenced character declaration if found, null otherwise
     */
    public function findCharacterFromDialogue(dialogue:NDialogueStatement):Null<NCharacterDecl> {

        return findCharacterByNameFromNode(dialogue.character, dialogue);

    }

    public function findCharacterByNameFromNode(name:String, node:Node):Null<NCharacterDecl> {

        var result:Null<NCharacterDecl> = null;

        if (name != null) {
            if (topLevelCharacters == null) buildTopLevelDeclarations();
            return topLevelCharacters.get(name);
        }

        // Look at top-level character declarations
        traverse(script, (child, parent) -> {
            if (result == null && (child is NCharacterDecl)) {
                final characterDecl:NCharacterDecl = cast child;
                if (characterDecl.name == name) {
                    result = characterDecl;
                }
            }
            return (child is NImportStatement || child is Script);
        });

        return result;

    }

    /**
     * Things about the names of the script that are likely mistakes, for editors:
     * - a name that mixes Latin, Greek or Cyrillic letters, often a lookalike typo
     *   (`rаven` written with a Cyrillic `а`). Emoji in the name are not counted;
     * - a line of narration that starts with the name of a character and a
     *   full-width colon `：`, typed by Chinese and Japanese input methods: only
     *   the ASCII colon makes a dialogue line;
     * - a `$name` in a text that reads an emoji as part of the name, when the name
     *   without the emoji exists: `$coins💰` is meant to be `${coins}💰`.
     */
    public function getNameWarnings():Array<NameWarning> {

        final warnings:Array<NameWarning> = [];

        function checkLetters(name:Null<String>, pos:Null<Position>) {
            if (name == null || pos == null) return;
            final scripts = [for (script in scriptsOf(name)) switch script {
                case 'Greek': I18n.t('Greek§letters');
                case 'Cyrillic': I18n.t('Cyrillic§letters');
                case _: I18n.t('Latin§letters');
            }];
            if (scripts.length > 1) {
                final last = scripts.pop();
                warnings.push({
                    pos: pos,
                    message: I18n.t('This name mixes {scripts} and {last} letters, often a lookalike typo: {name}', {scripts: scripts.join(', '), last: last, name: name})
                });
            }
        }

        script.eachExcludingImported((node, parent) -> {
            switch Type.getClass(node) {
                case NCharacterDecl:
                    final character:NCharacterDecl = cast node;
                    checkLetters(character.name, character.namePos ?? character.pos);
                case NBeatDecl:
                    final beat:NBeatDecl = cast node;
                    checkLetters(beat.name, beat.pos);
                    if (beat.params != null) {
                        for (param in beat.params) checkLetters(param.name, param.namePos);
                    }
                case NObjectField:
                    final field:NObjectField = cast node;
                    checkLetters(field.name, field.pos);
                case NFunctionDecl:
                    final func:NFunctionDecl = cast node;
                    checkLetters(func.name, func.pos);
                    if (func.args != null) {
                        for (arg in func.args) checkLetters(arg, func.pos);
                    }
                case NDialogueStatement:
                    final dialogue:NDialogueStatement = cast node;
                    checkLetters(dialogue.character, dialogue.characterPos);
                case NTransition:
                    final transition:NTransition = cast node;
                    checkLetters(transition.target, transition.targetPos);
                case NInsertion:
                    final insertion:NInsertion = cast node;
                    checkLetters(insertion.target, insertion.targetPos);
                case NAccess:
                    final access:NAccess = cast node;
                    checkLetters(access.name, access.pos);
                    if (access.target == null && parent is NStringPart) {
                        checkEmojiAfterName(access, warnings);
                    }
                case NTextStatement:
                    checkFullWidthColon(cast node, warnings);
                case _:
            }
        });

        return warnings;

    }

    /**
     * The alphabets with lookalike letters (Latin, Greek, Cyrillic) that a name
     * uses, in the order met.
     */
    static function scriptsOf(name:String):Array<String> {
        final scripts:Array<String> = [];
        var pos = 0;
        while (true) {
            final c = Chars.codeAt(name, pos);
            if (c == -1) break;
            final script = Identifiers.scriptOf(c);
            if (script != null && !scripts.contains(script)) scripts.push(script);
            pos += Chars.unitsAt(name, pos);
        }
        return scripts;
    }

    /**
     * A line of narration that starts with the name of a character followed by a
     * full-width colon `：`.
     */
    function checkFullWidthColon(text:NTextStatement, warnings:Array<NameWarning>):Void {
        if (text.content == null || text.content.parts.length == 0) return;
        switch text.content.parts[0].partType {
            case Raw(raw):
                final end = Identifiers.nameEnd(raw, 0);
                if (end == 0) return;
                var p = end;
                while (Chars.codeAt(raw, p) == " ".code || Chars.codeAt(raw, p) == "\t".code) p++;
                if (Chars.codeAt(raw, p) != 0xFF1A) return;
                final name = raw.uSubstr(0, end);
                if (findCharacterByNameFromNode(name, text) == null) return;
                warnings.push({
                    pos: text.pos,
                    message: I18n.t('"：" looks like ":" but isn\'t, so this line is narration. Write {name}: to make {name} speak.', {name: name})
                });
            case _:
        }
    }

    /**
     * A `$name` that reads an emoji as part of the name, when the name without
     * the emoji exists.
     */
    function checkEmojiAfterName(access:NAccess, warnings:Array<NameWarning>):Void {
        final name = access.name;
        var pos = 0;
        while (true) {
            final c = Chars.codeAt(name, pos);
            if (c == -1) return;
            if (Identifiers.isEmoji(c)) break;
            pos += Chars.unitsAt(name, pos);
        }
        if (pos == 0) return;
        final before = name.uSubstr(0, pos);
        final after = name.uSubstr(pos);
        if (isKnownName(name, access) || !isKnownName(before, access)) return;
        warnings.push({
            pos: access.pos,
            message: I18n.t("No name \"{name}\" here. To show the value of {before} followed by {after}, write ${{{before}}}{after}.", {name: name, before: before, after: after})
        });
    }

    /**
     * Whether a name is declared for the given node: a state field, a character,
     * a beat, a function, or a parameter of an enclosing beat.
     */
    function isKnownName(name:String, node:Node):Bool {
        if (findCharacterByNameFromNode(name, node) != null) return true;
        if (findFunctionByNameFromNode(name, node) != null) return true;
        if (findBeatByNameFromNode(name, node) != null) return true;
        var known = false;
        script.each((child, parent) -> {
            if (!known && child is NStateDecl) {
                for (field in (cast child:NStateDecl).fields) {
                    if (field.name == name) known = true;
                }
            }
        });
        if (known) return true;
        var beat = getFirstParentOfType(node, NBeatDecl);
        while (beat != null) {
            if (beat.params != null) {
                for (param in beat.params) {
                    if (param.name == name) return true;
                }
            }
            beat = getFirstParentOfType(beat, NBeatDecl);
        }
        return false;
    }

    /**
     * Things worth pointing out in a when block, for editors:
     * - a strategy that is neither `first`, `pick` nor a function of the script;
     * - a `-` glued to the condition at the start of a rule, which is a minus sign,
     *   not the mark of a rule played once.
     */
    public function getWhenWarnings(when:NWhenStatement):Array<WhenWarning> {

        final warnings:Array<WhenWarning> = [];

        final strategy = when.strategy;
        if (strategy != null && strategy != 'first' && strategy != 'pick' && findFunctionByNameFromNode(strategy, when) == null) {
            warnings.push({
                pos: when.strategyPos ?? when.pos,
                message: I18n.t('Unknown strategy: {strategy}. Use first, pick, or the name of a function. A function provided by the app running the story can be declared with `function {strategy}(rules)`.', {strategy: strategy}),
                isWarning: true,
                kind: 'unknown-strategy'
            });
        }

        for (rule in when.rules) {
            if (rule.insertion != null || rule.condition == null) {
                continue;
            }

            final first = leftmostOperand(rule.condition);
            if (!rule.once && first is NUnary && first.pos.offset == rule.pos.offset) {
                switch (cast first:NUnary).op {
                    case OpMinus:
                        warnings.push({
                            pos: new Position(first.pos.line, first.pos.column, first.pos.offset, 1),
                            message: I18n.t('This `-` is read as a minus sign in the condition. To play this rule only once, put a space after it: `- `.'),
                            isWarning: true
                        });
                    case _:
                }
            }
        }

        return warnings;

    }

    /** The first operand written in an expression, outside of parentheses. */
    static function leftmostOperand(expr:NExpr):NExpr {
        if (expr.parens == 0 && expr is NBinary) {
            return leftmostOperand((cast expr:NBinary).left);
        }
        return expr;
    }

    /** The clauses joined by an `and` at the top level of a condition. */
    static function topLevelClauses(expr:NExpr):Array<NExpr> {
        if (expr.parens == 0 && expr is NBinary) {
            final binary:NBinary = cast expr;
            switch binary.op {
                case OpAnd(_):
                    return topLevelClauses(binary.left).concat(topLevelClauses(binary.right));
                case _:
            }
        }
        return [expr];
    }

    /** A clause as written, without comments, to compare clauses of rules. */
    public static function printClause(expr:NExpr):String {
        final printer = new Printer();
        printer.enableComments = false;
        return printer.print(expr).trim();
    }

    static function isNumberLiteral(expr:NExpr):Bool {
        if (!(expr is NLiteral)) return false;
        return switch (cast expr:NLiteral).literalType {
            case Number: true;
            case _: false;
        }
    }

    public function findFunctionByNameFromNode(name:String, node:Node):Null<NFunctionDecl> {

        var result:Null<NFunctionDecl> = null;

        if (name != null) {
            if (topLevelFunctions == null) buildTopLevelDeclarations();
            return topLevelFunctions.get(name);
        }

        // Look at top-level function declarations
        traverse(script, (child, parent) -> {
            if (result == null && (child is NFunctionDecl)) {
                final functionDecl:NFunctionDecl = cast child;
                if (functionDecl.name == name) {
                    result = functionDecl;
                }
            }
            return (child is NImportStatement || child is Script);
        });

        return result;

    }

    /** The metadata block of the story, or null when it has none */
    public function getMetadata():Null<NMetadataDecl> {

        return script.metadataBlock();

    }

    public function getVisibleCharacters():Array<NCharacterDecl> {

        final result:Array<NCharacterDecl> = [];

        for (node in script) {
            if (node is NCharacterDecl) {
                result.push(cast node);
            }
        }

        return result;

    }

    public function getVisibleFunctions():Array<NFunctionDecl> {

        final result:Array<NFunctionDecl> = [];

        for (node in script) {
            if (node is NFunctionDecl) {
                result.push(cast node);
            }
        }

        return result;

    }

    /**
     * The functions declared without a body, in the script and its imports: the
     * app running the story must provide them.
     */
    public function getExternalFunctions():Array<NFunctionDecl> {

        return [for (func in getVisibleFunctions()) if (func.external && func.name != null) func];

    }

    /**
     * Gets all state fields visible from a given position.
     * This includes fields from both temporary and permanent states.
     */
    public function getVisibleStateFields(fromNode:Node):Array<NObjectField> {
        final fields:Array<NObjectField> = [];
        final seenFields = new NodeIdMap<Bool>();

        // Search through ancestor nodes
        var current = fromNode;
        while (current != null) {
            switch Type.getClass(current) {
                case NStateDecl:
                    final state:NStateDecl = cast current;
                    for (field in state.fields) {
                        if (!seenFields.exists(field.id)) {
                            seenFields.set(field.id, true);
                            fields.push(field);
                        }
                    }
                case _:
            }
            current = parentNodes.get(current.id);
        }

        // Add fields from top level states
        script.each((node, parent) -> {
            switch Type.getClass(node) {
                case NStateDecl:
                    final state:NStateDecl = cast node;
                    if (parent is Script) { // Only consider top-level states
                        for (field in state.fields) {
                            if (!seenFields.exists(field.id)) {
                                seenFields.set(field.id, true);
                                fields.push(field);
                            }
                        }
                    }
                case _:
            }
        });

        return fields;
    }

    /**
     * Gets all beat declarations available from a given position.
     * This includes both top-level beats and nested beats that are in scope.
     */
    public function getVisibleBeats(fromNode:Node):Array<NBeatDecl> {
        final beats:Array<NBeatDecl> = [];
        final seenBeats = new Map<String, Bool>();

        // Search through ancestor nodes for nested beats
        var current = getParentNode(fromNode);
        while (current != null) {
            switch Type.getClass(current) {
                case NBeatDecl:
                    final parent = getParentNode(current);
                    if (parent != null) {
                        for (child in getNodesOfType(NBeatDecl)) {
                            if (!seenBeats.exists(child.name)) {
                                seenBeats.set(child.name, true);
                                beats.push(child);
                            }
                        }
                    }
                case _:
            }
            current = getParentNode(current);
        }

        // Add top-level beats
        script.each((node, parent) -> {
            switch Type.getClass(node) {
                case NBeatDecl:
                    if (parent is Script) {
                        final beat:NBeatDecl = cast node;
                        if (!seenBeats.exists(beat.name)) {
                            seenBeats.set(beat.name, true);
                            beats.push(beat);
                        }
                    }
                case _:
            }
        });

        return beats;
    }

    /**
     * Gets all unique tags used in the script.
     * @return Array of unique tag strings
     */
    public function getAllTags():Array<String> {
        // Ordered: the tags come in the order they are first written
        final tags = new OrderedStringMap<Bool>();

        // Traverse AST looking for hash comments
        script.each((node, parent) -> {
            final astNode:AstNode = Std.isOfType(node, AstNode) ? cast node : null;
            if (astNode != null && astNode.trailingComments != null) {
                for (comment in astNode.trailingComments) {
                    if (comment.isHash) {
                        tags.set(StringTools.trim(comment.content), true);
                    }
                }
            }
        });

        return [for (tag in tags.keys()) tag];
    }

    /**
     * Count every occurence of tags (hash comments)
     * @return Map of tag counts
     */
    public function countTags():Map<String,Int> {
        final tags = new Map<String, Int>();

        // Traverse AST looking for hash comments
        script.each((node, parent) -> {
            final astNode:AstNode = Std.isOfType(node, AstNode) ? cast node : null;
            if (astNode != null && astNode.trailingComments != null) {
                for (comment in astNode.trailingComments) {
                    if (comment.isHash) {
                        final text = StringTools.trim(comment.content);
                        final prevCount = tags.get(text) ?? 0;
                        tags.set(text, prevCount + 1);
                    }
                }
            }
        });

        return tags;
    }

    /**
     * Find the state field being accessed by a field access expression
     * @param access The field access to analyze
     * @return The matching state field, if any
     */
    function findStateField(access:NAccess):Null<NObjectField> {
        if (access.target != null) return null; // Only top-level fields

        // Search through visible state fields
        final stateFields = getVisibleStateFields(access);
        for (field in stateFields) {
            if (field.name == access.name) {
                return field;
            }
        }
        return null;
    }

    /**
     * Find all beats that can be reached from a given beat through transitions or calls.
     * @param beatDecl The beat declaration to analyze
     * @return Array of references to reachable beats
     */
    public function findOutboundBeats(beatDecl:NBeatDecl):Array<Reference<NBeatDecl>> {
        // Beats in reading order: each one once, at its first reference in the body.
        // A NodeIdMap alone has no stable iteration order across targets.
        final targetBeats:Array<Reference<NBeatDecl>> = [];
        final seen:NodeIdMap<Bool> = new NodeIdMap();
        function add(targetBeat:NBeatDecl, node:Node) {
            if (!seen.exists(targetBeat.id)) {
                seen.set(targetBeat.id, true);
                targetBeats.push(new Reference(targetBeat, node));
            }
        }

        // Traverse the beat's body looking for transitions and calls
        traverse(beatDecl, (node, parent) -> {
            switch Type.getClass(node) {
                case NTransition:
                    final transition:NTransition = cast node;
                    if (transition.targetExpr == null) {
                        final targetBeat = findBeatByNameFromNode(transition.target, transition);
                        if (targetBeat != null) {
                            add(targetBeat, transition);
                        }
                    }

                case NInsertion:
                    final insertion:NInsertion = cast node;
                    if (insertion.targetExpr == null) {
                        final targetBeat = findBeatByNameFromNode(insertion.target, insertion);
                        if (targetBeat != null) {
                            add(targetBeat, insertion);
                        }
                    }

                case NCall:
                    final call:NCall = cast node;
                    // Only check calls that could be beat references
                    if (call.target is NAccess) {
                        final access:NAccess = cast call.target;
                        // Only simple identifiers can be beat references
                        if (access.target == null) {
                            final targetBeat = findBeatFromAccess(access);
                            if (targetBeat != null) {
                                add(targetBeat, call);
                            }
                        }
                    }

                case _:
            }
            return true;
        });

        return targetBeats;
    }

    /**
     * Finds all nodes that reference a specific beat declaration.
     * @param beatDecl The beat declaration to find references to
     * @return Array of references to this beat
     */
    public function findReferencesToBeat(beatDecl:NBeatDecl):Array<Reference<NBeatDecl>> {
        final references:Array<Reference<NBeatDecl>> = [];

        // Traverse full AST looking for references
        script.each((node, parent) -> {
            switch Type.getClass(node) {
                case NTransition:
                    final transition:NTransition = cast node;
                    if (transition.target == beatDecl.name) {
                        references.push(new Reference(beatDecl, transition));
                    }

                case NInsertion:
                    final insertion:NInsertion = cast node;
                    if (insertion.target == beatDecl.name) {
                        references.push(new Reference(beatDecl, insertion));
                    }

                case NCall:
                    final call:NCall = cast node;
                    // Only check calls that could be beat references
                    if (call.target is NAccess) {
                        final access:NAccess = cast call.target;
                        // Only simple identifiers can be beat references
                        if (access.target == null && access.name == beatDecl.name) {
                            final foundBeat = findBeatFromAccess(access);
                            if (foundBeat != null && foundBeat.id == beatDecl.id) {
                                references.push(new Reference(beatDecl, call));
                            }
                        }
                    }

                case _:
            }
        });

        return references;
    }

    /**
     * Finds all state fields that are modified within a given beat
     * @param beatDecl The beat declaration to analyze
     * @return Array of references to modified state fields
     */
    public function findModifiedStateFields(beatDecl:NBeatDecl):Array<Reference<NObjectField>> {
        final modifiedFields = new OrderedStringMap<Reference<NObjectField>>();

        // Traverse the beat's body looking for assignments
        traverse(beatDecl, (node, parent) -> {
            switch Type.getClass(node) {
                case NAssign:
                    final assign:NAssign = cast node;

                    // Check target is a field access
                    if (assign.target is NAccess) {
                        final access:NAccess = cast assign.target;
                        final field = findStateField(access);
                        if (field != null) {
                            modifiedFields.set(field.name, new Reference(field, assign));
                        }
                    }

                case _:
            }
            return true;
        });

        // Convert map to array, sorted by field name for consistency
        final refs = [for (ref in modifiedFields) ref];
        refs.sort((a, b) -> {
            final aName = a.target.name.toLowerCase();
            final bName = b.target.name.toLowerCase();
            return aName < bName ? -1 : aName > bName ? 1 : 0;
        });
        return refs;
    }

    /**
     * Finds all state fields that are read/accessed within a given beat
     * @param beatDecl The beat declaration to analyze
     * @return Array of references to read state fields
     */
    public function findReadStateFields(beatDecl:NBeatDecl):Array<Reference<NObjectField>> {
        final readFields = new OrderedStringMap<Reference<NObjectField>>();

        // Traverse the beat's body looking for state field reads
        traverse(beatDecl, (node, parent) -> {
            switch Type.getClass(node) {
                case NAccess:
                    final access:NAccess = cast node;

                    // Skip if this access is a target of an assignment
                    if (parent is NAssign) {
                        final assign:NAssign = cast parent;
                        if (assign.target == node) return true;
                    }

                    // Check if it's a state field
                    final field = findStateField(access);
                    if (field != null) {
                        readFields.set(field.name, new Reference(field, access));
                    }

                case _:
            }
            return true;
        });

        // Convert map to array, sorted by field name for consistency
        final refs = [for (ref in readFields) ref];
        refs.sort((a, b) -> {
            final aName = a.target.name.toLowerCase();
            final bName = b.target.name.toLowerCase();
            return aName < bName ? -1 : aName > bName ? 1 : 0;
        });
        return refs;
    }

    /**
     * Find all characters that have a presence in a given beat through:
     * - Field access to character state
     * - Dialogue statements
     * @param beatDecl The beat declaration to analyze
     * @return Array of references to characters involved in the beat
     */
    public function findBeatCharacters(beatDecl:NBeatDecl):Array<Reference<NCharacterDecl>> {
        final characters:NodeIdMap<Reference<NCharacterDecl>> = new NodeIdMap();

        // Traverse beat looking for character usage
        traverse(beatDecl, (node, parent) -> {
            switch Type.getClass(node) {
                case NDialogueStatement:
                    // Look for dialogue statements (character: "text")
                    final dialogue:NDialogueStatement = cast node;
                    final character = findCharacterFromDialogue(dialogue);
                    if (character != null) {
                        characters.set(character.id, new Reference(character, dialogue));
                    }

                case NAccess:
                    // Look for character field access (character.field)
                    final access:NAccess = cast node;
                    if (access.target == null) {
                        final character = findCharacterByNameFromNode(access.name, access);
                        // A character speaking in the beat keeps its dialogue as reference
                        if (character != null && !(characters.get(character.id)?.origin is NDialogueStatement)) {
                            characters.set(character.id, new Reference(character, access));
                        }
                    }

                case _:
            }
            return true;
        });

        // Convert map to array, sorted by character name
        final refs = [for (ref in characters) ref];
        refs.sort((a, b) -> {
            final aName = a.target.name.toLowerCase();
            final bName = b.target.name.toLowerCase();
            return aName < bName ? -1 : aName > bName ? 1 : 0;
        });
        return refs;
    }

    /**
     * Finds all character fields that are modified within a given beat
     * @param beatDecl The beat declaration to analyze
     * @return Array of references to modified character fields
     */
    public function findModifiedCharacterFields(beatDecl:NBeatDecl):Array<Reference<NObjectField>> {
        final used:NodeIdMap<Bool> = new NodeIdMap();
        final refs:Array<Reference<NObjectField>> = [];

        // Traverse the beat's body looking for assignments
        traverse(beatDecl, (node, parent) -> {
            switch (Type.getClass(node)) {
                case NAssign:
                    final assign:NAssign = cast node;

                    // Check target is a field access
                    if (assign.target is NAccess) {
                        final access:NAccess = cast assign.target;

                        // Check if we got an object field,
                        // and if so, check if that object field
                        // belongs to a character
                        final resolved = resolveAccess(access);
                        if (resolved is NObjectField) {
                            if (!used.exists(resolved.id)) {
                                final parent = getParentNode(resolved);
                                if (parent is NCharacterDecl) {
                                    used.set(resolved.id, true);
                                    refs.push(new Reference(
                                        cast resolved, node
                                    ));
                                }

                            }
                        }
                    }

                case _:
            }
            return true;
        });

        return refs;
    }

    /**
     * Finds all character fields that are read/accessed within a given beat
     * @param beatDecl The beat declaration to analyze
     * @return Array of references to read character fields
     */
    public function findReadCharacterFields(beatDecl:NBeatDecl):Array<Reference<NObjectField>> {
        final used:NodeIdMap<Bool> = new NodeIdMap();
        final refs:Array<Reference<NObjectField>> = [];

        // Traverse the beat's body looking for field reads
        traverse(beatDecl, (node, parent) -> {
            switch (Type.getClass(node)) {
                case NAccess:
                    final access:NAccess = cast node;

                    // Skip if this is an assign (modification)
                    final parent = getParentNode(access);
                    if (parent is NAssign) {
                        final assign:NAssign = cast parent;
                        if (assign.target == access) {
                            return true;
                        }
                    }

                    // Check if we got an object field,
                    // and if so, check if that object field
                    // belongs to a character
                    final resolved = resolveAccess(access);
                    if (resolved is NObjectField) {
                        if (!used.exists(resolved.id)) {
                            final parent = getParentNode(resolved);
                            if (parent is NCharacterDecl) {
                                used.set(resolved.id, true);
                                refs.push(new Reference(
                                    cast resolved, node
                                ));
                            }
                        }
                    }

                case _:
            }
            return true;
        });

        return refs;
    }

    public function traverse(node:Node, callback:(node:Node, parent:Node)->Bool):Void {

        if (childNodes == null) buildNodeMaps();
        final children = childNodes.get(node.id);
        if (children != null) {
            for (i in 0...children.length) {
                final child = children[i];
                if (callback(child, node)) {
                    traverse(child, callback);
                }
            }
        }

    }

    public function getFuncLorscript(func:NFunctionDecl):FuncLorscript {

        final id = func.id;

        var info = lorscriptFunctions.get(id);

        if (info == null) {
            info = new FuncLorscript(func);
            lorscriptFunctions.set(id, info);
        }

        return info;

    }

    public function getLorscriptExpr(func:NFunctionDecl, pos:Position):loreline.lorscript.Expr {

        final info = getFuncLorscript(func);

        if (info.expr == null) {
            return null;
        }

        final offset = pos.offset - func.pos.offset;

        var bestExpr:loreline.lorscript.Expr = null;

        var handler:(expr:loreline.lorscript.Expr)->Void = null;
        handler = expr -> {
            if (expr != null) {
                final min = info.codeToLorscript.inputPosFromProcessedPos(expr.pmin);
                final max = info.codeToLorscript.inputPosFromProcessedPos(expr.pmax);

                if (offset >= min && offset <= max) {
                    bestExpr = expr;
                }

                loreline.lorscript.Tools.iter(expr, handler);
            }
        };
        loreline.lorscript.Tools.iter(info.expr, handler);

        return bestExpr;

    }

    public function resolveLorscriptAccess(func:NFunctionDecl, expr:loreline.lorscript.Expr):Null<Node> {

        switch expr.e {

            case EIdent(name):

                // 1. Look for fields in top-level state declarations
                var stateField:Null<Node> = null;
                traverse(script, (node, parent) -> {
                    if (stateField != null) return false;

                    if (node is NStateDecl) {
                        final stateDecl:NStateDecl = cast node;
                        for (field in stateDecl.fields) {
                            if (field.name == name) {
                                stateField = field;
                                return false;
                            }
                        }
                    }
                    return (node is NImportStatement || node is Script);
                });
                if (stateField != null) {
                    return cast stateField;
                }

                // 2. Look for a top-level character declaration
                final characterDecl = findCharacterByNameFromNode(name, func);
                if (characterDecl != null) {
                    return cast characterDecl;
                }

                // 3. Finally, look for a beat declaration
                final beatDecl = findBeatByNameFromNode(name, func);
                if (beatDecl != null) {
                    return cast beatDecl;
                }

            case EField(e, f):
                // Recursively resolve the target object
                var targetNode = if (e != null) {
                    resolveLorscriptAccess(func, e);
                }
                else {
                    null;
                }

                if (targetNode != null) {

                    if (targetNode is NObjectField) {
                        targetNode = (cast targetNode:NObjectField).value;
                    }

                    switch Type.getClass(targetNode) {
                        case NCharacterDecl:
                            // If target is a character, look for field in its fields
                            final characterDecl:NCharacterDecl = cast targetNode;
                            for (prop in characterDecl.fields) {
                                if (prop.name == f) {
                                    return prop;
                                }
                            }
                        case NLiteral:
                            // If target is a literal, check if it is an object
                            final literal:NLiteral = cast targetNode;
                            switch literal.literalType {
                                case Object(style):
                                    final fields:Array<NObjectField> = cast literal.value;
                                    for (field in fields) {
                                        if (field.name == f) {
                                            return field;
                                        }
                                    }
                                case _:
                            }
                        case _:
                    }
                }

            case EArray(e, index):
                // TODO (but that's not the most useful here)

            case _:
        }

        return null;

    }

    public function isLorscriptExpr(input:Any):Bool {

        return input != null && Reflect.hasField(input, "e") && (Reflect.field(input, "e") is loreline.lorscript.Expr.ExprDef);

    }

    public function getLorscriptCompletion(func:NFunctionDecl, pos:Position):LorscriptCompletion {

        final info = getFuncLorscript(func);

        final inputPos = pos.offset - func.pos.offset + pos.length;
        final processedPos = info.codeToLorscript.processedPosFromInputPos(inputPos);

        var truncated = info.lorscript.uSubstring(0, Std.int(Math.min(processedPos, info.lorscript.uLength())));

        var fullLen = truncated.uLength();
        truncated = truncated.uSubstring(truncated.uIndexOf('{') + 1, fullLen);
        var truncatedLen = truncated.uLength();
        var spaces = new TextUnitsBuf();
        for (i in 0...(fullLen - truncatedLen)) {
            spaces.addChar(' '.code);
        }
        truncated = spaces.toString() + truncated;

        var completion:loreline.lorscript.Checker.Completion = null;
        var checker = new loreline.lorscript.Checker();
        try {
            @:privateAccess {
                checker.types.parser.allowJSON = true;
                checker.types.parser.allowTypes = true;
                checker.types.parser.resumeErrors = true;

                final expr = checker.types.parser.parseString(truncated);
                checker.check(expr, null, true);
            }
        }
        catch (e:Any) {
            if (e is loreline.lorscript.Checker.Completion) {
                completion = cast e;
            }
        }
        final locals = @:privateAccess checker.locals;

        return {
            locals: locals,
            completion: completion
        };

    }

    public function resolveAccessInFunction(func:NFunctionDecl, pos:Position):Null<Node> {

        final info = getFuncLorscript(func);
        if (info.expr == null) {
            return null;
        }

        final expr = getLorscriptExpr(func, pos);
        if (expr != null) {
            return resolveLorscriptAccess(func, expr);
        }

        return null;

    }

}