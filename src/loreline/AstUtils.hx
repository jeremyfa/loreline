package loreline;

import loreline.Node;
import loreline.Printer;

using loreline.TextUnits;

/**
 * Static utility functions for programmatic AST formatting transformations.
 * Usable as static extensions on AstNode via `using loreline.AstUtils`.
 */
#if js
@:expose
#end
class AstUtils {

    /**
     * Delimit all unquoted string literals in the AST: with backticks for the
     * text a story displays (so that nothing more shows), with double quotes
     * for values.
     */
    public static function addQuotes(node:AstNode):Void {
        node.each((child, parent) -> {
            if (Std.isOfType(child, NStringLiteral)) {
                final str:NStringLiteral = cast child;
                if (str.quotes == Unquoted) {
                    str.quotes = isDisplayedText(str, parent) ? Backticks : DoubleQuotes;
                    final quote = str.quotes == Backticks ? '`'.code : '"'.code;
                    // Transform raw parts: remove unquoted-only escapes, add quoted-only escapes
                    for (i in 0...str.parts.length) {
                        switch (str.parts[i].partType) {
                            case Raw(text):
                                str.parts[i].partType = Raw(unquotedRawToQuotedRaw(text, quote));
                            case _:
                        }
                    }
                }
            }
        });
    }

    /**
     * Remove the delimiters of string literals that don't strictly need them.
     * The double quotes of a displayed text are kept: they show with it.
     */
    public static function removeQuotes(node:AstNode):Void {
        node.each((child, parent) -> {
            if (Std.isOfType(child, NStringLiteral)) {
                final str:NStringLiteral = cast child;
                if (str.quotes == Backticks || (str.quotes == DoubleQuotes && !isDisplayedText(str, parent))) {
                    final quote = str.quotes == Backticks ? '`'.code : '"'.code;
                    // Concatenate all raw text to check safety
                    var fullText = "";
                    for (part in str.parts) {
                        switch (part.partType) {
                            case Raw(text): fullText += text;
                            case _:
                        }
                    }
                    if (canSafelyRemoveQuotes(fullText)) {
                        str.quotes = Unquoted;
                        for (i in 0...str.parts.length) {
                            switch (str.parts[i].partType) {
                                case Raw(text):
                                    str.parts[i].partType = Raw(quotedRawToUnquotedRaw(text, quote));
                                case _:
                            }
                        }
                    }
                }
            }
        });
    }

    /** Convert all blocks to brace style. */
    public static function toBraceStyle(node:AstNode):Void {
        node.each((child, _) -> {
            if (Std.isOfType(child, NStateDecl)) (cast(child, NStateDecl)).style = Braces;
            else if (Std.isOfType(child, NCharacterDecl)) (cast(child, NCharacterDecl)).style = Braces;
            else if (Std.isOfType(child, NBeatDecl)) (cast(child, NBeatDecl)).style = Braces;
            else if (Std.isOfType(child, NChoiceStatement)) (cast(child, NChoiceStatement)).style = Braces;
            else if (Std.isOfType(child, NChoiceOption)) (cast(child, NChoiceOption)).style = Braces;
            else if (Std.isOfType(child, NBlock)) (cast(child, NBlock)).style = Braces;
            else if (Std.isOfType(child, NLiteral)) {
                final lit:NLiteral = cast child;
                switch (lit.literalType) {
                    case Object(_): lit.literalType = Object(Braces);
                    case _:
                }
            }
        });
    }

    /** Convert all blocks to plain/indent style. */
    public static function toPlainStyle(node:AstNode):Void {
        node.each((child, _) -> {
            if (Std.isOfType(child, NStateDecl)) (cast(child, NStateDecl)).style = Plain;
            else if (Std.isOfType(child, NCharacterDecl)) (cast(child, NCharacterDecl)).style = Plain;
            else if (Std.isOfType(child, NBeatDecl)) (cast(child, NBeatDecl)).style = Plain;
            else if (Std.isOfType(child, NChoiceStatement)) (cast(child, NChoiceStatement)).style = Plain;
            else if (Std.isOfType(child, NChoiceOption)) (cast(child, NChoiceOption)).style = Plain;
            else if (Std.isOfType(child, NBlock)) (cast(child, NBlock)).style = Plain;
            else if (Std.isOfType(child, NLiteral)) {
                final lit:NLiteral = cast child;
                switch (lit.literalType) {
                    case Object(_): lit.literalType = Object(Plain);
                    case _:
                }
            }
        });
    }

    /** Convert &&/||/==/!=/! operators to and/or/is/is not/not word form. */
    public static function useWordOperators(node:AstNode):Void {
        setWordOperators(node, true);
    }

    /** Convert and/or/is/is not/not operators to &&/||/==/!=/! symbol form. */
    public static function useSymbolOperators(node:AstNode):Void {
        setWordOperators(node, false);
    }

    static function setWordOperators(node:AstNode, word:Bool):Void {
        node.each((child, _) -> {
            if (Std.isOfType(child, NBinary)) {
                final bin:NBinary = cast child;
                switch (bin.op) {
                    case OpAnd(_): bin.op = OpAnd(word);
                    case OpOr(_): bin.op = OpOr(word);
                    case OpEquals(_): bin.op = OpEquals(word);
                    case OpNotEquals(_): bin.op = OpNotEquals(word);
                    case _:
                }
            }
            else if (Std.isOfType(child, NUnary)) {
                final unary:NUnary = cast child;
                switch (unary.op) {
                    case OpNot(_): unary.op = OpNot(word);
                    case _:
                }
            }
        });
    }

    /**
     * How precise a rule of a when block is: the number of criteria it requires,
     * that is the clauses joined by an `and` at the top level of its condition.
     * `or`, `not x` and a group in parentheses count as a single criterion,
     * and `true` (a rule always eligible) counts 0, as it requires nothing. It
     * depends only on how the rule is written, and any
     * strategy can use it: the default one plays the eligible rule with the most
     * criteria, and custom strategies receive it as `criteria`. Among rules
     * with as many criteria, the default strategy leaves out the ones outranked
     * by a rule with stricter thresholds, see Lens.whenOutrankers.
     */
    public static function whenRuleScore(rule:NWhenRule):Int {
        return rule.condition == null ? 0 : andClauseCount(rule.condition);
    }

    /**
     * The number of clauses joined by `and` at the top level of a condition,
     * counted like whenRuleScore: the literal `true` counts 0.
     */
    public static function conditionClauseCount(expr:NExpr):Int {
        return andClauseCount(expr);
    }

    static function andClauseCount(expr:NExpr):Int {
        if (isLiteralTrue(expr)) return 0;
        if (expr.parens == 0 && expr is NBinary) {
            final binary:NBinary = cast expr;
            switch binary.op {
                case OpAnd(_):
                    return andClauseCount(binary.left) + andClauseCount(binary.right);
                case _:
            }
        }
        return 1;
    }

    /** Whether an expression is the literal `true`, in parentheses or not. */
    public static function isLiteralTrue(expr:NExpr):Bool {
        if (expr is NLiteral) {
            final literal:NLiteral = cast expr;
            return literal.literalType == Boolean && literal.value == true;
        }
        return false;
    }

    /**
     * The comments that document a node: those right above it, each one
     * touching the next and the last one touching the node. A comment set
     * apart by a blank line, like one about the whole file, is attached to
     * the node too (the printer keeps it in place) but doesn't document it.
     */
    public static function docComments(node:AstNode):Array<Comment> {
        final comments = node.leadingComments;
        if (comments == null) return [];
        final result:Array<Comment> = [];
        var expected = node.pos.line - 1;
        var i = comments.length - 1;
        while (i >= 0) {
            final comment = comments[i];
            // The line a comment ends on, a block comment taking several
            final lastLine = comment.pos.line + comment.content.split('\n').length - 1;
            if (lastLine != expected) break;
            result.unshift(comment);
            expected = comment.pos.line - 1;
            i--;
        }
        return result;
    }

    /** Convert all if conditions to use parentheses. */
    public static function useParenConditions(node:AstNode):Void {
        node.each((child, _) -> {
            if (Std.isOfType(child, NIfStatement)) (cast(child, NIfStatement)).conditionStyle = Parens;
            else if (Std.isOfType(child, NChoiceOption)) (cast(child, NChoiceOption)).conditionStyle = Parens;
        });
    }

    /** Convert all if conditions to plain style (no parentheses). */
    public static function usePlainConditions(node:AstNode):Void {
        node.each((child, _) -> {
            if (Std.isOfType(child, NIfStatement)) (cast(child, NIfStatement)).conditionStyle = Plain;
            else if (Std.isOfType(child, NChoiceOption)) (cast(child, NChoiceOption)).conditionStyle = Plain;
        });
    }

    /** Re-indent function body raw code strings. */
    public static function reindentFunctions(node:AstNode, oldIndent:String, newIndent:String):Void {
        node.each((child, _) -> {
            if (Std.isOfType(child, NFunctionDecl)) {
                final func:NFunctionDecl = cast child;
                if (func.code != null && func.code.length > 0 && !func.external) {
                    func.code = reindentCode(func.code, oldIndent, newIndent);
                }
            }
        });
    }

    // -- Localization -------------------------------------------------

    /**
     * Insert localization key hash comments directly into source text.
     * Returns the modified source content. Does NOT use the Printer,
     * so all existing content (comments, formatting, test blocks) is preserved.
     *
     * When `includeImports` is false and `node` is a `Script`, imported
     * scripts are skipped. Their byte offsets refer to other files'
     * contents and would land at wrong positions in `content`. Use this
     * for per-file rewrites that walk imports externally.
     *
     * When `reservedIds` is provided, it's used (and mutated) as the
     * shared existing-IDs set across calls. Useful for project-wide
     * coordination: pass the same map to every per-file call so
     * file B's generation avoids every ID already in file A (both
     * pre-existing AND just-generated). Existing IDs found in this
     * file are added to the map; newly-generated IDs are added too.
     */
    public static function insertLocalizationKeys(content:String, node:AstNode, includeImports:Bool = true, ?reservedIds:Map<String, Bool>, ?rng:Random):String {
        if (rng == null) rng = new Random();
        final sourceLines = content.split("\n");

        final eachFn:((Node, Node) -> Void) -> Void =
            (!includeImports && Std.isOfType(node, Script))
                ? (cast(node, Script)).eachExcludingImported
                : node.each;

        // Use the shared reserved set if provided so newly-generated IDs
        // avoid collisions across per-file calls (the caller passes the
        // same map to each invocation). Otherwise build a local set.
        final existingIds:Map<String, Bool> = reservedIds != null ? reservedIds : new Map();

        // Add this node's own hash IDs to existingIds (and therefore to
        // the shared reservedIds, when provided, so subsequent callers
        // see this file's pre-existing IDs too).
        eachFn((child, _) -> {
            if (Std.isOfType(child, AstNode)) {
                final astChild:AstNode = cast child;
                if (astChild.trailingComments != null)
                    for (c in astChild.trailingComments) if (c.isHash) existingIds.set(c.content, true);
                if (astChild.leadingComments != null)
                    for (c in astChild.leadingComments) if (c.isHash) existingIds.set(c.content, true);
            }
        });

        // Collect insertions using byte offsets (right after each NStringLiteral)
        final insertions:Array<{offset:Int, text:String}> = [];
        eachFn((child, _) -> {
            var str:NStringLiteral = null;
            if (Std.isOfType(child, NTextStatement)) str = (cast(child, NTextStatement)).content;
            else if (Std.isOfType(child, NDialogueStatement)) str = (cast(child, NDialogueStatement)).content;
            else if (Std.isOfType(child, NChoiceOption)) str = (cast(child, NChoiceOption)).text;

            if (str != null) {
                // Check the source line for an existing hash comment
                final endLine = getStringEndLine(str);
                final lineIdx = endLine - 1;
                if (lineIdx >= 0 && lineIdx < sourceLines.length && lineHasHashComment(sourceLines[lineIdx])) return;

                var id:String;
                var iterations:Int = 0;
                do {
                    id = randomId(rng, 7 + Std.int(iterations * 0.01));
                    iterations++;
                }
                while (existingIds.exists(id));
                existingIds.set(id, true);

                // Insert right after the string literal position
                insertions.push({offset: str.pos.offset + str.pos.length, text: ' #$id'});
            }
        });

        if (insertions.length == 0) return content;

        // Sort by offset descending and apply (avoids index shifting)
        insertions.sort((a, b) -> b.offset - a.offset);
        var result = content;
        for (ins in insertions) {
            result = result.uSubstr(0, ins.offset) + ins.text + result.uSubstr(ins.offset);
        }
        return result;
    }

    /** Remove all #hash localization keys from source content, using AST positions. */
    public static function removeLocalizationKeys(content:String, node:AstNode, includeImports:Bool = true):String {
        final removals:Array<{start:Int, end:Int}> = [];

        // Imported scripts' positions refer to their own files' contents
        final eachFn:((Node, Node) -> Void) -> Void =
            (!includeImports && Std.isOfType(node, Script))
                ? (cast(node, Script)).eachExcludingImported
                : node.each;

        eachFn((child, _) -> {
            if (Std.isOfType(child, AstNode)) {
                final astChild:AstNode = cast child;
                inline function collectHash(comments:Array<Comment>) {
                    if (comments != null) {
                        for (c in comments) {
                            if (c.isHash) {
                                var start = c.pos.offset;
                                var end = c.pos.offset + c.pos.length;
                                // Also remove preceding whitespace (spaces/tabs before #)
                                while (start > 0) {
                                    final ch = content.uCharCodeAt(start - 1);
                                    if (ch == ' '.code || ch == '\t'.code)
                                        start--;
                                    else
                                        break;
                                }
                                removals.push({start: start, end: end});
                            }
                        }
                    }
                }
                collectHash(astChild.trailingComments);
                collectHash(astChild.leadingComments);
            }
        });

        if (removals.length == 0) return content;

        // Sort by offset descending and apply
        removals.sort((a, b) -> b.start - a.start);
        var result = content;
        for (r in removals) {
            result = result.uSubstr(0, r.start) + result.uSubstr(r.end);
        }
        return result;
    }

    /**
     * Rewrites a source so that it shows the same text with the double quotes
     * of displayed text showing: each text, dialogue or choice option written
     * entirely between double quotes gets backticks instead, which delimit the
     * same text without showing. Values are not changed. The rest of the
     * source is kept as is.
     * @param content The source of the script
     * @param node The script parsed from that source
     * @param includeImports Whether to also rewrite texts of imported scripts
     * (their positions only make sense in their own file)
     * @return The rewritten source
     */
    public static function migrateQuotedText(content:String, node:AstNode, includeImports:Bool = true):String {
        final literals:Array<NStringLiteral> = [];

        final eachFn:((Node, Node) -> Void) -> Void =
            (!includeImports && Std.isOfType(node, Script))
                ? (cast(node, Script)).eachExcludingImported
                : node.each;

        eachFn((child, parent) -> {
            if (Std.isOfType(child, NStringLiteral)) {
                final str:NStringLiteral = cast child;
                if (str.quotes == DoubleQuotes && isDisplayedText(str, parent)) {
                    final start = str.pos.offset;
                    final end = str.pos.offset + str.pos.length - 1;
                    if (end > start && content.uCharCodeAt(start) == '"'.code && content.uCharCodeAt(end) == '"'.code) {
                        literals.push(str);
                    }
                }
            }
        });

        if (literals.length == 0) return content;

        // From the end of the source, so that earlier offsets stay right
        literals.sort((a, b) -> b.pos.offset - a.pos.offset);
        var result = content;
        for (str in literals) {
            final start = str.pos.offset;
            final end = str.pos.offset + str.pos.length - 1;
            final buf = new TextUnitsBuf();
            buf.addChar('`'.code);
            var i = start + 1;
            while (i < end) {
                final c = result.uCharCodeAt(i);
                if (c == '\\'.code && i + 1 < end) {
                    final next = result.uCharCodeAt(i + 1);
                    // A double quote needs no escape between backticks
                    if (next != '"'.code) buf.addChar(c);
                    buf.addChar(next);
                    i += 2;
                }
                else {
                    if (c == '`'.code) buf.addChar('\\'.code);
                    buf.addChar(c);
                    i++;
                }
            }
            buf.addChar('`'.code);
            result = result.uSubstr(0, start) + buf.toString() + result.uSubstr(end + 1);
        }
        return result;
    }

    /** Check if a source line contains a hash comment (# followed by word chars, not preceded by \). */
    static function lineHasHashComment(line:String):Bool {
        final length = line.uLength();
        var i = 0;
        while (i < length) {
            if (line.uCharCodeAt(i) == '#'.code) {
                // Skip escaped hashes (##)
                if (i + 1 < length && line.uCharCodeAt(i + 1) == '#'.code) {
                    i += 2;
                    continue;
                }
                // Check if preceded by backslash (escaped)
                if (i > 0 && line.uCharCodeAt(i - 1) == '\\'.code) {
                    i++;
                    continue;
                }
                // Check if followed by the start of a key: a name start (in any
                // language), a digit or a dash, as the lexer reads it
                final next = Chars.codeAt(line, i + 1);
                if (Identifiers.isStart(next) || (next >= '0'.code && next <= '9'.code) || next == '-'.code) return true;
            }
            i++;
        }
        return false;
    }

    /**
     * Extract translations from a parsed translation file.
     * Returns a map of localization key -> NStringLiteral, by bare `#key`: the
     * existing translations `generateTranslationFile` merges, not a map to play
     * (`Loreline.loadLocale` scopes each key by file).
     * Looks for hash comments (#key) on text/dialogue nodes.
     */
    public static function extractTranslations(node:AstNode):Map<String, NStringLiteral> {
        final result = new Map<String, NStringLiteral>();
        node.each((child, _) -> {
            var str:NStringLiteral = null;
            var astNode:AstNode = null;
            if (Std.isOfType(child, NTextStatement)) { astNode = cast child; str = (cast(child, NTextStatement)).content; }
            else if (Std.isOfType(child, NDialogueStatement)) { astNode = cast child; str = (cast(child, NDialogueStatement)).content; }

            if (str != null && astNode != null) {
                final hashId = findHashComment(astNode, str);
                if (hashId != null) {
                    result.set(hashId, str);
                }
            }
        });
        return result;
    }

    /**
     * Collects all translatable entries with #id from a source script, in source order.
     * Returns pairs of {id, str} for NTextStatement, NDialogueStatement, and NChoiceOption.
     */
    public static function extractTranslatableEntries(node:AstNode):Array<{id:String, str:NStringLiteral}> {
        final result:Array<{id:String, str:NStringLiteral}> = [];
        node.each((child, _) -> {
            var astNode:AstNode = null;
            var str:NStringLiteral = null;
            if (Std.isOfType(child, NTextStatement)) {
                astNode = cast child; str = (cast(child, NTextStatement)).content;
            } else if (Std.isOfType(child, NDialogueStatement)) {
                astNode = cast child; str = (cast(child, NDialogueStatement)).content;
            } else if (Std.isOfType(child, NChoiceOption)) {
                final opt:NChoiceOption = cast child;
                if (opt.text != null) { astNode = cast child; str = opt.text; }
            }
            if (str != null && astNode != null) {
                final hashId = findHashComment(astNode, str);
                if (hashId != null) result.push({id: hashId, str: str});
            }
        });
        return result;
    }

    /**
     * Returns true iff `node` contains at least one translatable string
     * (NTextStatement / NDialogueStatement / NChoiceOption text) that has
     * no `#id` hash comment. Used by tooling to gate "add tags?" prompts
     * without doing any AST or content mutation. Stops at the first
     * untagged occurrence.
     */
    public static function hasUntaggedTranslatableStrings(node:AstNode):Bool {
        var found = false;
        node.each((child, _) -> {
            if (found) return;
            var astNode:AstNode = null;
            var str:NStringLiteral = null;
            if (Std.isOfType(child, NTextStatement)) {
                astNode = cast child; str = (cast(child, NTextStatement)).content;
            } else if (Std.isOfType(child, NDialogueStatement)) {
                astNode = cast child; str = (cast(child, NDialogueStatement)).content;
            } else if (Std.isOfType(child, NChoiceOption)) {
                final opt:NChoiceOption = cast child;
                if (opt.text != null) { astNode = cast child; str = opt.text; }
            }
            if (str != null && astNode != null && findHashComment(astNode, str) == null) {
                found = true;
            }
        });
        return found;
    }

    /**
     * Lex-only scan of `content` for every hash-comment identifier
     * (`#xxxx`). Cheap compared to a full parse. Runs the lexer, walks
     * tokens, pulls out every `CommentHash` payload. No AST is built, no
     * imports are resolved.
     *
     * Use for project-wide reserved-IDs registries: scanning every
     * `.lor` file in a project to collect every hash ID currently in
     * use, so a subsequent `insertLocalizationKeys` call can be passed
     * the union as its `reservedIds` and avoid generating any of them.
     *
     * Fills + returns `out`; allocates a fresh map when `out` is null.
     */
    public static function collectHashIds(content:String, ?out:Map<String, Bool>):Map<String, Bool> {
        if (out == null) out = new Map();
        if (content == null) return out;
        final lexer = new Lexer(content);
        final tokens = lexer.tokenize();
        for (tok in tokens) {
            switch (tok.type) {
                case CommentHash(c): out.set(c, true);
                case _:
            }
        }
        return out;
    }

    /**
     * Generates a translation file from a source script.
     * Each entry has: #id // original-text-as-in-source (with quotes preserved),
     * followed by translated text or original as placeholder.
     */
    public static function generateTranslationFile(
        sourceScript:AstNode,
        existingTranslations:Null<Map<String, NStringLiteral>>,
        printer:Printer
    ):String {
        final entries = extractTranslatableEntries(sourceScript);
        final buf = new TextUnitsBuf();
        var first = true;
        buf.add("\n");

        for (entry in entries) {
            if (!first) buf.add("\n");
            first = false;

            final refText = printer.printStringLiteralAsReference(entry.str);
            final plainText = printer.printStringLiteralAsText(entry.str);

            buf.add("#");
            buf.add(entry.id);
            buf.add(" // ");
            buf.add(refText);
            buf.add("\n");

            if (existingTranslations != null && existingTranslations.exists(entry.id)) {
                buf.add(printer.printStringLiteralAsText(existingTranslations.get(entry.id)));
            } else {
                buf.add(plainText);
            }
            buf.add("\n");
        }

        return buf.toString();
    }

    // -- Private helpers ---------------------------------------------

    /**
     * Whether a string literal is the text of a line the story displays: a
     * text, a dialogue or a choice option. Double quotes show with such text.
     */
    static function isDisplayedText(str:NStringLiteral, parent:Node):Bool {
        if (parent == null) return false;
        if (Std.isOfType(parent, NTextStatement)) return (cast(parent, NTextStatement)).content == str;
        if (Std.isOfType(parent, NDialogueStatement)) return (cast(parent, NDialogueStatement)).content == str;
        if (Std.isOfType(parent, NChoiceOption)) return (cast(parent, NChoiceOption)).text == str;
        return false;
    }

    /**
     * Transform a Raw text part from unquoted to quoted context.
     * - Remove unquoted-only escapes: \= -> =, \{ -> {, \X -> X (for X not in {n,t,r,\,<})
     * - Add quoted-only escapes: the delimiter (" or `) gets a backslash
     * - Keep shared escapes: \n, \t, \r, \\, \<, $$
     */
    static function unquotedRawToQuotedRaw(text:String, quote:Int):String {
        var result = new StringBuf();
        var i = 0;
        while (i < text.length) {
            final c = text.charCodeAt(i);
            if (c == '\\'.code && i + 1 < text.length) {
                final next = text.charCodeAt(i + 1);
                // Shared escapes, keep as-is
                if (next == 'n'.code || next == 't'.code || next == 'r'.code || next == '\\'.code || next == '<'.code || next == quote) {
                    result.addChar(c);
                    result.addChar(next);
                    i += 2;
                } else {
                    // Unquoted-only escape (\=, \{, etc.), remove the backslash
                    result.addChar(next);
                    i += 2;
                }
            } else if (c == quote) {
                // Add quoted-only escape
                result.addChar('\\'.code);
                result.addChar(c);
                i++;
            } else {
                result.addChar(c);
                i++;
            }
        }
        return result.toString();
    }

    /**
     * Transform a Raw text part from quoted to unquoted context.
     * - Remove quoted-only escapes: a backslash before the delimiter (" or `)
     * - Keep shared escapes: \n, \t, \r, \\, \<, $$
     */
    static function quotedRawToUnquotedRaw(text:String, quote:Int):String {
        var result = new StringBuf();
        var i = 0;
        while (i < text.length) {
            final c = text.charCodeAt(i);
            if (c == '\\'.code && i + 1 < text.length) {
                final next = text.charCodeAt(i + 1);
                if (next == quote) {
                    // Quoted-only escape, remove backslash
                    result.addChar(next);
                    i += 2;
                } else {
                    // All other escapes, keep as-is
                    result.addChar(c);
                    result.addChar(next);
                    i += 2;
                }
            } else {
                result.addChar(c);
                i++;
            }
        }
        return result.toString();
    }

    /**
     * Checks if removing quotes from this text would be safe (re-parseable as unquoted).
     * Conservative: rejects if any condition makes the text ambiguous as unquoted.
     */
    static function canSafelyRemoveQuotes(text:String):Bool {
        if (text.length == 0) return false;

        // Check for real newlines (multiline quoted strings can't be unquoted safely)
        if (text.indexOf("\n") != -1) return false;

        // Check if contains { which would end unquoted string early
        if (text.indexOf("{") != -1) return false;

        final firstChar = text.charCodeAt(0);

        // Starts with problematic characters
        if (firstChar == '('.code || firstChar == '['.code || firstChar == '{'.code ||
            firstChar == '}'.code || firstChar == ']'.code || firstChar == ':'.code ||
            firstChar == '='.code || firstChar == '"'.code || firstChar == '`'.code) return false;

        // Starts with comment
        if (text.length >= 2 && firstChar == '/'.code) {
            final second = text.charCodeAt(1);
            if (second == '/'.code || second == '*'.code) return false;
        }

        // Starts with transition
        if (text.length >= 2 && firstChar == '-'.code && text.charCodeAt(1) == '>'.code) return false;

        // Starts with + followed by space+identifier (insertion)
        if (firstChar == '+'.code && text.length >= 3 && text.charCodeAt(1) == ' '.code) return false;

        // Check for keywords at start
        final keywords = ["beat ", "state ", "character ", "choice ", "import ", "new ", "function ", "if ", "else "];
        for (kw in keywords) {
            if (StringTools.startsWith(text, kw)) return false;
        }

        // Check for Identifier: pattern (dialogue), with a name in any language
        var nameEnd = Identifiers.nameEnd(text, 0);
        if (nameEnd > 0) {
            while (Chars.codeAt(text, nameEnd) == ' '.code || Chars.codeAt(text, nameEnd) == '\t'.code) nameEnd++;
            if (Chars.codeAt(text, nameEnd) == ':'.code) return false;
        }

        // Check for number literal, null, true, false
        if (text == "null" || text == "true" || text == "false") return false;
        if (isNumberLiteral(text)) return false;

        // Check for assignment operators
        if (text.length >= 2) {
            final second = text.charCodeAt(1);
            if (second == '='.code &&
                (firstChar == '+'.code || firstChar == '-'.code || firstChar == '*'.code || firstChar == '/'.code))
                return false;
        }

        return true;
    }

    static function isNumberLiteral(text:String):Bool {
        if (text.length == 0) return false;
        var i = 0;
        if (text.charCodeAt(0) == '-'.code) i++;
        if (i >= text.length) return false;
        var hasDigit = false;
        var hasDot = false;
        while (i < text.length) {
            final c = text.charCodeAt(i);
            if (c >= '0'.code && c <= '9'.code) { hasDigit = true; }
            else if (c == '.'.code && !hasDot) { hasDot = true; }
            else return false;
            i++;
        }
        return hasDigit;
    }

    /**
     * Re-indent code by replacing leading old-indent units with new-indent units.
     */
    static function reindentCode(code:String, oldIndent:String, newIndent:String):String {
        if (oldIndent == newIndent) return code;
        final lines = code.split("\n");
        var result = new StringBuf();
        for (i in 0...lines.length) {
            if (i > 0) result.add("\n");
            var line = lines[i];
            // Count how many old-indent units are at the start
            var level = 0;
            var pos = 0;
            while (StringTools.startsWith(line.substr(pos), oldIndent)) {
                level++;
                pos += oldIndent.length;
            }
            // Rebuild with new indent
            for (_ in 0...level) result.add(newIndent);
            result.add(line.substr(pos));
        }
        return result.toString();
    }

    /** Find the last line (1-based) occupied by a string literal, accounting for multiline raw parts. */
    static function getStringEndLine(str:NStringLiteral):Int {
        var endLine = str.pos.line;
        for (part in str.parts) {
            if (part.pos != null) {
                var partEndLine = part.pos.line;
                switch (part.partType) {
                    case Raw(text):
                        var i = 0;
                        while (i < text.length) {
                            if (text.charCodeAt(i) == '\n'.code) partEndLine++;
                            i++;
                        }
                    default:
                }
                if (partEndLine > endLine) endLine = partEndLine;
            }
        }
        return endLine;
    }

    /**
     * Helper: find the first hash comment on a node and return its content (the localization key).
     * Returns null if no hash comment is found.
     */
    public static function findHashComment(node:AstNode, ?str:NStringLiteral):Null<String> {
        if (node.trailingComments != null)
            for (c in node.trailingComments) if (c.isHash) return c.content;
        if (node.leadingComments != null)
            for (c in node.leadingComments) if (c.isHash) return c.content;
        if (str != null) {
            if (str.trailingComments != null)
                for (c in str.trailingComments) if (c.isHash) return c.content;
            if (str.leadingComments != null)
                for (c in str.leadingComments) if (c.isHash) return c.content;
        }
        return null;
    }

    /** Generate a random base36 ID of the given length, guaranteed to not be a valid hex string. */
    static function randomId(rng:Random, length:Int):String {
        static final chars = "0123456789abcdefghijklmnopqrstuvwxyz";
        static final nonHexChars = "ghijklmnopqrstuvwxyz";
        final buf = new TextUnitsBuf();
        for (_ in 0...length) {
            buf.addChar(chars.charCodeAt(rng.between(0, 36)));
        }
        var result = buf.toString();
        // Ensure result is not a valid hex string (prevent VSCode color code detection)
        var allHex = true;
        for (i in 0...result.length) {
            final c = result.charCodeAt(i);
            if (!((c >= '0'.code && c <= '9'.code) || (c >= 'a'.code && c <= 'f'.code))) {
                allHex = false;
                break;
            }
        }
        if (allHex) {
            // Replace one random position with a non-hex character
            final pos = rng.between(0, length);
            final replacement = nonHexChars.charCodeAt(rng.between(0, nonHexChars.length));
            result = result.substr(0, pos) + String.fromCharCode(replacement) + result.substr(pos + 1);
        }
        return result;
    }
}
