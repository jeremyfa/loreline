package loreline;

import loreline.Lexer;
import loreline.Node;

using loreline.TextUnits;

/**
 * A code printer that converts AST nodes back into formatted Loreline source code.
 * Handles indentation, newlines, and pretty-printing of all node types.
 * Respects AST style metadata (BlockStyle, ConditionStyle, Quotes, operator forms).
 */
class Printer {

    /**
     * Current indentation level.
     */
    var _level:Int;

    /**
     * Previous indentation level.
     */
    var _prevLevel:Int;

    /**
     * Buffer containing the generated output.
     */
    var _buf:TextUnitsBuf;

    /**
     * State tracking for blank lines at start of output.
     */
    var _beginLine:Int;

    /**
     * Last character written to the output.
     */
    var _lastChar:Int;

    /**
     * Last character written to the output that is visible (not a white space).
     */
    var _lastVisibleChar:Int;

    /**
     * If this value is higher than 0, new lines are not printed
     */
    var _noLn:Int;

    /**
     * A space owed after the last write, see space()
     */
    var _pendingSpace:Bool = false;

    /**
     * How deep the printer is inside interpolations: there, everything has to
     * fit on the line, objects included.
     */
    var _interpolationDepth:Int = 0;

    /**
     * Counts the number of empty lines being printed
     */
    var _numEmptyLines:Int;

    /**
     * String used for each level of indentation.
     */
    final _indent:String;

    /**
     * String used for line breaks.
     */
    final _newline:String;

    /**
     * Set to `false` to ignore comments.
     */
    public var enableComments:Bool = true;

    /**
     * Creates a new code printer with customizable formatting options.
     * @param indent String used for each level of indentation (default: 4 spaces)
     * @param newline String used for line breaks (default: \n)
     */
    public function new(indent:String = '  ', newline:String = '\n') {
        _indent = indent;
        _newline = newline;
        _beginLine = 0;
        _lastChar = -1;
        clear();
    }

    /**
     * Resets the printer to its initial state.
     */
    public inline function clear() {
        _noLn = 0;
        _pendingSpace = false;
        _level = 0;
        _prevLevel = 0;
        _numEmptyLines = 0;
        _buf = new TextUnitsBuf();
    }

    /**
     * Increases the current indentation level by one.
     */
    public inline function indent() {
        _level++;
    }

    /**
     * Decreases the current indentation level by one.
     */
    public inline function unindent() {
        _level--;
    }

    /**
     * Writes a string to the output buffer, handling indentation if at start of line.
     * @param s String to write
     * @return This printer instance for chaining
     */
    public function write(s:String) {
        if (s.uLength() > 0) {
            if (_beginLine > 0) {
                tab();
                _beginLine = 0;
            }
            if (_pendingSpace) {
                _pendingSpace = false;
                final first = s.uCharCodeAt(0);
                if (first != ' '.code && first != '\n'.code && first != '\r'.code) {
                    _buf.add(' ');
                }
            }
            _buf.add(s);
            _lastChar = s.uCharCodeAt(s.uLength() - 1);
            var i = s.uLength() - 1;
            while (i >= 0) {
                final c = s.uCharCodeAt(i);
                if (c != ' '.code && c != '\n'.code && c != '\r'.code && c != '\t'.code) {
                    _lastVisibleChar = c;
                    break;
                }
                i--;
            }
        }
        return this;
    }

    /**
     * Writes a line break to the output.
     * @return This printer instance for chaining
     */
    public extern inline overload function writeln() {
        return newline();
    }

    /**
     * Writes a string followed by a line break to the output.
     * @param s String to write before the line break
     * @return This printer instance for chaining
     */
    public extern inline overload function writeln(s:String) {
        write(s);
        return newline();
    }

    /**
     * Internal implementation of writeln.
     * @param s Optional string to write before the line break
     * @return This printer instance for chaining
     */
    function _writeln(s:String = "") {
        write(s);
        return newline();
    }

    /**
     * Adds a newline to the output, limiting consecutive blank lines to 1.
     * @return This printer instance for chaining
     */
    public function newline() {
        if (_noLn == 0) {
            // Nothing followed the owed space on this line
            _pendingSpace = false;
        }
        if (_beginLine < 2 && _noLn == 0) {
            if (_beginLine == 1) {
                _numEmptyLines++;
            }
            _buf.add(_newline);
            _beginLine++;
        }
        return this;
    }

    /**
     * Owes a space: it is written before whatever comes next on the same line
     * (an opening brace, a comment, a value), and dropped at the end of the line,
     * so that a line never ends with a space.
     * @return This printer instance for chaining
     */
    public function space() {
        _pendingSpace = true;
        return this;
    }

    /**
     * Adds indentation at the current level to the output.
     * @return This printer instance for chaining
     */
    public function tab() {
        for (_ in 0..._level)
            _buf.add(_indent);
        return this;
    }

    /**
     * Alias for newline().
     * @return This printer instance for chaining
     */
    public extern inline overload function line() {
        return newline();
    }

    /**
     * Alias for _line().
     * @param s String to write
     * @return This printer instance for chaining
     */
    public extern inline overload function line(s:String) {
        return _line(s);
    }

    /**
     * Writes an indented line to the output.
     * @param s String to write
     * @return This printer instance for chaining
     */
    function _line(s:String) {
        tab();
        _buf.add(s);
        return newline();
    }

    /**
     * Returns the current content of the output buffer.
     * @return Generated source code
     */
    public function toString() {
        return _buf.toString();
    }

    /**
     * Renders a string literal as it would appear in source code, but without comments
     * and with real newlines replaced by \n escapes. Preserves original quoting style.
     * Used for the reference text after // in translation files.
     */
    public function printStringLiteralAsReference(str:NStringLiteral):String {
        final saved = enableComments;
        enableComments = false;
        clear();
        _beginLine = 1;
        printStringLiteral(str);
        enableComments = saved;
        var result = StringTools.trim(toString());
        result = result.split("\n").join("\\n");
        return result;
    }

    /**
     * Renders a string literal as a line of text (no comments), with real
     * newlines replaced by \n escapes. Used for translation placeholder text.
     * Double quotes are kept, as they show with the line. Backticks are left
     * out, like double quotes were before they showed.
     */
    public function printStringLiteralAsText(str:NStringLiteral):String {
        final saved = enableComments;
        enableComments = false;
        clear();
        _beginLine = 1;
        final quote = (str.quotes == DoubleQuotes ? '"' : '');
        write(quote);
        for (i in 0...str.parts.length) {
            final part = str.parts[i];
            switch (part.partType) {
                case Raw(text):
                    if (str.quotes != Unquoted) writeQuotedRaw(text);
                    else writeUnquotedRaw(text);
                case Expr(expr):
                    final canBeSimple = isSimpleInterpolationExpr(expr) && !continuesInterpolation(i + 1 < str.parts.length ? str.parts[i + 1] : null);
                    write('$$');
                    if (!canBeSimple) write('{');
                    printNode(expr);
                    if (!canBeSimple) write('}');
                case Tag(closing, content):
                    write(closing ? '</' : '<');
                    printStringLiteral(content);
                    write('>');
            }
        }
        write(quote);
        enableComments = saved;
        var result = StringTools.trim(toString());
        result = result.split("\n").join("\\n");
        return result;
    }

    /**
     * Main entry point for printing an AST node to source code.
     * @param node Root node to print
     * @return Generated source code as string
     */
    public function print(node:Node):String {
        clear();
        _beginLine = 1;
        printNode(node);
        return toString();
    }

    /**
     * Dispatches a node to its appropriate printing function based on type.
     * @param node Node to print
     */
    function printNode(node:Node, sameLine:Bool = false) {
        if (node == null) return;
        // Parentheses written around an expression in the script
        final parens = node is NExpr ? (cast node:NExpr).parens : 0;
        for (_ in 0...parens) write('(');
        switch (Type.getClass(node)) {
            case Script:
                printScript(cast node);
            case NStateDecl:
                printStateDecl(cast node);
            case NMetadataDecl:
                printMetadataDecl(cast node);
            case NCharacterDecl:
                printCharacterDecl(cast node);
            case NBeatDecl:
                printBeatDecl(cast node);
            case NFunctionDecl:
                printFunctionDecl(cast node);
            case NTextStatement:
                printTextStatement(cast node);
            case NDialogueStatement:
                printDialogueStatement(cast node);
            case NChoiceStatement:
                printChoiceStatement(cast node);
            case NImportStatement:
                printImportStatement(cast node);
            case NChoiceOption:
                printChoiceOption(cast node);
            case NWhenStatement:
                printWhenStatement(cast node);
            case NWhenRule:
                printWhenRule(cast node);
            case NIfStatement:
                printIfStatement(cast node);
            case NAlternative:
                printAlternative(cast node);
            case NTransition:
                printTransition(cast node, sameLine);
            case NInsertion:
                printInsertion(cast node);
            case NBeatCall:
                printBeatCall(cast node);
            case NStringLiteral:
                printStringLiteral(cast node);
            case NLiteral:
                printLiteral(cast node);
            case NAccess:
                printAccess(cast node);
            case NArrayAccess:
                printArrayAccess(cast node);
            case NCall:
                printCall(cast node);
            case NBinary:
                printBinary(cast node);
            case NUnary:
                printUnary(cast node);
            case NTernary:
                printTernary(cast node);
            case NAssign:
                printAssignment(cast node);
            case _:
                throw 'Unsupported node type: ${Type.getClassName(Type.getClass(node))}';
        }
        for (_ in 0...parens) write(')');
    }

    /**
     * Binding strength of an expression, following the levels of the parser
     * (Parser.parseExpression down to parsePrimary): the higher, the tighter.
     */
    static function precedence(expr:NExpr):Int {
        if (expr is NAssign) return 1;
        if (expr is NTernary) return 2;
        if (expr is NUnary) return 9;
        if (expr is NBinary) {
            return switch (cast expr:NBinary).op {
                case OpOr(_): 3;
                case OpAnd(_): 4;
                case OpEquals(_) | OpNotEquals(_): 5;
                case OpGreater | OpGreaterEq | OpLess | OpLessEq: 6;
                case OpPlus | OpMinus: 7;
                case OpMultiply | OpDivide | OpModulo: 8;
                case _: 8;
            }
        }
        return 10;
    }

    /**
     * Prints a sub-expression that must bind at least as tightly as `minPrecedence`.
     * A tree parsed from a script already has the parentheses it needs (kept in
     * `parens`), so this only adds a pair to trees built another way, where the
     * printed script would otherwise mean something else.
     */
    function printOperand(expr:NExpr, minPrecedence:Int) {
        final extra = expr != null && expr.parens == 0 && precedence(expr) < minPrecedence;
        if (extra) write('(');
        printNode(expr);
        if (extra) write(')');
    }

    /**
     * Prints any leading comments attached to a node.
     * @param node Node with potential comments
     */
    function printLeadingComments(node:AstNode) {
        if (enableComments && node.leadingComments != null) {
            for (comment in node.leadingComments) {
                if (comment.multiline) {
                    writeln('/*${comment.content}*/');
                }
                else if (comment.isHash) {
                    writeln('#${comment.content}');
                }
                else {
                    writeln('//${comment.content}');
                }
            }
        }
    }

    /**
     * Prints any trailing comments attached to a node.
     * @param node Node with potential comments
     */
    function printHashTrailingComments(node:AstNode) {
        if (enableComments && node.trailingComments != null) {
            for (comment in node.trailingComments) {
                if (comment.isHash) {
                    if (_lastChar != ' '.code && _beginLine == 0) {
                        write(' ');
                    }
                    writeln('#${comment.content}');
                }
            }
        }
    }

    function printTrailingComments(node:AstNode) {
        if (enableComments && node.trailingComments != null) {
            for (comment in node.trailingComments) {
                if (_lastChar != ' '.code && _beginLine == 0) {
                    write(' ');
                }
                if (comment.multiline) {
                    write('/*${comment.content}*/');
                    space();
                }
                else if (comment.isHash) {
                    writeln('#${comment.content}');
                }
                else {
                    writeln('//${comment.content}');
                }
            }
        }
    }

    /**
     * Prints an import statement.
     * @param imp Import statement node
     */
    function printImport(imp:NImportStatement) {
        printLeadingComments(imp);
        writeln('import "${imp.path}"');
        printTrailingComments(imp);
    }

    /**
     * Prints a complete Loreline script node.
     * @param script Script node to print
     */
    function printScript(script:Script) {
        for (decl in script.body) {
            _prevLevel = _level;
            printNode(decl);
        }
    }

    /**
     * Prints a state declaration node.
     * @param state State declaration to print
     */
    function printStateDecl(state:NStateDecl) {
        writeln();
        writeln();
        printLeadingComments(state);
        if (state.temporary) write('new ');
        write('state');
        space();
        printTrailingComments(state);
        if (state.style == Braces) writeln('{');
        else writeln();
        indent();
        var first = true;
        for (field in state.fields) {
            if (!first) {
                if (_beginLine == 0) {
                    writeln();
                }
            }
            first = false;
            printLeadingComments(field);
            write('${field.name}:');
            space();
            printTrailingComments(field);
            printNode(field.value);
        }
        writeln();
        unindent();
        if (state.style == Braces) writeln('}');
    }

    /**
     * Prints the metadata block of a story, like a state.
     * @param metadata Metadata block to print
     */
    function printMetadataDecl(metadata:NMetadataDecl) {
        writeln();
        writeln();
        printLeadingComments(metadata);
        write('metadata');
        space();
        printTrailingComments(metadata);
        if (metadata.style == Braces) writeln('{');
        else writeln();
        indent();
        var first = true;
        for (field in metadata.fields) {
            if (!first) {
                if (_beginLine == 0) {
                    writeln();
                }
            }
            first = false;
            printLeadingComments(field);
            write('${field.name}:');
            space();
            printTrailingComments(field);
            printNode(field.value);
        }
        writeln();
        unindent();
        if (metadata.style == Braces) writeln('}');
    }

    /**
     * Prints a character declaration node.
     * @param char Character declaration to print
     */
    function printCharacterDecl(char:NCharacterDecl) {
        writeln();
        writeln();
        printLeadingComments(char);
        write('character ${char.name}');
        space();
        printTrailingComments(char);
        if (char.style == Braces) writeln('{');
        else writeln();
        indent();
        for (prop in char.fields) {
            printLeadingComments(prop);
            write('${prop.name}:');
            space();
            printTrailingComments(prop);
            printNode(prop.value);
            if (_beginLine == 0) {
                writeln();
            }
        }
        unindent();
        if (char.style == Braces) writeln('}');
    }

    /**
     * Prints a beat declaration node.
     * @param beat Beat declaration to print
     */
    function printBeatDecl(beat:NBeatDecl) {
        writeln();
        writeln();
        printLeadingComments(beat);
        if (beat.isPublic) write('public ');
        write('beat ${beat.name}');
        if (beat.params != null) {
            final savedComments = enableComments;
            enableComments = false;
            write('(');
            for (i in 0...beat.params.length) {
                if (i > 0) write(', ');
                final param = beat.params[i];
                write(param.name);
                if (param.defaultValue != null) {
                    write(' = ');
                    printNode(param.defaultValue);
                }
            }
            write(')');
            enableComments = savedComments;
        }
        space();
        printTrailingComments(beat);
        if (beat.style == Braces) writeln('{');
        writeln();
        writeln();
        indent();
        for (i in 0...beat.body.length) {
            _prevLevel = _level;
            printNode(beat.body[i]);
            if (i < beat.body.length - 1) {
                writeln();
            }
        }
        unindent();
        if (_beginLine == 0) writeln();
        if (_lastVisibleChar != '}'.code) writeln();
        if (beat.style == Braces) writeln('}');
    }

    /**
     * Prints a function declaration node.
     * @param func Function declaration to print
     */
    function printFunctionDecl(func:NFunctionDecl) {
        writeln();
        writeln();
        printLeadingComments(func);
        write(func.code);
        printTrailingComments(func);
    }

    /**
     * Prints a text statement node.
     * @param text Text statement to print
     */
    function printTextStatement(text:NTextStatement) {
        if (_level == _prevLevel) {
            writeln();
        }
        printLeadingComments(text);
        printNode(text.content);
        if (text.condition != null) {
            write(' if ');
            printInLineExpression(text.condition, text.conditionStyle == Parens);
        }
        printTrailingComments(text);
    }

    /**
     * Prints a dialogue statement node.
     * @param dialogue Dialogue statement to print
     */
    function printDialogueStatement(dialogue:NDialogueStatement) {
        if (_level == _prevLevel) {
            writeln();
        }
        printLeadingComments(dialogue);
        if (dialogue.content != null && hasRealNewlines(dialogue.content)) {
            // Multiline dialogue: put text on next line, indented
            write('${dialogue.character}:');
            printTrailingComments(dialogue);
            writeln();
            indent();
            printNode(dialogue.content);
            unindent();
        } else {
            write('${dialogue.character}: ');
            printTrailingComments(dialogue);
            printNode(dialogue.content);
        }
        if (dialogue.condition != null) {
            write(' if ');
            printInLineExpression(dialogue.condition, dialogue.conditionStyle == Parens);
        }
    }

    /**
     * Prints a choice statement node.
     * @param choice Choice statement to print
     */
    function printChoiceStatement(choice:NChoiceStatement) {
        writeln();
        writeln();
        printLeadingComments(choice);
        write('choice');
        space();
        printTrailingComments(choice);
        if (choice.style == Braces) writeln('{');
        else writeln();
        indent();
        if (choice.options.length > 0) {
            _noLn++;
            for (option in choice.options) {
                printNode(option);
                writeln();
            }
        }
        unindent();
        if (choice.style == Braces) writeln('}');
    }

    /**
     * Prints a when block and its rules.
     * @param when When statement to print
     */
    function printWhenStatement(when:NWhenStatement) {
        writeln();
        writeln();
        printLeadingComments(when);
        write('when');
        if (when.strategy != null) {
            write(' ' + when.strategy);
        }
        printTrailingComments(when);
        if (when.style == Braces) writeln(' {');
        else if (_beginLine == 0) writeln();
        indent();
        if (when.rules.length > 0) {
            _noLn++;
            for (rule in when.rules) {
                printNode(rule);
                writeln();
            }
        }
        unindent();
        if (when.style == Braces) writeln('}');
    }

    /**
     * Prints a rule of a when block: its header (condition, `always` or insertion) and body.
     * @param rule When rule to print
     */
    function printWhenRule(rule:NWhenRule) {
        writeln();
        writeln();
        _noLn = 0;
        printLeadingComments(rule);
        if (rule.insertion != null) {
            printNode(rule.insertion);
            if (rule.insertionCondition != null) {
                write(' if ');
                printInLineExpression(rule.insertionCondition, rule.insertionConditionStyle == Parens);
            }
            printTrailingComments(rule);
            writeln();
            return;
        }
        if (rule.once) {
            write('- ');
        }
        if (rule.condition == null) {
            // Only in a tree built by hand: a rule without condition is always eligible
            write('true');
        }
        else {
            printInLineExpression(rule.condition, false);
        }
        printTrailingComments(rule);
        if (rule.style == Braces)
            writeln(' {');
        else if (_beginLine == 0)
            writeln();
        _prevLevel = _level;
        indent();
        for (node in rule.body) {
            printNode(node);
            if (_beginLine == 0 && node != rule.body[rule.body.length - 1]) {
                writeln();
            }
            _prevLevel = _level;
        }
        unindent();
        writeln();
        if (rule.style == Braces)
            writeln('}');
    }

    /**
     * Prints an import statement node.
     * @param imp Import statement to print
     */
    function printImportStatement(imp:NImportStatement) {
        writeln();
        writeln();
        printLeadingComments(imp);
        write('import ');
        printStringLiteral(imp.path);
        printTrailingComments(imp);
    }

    /**
     * Prints a choice option node.
     * @param option Choice option to print
     */
    function printChoiceOption(option:NChoiceOption) {
        writeln();
        writeln();
        _noLn = 0;
        printLeadingComments(option);
        if (option.once) {
            write('- ');
        }
        if (option.insertion != null) {
            printNode(option.insertion);
        } else {
            printNode(option.text);
        }
        printTrailingComments(option);
        if (option.condition != null) {
            write(' if ');
            printInLineExpression(option.condition, option.conditionStyle == Parens);
        }
        if (option.body.length > 0) {
            if (option.condition == null && option.body.length == 1 && (Std.isOfType(option.body[0], NTransition))) {
                _prevLevel = _level;
                write(' ');
                printNode(option.body[0], true);
                if (_beginLine == 0) writeln();
            }
            else {
                if (option.style == Braces)
                    writeln(' {');
                else
                    writeln();
                _prevLevel = _level;
                indent();
                for (node in option.body) {
                    printNode(node);
                    if (_beginLine == 0 && node != option.body[option.body.length - 1]) {
                        writeln();
                    }
                    _prevLevel = _level;
                }
                unindent();
                writeln();
                if (option.style == Braces)
                    writeln('}');
            }
        }
        else {
            writeln();
        }
    }

    /**
     * Prints an if statement node, handling both simple if and if-else structures.
     * @param ifStmt If statement to print
     * @param isElseIf Whether this is part of an else-if chain
     */
    function printIfStatement(ifStmt:NIfStatement, isElseIf:Bool = false) {
        if (_level == _prevLevel) {
            writeln();
        }
        printLeadingComments(ifStmt);
        write('if ');
        printInLineExpression(ifStmt.condition, ifStmt.conditionStyle == Parens);
        printTrailingComments(ifStmt);
        if (ifStmt.thenBranch.style == Braces) write(' {');
        writeln();
        _prevLevel = _level;
        indent();
        var emptyLinesBeforeIf = _numEmptyLines;
        for (node in ifStmt.thenBranch.body) {
            printNode(node);
            writeln();
            _prevLevel = _level;
        }
        unindent();
        if (ifStmt.thenBranch.style == Braces) write('}');
        if (ifStmt.elseBranch != null) {
            if (ifStmt.elseBranch.body.length == 1 && ifStmt.elseBranch.body[0] is NIfStatement) {
                final subIf:NIfStatement = cast ifStmt.elseBranch.body[0];
                if (_numEmptyLines - emptyLinesBeforeIf > 0 || needsEmptyLines(subIf))
                    writeln();
                write('else ');
                printIfStatement(cast ifStmt.elseBranch.body[0], true);
            }
            else {
                if (_numEmptyLines - emptyLinesBeforeIf > 0)
                    writeln();
                if (ifStmt.elseBranch.style == Braces) writeln('else {');
                else writeln('else');
                _prevLevel = _level;
                indent();
                for (node in ifStmt.elseBranch.body) {
                    printNode(node);
                    writeln();
                    _prevLevel = _level;
                }
                unindent();
                if (ifStmt.elseBranch.style == Braces) writeln('}');
            }
        }
    }

    function printAlternative(alt:NAlternative) {
        if (_level == _prevLevel) {
            writeln();
        }
        printLeadingComments(alt);
        final keyword = switch (alt.mode) {
            case Sequence: 'sequence';
            case Cycle: 'cycle';
            case Once: 'once';
            case Pick: 'pick';
            case Shuffle: 'shuffle';
        };
        write(keyword);
        printTrailingComments(alt);
        if (alt.style == Braces) write(' {');
        writeln();
        _prevLevel = _level;

        for (i in 0...alt.items.length) {
            final item = alt.items[i];
            indent();
            for (node in item.body) {
                printNode(node);
                writeln();
                _prevLevel = _level;
            }
            unindent();
            if (alt.style == Braces) write('}');
            if (i < alt.items.length - 1) {
                writeln('--');
                if (alt.style == Braces) write(' {');
                writeln();
                _prevLevel = _level;
            }
        }
    }

    function needsEmptyLines(node:AstNode) {

        // Not optimal, but accurate
        final printer = new Printer(_indent, "\n");
        return printer.print(node).indexOf("\n\n") != -1;

    }

    /**
     * Prints a transition node.
     * @param trans Transition to print
     */
    function printTransition(trans:NTransition, sameLine:Bool) {
        if (!sameLine && _prevLevel == _level) {
            writeln();
        }
        printLeadingComments(trans);
        if (trans.targetExpr != null) {
            write('-> beat(');
            printTargetExprAndArgs(trans.targetExpr, trans.args);
            write(')');
        }
        else {
            write('-> ${trans.target}');
            if (trans.args != null) {
                write('(');
                printTargetExprAndArgs(null, trans.args);
                write(')');
            }
        }
        printTrailingComments(trans);
    }

    /**
     * Prints an insertion node.
     * @param insert Insertion to print
     */
    function printInsertion(insert:NInsertion) {
        if (_prevLevel == _level) {
            writeln();
        }
        printLeadingComments(insert);
        if (insert.targetExpr != null) {
            write('+ beat(');
            printTargetExprAndArgs(insert.targetExpr, insert.args);
            write(')');
        }
        else {
            write('+ ${insert.target}');
            if (insert.args != null) {
                write('(');
                printTargetExprAndArgs(null, insert.args);
                write(')');
            }
        }
        printTrailingComments(insert);
    }

    /**
     * Prints a dynamic beat call statement node.
     * @param call Beat call to print
     */
    function printBeatCall(call:NBeatCall) {
        if (_prevLevel == _level) {
            writeln();
        }
        printLeadingComments(call);
        write('beat(');
        printTargetExprAndArgs(call.targetExpr, call.args);
        write(')');
        printTrailingComments(call);
    }

    /**
     * Prints the dynamic target expression and/or argument list of a
     * transition or insertion, comma separated, with comments suppressed
     * (they should be attached to the parent node).
     */
    function printTargetExprAndArgs(targetExpr:Null<NExpr>, args:Null<Array<NExpr>>) {
        final savedComments = enableComments;
        enableComments = false;
        var first = true;
        if (targetExpr != null) {
            printNode(targetExpr);
            first = false;
        }
        if (args != null) {
            for (arg in args) {
                if (!first) write(', ');
                first = false;
                printNode(arg);
            }
        }
        enableComments = savedComments;
    }

    /**
     * Prints a string literal node, handling both plain strings and strings with quotes.
     * @param str String literal to print
     * @param surroundWithQuotes Whether to add quotation marks
     */
    function printStringLiteral(str:NStringLiteral) {
        final surroundWithQuotes = (str.quotes != Unquoted);
        final quote = (str.quotes == Backticks ? '`' : '"');
        if (surroundWithQuotes) {
            printLeadingComments(str);
            write(quote);
        }
        for (i in 0...str.parts.length) {
            final part = str.parts[i];
            switch (part.partType) {
                case Raw(text):
                    if (surroundWithQuotes)
                        writeQuotedRaw(text);
                    else
                        writeUnquotedRaw(text);
                case Expr(expr):
                    // Use simple interpolation ($var, $var.prop, $var[idx], $var.call())
                    // when the expression is a pure access chain, and the text that
                    // follows wouldn't be read as part of it.
                    final canBeSimple = isSimpleInterpolationExpr(expr) && !continuesInterpolation(i + 1 < str.parts.length ? str.parts[i + 1] : null);
                    write('$');
                    if (!canBeSimple) write('{');
                    _interpolationDepth++;
                    printNode(expr);
                    _interpolationDepth--;
                    if (!canBeSimple) write('}');
                case Tag(closing, content):
                    write(closing ? '</' : '<');
                    printStringLiteral(content);
                    write('>');
            }
        }
        if (surroundWithQuotes) {
            write(quote);
            printTrailingComments(str);
        } else {
            printHashTrailingComments(str);
        }
    }

    /**
     * Writes a Raw text part for an unquoted string literal.
     * Escape sequences are preserved as-is from the AST (already in correct form for unquoted context).
     * Handles multiline continuation by stripping source indentation and re-indenting at current level.
     */
    function writeUnquotedRaw(text:String) {
        writeRawWithContinuation(text, true);
    }

    /**
     * Writes a Raw text part for a double-quoted string literal.
     * Escape sequences are preserved as-is from the AST (already in correct form for quoted context).
     * Content inside quotes is written verbatim, no indentation is added for continuation lines.
     */
    function writeQuotedRaw(text:String) {
        if (text.indexOf("\n") == -1) {
            write(text);
            return;
        }
        // For quoted strings, write content verbatim without triggering indentation.
        // Newlines inside quotes are part of the content, not structural.
        final lines = text.split("\n");
        for (i in 0...lines.length) {
            if (i > 0) {
                _buf.add(_newline);
            }
            var line = lines[i];
            // Strip trailing \r from CRLF sources
            if (line.uLength() > 0 && line.uCharCodeAt(line.uLength() - 1) == '\r'.code) {
                line = line.uSubstring(0, line.uLength() - 1);
            }
            if (line.uLength() > 0) {
                _buf.add(line);
                _lastChar = line.uCharCodeAt(line.uLength() - 1);
            }
        }
    }

    /**
     * Writes raw text, handling embedded real newlines.
     * @param stripIndent If true, strips leading whitespace from continuation lines
     *        (for unquoted strings where source indentation is in the raw text).
     */
    function writeRawWithContinuation(text:String, stripIndent:Bool) {
        if (text.indexOf("\n") == -1) {
            write(text);
            return;
        }
        final lines = text.split("\n");
        for (i in 0...lines.length) {
            if (i > 0) {
                _buf.add(_newline);
                _beginLine = 1;
            }
            var line = lines[i];
            // Strip trailing \r that may remain from CRLF sources
            if (line.uLength() > 0 && line.uCharCodeAt(line.uLength() - 1) == '\r'.code) {
                line = line.uSubstring(0, line.uLength() - 1);
            }
            if (stripIndent && i > 0) {
                // Strip source-level indentation from continuation lines;
                // the Printer's tab() will add the correct indentation for the current level.
                var j = 0;
                while (j < line.uLength() && (line.uCharCodeAt(j) == ' '.code || line.uCharCodeAt(j) == '\t'.code)) {
                    j++;
                }
                if (j > 0) line = line.uSubstring(j);
            }
            if (line.uLength() > 0) {
                write(line);
            }
        }
    }

    /**
     * Prints a literal value node (numbers, booleans, arrays, objects).
     * @param lit Literal node to print
     */
    function printLiteral(lit:NLiteral) {
        printLeadingComments(lit);
        switch (lit.literalType) {
            case Number:
                // Plain decimal notation, the same on every target
                write(Values.numberLiteral(Values.numberArg(lit.value, 'print')));
            case Boolean:
                write(lit.value ? 'true' : 'false');
            case Null:
                write('null');
            case Array:
                // Check if any element is a multiline unquoted string.
                // If so, use expanded format so both lines of the element share the same
                // column (required for the re-lexer's combining logic to work on roundtrip).
                var hasMultilineUnquoted = false;
                for (elem in (lit.value:Array<Dynamic>)) {
                    if (hasRealNewlines(elem)) {
                        hasMultilineUnquoted = true;
                        break;
                    }
                }
                if (hasMultilineUnquoted) {
                    write('[');
                    writeln();
                    indent();
                    var first = true;
                    for (elem in (lit.value:Array<Dynamic>)) {
                        if (!first) {
                            write(',');
                            writeln();
                        }
                        first = false;
                        printNode(elem);
                    }
                    writeln();
                    unindent();
                    write(']');
                } else {
                    var first = true;
                    write('[');
                    for (elem in (lit.value:Array<Dynamic>)) {
                        if (!first) write(', ');
                        first = false;
                        printNode(elem);
                    }
                    write(']');
                }
            case Object(_) if (_interpolationDepth > 0):
                // On one line: a line break would end the interpolation
                write('{');
                var first = true;
                for (field in (lit.value:Array<NObjectField>)) {
                    if (!first) write(', ');
                    first = false;
                    write('${field.name}: ');
                    printNode(field.value);
                }
                write('}');
            case Object(style):
                if (style == Braces) writeln('{');
                else writeln();
                indent();
                var first = true;
                for (field in (lit.value:Array<NObjectField>)) {
                    if (!first) {
                        if (_beginLine == 0) {
                            writeln();
                        }
                    }
                    first = false;
                    printLeadingComments(field);
                    write('${field.name}:');
                    space();
                    printTrailingComments(field);
                    printNode(field.value);
                }
                writeln();
                unindent();
                if (style == Braces) write('}');
        }
        printTrailingComments(lit);
    }

    /**
     * Prints a field access expression (object.field).
     * @param access Field access node to print
     */
    function printAccess(access:NAccess) {
        printLeadingComments(access);
        if (access.target != null) {
            printOperand(access.target, 10);
            write('.');
        }
        write(access.name);
        printTrailingComments(access);
    }

    /**
     * Prints an array access expression (array[index]).
     * @param access Array access node to print
     */
    function printArrayAccess(access:NArrayAccess) {
        printLeadingComments(access);
        printOperand(access.target, 10);
        write('[');
        printNode(access.index);
        write(']');
        printTrailingComments(access);
    }

    /**
     * Prints a function call expression.
     * @param call Function call node to print
     */
    function printCall(call:NCall) {
        printLeadingComments(call);
        printOperand(call.target, 10);
        write('(');
        var first = true;
        for (arg in call.args) {
            if (!first) write(', ');
            first = false;
            printNode(arg);
        }
        write(')');
        printTrailingComments(call);
    }

    /**
     * Prints a binary operation expression (a + b, a && b, etc).
     * Operators are left associative, so a right operand of the same level
     * needs parentheses too: `a - (b - c)`.
     * @param binary Binary operation node to print
     */
    function printBinary(binary:NBinary) {
        printLeadingComments(binary);
        final level = precedence(binary);
        printOperand(binary.left, level);
        write(' ${getOperator(binary.op)} ');
        if (isWordNotAfterIs(binary)) {
            // `is` then `not` reads back as the single operator `is not` (!=)
            write('(');
            printNode(binary.right);
            write(')');
        }
        else {
            printOperand(binary.right, level + 1);
        }
        printTrailingComments(binary);
    }

    /**
     * Whether a binary `is` is directly followed by a word `not`, without
     * parentheses in between: `a is (not b)` would print as `a is not b`.
     */
    static function isWordNotAfterIs(binary:NBinary):Bool {
        switch binary.op {
            case OpEquals(true):
            case _: return false;
        }
        final right = binary.right;
        if (right == null || right.parens > 0 || !(right is NUnary)) return false;
        return switch (cast right:NUnary).op {
            case OpNot(true): true;
            case _: false;
        }
    }

    /**
     * Prints a unary operation expression (!x, -x).
     * @param unary Unary operation node to print
     */
    function printUnary(unary:NUnary) {
        printLeadingComments(unary);
        write(getOperator(unary.op));
        // `not` is a word: it needs a space before its operand
        switch unary.op {
            case OpNot(true): write(' ');
            case _:
        }
        printTrailingComments(unary);
        printOperand(unary.operand, 9);
    }

    /**
     * Prints a ternary expression (condition ? trueExpr : falseExpr).
     * @param ternary Ternary node to print
     */
    function printTernary(ternary:NTernary) {
        printLeadingComments(ternary);
        printOperand(ternary.condition, 3);
        write(' ? ');
        printOperand(ternary.trueExpr, 2);
        write(' : ');
        printOperand(ternary.falseExpr, 2);
        printTrailingComments(ternary);
    }

    /**
     * Prints an assignment expression (a = b, a += b).
     * @param assign Assignment node to print
     */
    function printAssignment(assign:NAssign) {
        printLeadingComments(assign);
        printNode(assign.target);
        printTrailingComments(assign);
        write(' ${getOperator(assign.op)} ');
        printNode(assign.value);
    }

    /**
     * Prints an in-line expression optionally wrapped in parentheses.
     * Comments on the expression are suppressed (they should be attached to the parent node).
     * @param expr Expression to wrap in parentheses
     */
    function printInLineExpression(expr:NExpr, parens:Bool) {
        final savedComments = enableComments;
        enableComments = false;
        if (parens) write('(');
        printNode(expr);
        if (parens) write(')');
        enableComments = savedComments;
    }

    /**
     * Checks if an expression can be printed as simple interpolation ($var, $var.field, $var[idx], $var.call()).
     * Simple interpolation is a chain of NAccess, NArrayAccess, and NCall rooted at a plain NAccess (no target).
     */
    /**
     * Whether the text right after a `$name` interpolation would be read as part of
     * it: a name character (`${name}s`, `${国王}说`, `${hp}💖`), a `.` followed by
     * one, `(` or `[`. The braces must then stay.
     */
    function continuesInterpolation(next:Null<NStringPart>):Bool {
        if (next == null) return false;
        return switch next.partType {
            case Raw(text):
                final c = Chars.codeAt(text, 0);
                Identifiers.isPart(c) || c == "(".code || c == "[".code
                    || (c == ".".code && Identifiers.isStart(Chars.codeAt(text, 1)));
            case _:
                false;
        }
    }

    function isSimpleInterpolationExpr(expr:NExpr):Bool {
        if (Std.isOfType(expr, NAccess)) {
            final access:NAccess = cast expr;
            if (access.target == null) return true;
            return isSimpleInterpolationExpr(access.target);
        }
        if (Std.isOfType(expr, NArrayAccess)) {
            return isSimpleInterpolationExpr((cast(expr, NArrayAccess)).target);
        }
        if (Std.isOfType(expr, NCall)) {
            return isSimpleInterpolationExpr((cast(expr, NCall)).target);
        }
        return false;
    }

    /**
     * Checks if a string literal contains real newlines in its raw parts.
     * Real newlines indicate multiline text from the source (as opposed to escape sequences).
     */
    function hasRealNewlines(node:Node):Bool {
        if (Std.isOfType(node, NStringLiteral)) {
            final str:NStringLiteral = cast node;
            // Only unquoted strings have structural newlines (multiline continuation).
            // Quoted strings have embedded newlines that are part of the content.
            if (str.quotes != Unquoted) return false;
            for (part in str.parts) {
                switch (part.partType) {
                    case Raw(text):
                        if (text.indexOf("\n") != -1) return true;
                    case _:
                }
            }
        }
        return false;
    }

    /**
     * Converts a token type to its corresponding operator string representation.
     * @param op Token type to convert
     * @return String representation of the operator
     * @throws String if the operator is not supported
     */
    function getOperator(op:TokenType):String {
        return switch (op) {
            case OpAssign: "=";
            case OpUnquotedAssign: ":=";
            case OpPlusAssign: "+=";
            case OpMinusAssign: "-=";
            case OpMultiplyAssign: "*=";
            case OpDivideAssign: "/=";
            case OpPlus: "+";
            case OpMinus: "-";
            case OpMultiply: "*";
            case OpDivide: "/";
            case OpModulo: "%";
            case OpEquals(word): word ? "is" : "==";
            case OpNotEquals(word): word ? "is not" : "!=";
            case OpGreater: ">";
            case OpLess: "<";
            case OpGreaterEq: ">=";
            case OpLessEq: "<=";
            case OpAnd(false): "&&";
            case OpOr(false): "||";
            case OpAnd(true): "and";
            case OpOr(true): "or";
            case OpNot(word): word ? "not" : "!";
            case _: throw 'Unsupported operator: $op';
        }
    }
}