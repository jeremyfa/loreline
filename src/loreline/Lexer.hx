package loreline;

import loreline.i18n.I18n;

using StringTools;
using loreline.TextUnits;
using loreline.TextUnitsVector;

/**
 * Represents an error that occurred during lexical analysis.
 */
class LexerError extends Error {

    /** A lexer error from a text the tools can show in another language, see `Error.of` */
    public static function of(text:loreline.i18n.I18nText, ?pos:Position):LexerError {
        final error = new LexerError(text.toString(), pos);
        @:privateAccess error.keep(text);
        return error;
    }

}

/**
 * Represents additional information attached to a string token, such as interpolations or tags.
 */
enum LStringAttachment {

    /**
     * String interpolation expression.
     * @param braces Whether the interpolation uses braces
     * @param inTag Whether the interpolation is inside a tag
     * @param expr The tokens making up the interpolation expression
     * @param start Starting position in the string
     * @param length Length of the interpolation
     */
    Interpolation(braces:Bool, inTag:Bool, expr:Tokens, start:Int, length:Int);

    /**
     * String formatting tag.
     * @param closing Whether this is a closing tag
     * @param start Starting position in the string
     * @param length Length of the tag
     */
    Tag(closing:Bool, start:Int, length:Int);

}

enum abstract StrictExprType(Int) {

    var Loose = 0;

    var Strict = 1;

    var Inherit = 2;

}

enum abstract TokenStackType(Int) {

    var ChoiceBrace;

    var ChoiceIndent;

    var WhenBrace;

    var WhenIndent;

    var StateBrace;

    var StateIndent;

    var CharacterBrace;

    var CharacterIndent;

    var BeatBrace;

    var BeatIndent;

    var AlternativeBrace;

    var AlternativeIndent;

    var Brace;

    var Indent;

    var Bracket;

    public function toString() {

        return switch abstract {
            case ChoiceBrace: 'ChoiceBrace';
            case ChoiceIndent: 'ChoiceIndent';
            case WhenBrace: 'WhenBrace';
            case WhenIndent: 'WhenIndent';
            case StateBrace: 'StateBrace';
            case StateIndent: 'StateIndent';
            case CharacterBrace: 'CharacterBrace';
            case CharacterIndent: 'CharacterIndent';
            case BeatBrace: 'BeatBrace';
            case BeatIndent: 'BeatIndent';
            case AlternativeBrace: 'AlternativeBrace';
            case AlternativeIndent: 'AlternativeIndent';
            case Brace: 'Brace';
            case Indent: 'Indent';
            case Bracket: 'Bracket';
        }

    }

}

/**
 * Represents the different types of tokens that can be produced by the lexer.
 */
@:using(loreline.Lexer.TokenTypeHelpers)
enum TokenType {

    /** Import statement keyword */
    KwImport;
    /** State declaration keyword */
    KwState;
    /** Metadata block of a story, only where it opens a top-level block (see Lexer.isMetadataStart) */
    KwMetadata;
    /** Beat declaration keyword */
    KwBeat;
    /** Character declaration keyword */
    KwCharacter;
    /** Choice block keyword */
    KwChoice;
    /** Saliency block keyword, only at the start of a statement that opens a block (see Lexer.isWhenStart) */
    KwWhen;
    /** Mark of a beat the game starts or calls by name, only right before `beat` (see Lexer.isPublicBeatStart) */
    KwPublic;
    /** If statement keyword */
    KwIf;
    /** Else statement keyword */
    KwElse;
    /** New state keyword */
    KwNew;
    /** Sequence alternative keyword */
    KwSequence;
    /** Cycle alternative keyword */
    KwCycle;
    /** Once alternative keyword */
    KwOnce;
    /** Pick alternative keyword */
    KwPick;
    /** Shuffle alternative keyword */
    KwShuffle;
    /** Item separator (--) */
    Separator;

    /** Function code */
    Function(name:Null<String>, args:Array<String>, code:String, external:Bool);

    /** String literal with optional attachments */
    LString(quotes:Quotes, s:String, ?attachments:Array<LStringAttachment>);
    /** Numeric literal */
    LNumber(n:Float);
    /** Boolean literal */
    LBoolean(b:Bool);
    /** Null literal */
    LNull;

    /** Identifier token */
    Identifier(name:String);

    /** Assignment operator (=) */
    OpAssign;
    /** Plus-assignment operator (+=) */
    OpPlusAssign;
    /** Minus-assignment operator (-=) */
    OpMinusAssign;
    /** Multiply-assignment operator (*=) */
    OpMultiplyAssign;
    /** Divide-assignment operator (/=) */
    OpDivideAssign;
    /** Unquoted-assign operator (:=) */
    OpUnquotedAssign;
    /** Addition operator (+) */
    OpPlus;
    /** Subtraction operator (-) */
    OpMinus;
    /** Multiplication operator (*) */
    OpMultiply;
    /** Division operator (/) */
    OpDivide;
    /** Modulo operator (%) */
    OpModulo;
    /** Equality operator (== / is) */
    OpEquals(word:Bool);
    /** Inequality operator (!= / is not) */
    OpNotEquals(word:Bool);
    /** Greater than operator (>) */
    OpGreater;
    /** Less than operator (<) */
    OpLess;
    /** Greater than or equal operator (>=) */
    OpGreaterEq;
    /** Less than or equal operator (<=) */
    OpLessEq;
    /** Logical AND operator (&& / and) */
    OpAnd(word:Bool);
    /** Logical OR operator (|| / or) */
    OpOr(word:Bool);
    /** Logical NOT operator (! / not) */
    OpNot(word:Bool);

    /** Transition arrow (->) */
    Arrow;
    /** Colon (:) */
    Colon;
    /** Question mark (?) */
    Question;
    /** Comma (,) */
    Comma;
    /** Dot (.) */
    Dot;
    /** Left brace ({) */
    LBrace;
    /** Right brace (}) */
    RBrace;
    /** Left parenthesis (() */
    LParen;
    /** Right parenthesis ()) */
    RParen;
    /** Left bracket ([) */
    LBracket;
    /** Right bracket (]) */
    RBracket;

    /** Single-line comment */
    CommentLine(content:String);
    /** Multi-line comment */
    CommentMultiLine(content:String);
    /** Hash comment (#identifier) */
    CommentHash(content:String);

    /** Increase indentation level */
    Indent;
    /** Decrease indentation level */
    Unindent;

    /** Line break token */
    LineBreak;

    /** End of file token */
    Eof;

}

/**
 * Helper functions for TokenType enum.
 */
class TokenTypeHelpers {

    /**
     * Compares two token types for equality.
     * @param a First token type
     * @param b Second token type
     * @return Whether the token types are equal
     */
    @:noDebug
    public static function equals(a:TokenType, b:TokenType):Bool {
        return switch [a, b] {
            case [Arrow, Arrow]: true;
            case [Colon, Colon]: true;
            case [Question, Question]: true;
            case [Dot, Dot]: true;
            case [LBrace, LBrace]: true;
            case [RBrace, RBrace]: true;
            case [LParen, LParen]: true;
            case [RParen, RParen]: true;
            case [LBracket, LBracket]: true;
            case [RBracket, RBracket]: true;
            case [Indent, Indent]: true;
            case [Unindent, Unindent]: true;
            case [LineBreak, LineBreak]: true;
            case [KwState, KwState]: true;
            case [KwMetadata, KwMetadata]: true;
            case [KwBeat, KwBeat]: true;
            case [KwCharacter, KwCharacter]: true;
            case [KwChoice, KwChoice]: true;
            case [KwWhen, KwWhen]: true;
            case [KwPublic, KwPublic]: true;
            case [KwIf, KwIf]: true;
            case [KwElse, KwElse]: true;
            case [KwNew, KwNew]: true;
            case [KwSequence, KwSequence]: true;
            case [KwCycle, KwCycle]: true;
            case [KwOnce, KwOnce]: true;
            case [KwPick, KwPick]: true;
            case [KwShuffle, KwShuffle]: true;
            case [Separator, Separator]: true;
            case [OpAssign, OpAssign]: true;
            case [OpPlusAssign, OpPlusAssign]: true;
            case [OpMinusAssign, OpMinusAssign]: true;
            case [OpMultiplyAssign, OpMultiplyAssign]: true;
            case [OpDivideAssign, OpDivideAssign]: true;
            case [OpUnquotedAssign, OpUnquotedAssign]: true;
            case [OpPlus, OpPlus]: true;
            case [OpMinus, OpMinus]: true;
            case [OpMultiply, OpMultiply]: true;
            case [OpDivide, OpDivide]: true;
            case [OpModulo, OpModulo]: true;
            case [OpEquals(_), OpEquals(_)]: true;
            case [OpNotEquals(_), OpNotEquals(_)]: true;
            case [OpGreater, OpGreater]: true;
            case [OpLess, OpLess]: true;
            case [OpGreaterEq, OpGreaterEq]: true;
            case [OpLessEq, OpLessEq]: true;
            case [OpAnd(_), OpAnd(_)]: true;
            case [OpOr(_), OpOr(_)]: true;
            case [OpNot(_), OpNot(_)]: true;
            case [LNull, LNull]: true;
            case [Identifier(n1), Identifier(n2)]: n1 == n2;
            case [LString(s1, _), LString(s2, _)]: s1 == s2;
            case [LNumber(n1), LNumber(n2)]: n1 == n2;
            case [LBoolean(b1), LBoolean(b2)]: b1 == b2;
            case [CommentLine(c1), CommentLine(c2)]: c1 == c2;
            case [CommentMultiLine(c1), CommentMultiLine(c2)]: c1 == c2;
            case [CommentHash(c1), CommentHash(c2)]: c1 == c2;
            case [Eof, Eof]: true;
            case _: Type.enumEq(a, b);
        }
    }

    /**
     * Checks if a token type is a comment.
     * @param a Token type to check
     * @return Whether the token type is a comment
     */
    @:noDebug
    public static function isComment(a:TokenType):Bool {
        return switch a {
            case CommentLine(_) | CommentMultiLine(_) | CommentHash(_): true;
            case _: false;
        }
    }

    public static function isAssignOp(a:TokenType):Bool {
        return switch a {
            case OpAssign | OpPlusAssign | OpMinusAssign | OpMultiplyAssign | OpDivideAssign | OpUnquotedAssign: true;
            case _: false;
        }
    }

    /**
     * Checks if a token type is an identifier.
     * @param a Token type to check
     * @return Whether the token type is an identifier
     */
    public static function isIdentifier(a:TokenType):Bool {
        return switch a {
            case Identifier(_): true;
            case _: false;
        }
    }

    /**
     * Checks if a token is a block start
     * @param a Token type to check
     * @return Whether the token type is a block start
     */
    public static function isBlockStart(a:TokenType):Bool {
        return switch a {
            case KwState | KwMetadata | KwBeat | KwCharacter | KwChoice | KwWhen | KwIf: true;
            case KwSequence | KwCycle | KwOnce | KwPick | KwShuffle | Separator: true;
            case _: false;
        }
    }

    public static function toCodeString(a:TokenType):String {
        return switch a {
            case KwImport: 'import';
            case KwState: 'state';
            case KwMetadata: 'metadata';
            case KwBeat: 'beat';
            case KwCharacter: 'character';
            case KwChoice: 'choice';
            case KwWhen: 'when';
            case KwPublic: 'public';
            case KwIf: 'if';
            case KwElse: 'else';
            case KwNew: 'new';
            case KwSequence: 'sequence';
            case KwCycle: 'cycle';
            case KwOnce: 'once';
            case KwPick: 'pick';
            case KwShuffle: 'shuffle';
            case Separator: '--';
            case Function(_, _, _): 'function';
            case LString(_, _, _): 'string';
            case LNumber(_): 'number';
            case LBoolean(_): 'boolean';
            case LNull: 'null';
            case Identifier(name): 'identifier';
            case OpAssign: '=';
            case OpPlusAssign: '+=';
            case OpMinusAssign: '-=';
            case OpMultiplyAssign: '*=';
            case OpDivideAssign: '/=';
            case OpUnquotedAssign: ':=';
            case OpPlus: '+';
            case OpMinus: '-';
            case OpMultiply: '*';
            case OpDivide: '/';
            case OpModulo: '%';
            case OpEquals(word): word ? 'is' : '==';
            case OpNotEquals(word): word ? 'is not' : '!=';
            case OpGreater: '>';
            case OpLess: '<';
            case OpGreaterEq: '>=';
            case OpLessEq: '<=';
            case OpAnd(word): word ? 'and' : '&&';
            case OpOr(word): word ? 'or' : '||';
            case OpNot(word): word ? 'not' : '!';
            case Arrow: '->';
            case Colon: ':';
            case Question: '?';
            case Comma: ',';
            case Dot: '.';
            case LBrace: '{';
            case RBrace: '}';
            case LParen: '(';
            case RParen: ')';
            case LBracket: '[';
            case RBracket: ']';
            case CommentLine(content): 'comment';
            case CommentMultiLine(content): 'multiline comment';
            case CommentHash(content): 'hash comment';
            case Indent: 'indent';
            case Unindent: 'unindent';
            case LineBreak: 'line break';
            case Eof: 'end of file';
        }
    }

}

/**
 * Represents an array of tokens (a tokenized source code).
 */
typedef Tokens = Array<Token>;

/**
 * Represents a token in the source code.
 */
class Token {
    /**
     * The type of this token.
     */
    public final type:TokenType;

    /**
     * The position of this token in the source code.
     */
    public var pos:Position;

    /**
     * Creates a new token.
     * @param type The token type
     * @param pos The token's position
     */
    public function new(type:TokenType, pos:Position) {
        this.type = type;
        this.pos = pos;
    }

    /**
     * Converts the token to a human-readable string.
     * @return Formatted token information with position
     */
    public function toString():String {
        return '$type at ${pos.toString()}';
    }

}

/**
 * The lexical analyzer for the Loreline language.
 * Converts source code text into a sequence of tokens.
 */
@:keep class Lexer {

    /**
     * Mapping of keywords to their corresponding token types.
     */
    static final KEYWORDS = [
        "import" => TokenType.KwImport,
        "state" => TokenType.KwState,
        "beat" => TokenType.KwBeat,
        "character" => TokenType.KwCharacter,
        "choice" => TokenType.KwChoice,
        "if" => TokenType.KwIf,
        "else" => TokenType.KwElse,
        "new" => TokenType.KwNew,
        "sequence" => TokenType.KwSequence,
        "cycle" => TokenType.KwCycle,
        "once" => TokenType.KwOnce,
        "pick" => TokenType.KwPick,
        "shuffle" => TokenType.KwShuffle,
        "true" => TokenType.LBoolean(true),
        "false" => TokenType.LBoolean(false),
        "null" => TokenType.LNull,
        "and" => TokenType.OpAnd(true),
        "or" => TokenType.OpOr(true),
        "is" => TokenType.OpEquals(true),
        "not" => TokenType.OpNot(true)
    ];

    /**
     * The input source code being lexed.
     */
    #if (neko || php)
    final input:haxe.ds.Vector<Int>;
    #else
    final input:String;
    #end

    /**
     * Current position in the input.
     */
    var pos:Int;

    /**
     * Length of the input string.
     */
    var length:Int;

    /**
     * Current line number.
     */
    var line:Int;

    /**
     * Current column number.
     */
    var column:Int;

    /**
     * Starting line of the current token.
     */
    var startLine:Int;

    /**
     * Starting column of the current token.
     */
    var startColumn:Int;

    /**
     * Previous token that was read.
     */
    var previous:Token;

    /**
     * Current token lists during tokenization
     */
    var tokenized:Tokens;

    /**
     * A stack to keep track of whether we are inside a `beat` or a `state`/`character` block.
     * Depending on that, the rules for reading unquoted string tokens are different.
     */
    var stack:Array<TokenStackType>;

    /**
     * The token type that will be added to the `stack`
     * next time we find a `LBrace` token
     */
    var nextBlock:TokenStackType;

    /**
     * When last value is true, that means only strictly
     * correct expressions are accepted, thus
     * unquoted strings will be disabled. Mostly
     * used to handle interpolated values in strings
     * or object/array literals in strict expressions that loosen the rules
     */
    var strictExprs:Array<StrictExprType>;

    /** Current indentation level (number of spaces/tabs) */
    var indentLevel:Int = 0;

    /** Stack of indentation levels */
    var indentStack:Array<Int> = [];

    /** Queue of generated indentation tokens */
    var indentTokens:Tokens = [];

    /** The indentation size (e.g., 4 spaces or 1 tab) */
    var indentSize:Int = 4;

    /** The detected indentation size from the source (set on first indent). */
    public var detectedIndentSize(default, null):Int = 2;

    /** Whether tabs are allowed for indentation */
    var allowTabs:Bool = true;

    /** Errors collected during lexing, if any */
    var errors:Array<LexerError> = null;

    /** When true, standalone identifier expressions (without assignment) are parsed as
     *  variable access instead of unquoted text. Used by LSP for code completion. */
    public var keepOrphanExpressions:Bool = false;

    /**
     * Whether keepOrphanExpressions decided how some text was read. When it stays
     * false after `tokenize`, the tokens are those of a lexer without the option.
     */
    public var orphanExpressionsKept(default, null):Bool = false;

    /**
     * Creates a new lexer for the given input.
     * @param input The source code to lex
     */
    public function new(input:String) {
        #if (neko || php)
        this.input = TextUnits.toCodes(input);
        this.length = this.input.length;
        #else
        this.input = input;
        this.length = input.uLength();
        #end
        reset();
    }

    /**
     * Resets the lexer to the beginning of the input.
     */
    public function reset() {
        this.pos = 0;
        this.line = 1;
        this.column = 1;
        this.startLine = 1;
        this.startColumn = 1;
        this.previous = null;
        this.stack = [];
        this.nextBlock = Brace;
        this.tokenized = null;
        this.strictExprs = [];
        this.indentLevel = 0;
        this.indentStack = [0];
        this.indentTokens = [];
        this.orphanExpressionsKept = false;
    }

    /**
     * Converts the entire input into an array of tokens.
     * @return Array of tokens
     */
    public function tokenize():Tokens {
        final tokens = [];
        this.tokenized = tokens;
        while (true) {
            final token = nextToken();

            // Handle EOF
            if (token.type == Eof) {
                // Generate any remaining unindents
                if (indentStack.length > 1) {
                    var count = indentStack.length - 1;
                    for (_ in 0...count) {
                        tokens.push(makeToken(Unindent));
                    }
                }
                break;
            }

            tokens.push(token);

            switch token.type {
                case KwState | KwMetadata:
                    // The fields of a metadata block read like those of a state
                    nextBlock = StateIndent;
                case KwCharacter:
                    nextBlock = CharacterIndent;
                case KwBeat:
                    // A `beat` keyword right after `->` or `+` is a dynamic target
                    // (e.g. `-> beat(expr)`), not a beat declaration. Skipping the
                    // classifier prevents a later Indent block from being
                    // misclassified as a beat body.
                    var prevIndex = tokens.length - 2;
                    while (prevIndex >= 0) {
                        switch tokens[prevIndex].type {
                            case CommentLine(_) | CommentMultiLine(_):
                                prevIndex--;
                            case _:
                                break;
                        }
                    }
                    final isDynamicTargetKeyword = prevIndex >= 0 && switch tokens[prevIndex].type {
                        case Arrow | OpPlus: true;
                        case _: false;
                    };
                    // A `beat` keyword directly followed by `(` is a dynamic beat
                    // call statement (e.g. `beat("Name")`), not a declaration either.
                    var lookahead = pos;
                    while (lookahead < length) {
                        final c = input.uCharCodeAt(lookahead);
                        if (c == " ".code || c == "\t".code) {
                            lookahead++;
                        }
                        else {
                            break;
                        }
                    }
                    final isBeatCallStatement = lookahead < length && input.uCharCodeAt(lookahead) == "(".code;
                    if (!isDynamicTargetKeyword && !isBeatCallStatement) {
                        nextBlock = BeatIndent;
                    }
                case KwChoice:
                    nextBlock = ChoiceIndent;
                case KwWhen:
                    nextBlock = WhenIndent;
                case KwSequence | KwCycle | KwOnce | KwPick | KwShuffle | Separator:
                    nextBlock = AlternativeIndent;
                case LBrace:
                    stack.push(switch nextBlock {
                        case ChoiceBrace | ChoiceIndent: ChoiceBrace;
                        case WhenBrace | WhenIndent: WhenBrace;
                        case StateBrace | StateIndent: StateBrace;
                        case CharacterBrace | CharacterIndent: CharacterBrace;
                        case BeatBrace | BeatIndent: BeatIndent;
                        case AlternativeBrace | AlternativeIndent: AlternativeBrace;
                        case Brace | Indent | Bracket: Brace;
                    });
                    nextBlock = Brace;
                case Indent:
                    stack.push(switch nextBlock {
                        case ChoiceBrace | ChoiceIndent: ChoiceIndent;
                        case WhenBrace | WhenIndent: WhenIndent;
                        case StateBrace | StateIndent: StateIndent;
                        case CharacterBrace | CharacterIndent: CharacterIndent;
                        case BeatBrace | BeatIndent: BeatIndent;
                        case AlternativeBrace | AlternativeIndent: AlternativeIndent;
                        case Brace | Indent | Bracket: Indent;
                    });
                    nextBlock = Brace;
                case LBracket:
                    stack.push(Bracket);
                    nextBlock = Brace;
                case RBrace | Unindent | RBracket:
                    stack.pop();
                    nextBlock = Brace;
                case _:
            }
        }
        return tokens;
    }

    /**
     * Reads and returns the next token from the input.
     * @return The next token
     * @throws LexerError if invalid input is encountered
     */
    public function nextToken():Token {
        // Check for queued indentation tokens first
        if (indentTokens.length > 0) {
            return indentTokens.shift();
        }

        skipWhitespace();

        if (pos >= length) {
            return makeToken(Eof);
        }

        startLine = line;
        startColumn = column;
        final c = input.uCharCodeAt(pos);

        if (c == "\n".code || c == "\r".code) {
            final lineBreakToken = readLineBreak();

            // After a line break, check for indentation changes
            var currentIndent = countIndentation();

            if (currentIndent > indentStack[indentStack.length - 1]) {
                // Indent, just check that it's more than previous level
                if (indentStack.length == 1) {
                    // First indent seen, detect indent size from source
                    detectedIndentSize = currentIndent - indentStack[0];
                }
                indentStack.push(currentIndent);
                indentTokens.push(makeToken(Indent));
            } else if (currentIndent < indentStack[indentStack.length - 1]) {
                // Unindent, pop until we find a matching or lower level
                while (indentStack.length > 0 && currentIndent < indentStack[indentStack.length - 1]) {
                    indentStack.pop();
                    indentTokens.push(makeToken(Unindent));
                }
            }

            return lineBreakToken;
        }

        final startPos = makePosition();

        // If following import keyword, read import value. A comment between
        // `import` and the path is read as a comment first.
        if (followsImportKeyword() && !(c == "/".code && (peek() == "/".code || peek() == "*".code))) {
            return readImportValue(c, startPos);
        }

        return switch (c) {
            case "{".code: advance(); makeToken(LBrace, startPos);
            case "}".code: advance(); makeToken(RBrace, startPos);
            case '"'.code | '`'.code: tryReadUnquotedString() ?? readString(startPos);
            case "[".code: advance(); makeLooseOrStrictAfterBracket(); makeToken(LBracket, startPos);
            case _:
                tryReadUnquotedString() ?? switch (c) {
                    case "]".code: advance(); strictExprs.pop(); makeToken(RBracket, startPos);
                    case "(".code: advance(); makeStrictIfFollowingCallable(); makeToken(LParen, startPos);
                    case ")".code: advance(); strictExprs.pop(); makeToken(RParen, startPos);
                    case ":".code:
                        if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpUnquotedAssign, startPos);
                        } else {
                            advance();
                            makeToken(Colon, startPos);
                        }
                    case ",".code: advance(); makeToken(Comma, startPos);
                    case ".".code: advance(); makeToken(Dot, startPos);
                    case c if (isDigit(c)): readNumber();
                    case _ if (isNameStartAt(pos)): readIdentifier();

                    case "+".code:
                        if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpPlusAssign, startPos);
                        }
                        else {
                            advance();
                            makeToken(OpPlus, startPos);
                        }

                    case "-".code:
                        if (peek() == ">".code) {
                            advance(2);
                            makeToken(Arrow, startPos);
                        }
                        else if (peek() == "-".code && strictExprs.length == 0) {
                            advance(2);
                            makeToken(Separator, startPos);
                        }
                        else if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpMinusAssign, startPos);
                        }
                        else {
                            advance();
                            makeToken(OpMinus, startPos);
                        }

                    case "*".code:
                        if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpMultiplyAssign, startPos);
                        }
                        else {
                            advance();
                            makeToken(OpMultiply, startPos);
                        }

                    case "/".code:
                        if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpDivideAssign, startPos);
                        }
                        else if (peek() == "/".code) {
                            return readLineComment();
                        }
                        else if (peek() == "*".code) {
                            return readMultiLineComment();
                        }
                        else {
                            advance();
                            makeToken(OpDivide, startPos);
                        }

                    case "%".code:
                        advance();
                        makeToken(OpModulo, startPos);

                    case "&".code:
                        if (peek() == "&".code) {
                            advance(2);
                            makeToken(OpAnd(false), startPos);
                        }
                        else {
                            advance();
                            error(I18n.text('Write && (or and), not a single &'), false);
                            makeToken(OpAnd(false), startPos);
                        }

                    case "|".code:
                        if (peek() == "|".code) {
                            advance(2);
                            makeToken(OpOr(false), startPos);
                        }
                        else {
                            advance();
                            error(I18n.text('Write || (or or), not a single |'), false);
                            makeToken(OpOr(false), startPos);
                        }

                    case "!".code:
                        if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpNotEquals(false), startPos);
                        }
                        else {
                            advance();
                            makeToken(OpNot(false), startPos);
                        }

                    case "=".code:
                        if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpEquals(false), startPos);
                        }
                        else {
                            advance();
                            makeToken(OpAssign, startPos);
                        }

                    case ">".code:
                        if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpGreaterEq, startPos);
                        }
                        else {
                            advance();
                            makeToken(OpGreater, startPos);
                        }

                    case "<".code:
                        if (peek() == "=".code) {
                            advance(2);
                            makeToken(OpLessEq, startPos);
                        }
                        else {
                            advance();
                            makeToken(OpLess, startPos);
                        }

                    case "?".code:
                        pos++;
                        makeToken(Question);

                    case "#".code:
                        if (isKeyStartAt(pos + 1)) {
                            return readHashComment();
                        }
                        else {
                            error(I18n.text('Unexpected character: {text}', {text: '#'}), true);
                            null;
                        }

                    case _:
                        error(Identifiers.unexpectedCharacterMessage(codeAt(pos)), true);
                        null;
                }
        }

    }

    /**
     * Whether `beat` follows on the same line, after spaces: the word before it,
     * `public`, then marks a public beat. Anywhere else `public` is a plain word,
     * a name or the start of a line of text.
     * @param pos Position right after the word `public`
     */
    function isPublicBeatStart(pos:Int):Bool {
        var p = pos;
        if (p >= length || !isWhitespace(input.uCharCodeAt(p))) return false;
        while (p < length && isWhitespace(input.uCharCodeAt(p))) p++;
        return wordEnd(p, 'beat') != -1;
    }

    /**
     * Whether the last token read, comments aside, is the `import` keyword.
     */
    function followsImportKeyword():Bool {
        if (tokenized == null) return false;
        var i = tokenized.length - 1;
        while (i >= 0) {
            switch tokenized[i].type {
                case CommentLine(_) | CommentMultiLine(_):
                    i--;
                case KwImport:
                    return true;
                case _:
                    return false;
            }
        }
        return false;
    }

    function countIndentation():Int {
        var pos = this.pos;
        var spaces = 0;

        // Count spaces/tabs
        while (pos < length) {
            final c = input.uCharCodeAt(pos);
            if (c == " ".code) {
                spaces++;
            } else if (c == "\t".code) {
                spaces++;
            } else {
                break;
            }
            pos++;
        }

        // Check if line is empty or only whitespace
        if (pos >= length || input.uCharCodeAt(pos) == "\n".code || input.uCharCodeAt(pos) == "\r".code) {
            // Return previous indentation level for empty lines
            return indentStack[indentStack.length - 1];
        }

        return spaces;
    }

    /**
     * Returns the token type of the parent block.
     * @return The token type of the parent block or KwBeat if at top level
     */
    function parentBlockType():TokenType {

        var i = stack.length - 1;
        while (i >= 0) {
            if (stack[i] != Brace && stack[i] != Indent && stack[i] != Bracket) {
                return switch stack[i] {
                    case ChoiceBrace | ChoiceIndent: KwBeat;
                    case WhenBrace | WhenIndent: KwBeat;
                    case StateBrace | StateIndent: KwState;
                    case CharacterBrace | CharacterIndent: KwCharacter;
                    case BeatBrace | BeatIndent: KwBeat;
                    case AlternativeBrace | AlternativeIndent: KwBeat;
                    case Brace: LBrace;
                    case Indent: Indent;
                    case Bracket: LBracket;
                };
            }
            i--;
        }

        // Assume top level is like being in a beat
        return KwBeat;

    }

    /**
     * Checks if currently in a beat block.
     * @return True if inside a beat block, false otherwise
     */
    function inBeat():Bool {
        return parentBlockType() == KwBeat;
    }

    /**
     * Checks if currently at the root level of a choice block (not inside an option body).
     * @return True if the top of the stack is a choice entry, false otherwise
     */
    function inChoiceRoot():Bool {
        return stack.length > 0
            && (stack[stack.length - 1] == ChoiceIndent || stack[stack.length - 1] == ChoiceBrace);
    }

    /**
     * Checks if currently at the root level of a when block (not inside a rule body),
     * where lines are rule headers: expressions, never text.
     * @return True if the top of the stack is a when entry, false otherwise
     */
    function inWhenRoot():Bool {
        if (stack.length == 0) return false;
        final top = stack[stack.length - 1];
        if (top == WhenIndent || top == WhenBrace) return true;
        // Inside `when {`, the indentation of the rule lines pushes an Indent of its own
        return top == Indent && stack.length > 1 && stack[stack.length - 2] == WhenBrace;
    }

    /**
     * Returns whether a `when` block starts at the given position: `when` first on its
     * line, optionally followed by a single strategy name (`when first`, `when pick`,
     * `when my_strategy`), then the end of the line (or `{`), and a block. Anything
     * else keeps the line as text, such as "when she arrives, it rains."
     * Only in beat content, not directly inside a choice or at the root of a when.
     * @param pos Position of the `when` word
     * @return True if a when block starts there
     */
    function isWhenStart(pos:Int):Bool {
        var end = wordEnd(pos, 'when');
        if (end == -1) return false;
        if (parentBlockType() != KwBeat || inChoiceRoot() || inWhenRoot()) return false;

        // First on its line
        var lineStart = pos;
        while (lineStart > 0 && (input.uCharCodeAt(lineStart - 1) == " ".code || input.uCharCodeAt(lineStart - 1) == "\t".code)) lineStart--;
        if (lineStart > 0 && input.uCharCodeAt(lineStart - 1) != "\n".code && input.uCharCodeAt(lineStart - 1) != "\r".code) return false;
        final indent = pos - lineStart;

        // Optional strategy name
        var p = skipInlineSpacesAndComments(end);
        if (p < this.length && isNameStartAt(p)) {
            p = nameEnd(p);
            p = skipInlineSpacesAndComments(p);
        }

        // Brace block on the same line
        if (p < this.length && input.uCharCodeAt(p) == "{".code) return true;

        // Otherwise the line must end here, and a block must follow
        if (p < this.length && input.uCharCodeAt(p) == "/".code && p + 1 < this.length && input.uCharCodeAt(p + 1) == "/".code) {
            while (p < this.length && input.uCharCodeAt(p) != "\n".code && input.uCharCodeAt(p) != "\r".code) p++;
        }
        if (p < this.length && input.uCharCodeAt(p) != "\n".code && input.uCharCodeAt(p) != "\r".code) return false;
        return nextLineOpensBlock(p, indent);
    }

    /**
     * Whether `metadata` at a position opens the metadata block of a story:
     * at the top level, first on its line and not indented, then a block,
     * indented or in braces. Anywhere else it's a name like any other.
     */
    function isMetadataStart(pos:Int):Bool {
        final end = wordEnd(pos, 'metadata');
        if (end == -1 || stack.length > 0) return false;

        // First on its line, not indented
        if (pos > 0 && input.uCharCodeAt(pos - 1) != "\n".code && input.uCharCodeAt(pos - 1) != "\r".code) return false;

        // Brace block on the same line
        var p = skipInlineSpacesAndComments(end);
        if (p < this.length && input.uCharCodeAt(p) == "{".code) return true;

        // Otherwise the line must end here, and a block must follow
        if (p < this.length && input.uCharCodeAt(p) == "/".code && p + 1 < this.length && input.uCharCodeAt(p + 1) == "/".code) {
            while (p < this.length && input.uCharCodeAt(p) != "\n".code && input.uCharCodeAt(p) != "\r".code) p++;
        }
        if (p < this.length && input.uCharCodeAt(p) != "\n".code && input.uCharCodeAt(p) != "\r".code) return false;
        return nextLineOpensBlock(p, 0);
    }

    /**
     * Whether the first non blank line after the given line end is more indented
     * than `indent`, or starts a brace block at any indentation.
     */
    function nextLineOpensBlock(p:Int, indent:Int):Bool {
        while (p < this.length) {
            // Go to the start of the next line
            while (p < this.length && input.uCharCodeAt(p) != "\n".code && input.uCharCodeAt(p) != "\r".code) p++;
            while (p < this.length && (input.uCharCodeAt(p) == "\n".code || input.uCharCodeAt(p) == "\r".code)) p++;
            final lineStart = p;
            while (p < this.length && (input.uCharCodeAt(p) == " ".code || input.uCharCodeAt(p) == "\t".code)) p++;
            if (p >= this.length) return false;
            final c = input.uCharCodeAt(p);
            if (c == "\n".code || c == "\r".code) continue;
            if (c == "{".code) return true;
            return p - lineStart > indent;
        }
        return false;
    }

    /**
     * Checks if currently in a state or character block.
     * @return True if inside a state or character block, false otherwise
     */
    function inStateOrCharacter():Bool {
        final parent = parentBlockType();
        return parent == KwState || parent == KwCharacter;
    }

    /**
     * Reads a line break token (newline or carriage return + newline).
     * @return Line break token
     */
    function readLineBreak():Token {
        final start = makePosition();
        if (input.uCharCodeAt(pos) == "\r".code) {
            advance();
            if (pos < length && input.uCharCodeAt(pos) == "\n".code) {
                advance();
            }
        }
        else {
            advance();
        }
        return makeToken(LineBreak, start);
    }

    /**
     * Helper function to check if a character is whitespace.
     * @param c The character code to check
     * @return True if the character is whitespace, false otherwise
     */
    /** Whether a character opens a delimited string: double quote or backtick */
    inline function isQuoteChar(c:Int):Bool {
        return c == '"'.code || c == '`'.code;
    }

    inline function isWhitespace(c:Int):Bool {
        return c == " ".code || c == "\t".code;
    }

    /**
     * Helper function to match an identifier at the given position.
     * @param pos The position to start matching from
     * @return The matched identifier, or `null` if not matching
     */
    @:noDebug
    function matchIdentifier(pos:Int):Null<String> {
        if (!isNameStartAt(pos)) {
            return null;
        }
        return input.uSubstr(pos, nameEnd(pos) - pos);
    }

    /**
     * Helper function to skip whitespace and comments
     */
    extern inline overload function skipWhitespaceAndComments(pos:Int, stopNextLine:Bool = false):Int {
        return _skipWhitespaceAndComments(pos, stopNextLine);
    }

    /**
     * Helper function to skip whitespace and comments
     */
    extern inline overload function skipWhitespaceAndComments(stopNextLine:Bool = false):Void {
        final newPos = skipWhitespaceAndComments(pos, stopNextLine);
        while (pos < newPos) {
            advance();
        }
    }

    @:noDebug
    function _skipWhitespaceAndComments(pos:Int, stopNextLine:Bool = false):Int {
        if (stopNextLine) {
            return _skipWhitespaceAndCommentsStopNextLine(pos);
        }
        else {
            final startPos = pos;
            var foundContent = false;
            while (pos < this.length) {
                // Skip whitespace
                while (pos < this.length && (input.uCharCodeAt(pos) == " ".code || input.uCharCodeAt(pos) == "\t".code)) {
                    pos++;
                    foundContent = true;
                }

                // Check for comments
                if (pos < this.length - 1) {
                    if (input.uCharCodeAt(pos) == "/".code) {
                        if (input.uCharCodeAt(pos + 1) == "/".code) {
                            // Single line comment - invalid in single line
                            pos = startPos;
                            return pos;
                        }
                        else if (input.uCharCodeAt(pos + 1) == "*".code) {
                            // Multi-line comment
                            pos += 2;
                            foundContent = true;
                            var commentClosed = false;
                            while (pos < this.length - 1) {
                                if (input.uCharCodeAt(pos) == "*".code && input.uCharCodeAt(pos + 1) == "/".code) {
                                    pos += 2;
                                    commentClosed = true;
                                    break;
                                }
                                pos++;
                            }
                            if (!commentClosed) {
                                pos = startPos;
                                return pos;
                            }
                            continue;
                        }
                    }
                }
                break;
            }
            return foundContent ? pos : startPos;
        }
    }

    @:noDebug
    function _skipWhitespaceAndCommentsStopNextLine(pos:Int):Int {
        final startPos = pos;
        var foundContent = false;
        var isNextLine = false;
        while (pos < this.length) {
            // Skip whitespace including newlines
            while (pos < this.length) {
                final c = input.uCharCodeAt(pos);
                if (c == " ".code || c == "\t".code || c == "\r".code || (!isNextLine && c == "\n".code)) {
                    if (c == "\n".code) {
                        isNextLine = true;
                    }
                    pos++;
                    foundContent = true;
                }
                else {
                    break;
                }
            }

            // Check for comments
            if (pos < this.length - 1 && !isNextLine) {
                if (input.uCharCodeAt(pos) == "/".code) {
                    if (input.uCharCodeAt(pos + 1) == "/".code) {
                        // Single line comment - skip until end of line
                        pos += 2; // Skip //
                        foundContent = true;
                        while (pos < this.length && input.uCharCodeAt(pos) != "\n".code && input.uCharCodeAt(pos) != "\r".code) {
                            pos++;
                        }
                        continue; // Continue to process potential newline after comment
                    }
                    else if (input.uCharCodeAt(pos + 1) == "*".code) {
                        // Multi-line comment
                        pos += 2; // Skip /*
                        foundContent = true;
                        var commentClosed = false;
                        while (pos < this.length - 1) {
                            if (input.uCharCodeAt(pos) == "*".code && input.uCharCodeAt(pos + 1) == "/".code) {
                                pos += 2; // Skip */
                                commentClosed = true;
                                break;
                            }
                            pos++;
                        }
                        if (!commentClosed) {
                            pos = startPos;
                            return pos; // Unclosed comment, return original position
                        }
                        continue;
                    }
                }
            }

            break;
        }

        return foundContent ? pos : startPos;

    }

    /**
     * Returns whether the input at the given position is the start of an if condition:
     * `if` followed by a whole expression that ends the line. The expression may be
     * followed by a comment, `->`, `{` or `#`, and nothing else. Anything else keeps
     * the line as text, so that prose such as `Tell me if it is true.` or
     * `Tell me if you and I agree.` is not mistaken for a condition.
     * @param pos Position to check from
     * @return True if an if condition starts at the position, false otherwise
     */
    function isIfStart(pos:Int):Bool {
        pos = skipWhitespaceAndComments(pos);

        // Check "if" literal first
        if (input.uCharCodeAt(pos) != "i".code) return false;
        pos++;

        if (input.uCharCodeAt(pos) != "f".code) return false;
        pos++;

        // If "if" is directly followed by an identifier or digit (without space), that's part of a word, not an if
        if (pos < this.length && isNamePartAt(pos)) {
            return false;
        }

        return isConditionUntilLineEnd(pos);
    }

    /**
     * Returns whether the input at the given position is a whole expression that
     * ends the line: operands separated by binary operators, each operand optionally
     * preceded by `!`, `not` or `-`. This only looks at the shape of the line, the
     * parser checks the expression itself.
     * @param pos Position to check from
     * @return True if a whole expression follows until the end of the line
     */
    function isConditionUntilLineEnd(pos:Int):Bool {
        var expectOperand = true;
        while (true) {
            pos = skipInlineSpacesAndComments(pos);
            if (expectOperand) {
                if (pos >= this.length) return false;
                final c = input.uCharCodeAt(pos);
                final next = pos + 1 < this.length ? input.uCharCodeAt(pos + 1) : 0;
                // Prefix operators
                if (c == "!".code && next != "=".code) {
                    pos++;
                    continue;
                }
                if (c == "-".code && next != ">".code) {
                    pos++;
                    continue;
                }
                final notEnd = wordEnd(pos, 'not');
                if (notEnd != -1) {
                    pos = notEnd;
                    continue;
                }
                pos = conditionOperandEnd(pos);
                if (pos == -1) return false;
                expectOperand = false;
            }
            else {
                if (isConditionEnd(pos)) return true;
                pos = conditionOperatorEnd(pos);
                if (pos == -1) return false;
                expectOperand = true;
            }
        }
    }

    /**
     * Whether a condition can end at the given position: end of line or input,
     * a line comment, a transition `->`, a brace block `{` or a hash comment `#`.
     */
    @:noDebug
    function isConditionEnd(pos:Int):Bool {
        if (pos >= this.length) return true;
        final c = input.uCharCodeAt(pos);
        final next = pos + 1 < this.length ? input.uCharCodeAt(pos + 1) : 0;
        return c == "\n".code || c == "\r".code || c == "{".code || c == "#".code
            || (c == "/".code && next == "/".code)
            || (c == "-".code && next == ">".code);
    }

    /**
     * Skips spaces, tabs and multiline comments that stay on the current line.
     */
    @:noDebug
    function skipInlineSpacesAndComments(pos:Int):Int {
        while (pos < this.length) {
            final c = input.uCharCodeAt(pos);
            if (c == " ".code || c == "\t".code) {
                pos++;
            }
            else if (c == "/".code && pos + 1 < this.length && input.uCharCodeAt(pos + 1) == "*".code) {
                var p = pos + 2;
                while (p + 1 < this.length && !(input.uCharCodeAt(p) == "*".code && input.uCharCodeAt(p + 1) == "/".code)) {
                    if (input.uCharCodeAt(p) == "\n".code) return pos;
                    p++;
                }
                if (p + 1 >= this.length) return pos;
                pos = p + 2;
            }
            else {
                break;
            }
        }
        return pos;
    }

    /**
     * Reads a condition operand: a number, a string, a group in parentheses or
     * brackets, or an identifier, each followed by any `.field`, `[index]` and
     * `(arguments)`.
     * @return The position after the operand, or -1 if there is none
     */
    function conditionOperandEnd(pos:Int):Int {
        final c = input.uCharCodeAt(pos);
        if (isDigit(c)) {
            while (pos < this.length && isDigit(input.uCharCodeAt(pos))) pos++;
            if (pos + 1 < this.length && input.uCharCodeAt(pos) == ".".code && isDigit(input.uCharCodeAt(pos + 1))) {
                pos++;
                while (pos < this.length && isDigit(input.uCharCodeAt(pos))) pos++;
            }
            return pos;
        }
        if (isQuoteChar(c)) {
            return conditionGroupEnd(pos);
        }
        if (c == "(".code || c == "[".code) {
            pos = conditionGroupEnd(pos);
        }
        else if (isNameStartAt(pos)) {
            final start = pos;
            pos = nameEnd(pos);
            // Operator words are not operands
            switch input.uSubstr(start, pos - start) {
                case 'and' | 'or' | 'is' | 'not': return -1;
                case _:
            }
        }
        else {
            return -1;
        }
        // Field access, index and call
        while (pos != -1 && pos < this.length) {
            final p = input.uCharCodeAt(pos);
            if (p == ".".code) {
                // No space after the dot: `tired. Now` is prose, not a field access
                pos++;
                if (pos >= this.length || !isNameStartAt(pos)) return -1;
                pos = nameEnd(pos);
            }
            else if (p == "(".code || p == "[".code) {
                pos = conditionGroupEnd(pos);
            }
            else {
                break;
            }
        }
        return pos;
    }

    /**
     * Skips a string, or a group in parentheses or brackets with everything it
     * contains, on the current line.
     * @return The position after the closing character, or -1 if it is not closed on this line
     */
    function conditionGroupEnd(pos:Int):Int {
        final closers:Array<Int> = [];
        while (pos < this.length) {
            final c = input.uCharCodeAt(pos);
            if (c == "\n".code || c == "\r".code) return -1;
            if (isQuoteChar(c)) {
                // String: up to the closing quote, skipping escaped characters
                pos++;
                while (pos < this.length && input.uCharCodeAt(pos) != c) {
                    final sc = input.uCharCodeAt(pos);
                    if (sc == "\n".code || sc == "\r".code) return -1;
                    if (sc == "\\".code) pos++;
                    pos++;
                }
                if (pos >= this.length) return -1;
                pos++;
                if (closers.length == 0) return pos;
                continue;
            }
            if (c == "(".code) closers.push(")".code);
            else if (c == "[".code) closers.push("]".code);
            else if (c == ")".code || c == "]".code) {
                if (closers.length == 0 || closers.pop() != c) return -1;
                if (closers.length == 0) return pos + 1;
            }
            pos++;
        }
        return -1;
    }

    /**
     * Reads a binary operator of a condition: `and`, `or`, `is`, `is not`,
     * `&&`, `||`, comparisons and arithmetic operators.
     * @return The position after the operator, or -1 if there is none
     */
    function conditionOperatorEnd(pos:Int):Int {
        for (word in ['and', 'or', 'is']) {
            final end = wordEnd(pos, word);
            if (end != -1) return end;
        }
        final c = input.uCharCodeAt(pos);
        final next = pos + 1 < this.length ? input.uCharCodeAt(pos + 1) : 0;
        if ((c == "&".code && next == "&".code) || (c == "|".code && next == "|".code)
            || ((c == "=".code || c == "!".code || c == "<".code || c == ">".code) && next == "=".code)) {
            return pos + 2;
        }
        if (c == "<".code || c == ">".code || c == "+".code || c == "*".code || c == "%".code) {
            return pos + 1;
        }
        if (c == "/".code && next != "/".code && next != "*".code) {
            return pos + 1;
        }
        if (c == "-".code && next != ">".code) {
            return pos + 1;
        }
        return -1;
    }

    /**
     * Returns whether the input at the given position is the start of an identifier expression.
     * @param pos Position to check from
     * @return True if an identifier expression starts at the position, false otherwise
     */
    function isIdentifierExpressionStart(pos:Int, lowercaseIdentOnly:Bool):Bool {
        pos = skipWhitespaceAndComments(pos);

        // Helper function to read identifier
        inline function readIdent(lowercaseIdentOnly = false):Bool {
            var result = true;

            if (pos >= this.length) {
                result = false;
            }
            else {
                var c = codeAt(pos);
                var isUnderscore = (c == "_".code);

                // A letter without case (Chinese, Japanese, an emoji...) can't tell an
                // expression from prose the way lower case does: the name then needs a
                // `.`, `(` or `[` right after it. In Chinese, a sentence ends with `。`.
                var needsAccess = false;

                // First char must be a letter, `_` or an emoji
                if (!Identifiers.isStart(c)) {
                    result = false;
                }
                else if (lowercaseIdentOnly && !isUnderscore && !Identifiers.isLowerCase(c)) {
                    if (isUncased(c)) needsAccess = true;
                    else result = false;
                }

                if (result) {
                    pos += unitsAt(pos);

                    // Continue reading identifier chars
                    while (pos < this.length) {
                        final wasUnderscore = isUnderscore;
                        c = codeAt(pos);
                        isUnderscore = (c == "_".code);
                        if (!Identifiers.isPart(c)) break;
                        if (lowercaseIdentOnly && wasUnderscore && !isUnderscore && !Identifiers.isLowerCase(c)) {
                            if (isUncased(c)) {
                                needsAccess = true;
                            }
                            else {
                                result = false;
                                break;
                            }
                        }
                        pos += unitsAt(pos);
                    }

                    if (result && needsAccess) {
                        final next = codeAt(pos);
                        result = (next == ".".code || next == "(".code || next == "[".code);
                    }
                }
            }

            return result;
        }

        pos = skipWhitespaceAndComments(pos);

        // Must start with identifier or opening parenthesis
        if (pos >= this.length) {
            return false;
        }

        // Check for function call
        if (input.uCharCodeAt(pos) == "(".code) {
            return true;
        }

        // Must start with identifier
        if (!readIdent(lowercaseIdentOnly)) {
            return false;
        }

        // Keep reading dot access, array access segments
        while (pos < this.length) {
            pos = skipWhitespaceAndComments(pos);
            if (pos >= this.length) {
                return true;
            }

            var c = input.uCharCodeAt(pos);

            // If we hit a non-special char after identifier,
            // and it's not a dot or bracket, expression is invalid
            if (!isWhitespace(c) && c != ".".code && c != "[".code &&
                c != "\n".code && c != "\r".code && c != "/".code) {
                return false;
            }

            // End of line or comment is valid
            if (c == "\n".code || c == "\r".code ||
                (c == "/".code && pos + 1 < this.length &&
                 (input.uCharCodeAt(pos + 1) == "/".code ||
                  input.uCharCodeAt(pos + 1) == "*".code))) {
                return true;
            }

            // Handle dot access
            if (c == ".".code) {
                pos++;
                pos = skipWhitespaceAndComments(pos);

                // A dot by itself at end is valid
                if (pos >= this.length) {
                    return true;
                }

                // Must be followed by identifier
                if (!readIdent()) {
                    return true; // Trailing dot is valid
                }
                continue;
            }

            // Handle array access
            // Handle array access (skip strings inside brackets)
            if (c == "[".code) {
                pos++;
                var bracketLevel = 1;
                while (pos < this.length && bracketLevel > 0) {
                    c = input.uCharCodeAt(pos);
                    if (isQuoteChar(c)) {
                        pos = scanStringEnd(pos, false);
                        if (pos == -1) return false;
                        continue;
                    }
                    if (c == "[".code) bracketLevel++;
                    if (c == "]".code) bracketLevel--;
                    pos++;
                }
                continue;
            }

            // Skip whitespace
            if (isWhitespace(c)) {
                pos++;
                continue;
            }

            break;
        }

        return true;
    }

    /**
     * Returns whether the input at the given position is a valid transition start.
     * A valid transition consists of "->" followed by an identifier, with optional
     * whitespace and comments in between. Nothing but whitespace and comments can
     * follow the identifier.
     * @param pos Position to check from
     * @return True if a valid transition starts at the position, false otherwise
     */
    function isTransitionStart(pos:Int):Bool {

        // Check for ->
        if (input.uCharCodeAt(pos) != "-".code || pos >= this.length - 1 || input.uCharCodeAt(pos + 1) != ">".code) {
            return false;
        }
        pos += 2;

        // Skip whitespace and comments between -> and identifier
        pos = skipWhitespaceAndComments(pos);

        // Read target
        if (pos >= this.length) {
            return false;
        }

        final char = input.uCharCodeAt(pos);
        if (char == ".".code) {
            // Move past dot
            pos++;
        }
        else if (isNamePartAt(pos)) {
            // Move past identifier
            pos = nameEnd(pos);
            // Optional argument list right after the identifier: -> Name(args)
            // or a dynamic target: -> beat(expr, args). Single-line, balanced.
            if (pos < this.length && input.uCharCodeAt(pos) == "(".code) {
                pos = skipBalancedParens(pos, parentBlockType() == KwBeat);
                if (pos == -1) {
                    return false;
                }
            }
        }
        else {
            return false;
        }

        // Skip any trailing comments
        pos = skipWhitespaceAndComments(pos);

        // Check that we're at end of line, end of input, or only have whitespace/comments/hash left
        if (pos < this.length) {
            var c = input.uCharCodeAt(pos);
            if (c != "\n".code && c != "\r".code && c != " ".code && c != "\t".code && c != "/".code && c != "#".code) {
                return false;
            }
        }

        // Return success
        return true;
    }

    function isInsertionStart(pos:Int):Bool {

        // Check for +
        if (input.uCharCodeAt(pos) != "+".code) {
            return false;
        }
        pos += 1;

        // Skip whitespace and comments between -> and identifier
        pos = skipWhitespaceAndComments(pos);

        // Read target
        if (pos >= this.length) {
            return false;
        }

        final char = input.uCharCodeAt(pos);
        if (char == ".".code) {
            // Move past dot
            pos++;
        }
        else if (isNamePartAt(pos)) {
            // Move past identifier
            pos = nameEnd(pos);
            // Optional argument list right after the identifier: + Name(args)
            // or a dynamic target: + beat(expr, args). Single-line, balanced.
            if (pos < this.length && input.uCharCodeAt(pos) == "(".code) {
                pos = skipBalancedParens(pos, parentBlockType() == KwBeat);
                if (pos == -1) {
                    return false;
                }
            }
        }
        else {
            return false;
        }

        // Skip any trailing comments
        pos = skipWhitespaceAndComments(pos);

        // Check that we're at end of line, end of input, or only have whitespace/comments left
        // Also allow trailing "if" condition (e.g., + BeatName if condition)
        if (pos < this.length) {
            var c = input.uCharCodeAt(pos);
            // Allow trailing "if" keyword (conditional insertion)
            if (c == "i".code && pos + 1 < this.length && input.uCharCodeAt(pos + 1) == "f".code) {
                // Make sure "if" is followed by a non-identifier char (word boundary)
                if (pos + 2 >= this.length || !isNamePartAt(pos + 2)) {
                    return true;
                }
            }
            if (c != "\n".code && c != "\r".code && c != " ".code && c != "\t".code && c != "/".code) {
                return false;
            }
        }

        // Return success
        return true;
    }

    function isChoiceOnceStart(pos:Int):Bool {
        // Must be in a choice root context
        if (!inChoiceRoot()) return false;

        // Check for -
        if (input.uCharCodeAt(pos) != "-".code) return false;
        pos += 1;

        // Must be followed by a space (to distinguish from -> or -= etc.)
        if (pos >= this.length) return false;
        if (input.uCharCodeAt(pos) != " ".code) return false;

        return true;
    }

    /**
     * Returns whether the input at the given position begins with a label pattern (identifier:).
     * @param pos Position to check from
     * @return True if a label starts at the position, false otherwise
     */
    function isLabelStart(pos:Int):Bool {
        // Skip any whitespace and comments before looking for label
        pos = skipWhitespaceAndComments(pos);

        // Check if we have a valid identifier
        if (!isNameStartAt(pos)) {
            return false;
        }

        // Track the initial position
        var startPos = pos;

        // Read through identifier characters
        pos = nameEnd(pos);

        // Skip whitespace between identifier and colon
        while (pos < length && isWhitespace(input.uCharCodeAt(pos))) {
            pos++;
        }

        // Must end with a colon
        if (pos >= length || input.uCharCodeAt(pos) != ":".code) {
            return false;
        }

        // Verify that what we read is an identifier is not a keyword
        final word = input.uSubstr(startPos, pos - startPos);
        if (KEYWORDS.exists(word)) {
            return false;
        }

        return true;
    }

    /**
     * Returns whether the input at the given position is the start of a function or method call.
     * @param pos Position to check from
     * @return True if a function call starts at the position, false otherwise
     */
    function isCallStart(pos:Int):Bool {

        // Save initial position to restore it later
        var startPos = pos;

        // Helper function to read identifier
        inline function readIdent():Bool {
            var result = true;

            if (pos >= this.length) {
                result = false;
            }
            else {
                // First char must be a letter, `_` or an emoji
                if (!isNameStartAt(pos)) {
                    result = false;
                }
                else {
                    pos = nameEnd(pos);
                }
            }

            return result;
        }

        // Must start with identifier
        if (!readIdent()) {
            pos = startPos;
            return false;
        }

        // Keep reading segments until we find opening parenthesis
        while (pos < this.length) {
            pos = skipWhitespaceAndComments(pos);

            if (pos >= this.length) {
                pos = startPos;
                return false;
            }

            var c = input.uCharCodeAt(pos);

            // Found opening parenthesis - success!
            if (c == "(".code) {
                pos = startPos;
                return true;
            }

            // Handle dot access
            if (c == ".".code) {
                pos++;
                pos = skipWhitespaceAndComments(pos);
                if (!readIdent()) {
                    pos = startPos;
                    return false;
                }
                continue;
            }

            // Handle bracket access (skip strings inside brackets)
            if (c == "[".code) {
                pos++;
                while (pos < this.length) {
                    final bc = input.uCharCodeAt(pos);
                    if (isQuoteChar(bc)) {
                        pos = scanStringEnd(pos, false);
                        if (pos == -1) {
                            pos = startPos;
                            return false;
                        }
                        continue;
                    }
                    if (bc == "]".code) {
                        pos++;
                        break;
                    }
                    pos++;
                }
                continue;
            }

            // Any other character means this isn't a call
            pos = startPos;
            return false;
        }

        pos = startPos;
        return false;

    }

    /**
     * Returns whether a line starting at the given position is an assignment.
     * What it assigns comes first: a name, then any fields, indexes and calls,
     * such as `list[i].count` or `find().items[a - b]`, followed by `=`, `+=`,
     * `-=`, `*=`, `/=` or `:=`. Any other line holding one of those signs is
     * text, such as `The score = 3.` or `Hi $name= welcome.`
     * @param pos Position to check from
     * @return True if an assignment starts at the position, false otherwise
     */
    function isAssignStart(pos:Int):Bool {

        if (pos >= this.length || !isNameStartAt(pos)) {
            return false;
        }

        final firstEnd = nameEnd(pos);
        if (firstEnd == pos + 2 && input.uCharCodeAt(pos) == "i".code && input.uCharCodeAt(pos + 1) == "f".code) {
            // `if` keyword isn't valid here
            return false;
        }
        pos = firstEnd;

        // Fields, indexes and calls, glued to what they apply to
        while (pos < this.length) {
            final c = input.uCharCodeAt(pos);
            if (c == ".".code) {
                pos++;
                if (pos >= this.length || !isNameStartAt(pos)) {
                    return false;
                }
                pos = nameEnd(pos);
            }
            else if (c == "[".code || c == "(".code) {
                pos = bracketsEnd(pos);
                if (pos == -1) {
                    return false;
                }
            }
            else {
                break;
            }
        }

        pos = skipWhitespaceAndComments(pos, true);
        if (pos >= this.length) {
            return false;
        }

        // An assign operator, but not a comparison (==)
        final c = input.uCharCodeAt(pos);
        final next = pos + 1 < this.length ? input.uCharCodeAt(pos + 1) : -1;
        if (c == "=".code) {
            return next != "=".code;
        }
        return next == "=".code && (c == "+".code || c == "-".code || c == "*".code || c == "/".code || c == ":".code);

    }

    /**
     * Returns the position right after a group in brackets or parentheses
     * starting at the given position, groups inside it and strings included,
     * or -1 when it doesn't close on the same line.
     */
    function bracketsEnd(pos:Int):Int {

        var depth = 0;
        while (pos < this.length) {
            final c = input.uCharCodeAt(pos);
            if (isQuoteChar(c)) {
                pos = scanStringEnd(pos, false);
                if (pos == -1) return -1;
                continue;
            }
            if (c == "\n".code || c == "\r".code) {
                return -1;
            }
            if (c == "[".code || c == "(".code) {
                depth++;
            }
            else if (c == "]".code || c == ")".code) {
                depth--;
                if (depth == 0) return pos + 1;
            }
            pos++;
        }
        return -1;

    }

    /**
     * Returns whether the next token is a colon.
     * @param pos Position to check from
     * @param skipWhitespaces Whether to skip whitespace before checking
     * @return True if next token is a colon, false otherwise
     */
    function isColon(pos:Int, skipWhitespaces:Bool = true):Bool {

        if (skipWhitespaces) {
            while (pos < this.length && (input.uCharCodeAt(pos) == " ".code || input.uCharCodeAt(pos) == "\t".code)) {
                pos++;
            }
        }

        return pos < this.length && input.uCharCodeAt(pos) == ":".code;

    }

    /**
     * If we are currently right after a label, return the related identifier token index (before colon),
     * or -1 if not after a label.
     */
    function afterLabelIdentifierToken(inSameLine:Bool = true):Int {

        var i = tokenized.length - 1;
        while (i >= 0) {
            final token = tokenized[i];

            if (!token.type.isComment() && (inSameLine || (token.type != LineBreak && token.type != Indent && token.type != Unindent))) {
                if (token.type == Colon && i > 0 && tokenized[i-1].type.isIdentifier()) {
                    return i - 1;
                }
                return -1;
            }

            i--;
        }

        return -1;

    }

    /**
     * Checks if a dialogue statement continues over multiple lines.
     *
     * @param labelIdentifierToken The token containing the character name before the colon
     * @return The indentation of the multiline dialogue or -1
     */
    function isStartingMultilineDialogue(labelIdentifierTokenIndex:Int):Int {

        final labelIdentifierToken = tokenized[labelIdentifierTokenIndex];
        var i = labelIdentifierTokenIndex + 1;
        while (tokenized[i].type != Colon) {
            i++;
        }
        var pos = tokenized[i].pos.offset + 1;

        // Calculate the indentation level of the label identifier token
        final labelColumn = labelIdentifierToken.pos.column;

        // First, check if the first line contains only tags or is empty
        // A valid tag pattern would be: whitespace* (<...> whitespace*)+
        var onlyTagsOnFirstLine = true;
        var insideTag = false;

        // Trim leading whitespace
        while (pos < length) {
            final c = input.uCharCodeAt(pos);
            if (c == " ".code || c == "\t".code) {
                pos++;
            } else {
                break;
            }
        }

        // Check if there's any content besides tags and whitespace on the first line
        while (pos < length) {
            final c = input.uCharCodeAt(pos);

            // Found end of first line
            if (c == "\n".code || c == "\r".code) {
                break;
            }

            // Handle comments
            if (c == "/".code && pos + 1 < length) {
                final next = input.uCharCodeAt(pos + 1);
                if (next == "/".code) {
                    // Single-line comment, skip to end of line
                    break;
                } else if (next == "*".code) {
                    // Skip multiline comment
                    pos += 2; // Skip /*
                    while (pos < length) {
                        if (input.uCharCodeAt(pos) == "*".code &&
                            pos + 1 < length &&
                            input.uCharCodeAt(pos + 1) == "/".code) {
                                pos += 2; // Skip */
                            break;
                        }
                        pos++;
                    }
                    continue;
                }
            }

            // Handle tags
            if (c == "<".code) {
                insideTag = true;
            } else if (c == ">".code) {
                insideTag = false;
            } else if (!insideTag && !(c == " ".code || c == "\t".code)) {
                // Found non-tag, non-whitespace content on first line
                onlyTagsOnFirstLine = false;
                break;
            }

            pos++;
        }

        // If the first line has text content (not just tags),
        // skip to end of the first line and still check if next line is an indented continuation
        if (!onlyTagsOnFirstLine) {
            while (pos < length && input.uCharCodeAt(pos) != "\n".code && input.uCharCodeAt(pos) != "\r".code) {
                pos++;
            }
        }

        final prevPos = pos;
        pos = skipWhitespaceAndComments(pos, true);
        if (pos <= prevPos) {
            // Not indented
            return -1;
        }

        // Compute indent
        var indent = 0;
        var tmpPos = pos;
        while (tmpPos > 0 && (input.uCharCodeAt(tmpPos-1) == " ".code || input.uCharCodeAt(tmpPos-1) == "\t".code)) {
            indent++;
            tmpPos--;
        }

        // Check that it's enough
        if (indent <= labelColumn - 1) {
            return -1;
        }

        // Check that there is content in this line
        pos = skipWhitespaceAndComments(pos, false);
        if (isWhitespace(input.uCharCodeAt(pos)) || (input.uCharCodeAt(pos) == "/".code && input.uCharCodeAt(pos+1) == "/".code)) {
            return -1;
        }

        return indent;

    }

    function isContinuingMultilineText(pos:Int, indent:Int):Bool {

        if (input.uCharCodeAt(pos) == "/".code && input.uCharCodeAt(pos+1) == "/".code) {
            while (pos < length && input.uCharCodeAt(pos) != "\r".code && input.uCharCodeAt(pos) != "\n".code) {
                pos++;
            }
        }

        if (input.uCharCodeAt(pos) == "\r".code) {
            pos++;
        }

        if (input.uCharCodeAt(pos) == "\n".code) {
            pos++;
        }
        else {
            return false;
        }

        var computedIndent = 0;
        while (input.uCharCodeAt(pos) == " ".code || input.uCharCodeAt(pos) == "\t".code) {
            computedIndent++;
            pos++;
        }

        if (computedIndent != indent) {
            return false;
        }

        // Check that there is content in this line
        pos = skipWhitespaceAndComments(pos, false);
        if (isWhitespace(input.uCharCodeAt(pos)) || input.uCharCodeAt(pos) == "\r".code || input.uCharCodeAt(pos) == "\n".code || (input.uCharCodeAt(pos) == "/".code && input.uCharCodeAt(pos+1) == "/".code)) {
            return false;
        }

        return true;

    }

    function isAfterComma():Bool {

        var i = tokenized.length - 1;
        while (i >= 0) {
            final token = tokenized[i];

            if (!token.type.isComment() && token.type != LineBreak && token.type != Indent && token.type != Unindent) {
                return (token.type == Comma);
            }

            i--;
        }

        return false;

    }

    function isAfterLBracket():Bool {

        var i = tokenized.length - 1;
        while (i >= 0) {
            final token = tokenized[i];

            if (!token.type.isComment() && token.type != LineBreak && token.type != Indent && token.type != Unindent) {
                return (token.type == LBracket);
            }

            i--;
        }

        return false;

    }

    /**
     * Returns whether we are currently inside brackets [ ].
     * @return True if inside brackets, false otherwise
     */
    function isInsideBrackets():Bool {

        var i = stack.length - 1;
        while (i >= 0 && stack[i] == Indent) {
            i--;
        }
        return i >= 0 && stack[i] == Bracket;

    }

    function followsAssignStart() {

        var i = tokenized.length - 1;
        while (i >= 0) {
            final token = tokenized[i];
            if (token.type.isComment() || token.type == Indent || token.type == Unindent) {
                i--;
            }
            else if (token.type.isAssignOp()) {
                return true;
            }
            else {
                return false;
            }
        }

        return false;

    }

    function followsUnquotedAssign():Bool {
        var i = tokenized.length - 1;
        while (i >= 0) {
            final token = tokenized[i];
            if (token.type.isComment() || token.type == Indent || token.type == Unindent) {
                i--;
            } else if (token.type == OpUnquotedAssign) {
                return true;
            } else {
                return false;
            }
        }
        return false;
    }

    /**
     * Returns whether the resolved tokens in the current line are only white spaces,
     * a single label `someLabel:`, or comments.
     * @return True if line only contains label or comments, false otherwise
     */
    function followsOnlyLabelOrCommentsInLine() {

        var foundLabel = false;
        var i = tokenized.length - 1;
        while (i >= 0) {
            final token = tokenized[i];
            if (token.type.isComment() || token.type == Indent || token.type == Unindent) {
                i--;
            }
            else if (!foundLabel && token.type == Colon) {
                i--;
                if (i >= 0) {
                    if (tokenized[i].type.isIdentifier()) {
                        foundLabel = true;
                        i--;
                    }
                }
                else {
                    return false;
                }
            }
            else if (token.type == LineBreak) {
                return true;
            }
            else {
                return false;
            }
        }

        return true;

    }

    /**
     * Returns whether the resolved tokens in the current line are only white spaces or comments.
     * @return True if line only contains whitespace or comments, false otherwise
     */
    function followsOnlyWhitespacesOrCommentsInLine() {

        var i = tokenized.length - 1;
        while (i >= 0) {
            final token = tokenized[i];

            if (token.type.isComment() || token.type == Indent || token.type == Unindent) {
                i--;
            }
            else if (token.type == LineBreak) {
                return true;
            }
            else {
                return false;
            }
        }

        return true;

    }

    function followsChoiceOncePrefix():Bool {
        if (!inChoiceRoot()) return false;

        var i = tokenized.length - 1;
        while (i >= 0) {
            final token = tokenized[i];
            if (token.type.isComment() || token.type == Indent || token.type == Unindent) {
                i--;
            }
            else if (token.type == OpMinus) {
                // A once-option `-` starts its line; a binary minus (e.g. `score - bonus`
                // in a condition) does not. Require the `-` to be first on its line so the
                // operand after it is not read as option text.
                i--;
                while (i >= 0 && (tokenized[i].type.isComment() || tokenized[i].type == Indent || tokenized[i].type == Unindent)) {
                    i--;
                }
                return i < 0 || tokenized[i].type == LineBreak;
            }
            else {
                return false;
            }
        }

        return false;
    }

    /**
     * Returns whether the given string has a non special character that could be
     * considered as actual text.
     * @param str String to check
     * @return True if string contains non-special characters, false otherwise
     */
    function hasNonSpecialChar(str:String):Bool {

        static final specialChars = " \t\"+=*/-(){}[]:\n\r";

        for (i in 0...str.uLength()) {
            var found = false;
            var code = str.uCharCodeAt(i);
            for (j in 0...specialChars.uLength()) {
                if (code == specialChars.uCharCodeAt(j)) {
                    found = true;
                    break;
                }
            }
            if (!found) return true;
        }

        return false;

    }

    /**
     * Returns whether the given input is a valid number.
     * @param value String to check
     * @return True if string represents a valid number, false otherwise
     */
    function isNumber(value:String):Bool {
        var pos:Int = 0;
        var length = value.uLength();

        if (pos < length && value.uCharCodeAt(pos) == "-".code) {
            pos++;
        }

        final digitStart = pos;
        while (pos < length && isDigit(value.uCharCodeAt(pos))) {
            pos++;
        }

        if (pos == digitStart) return false; // No digits found

        if (pos < length && value.uCharCodeAt(pos) == ".".code && pos + 1 < length && isDigit(value.uCharCodeAt(pos + 1))) {
            pos++;
            while (pos < length && isDigit(value.uCharCodeAt(pos))) pos++;
        }

        return pos == length;
    }

    function makeLooseOrStrictAfterBracket():Void {
        if (isStrict()) {
            strictExprs.push(Strict);
            return;
        }

        var i = tokenized.length - 1;

        while (i >= 0) {
            final token = tokenized[i];
            switch token.type {
                case Identifier(_) | RParen | RBracket:
                    strictExprs.push(Strict);
                    return;
                case CommentLine(_) | CommentMultiLine(_) | CommentHash(_) | Indent | Unindent | LineBreak:
                    // Continue
                case _:
                    strictExprs.push(Loose);
                    return;
            }
            i--;
        }

        strictExprs.push(Inherit);
    }

    function makeStrictIfFollowingCallable():Void {
        if (followsCallableOrIndexable()) {
            strictExprs.push(Strict);
        }
        else {
            strictExprs.push(Inherit);
        }
    }

    function followsCallableOrIndexable():Bool {
        var i = tokenized.length - 1;

        while (i >= 0) {
            final token = tokenized[i];
            switch token.type {
                case Identifier(_) | RParen | RBracket | KwBeat:
                    return true;
                case CommentLine(_) | CommentMultiLine(_) | CommentHash(_) | Indent | Unindent | LineBreak:
                    // Continue
                case _:
                    return false;
            }
            i--;
        }

        return false;
    }

    function isStrict():Bool {
        var i = strictExprs.length - 1;
        while (i >= 0 && strictExprs[i] == Inherit) {
            i--;
        }
        return i >= 0 && strictExprs[i] == Strict;
    }

    /**
     * Whether tryReadUnquotedString returns null for this first word of a text
     * that is not a value, as it does for `function` and most keywords.
     */
    function startsWithKeyword(identifier:Null<String>):Bool {
        if (identifier == null) return false;
        if (identifier == 'function') return true;
        return identifier != 'if' && identifier != 'null' && identifier != 'true' && identifier != 'false' && identifier != 'and' && identifier != 'or' && identifier != 'is' && identifier != 'not' && KEYWORDS.exists(identifier);
    }

    function readImportValue(c:Int, startPos:Position):Token {

        if (c == '"'.code) {
            return readString(startPos);
        }
        else {
            final buf = new TextUnitsBuf();
            while (pos < length) {
                final cc = input.uCharCodeAt(pos);
                if (cc == "\n".code) {
                    break;
                }
                // Stop before comment delimiters
                if (cc == "/".code && pos + 1 < length) {
                    final next = input.uCharCodeAt(pos + 1);
                    if (next == "/".code || next == "*".code) break;
                }
                if (cc == "#".code && pos + 1 < length) {
                    if (isKeyStartAt(pos + 1)) break;
                }
                buf.addChar(cc);
                pos++;
            }
            final value = buf.toString().rtrim();
            return makeToken(LString(
                Unquoted, value, []
            ), new Position(
                startPos.line, startPos.column, startPos.offset, value.uLength()
            ));
        }

    }

    /**
     * Returns whether a text tag starts at the given position: a `<` followed by an
     * optional `/` and then a tag name start. Single source of truth for the tag
     * detection performed by readString(), tryReadUnquotedString() and
     * scanStringEnd(), so that they cannot drift apart.
     */
    function isTagStart(pos:Int):Bool {
        if (pos >= length || input.uCharCodeAt(pos) != "<".code) {
            return false;
        }
        final isClosing = pos + 1 < length && input.uCharCodeAt(pos + 1) == "/".code;
        final checkPos = pos + (isClosing ? 2 : 1);
        if (checkPos >= length) {
            return false;
        }
        final nameStart = input.uCharCodeAt(checkPos);
        return isNameStartAt(checkPos) || nameStart == "$".code ||
            (isClosing && nameStart == ">".code);
    }

    /**
     * Stateless lookahead: finds the position immediately after the closing `"` of a
     * double-quoted string starting at `startPos`. Follows identical character-handling
     * rules to readString() but is pure (no lexer state mutations).
     * Returns -1 if the string is multiline (\n) or unterminated.
     * allowTags mirrors readString()'s allowTags = (parentBlockType() == KwBeat).
     */
    function scanStringEnd(startPos:Int, allowTags:Bool):Int {
        final quote = input.uCharCodeAt(startPos); // " or `
        var p = startPos + 1; // skip opening "
        var inTag = false;    // mirrors readString()'s tagStart != -1
        while (p < length) {
            final c = input.uCharCodeAt(p);
            // Escape: \ + any char (even \<newline> is a valid escape, not multiline)
            // Must be checked before the \n test so \<newline> is consumed, not rejected
            if (c == '\\'.code) { p += 2; continue; }
            // Only \n causes line increment in readString(); bare \r is a regular char
            if (c == '\n'.code) return -1;
            // Closing quote: only when not inside a tag (mirrors tagStart == -1 check)
            if (c == quote && !inTag) return p + 1;
            // Tag open: guarded by allowTags, exactly like readString()
            if (allowTags && c == '<'.code && !inTag && isTagStart(p)) {
                inTag = true;
            }
            // Tag close: unconditional (mirrors readString()'s else-if c == '>');
            // inTag can only be true if allowTags was true when the < was seen
            if (c == '>'.code && inTag) inTag = false;
            // Interpolation (no escaped guard needed, `\` already consumed by p+=2 above)
            if (c == '$'.code && p + 1 < length) {
                final next = input.uCharCodeAt(p + 1);
                if (next == '{'.code) {
                    // ${...}: mirrors readComplexInterpolation() which uses nextToken()
                    // nextToken() skips // and /* */ comments, so we must too
                    p += 2;
                    var depth = 1;
                    while (p < length && depth > 0) {
                        final ic = input.uCharCodeAt(p);
                        if (ic == '\\'.code) { p += 2; continue; }
                        if (ic == '\n'.code) return -1;
                        // // line comment always leads to \n -> multiline -> reject immediately
                        if (ic == '/'.code && p + 1 < length && input.uCharCodeAt(p + 1) == '/'.code) return -1;
                        // /* */ block comment: skip entirely, reject if it spans a line
                        if (ic == '/'.code && p + 1 < length && input.uCharCodeAt(p + 1) == '*'.code) {
                            p += 2;
                            while (true) {
                                if (p >= length) return -1;
                                if (input.uCharCodeAt(p) == '\n'.code) return -1;
                                if (p + 1 < length && input.uCharCodeAt(p) == '*'.code && input.uCharCodeAt(p + 1) == '/'.code) {
                                    p += 2; break;
                                }
                                p++;
                            }
                            continue;
                        }
                        if (isQuoteChar(ic)) {
                            p = scanStringEnd(p, allowTags);
                            if (p == -1) return -1;
                            continue;
                        }
                        if (ic == '{'.code) depth++;
                        else if (ic == '}'.code) depth--;
                        p++;
                    }
                    if (depth != 0) return -1;
                    continue;
                }
                if (next == '$'.code) { p += 2; continue; }  // $$: literal dollar
                if (isNameStartAt(p + 1)) {
                    p++;  // skip $
                    p = nameEnd(p);
                    p = scanAccessorChain(p, allowTags);
                    if (p == -1) return -1;
                    continue;
                }
                // $<other>: fall through to p++ (skip $, continue scanning)
            }
            p++;
        }
        return -1; // unterminated
    }

    /**
     * Stateless lookahead: scans past optional .field, [expr], (args) accessor chains,
     * mirroring readFieldAccessInterpolation()'s loop. Line and block comments inside
     * [ ] and ( ) are handled like nextToken() does (skipped). Nested " strings are
     * handled via scanStringEnd().
     * Returns updated position, or -1 on \n / unterminated bracket or comment.
     */
    function scanAccessorChain(p:Int, allowTags:Bool):Int {
        while (p < length) {
            final c = input.uCharCodeAt(p);
            // .field
            if (c == '.'.code && p + 1 < length && isNameStartAt(p + 1)) {
                p++;
                p = nameEnd(p);
            }
            // [expr] or (args): mirrors readFieldAccessInterpolation()'s bracket/paren loops
            else if (c == '['.code || c == '('.code) {
                final close = c == '['.code ? ']'.code : ')'.code;
                p++;
                var depth = 1;
                while (p < length && depth > 0) {
                    final ic = input.uCharCodeAt(p);
                    if (ic == '\\'.code) { p += 2; continue; }
                    if (ic == '\n'.code) return -1;
                    if (ic == '/'.code && p + 1 < length && input.uCharCodeAt(p + 1) == '/'.code) return -1;
                    if (ic == '/'.code && p + 1 < length && input.uCharCodeAt(p + 1) == '*'.code) {
                        p += 2;
                        while (true) {
                            if (p >= length) return -1;
                            if (input.uCharCodeAt(p) == '\n'.code) return -1;
                            if (p + 1 < length && input.uCharCodeAt(p) == '*'.code && input.uCharCodeAt(p + 1) == '/'.code) {
                                p += 2; break;
                            }
                            p++;
                        }
                        continue;
                    }
                    if (isQuoteChar(ic)) {
                        p = scanStringEnd(p, allowTags);
                        if (p == -1) return -1;
                        continue;
                    }
                    if (ic == c) depth++;
                    else if (ic == close) depth--;
                    p++;
                }
                if (depth != 0) return -1;
            }
            else break;
        }
        return p;
    }

    /**
     * Stateless lookahead: scans exactly one balanced (...) group starting at `(`.
     * Single-line only. Line and block comments inside are handled like nextToken()
     * does; nested " strings are handled via scanStringEnd().
     * Returns the position after the closing paren, or -1 on newline/unterminated.
     */
    function skipBalancedParens(p:Int, allowTags:Bool):Int {
        if (p >= length || input.uCharCodeAt(p) != "(".code) return -1;
        p++;
        var depth = 1;
        while (p < length && depth > 0) {
            final ic = input.uCharCodeAt(p);
            if (ic == '\\'.code) { p += 2; continue; }
            if (ic == '\n'.code) return -1;
            if (ic == '/'.code && p + 1 < length && input.uCharCodeAt(p + 1) == '/'.code) return -1;
            if (ic == '/'.code && p + 1 < length && input.uCharCodeAt(p + 1) == '*'.code) {
                p += 2;
                while (true) {
                    if (p >= length) return -1;
                    if (input.uCharCodeAt(p) == '\n'.code) return -1;
                    if (p + 1 < length && input.uCharCodeAt(p) == '*'.code && input.uCharCodeAt(p + 1) == '/'.code) {
                        p += 2; break;
                    }
                    p++;
                }
                continue;
            }
            if (isQuoteChar(ic)) {
                p = scanStringEnd(p, allowTags);
                if (p == -1) return -1;
                continue;
            }
            if (ic == '('.code) depth++;
            else if (ic == ')'.code) depth--;
            p++;
        }
        if (depth != 0) return -1;
        return p;
    }

    /**
     * Tries to read an unquoted string literal from the current position.
     * Returns null if the current position cannot start an unquoted string.
     * @return Token if an unquoted string was read, null otherwise
     */
    function tryReadUnquotedString():Null<Token> {

        // Skip in strict expression area
        if (isStrict()) return null;

        // Rule headers at the root of a when block are expressions, never text
        if (inWhenRoot()) return null;

        // Look ahead to validate if this could be an unquoted string start
        final c = input.uCharCodeAt(pos);
        final cc = peek();

        // Skip if it's a comment
        if (c == "/".code && pos < length - 1) {
            final next = input.uCharCodeAt(pos + 1);
            if (next == "/".code || next == "*".code) return null;
        }

        // Skip if it's one of those operators:
        // {
        // }
        // [
        // ]
        // :
        if (c == "{".code || c == "}".code || c == "[".code || c == "]".code ||
            c == ":".code || c == "#".code ||
            isWhitespace(c)) {
            return null;
        }

        // Check what is the parent block
        final parent = parentBlockType();

        // Skip if parent is not a beat, character, state
        if (parent != KwBeat && parent != KwState && parent != KwCharacter) {
            return null;
        }

        // Whether this is an unquoted string value or not
        final inBrackets = isInsideBrackets();

        // Unquoted string values are always allowed after :=
        // If loreline_assign_unquoted is defined, they are also allowed after = += -= /= etc...
        final isAssignValue = followsUnquotedAssign() #if loreline_assign_unquoted || followsAssignStart() #end;

        final labelIdentifierIndex = afterLabelIdentifierToken(false);

        // When after label, but starting the line after, check that we are indented
        if (labelIdentifierIndex != -1 && tokenized[labelIdentifierIndex].pos.line < line) {
            if (tokenized[labelIdentifierIndex].pos.column >= column) {
                return null;
            }
            // Also check that the line gap is 1 maximum
            if (line - tokenized[labelIdentifierIndex].pos.line > 1) {
                return null;
            }
        }

        final multilineIndent = if (labelIdentifierIndex != -1) {
            isStartingMultilineDialogue(labelIdentifierIndex);
        }
        else {
            -1;
        }

        final isAfterLabel = (labelIdentifierIndex != -1);
        final isValue = (parent == KwState || parent == KwCharacter || inBrackets || isAssignValue);

        var identifier = matchIdentifier(pos);

        // More skip cases
        if (isValue) {
            if (isCallStart(pos) || isLabelStart(pos)) {
                return null;
            }
        }
        else {
            if (!isAfterLabel && identifier != 'true' && identifier != 'false' && identifier != 'null') {
                if (keepOrphanExpressions && isIdentifierExpressionStart(pos, true)) {
                    // Without keepOrphanExpressions, this text could have been read otherwise,
                    // unless the checks below return null too: those of a keyword, and
                    // those of a text that doesn't start its line or follow a label
                    if (!(isIfStart(pos) || isCallStart(pos) || isAssignStart(pos)) && !startsWithKeyword(identifier)
                        && (followsOnlyLabelOrCommentsInLine() || followsOnlyWhitespacesOrCommentsInLine() || followsChoiceOncePrefix())) {
                        orphanExpressionsKept = true;
                    }
                    return null;
                }
                if (isIfStart(pos) || isCallStart(pos) || isAssignStart(pos)) {
                    return null;
                }
            }
        }

        // Skip if it's one of those operators too, when not a value:
        // =
        // +=
        // -=
        // *=
        // /=
        if (!isValue) {
            if (c == "=".code ||
                (cc == "=".code && (c == "+".code || c == "-".code || c == "*".code || c == "/".code))) {
                return null;
            }
        }

        // Skip if this is a beat insertion
        if (!isValue && !isAfterLabel) {
            if (isInsertionStart(pos)) {
                return null;
            }
            // Skip if this is a when block
            if (isWhenStart(pos)) {
                return null;
            }
            // Skip if this is a once-only choice option prefix
            if (isChoiceOnceStart(pos)) {
                return null;
            }
        }

        if (identifier != null) {
            if (identifier == 'function') {
                // Cannot start with function keyword
                return null;
            }
            if (!isValue) {
                // Skip if starting with some keywords
                if (identifier != 'if' && identifier != 'null' && identifier != 'true' && identifier != 'false' && identifier != 'and' && identifier != 'or' && identifier != 'is' && identifier != 'not' && KEYWORDS.exists(identifier)) return null;

                // Skip if starting with a label
                if (isColon(nameEnd(pos))) {
                    return null;
                }

                // Skip if declaring a public beat
                if (identifier == 'public' && isPublicBeatStart(nameEnd(pos))) {
                    return null;
                }

                // Skip if opening the metadata block of the story
                if (identifier == 'metadata' && isMetadataStart(pos)) {
                    return null;
                }
            }
        }

        // By default, tags are not allowed unless inside beat content
        var allowTags = !isValue;

        // Tells whether we are reading a dialogue text or not
        var isDialogue = false;

        // If inside a character or state block,
        // Only allow unquoted strings after labels (someKey: ...)
        // or inside array brackets
        if (isValue) {
            // Skip if not after a label or inside brackets
            if (inBrackets) {
                if (!isAfterLabel && !followsOnlyWhitespacesOrCommentsInLine() && !isAfterComma() && !isAfterLBracket()) {
                    return null;
                }
            }
            else {
                if (!isAssignValue && !isAfterLabel) {
                    return null;
                }
            }
        }

        // If not a value,
        // Only allow unquoted strings after labels (someKey: ...) starting the line
        // or if only preceded by white spaces or comments in current line
        else {

            // Skip if not after a label or starting line
            isDialogue = followsOnlyLabelOrCommentsInLine();
            if (!isDialogue && !followsOnlyWhitespacesOrCommentsInLine() && !followsChoiceOncePrefix()) {
                return null;
            }

            if (!isDialogue) {
                // When not in dialogue, in beat, forbid starting with arrow
                if (cc == ">".code && (c == "-".code)) {
                    return null;
                }
            }
        }

        // When starting with a double quote, only treat as unquoted if more content follows
        // (either on the same line, or as a paragraph continuation on the next line).
        // Pure standalone "..." strings are left for readString() to handle.
        if (isQuoteChar(c)) {
            final scanEndPos = scanStringEnd(pos, parent == KwBeat);
            if (scanEndPos == -1) return null;

            // Check for text content after closing quote (same line).
            // Structural chars (], }, ), ,), hash tags (#), and comments do NOT count.
            var hasSameLineContent = false;
            var eolPos = scanEndPos;
            while (eolPos < length) {
                final sc = input.uCharCodeAt(eolPos);
                if (sc == ' '.code || sc == '\t'.code) { eolPos++; continue; }
                if (sc == '\n'.code || sc == '\r'.code) break;
                if (sc == '/'.code && eolPos + 1 < length &&
                    (input.uCharCodeAt(eolPos+1) == '/'.code || input.uCharCodeAt(eolPos+1) == '*'.code)) break;
                if (sc == ']'.code || sc == '}'.code || sc == ')'.code || sc == ','.code) break;
                if (sc == '#'.code) break;
                hasSameLineContent = true;
                break;
            }
            if (!hasSameLineContent && !isValue) {
                // Check if next line continues at same column with narrative text (not a statement)
                final nextLinePos = skipWhitespaceAndComments(eolPos, true);
                if (nextLinePos <= eolPos || nextLinePos >= length) return null;
                final nextChar = input.uCharCodeAt(nextLinePos);
                // Blank line, comment, or another quoted string -> not a continuation
                if (nextChar == '\n'.code || nextChar == '\r'.code || isQuoteChar(nextChar) ||
                    (nextChar == '/'.code && nextLinePos + 1 < length &&
                        (input.uCharCodeAt(nextLinePos + 1) == '/'.code || input.uCharCodeAt(nextLinePos + 1) == '*'.code))) return null;
                // Check indent matches current column
                var nextIndent = 0;
                var tmpPos = nextLinePos;
                while (tmpPos > 0 && (input.uCharCodeAt(tmpPos - 1) == ' '.code || input.uCharCodeAt(tmpPos - 1) == '\t'.code)) {
                    nextIndent++; tmpPos--;
                }
                final expectedIndent = multilineIndent != -1 ? multilineIndent : column - 1;
                if (nextIndent != expectedIndent) return null;
                // -> transition or + choice insertion
                if (nextChar == '-'.code && nextLinePos + 1 < length && input.uCharCodeAt(nextLinePos + 1) == '>'.code) return null;
                if (nextChar == '+'.code) return null;
                // Reuse existing statement-detection helpers (all take pos:Int, don't modify this.pos)
                if (isAssignStart(nextLinePos)) return null;
                if (isCallStart(nextLinePos)) return null;
                if (isLabelStart(nextLinePos)) return null;
                if (isIfStart(nextLinePos)) return null;
                if (isWhenStart(nextLinePos)) return null;
                if (isMetadataStart(nextLinePos)) return null;
                if (isIdentifierExpressionStart(nextLinePos, true)) return null;
                // Check for keywords (beat, state, character, choice, function, etc.)
                if (isNameStartAt(nextLinePos)) {
                    final wordEnd = nameEnd(nextLinePos);
                    final kw = input.uSubstr(nextLinePos, wordEnd - nextLinePos);
                    // `is` and `not` also start prose ("not now", "is it?"), as they did before being keywords
                    if (kw != 'null' && kw != 'true' && kw != 'false' && kw != 'is' && kw != 'not' && KEYWORDS.exists(kw)) return null;
                }
                // Same column, looks like narrative text -> paragraph combining will merge -> proceed as unquoted
            } else if (!hasSameLineContent) {
                return null; // isValue + nothing after closing quote -> pure quoted string
            }
            // Fall through: treat as unquoted string (quote chars handled by inner loop)
        }

        // If we get here, we can start reading the unquoted string
        final start = makePosition();
        final buf = new loreline.TextUnits.TextUnitsBuf();
        final attachments = new Array<LStringAttachment>();

        final startLine = line;
        final startColumn = column;
        final startPos = pos;

        var escaped = false;
        var tagStart = -1;
        var tagIsClosing = false;
        var currentColumn = column;
        var currentLine = line;
        var valid = true;
        var hasContent = false;

        while (pos < length) {
            final c = input.uCharCodeAt(pos);
            final isSpace = isWhitespace(c);

            if (!hasContent) {
                if (!isSpace && tagStart == -1 && (c != "<".code || !allowTags)) {
                    hasContent = true;
                }
            }

            if (escaped) {
                buf.addChar("\\".code);
                buf.addChar(c);
                escaped = false;
                advance();
                currentColumn += 2;
            }
            else if (c == "\\".code) {
                escaped = true;
                advance();
            }
            else if (tagStart == -1 && isSpace && !hasContent && attachments.length == 0) {
                // Skip leading white spaces
                advance();
            }
            // Check for end of string conditions
            else if (tagStart == -1 && (c == "{".code)) {
                break;
            }
            // Check for line breaks, which end the string only if not followed by more
            // string content on the next non-empty line
            // Also check trailing comments //
            else if (tagStart == -1 && (c == "\n".code || c == "\r".code || (c == "/".code && pos < length - 1 && input.uCharCodeAt(pos+1) == "/".code))) {
                if (multilineIndent != -1) {
                    if (isContinuingMultilineText(pos, multilineIndent)) {
                        buf.addChar(c);
                        advance();
                        // CRLF
                        if (c == "\r".code && input.uCharCodeAt(pos) == "\n".code) {
                            buf.addChar("\n".code);
                            advance();
                        }
                        currentColumn = column;
                        currentLine = line;
                    }
                    else {
                        break;
                    }
                }
                else {
                    break;
                }
            }
            else if (tagStart == -1 && (c == "/".code && pos < length - 1 && input.uCharCodeAt(pos+1) == "*".code)) {
                // Skip multiline comment in unquoted string
                buf.addChar("/".code);
                buf.addChar("*".code);
                advance(2); // Process /*

                // Read until comment end
                var commentClosed = false;
                while (pos < length) {
                    if (input.uCharCodeAt(pos) == "*".code && pos + 1 < length && input.uCharCodeAt(pos + 1) == "/".code) {
                        buf.addChar("*".code);
                        buf.addChar("/".code);
                        advance(2); // Process */
                        commentClosed = true;
                        break;
                    }
                    buf.addChar(input.uCharCodeAt(pos));
                    advance();
                }

                currentColumn = column;
                currentLine = line;

                if (!commentClosed) {
                    error(I18n.text('Unterminated multiline comment'), false);
                }
            }
            // Check for trailing if. isIfStart only steps over spaces, tabs and
            // comments before the `i`: any other character can't start one
            else if (tagStart == -1 && !isValue && (c == "i".code || c == " ".code || c == "\t".code || c == "/".code) && isIfStart(pos)) {
                break;
            }
            // Check for arrow start
            else if (tagStart == -1 && c == "-".code && pos < length - 1 && input.uCharCodeAt(pos+1) == ">".code && isTransitionStart(pos)) {
                break;
            }
            else if (tagStart == -1 && isValue && (c == ",".code || c == "]".code || c == "}".code)) {
                break;
            }
            else if (allowTags && c == "<".code) {
                if (tagStart != -1) {
                    error(I18n.text('Unexpected < inside tag'), true);
                }
                final nextChar = pos + 1 < length ? input.uCharCodeAt(pos + 1) : 0;
                tagIsClosing = nextChar == "/".code;
                if (isTagStart(pos)) {
                    tagStart = buf.length;
                }
                buf.addChar(c);
                advance();
                currentColumn++;
            }
            else if (allowTags && c == ">".code) {
                buf.addChar(c);
                advance();
                currentColumn++;
                if (tagStart != -1) {
                    attachments.push(Tag(tagIsClosing, tagStart, buf.length - tagStart));
                    tagStart = -1;
                }
            }
            else if (tagStart == -1 && c == "#".code && !escaped) {
                // # in unquoted string: handle ## escape or break for hash comment
                final nextChar = pos + 1 < length ? input.uCharCodeAt(pos + 1) : 0;
                if (nextChar == "#".code) {
                    // ## escape: keep both in buffer, interpreter converts ## -> #
                    buf.addChar("#".code);
                    buf.addChar("#".code);
                    advance();
                    advance();
                    currentColumn += 2;
                }
                else if (isKeyStartAt(pos + 1)) {
                    // #identifier: break out, let main lexer handle as hash comment
                    break;
                }
                else {
                    buf.addChar(c);
                    advance();
                    currentColumn++;
                }
            }
            else if (c == "$".code && !escaped) {
                final interpStart = buf.length;
                final interpLine = currentLine;
                final interpColumn = currentColumn;
                final tokenStartPos = pos;

                try {
                    advance();
                    currentColumn++;

                    if (input.uCharCodeAt(pos) == "{".code) {
                        advance();
                        currentColumn++;

                        final interpPos = new Position(interpLine, interpColumn + 2, pos);
                        final tokens = readComplexInterpolation(interpPos);
                        final interpLength = pos - tokenStartPos;
                        attachments.push(Interpolation(true, tagStart != -1, tokens, interpStart, interpLength));

                        buf.add(input.uSubstr(tokenStartPos, interpLength));
                    }
                    else if (isNameStartAt(pos)) {
                        final interpPos = new Position(interpLine, interpColumn + 1, pos);
                        final tokens = readFieldAccessInterpolation(interpPos);
                        final interpLength = pos - tokenStartPos;
                        attachments.push(Interpolation(false, tagStart != -1, tokens, interpStart, interpLength));

                        buf.add(input.uSubstr(tokenStartPos, interpLength));
                    }
                    else if (input.uCharCodeAt(pos) == "$".code) {
                        buf.addChar("$".code);
                        buf.addChar("$".code);
                        advance();
                        currentColumn += 1;
                    }
                    else {
                        error(I18n.text("Expected name or { after $"), false);
                        final interpLength = pos - tokenStartPos;
                        attachments.push(Interpolation(false, tagStart != -1, [], interpStart, interpLength));

                        buf.add(input.uSubstr(tokenStartPos, interpLength));
                    }
                } catch (e:LexerError) {
                    if (e.pos == null) e.pos = new Position(interpLine, interpColumn, pos);
                    throw e;
                }

                currentColumn = interpColumn + (pos - tokenStartPos);
            }
            else {
                if (c == "\n".code) {
                    currentLine++;
                    currentColumn = 1;
                }
                else {
                    currentColumn++;
                }
                buf.addChar(c);
                advance();
            }
        }

        // If we found valid content, return the string token
        if (valid) {
            var content = buf.toString();
            final rawContentLength = content.uLength();
            content = content.rtrim();

            var contentLength = content.uLength();
            var rtrimmedOffset = (rawContentLength - contentLength);
            if (contentLength > 0 && hasNonSpecialChar(content) && (isValue ? (!isNumber(content) && content != 'null' && content != 'true' && content != 'false') : true)) {

                if (multilineIndent == -1 && !isAfterLabel && !inChoiceRoot()) {
                    // Look for more text to compose a paragraph
                    final savedLine = line;
                    final savedColumn = column;
                    final savedPos = pos;

                    skipWhitespaceAndComments(true);

                    final afterWhitespaceAndCommentsPos = pos;
                    if (column == startColumn) {
                        // Only valid if the indentation is identical
                        final followingText = tryReadUnquotedString();
                        if (followingText != null) {
                            final between = input.uSubstring(savedPos - rtrimmedOffset, afterWhitespaceAndCommentsPos);
                            switch followingText.type {
                                case LString(_, s_, attachments_):
                                    if (attachments_ != null) {
                                        for (attachment in attachments_) {
                                            switch attachment {
                                                case Interpolation(braces, inTag, expr, start, length):
                                                    attachments.push(
                                                        Interpolation(braces, inTag, expr, start + afterWhitespaceAndCommentsPos - startPos, length)
                                                    );
                                                case Tag(closing, start, length):
                                                    attachments.push(
                                                        Tag(closing, start + afterWhitespaceAndCommentsPos - startPos, length)
                                                    );
                                            }
                                        }
                                    }
                                    content += between;
                                    content += s_;
                                case _:
                            }
                            rtrimmedOffset = 0;
                            var n = pos - 1;
                            while (n >= 0 && (input.uCharCodeAt(n) == " ".code || input.uCharCodeAt(n) == "\t".code)) {
                                rtrimmedOffset++;
                                n--;
                            }
                        }
                        else {
                            line = savedLine;
                            column = savedColumn;
                            pos = savedPos;
                        }
                    }
                    else {
                        line = savedLine;
                        column = savedColumn;
                        pos = savedPos;
                    }
                }

                attachments.sort((a, b) -> compareAttachments(a, b));

                final token = makeToken(LString(
                    Unquoted, content,
                    attachments.length > 0 ? attachments : null
                ), start);
                token.pos.length -= rtrimmedOffset;

                return token;
            }

        }

        // Not matching an unquoted string, restore
        // position like before
        line = startLine;
        column = startColumn;
        pos = startPos;

        return null;
    }

    /**
     * Reads a string literal, handling escape sequences, interpolation, and tags.
     * @param stringStart Starting position of the string
     * @return String literal token
     * @throws LexerError if string is malformed or unterminated
     */
    function readString(stringStart:Position):Token {
        final quote = input.uCharCodeAt(pos); // " or `
        advance(); // Skip opening quote
        final buf = new loreline.TextUnits.TextUnitsBuf();
        final attachments = new Array<LStringAttachment>();
        var escaped = false;
        var tagStart = -1;
        var tagIsClosing = false;
        var currentColumn = stringStart.column + 1; // Add 1 for the opening quote
        var currentLine = stringStart.line;

        // By default, tags are not allowed unless inside beat content
        var allowTags = (parentBlockType() == KwBeat);

        while (pos < length) {
            final c = input.uCharCodeAt(pos);

            if (escaped) {
                buf.addChar("\\".code);
                buf.addChar(c);
                escaped = false;
                advance();
                currentColumn += 2;
            }
            else if (c == "\\".code) {
                escaped = true;
                advance();
            }
            else if (c == quote && tagStart == -1) {
                advance();
                attachments.sort((a, b) -> compareAttachments(a, b));

                return makeToken(LString(
                    quote == '`'.code ? Backticks : DoubleQuotes, buf.toString(),
                    attachments.length > 0 ? attachments : null
                ), stringStart);
            }
            else if (allowTags && c == "<".code) {
                if (tagStart != -1) {
                    error(I18n.text('Unexpected < inside tag'), true);
                }
                final nextChar = pos + 1 < length ? input.uCharCodeAt(pos + 1) : 0;
                tagIsClosing = nextChar == "/".code;
                if (isTagStart(pos)) {
                    tagStart = buf.length;
                }
                buf.addChar(c);
                advance();
                currentColumn++;
            }
            else if (c == ">".code) {
                buf.addChar(c);
                advance();
                currentColumn++;
                if (tagStart != -1) {
                    attachments.push(Tag(tagIsClosing, tagStart, buf.length - tagStart));
                    tagStart = -1;
                }
            }
            else if (c == "$".code && !escaped) {
                final interpStart = buf.length;
                final interpLine = currentLine;
                final interpColumn = currentColumn;
                final tokenStartPos = pos;

                try {
                    advance();
                    currentColumn++;

                    if (input.uCharCodeAt(pos) == "{".code) {
                        advance();
                        currentColumn++;

                        final interpPos = new Position(interpLine, interpColumn + 2, pos);
                        final tokens = readComplexInterpolation(interpPos);
                        final interpLength = pos - tokenStartPos;
                        attachments.push(Interpolation(true, tagStart != -1, tokens, interpStart, interpLength));

                        buf.add(input.uSubstr(tokenStartPos, interpLength));
                    }
                    else if (isNameStartAt(pos)) {
                        final interpPos = new Position(interpLine, interpColumn + 1, pos);
                        final tokens = readFieldAccessInterpolation(interpPos);
                        final interpLength = pos - tokenStartPos;
                        attachments.push(Interpolation(false, tagStart != -1, tokens, interpStart, interpLength));

                        buf.add(input.uSubstr(tokenStartPos, interpLength));
                    }
                    else if (input.uCharCodeAt(pos) == "$".code) {
                        buf.addChar("$".code);
                        buf.addChar("$".code);
                        advance();
                        currentColumn += 1;
                    }
                    else {
                        error(I18n.text("Expected name or { after $"), false);
                        final interpLength = pos - tokenStartPos;
                        attachments.push(Interpolation(false, tagStart != -1, [], interpStart, interpLength));

                        buf.add(input.uSubstr(tokenStartPos, interpLength));
                    }
                } catch (e:LexerError) {
                    if (e.pos == null) e.pos = new Position(interpLine, interpColumn, pos);
                    throw e;
                }

                currentColumn = interpColumn + (pos - tokenStartPos);
            }
            else {
                if (c == "\n".code) {
                    currentLine++;
                    currentColumn = 1;
                }
                else {
                    currentColumn++;
                }
                buf.addChar(c);
                advance();
            }
        }

        error(I18n.text('Unterminated string'), true);
        return null;
    }

    /**
     * Compares two string attachments by their starting position.
     * @param l First attachment
     * @param r Second attachment
     * @return Negative if l comes before r, positive if r comes before l, 0 if equal
     */
    static function compareAttachments(l:LStringAttachment, r:LStringAttachment):Int {
        final lStart = switch l {
            case Interpolation(_, _, _, start, _): start;
            case Tag(_, start, _): start;
        }
        final rStart = switch r {
            case Interpolation(_, _, _, start, _): start;
            case Tag(_, start, _): start;
        }
        return lStart - rStart;
    }

    /**
     * Reads a complex interpolation expression inside ${...}.
     * @param interpStart Starting position of the interpolation
     * @return Array of tokens making up the interpolation expression
     * @throws LexerError if interpolation is malformed or unterminated
     */
    function readComplexInterpolation(interpStart:Position):Tokens {
        strictExprs.push(Strict);

        final tokens = new Tokens();
        var braceLevel = 1;
        var currentColumn = interpStart.column;
        var currentLine = interpStart.line;

        while (pos < length && braceLevel > 0) {

            if (isQuoteChar(input.uCharCodeAt(pos))) {
                final stringPos = new Position(currentLine, currentColumn, pos);
                tokens.push(readString(stringPos));
                currentColumn += (pos - stringPos.offset);
                continue;
            }

            final token = nextToken();
            tokens.push(token);

            if (token.type == LineBreak) {
                currentLine++;
                currentColumn = 1;
            }
            else if (token.type == Indent || token.type == Unindent) {
                // Ignore
            }
            else {
                var tokenLength = switch (token.type) {
                    case Identifier(name): name.uLength();
                    case LString(q, s, _): s.uLength() + (q != Unquoted ? 2 : 0);
                    case LNumber(n): Std.string(n).uLength();
                    case _: 1;
                }
                currentColumn += tokenLength;
            }

            switch (token.type) {
                case LBrace: braceLevel++;
                case RBrace: braceLevel--;
                case _:
            }

            if (token.type == Eof) {
                error(I18n.text('Unterminated interpolation expression'), true);
            }
        }

        // Remove last closing brace
        tokens.pop();

        strictExprs.pop();

        return tokens;
    }

    /**
     * Reads a token with proper position tracking in a nested context.
     * @param startPos Starting position for position calculation
     * @return Token with adjusted position
     */
    function nextTokenWithPosition(startPos:Position):Token {
        final savedLine = line;
        final savedColumn = column;
        final savedPos = pos;

        final token = nextToken();
        final len = token.pos.length;

        final tokenOffset = pos - savedPos;
        token.pos = new Position(
            startPos.line,
            startPos.column + tokenOffset,
            startPos.offset + tokenOffset,
            len
        );

        line = savedLine;
        column = savedColumn;

        return token;
    }

    /**
     * Reads a simple field access interpolation (e.g. $foo.bar[baz].qux).
     * @param interpStart Starting position of the interpolation
     * @return Array of tokens making up the field access
     * @throws LexerError if field access is malformed
     */
    function readFieldAccessInterpolation(interpStart:Position):Tokens {
        strictExprs.push(Strict);

        final tokens = new Tokens();

        // Read initial identifier
        if (!isNameStartAt(pos)) {
            error(I18n.text('Expected name in field access'), true);
        }

        // Read identifier token
        final idStartPos = pos;
        advance(nameEnd(pos) - pos);
        final name = input.uSubstr(idStartPos, pos - idStartPos);
        final tokenType = KEYWORDS.exists(name) ? KEYWORDS.get(name) : Identifier(name);
        tokens.push(new Token(tokenType, new Position(interpStart.line, interpStart.column, idStartPos, pos - idStartPos)));

        // Keep reading field access, array access, function calls, and their combinations
        while (pos < length) {
            switch (input.uCharCodeAt(pos)) {
                case "[".code:
                    // Push the [ token
                    tokens.push(new Token(LBracket, new Position(line, column, pos, 1)));
                    advance();

                    // Enter array bracket expression mode
                    stack.push(Bracket);
                    strictExprs.push(Strict);

                    // Read tokens until closing bracket
                    var bracketLevel = 1;
                    while (pos < length && bracketLevel > 0) {
                        if (input.uCharCodeAt(pos) == "]".code) {
                            bracketLevel--;
                            if (bracketLevel == 0) {
                                tokens.push(new Token(RBracket, new Position(line, column, pos, 1)));
                                advance();
                                stack.pop();
                                strictExprs.pop();
                                break;
                            }
                        }
                        else if (input.uCharCodeAt(pos) == "[".code) {
                            bracketLevel++;
                        }

                        // Read next token within brackets
                        tokens.push(nextToken());
                    }

                    if (bracketLevel > 0) {
                        error(I18n.text('Unterminated array access in interpolation'), true);
                    }

                case "(".code:
                    // Push the ( token
                    tokens.push(new Token(LParen, new Position(line, column, pos, 1)));
                    advance();

                    // Enter function call expression mode
                    stack.push(Brace);
                    strictExprs.push(Strict);

                    // Read tokens until closing parenthesis
                    var parenLevel = 1;
                    while (pos < length && parenLevel > 0) {
                        if (input.uCharCodeAt(pos) == ")".code) {
                            parenLevel--;
                            if (parenLevel == 0) {
                                tokens.push(new Token(RParen, new Position(line, column, pos, 1)));
                                advance();
                                stack.pop();
                                strictExprs.pop();
                                break;
                            }
                        }
                        else if (input.uCharCodeAt(pos) == "(".code) {
                            parenLevel++;
                        }

                        if (input.uCharCodeAt(pos) == ",".code) {
                            tokens.push(new Token(Comma, new Position(line, column, pos, 1)));
                            advance();
                        }
                        else {
                            // Read next token within parentheses
                            tokens.push(nextToken());
                        }
                    }

                    if (parenLevel > 0) {
                        error(I18n.text('Unterminated function call in interpolation'), true);
                    }

                case ".".code if (pos + 1 < length && isNameStartAt(pos + 1)):
                    tokens.push(new Token(Dot, new Position(line, column, pos, 1)));
                    advance();

                    // Read the identifier after the dot
                    final idStartPos = pos;
                    advance(nameEnd(pos) - pos);
                    final name = input.uSubstr(idStartPos, pos - idStartPos);
                    final tokenType = KEYWORDS.exists(name) ? KEYWORDS.get(name) : Identifier(name);
                    tokens.push(new Token(tokenType, new Position(line, column - (pos - idStartPos), idStartPos)));

                case _:
                    break;
            }
        }

        strictExprs.pop();
        return tokens;
    }

    /**
     * Reads an identifier token in a string interpolation context.
     * @param stringStart Starting position for position calculation
     * @return Identifier token
     */
    function readIdentifierTokenInInterpolation(stringStart:Position):Token {
        final startPos = makePositionRelativeTo(stringStart);
        final startOffset = pos;

        advance(nameEnd(pos) - pos);

        final name = input.uSubstr(startOffset, pos - startOffset);
        final tokenType = mergeIsNot(KEYWORDS.exists(name) ? KEYWORDS.get(name) : Identifier(name));
        return new Token(
            tokenType,
            startPos
        );
    }

    /**
     * Makes position relative to the given string start position.
     * @param stringStart Starting position for calculation
     * @return Position object relative to string start
     */
    function makePositionRelativeTo(stringStart:Position):Position {
        var line = stringStart.line;
        var column = stringStart.column;
        var i = stringStart.offset;

        while (i < pos) {
            if (input.uCharCodeAt(i) == "\n".code) {
                line++;
                column = 1;
            }
            else {
                column++;
            }
            i++;
        }

        return new Position(line, column, pos, stringStart.length);
    }

    /**
     * Reads a single-line comment.
     * @return Comment token
     */
    function readLineComment():Token {
        final start = makePosition();
        advance(2);
        final contentStart = pos;

        while (pos < length) {
            final c = input.uCharCodeAt(pos);
            if (c == "\n".code || c == "\r".code) break;
            advance();
        }

        return makeToken(CommentLine(input.uSubstr(contentStart, pos - contentStart)), start);
    }

    /**
     * Reads a multi-line comment, handling nested comments.
     * @return Comment token
     * @throws LexerError if comment is unterminated
     */
    function readMultiLineComment():Token {
        final start = makePosition();
        advance(2);
        final contentStart = pos;
        var nestLevel = 1;

        while (pos < length && nestLevel > 0) {
            if (input.uCharCodeAt(pos) == "*".code && peek() == "/".code) {
                nestLevel--;
                if (nestLevel == 0) {
                    final content = input.uSubstr(contentStart, pos - contentStart);
                    advance(2);
                    return makeToken(CommentMultiLine(content), start);
                }
                advance(2);
            }
            else if (input.uCharCodeAt(pos) == "/".code && peek() == "*".code) {
                nestLevel++;
                advance(2);
            }
            else {
                advance();
            }
        }

        error(I18n.text('Unterminated multiline comment'), true);
        return null;
    }

    /**
     * Reads a hash comment (#identifier...).
     * Similar to readLineComment but starts with # instead of //.
     * @return Hash comment token
     */
    function readHashComment():Token {
        final start = makePosition();
        advance(); // Skip #
        final contentStart = pos;

        // Only allow tag-syntax chars: identifier chars and dashes
        while (pos < length) {
            if (isNamePartAt(pos)) {
                advance(unitsAt(pos));
            }
            else if (input.uCharCodeAt(pos) == "-".code) {
                advance();
            }
            else break;
        }

        return makeToken(CommentHash(input.uSubstr(contentStart, pos - contentStart)), start);
    }

    /**
     * Reads a numeric literal.
     * @return Number token
     */
    function readNumber():Token {
        final start = makePosition();
        final startPos = pos;

        while (pos < length && isDigit(input.uCharCodeAt(pos))) {
            advance();
        }

        if (pos < length && input.uCharCodeAt(pos) == ".".code && pos + 1 < length && isDigit(input.uCharCodeAt(pos + 1))) {
            advance();
            while (pos < length && isDigit(input.uCharCodeAt(pos))) advance();
        }

        final token = makeToken(LNumber(Std.parseFloat(input.uSubstr(startPos, pos - startPos))), start);
        return token;
    }

    /**
     * `is` followed by `not` (spaces or tabs in between) is a single operator,
     * `!=`, as in Python: reads the `not` too and returns `OpNotEquals`. To compare
     * with a negation, a script writes `a is (not b)` or `a == not b`.
     * @param tokenType Token type of the word just read
     * @return The token type to use
     */
    function mergeIsNot(tokenType:TokenType):TokenType {
        switch tokenType {
            case OpEquals(true):
                final end = wordEnd(skipSpacesAndTabs(pos), 'not');
                if (end != -1) {
                    while (pos < end) advance();
                    return OpNotEquals(true);
                }
            case _:
        }
        return tokenType;
    }

    /**
     * @return The position after `word` if the input has that whole word at `p`
     * (not followed by an identifier character), or -1
     */
    @:noDebug
    function wordEnd(p:Int, word:String):Int {
        final end = p + word.length;
        if (end > length) return -1;
        for (i in 0...word.length) {
            if (input.uCharCodeAt(p + i) != word.uCharCodeAt(i)) return -1;
        }
        if (end < length && isNamePartAt(end)) return -1;
        return end;
    }

    @:noDebug
    function skipSpacesAndTabs(p:Int):Int {
        while (p < length && (input.uCharCodeAt(p) == " ".code || input.uCharCodeAt(p) == "\t".code)) p++;
        return p;
    }

    /**
     * Reads an identifier or keyword.
     * @return Identifier or keyword token
     */
    function readIdentifier():Token {
        final start = makePosition();
        final startPos = pos;

        advance(nameEnd(pos) - pos);

        final word = input.uSubstr(startPos, pos - startPos);

        if (word == 'function') {
            return readFunction(start);
        }

        var tokenType = KEYWORDS.exists(word) ? KEYWORDS.get(word) : Identifier(word);

        // `when` is a keyword only where it opens a block
        if (word == 'when' && isWhenStart(startPos)) {
            tokenType = KwWhen;
        }

        // `metadata` is a keyword only where it opens a block at the top level
        if (word == 'metadata' && isMetadataStart(startPos)) {
            tokenType = KwMetadata;
        }

        // `public` is a keyword only right before `beat`
        if (word == 'public' && isPublicBeatStart(pos)) {
            tokenType = KwPublic;
        }

        // Alternative keywords (sequence, cycle, once, pick, shuffle) and the word
        // operators is / not are context-sensitive: after a dot they become
        // identifiers (e.g. items.pick(), items.shuffle(), result.is)
        if (previous != null && previous.type == Dot) {
            switch tokenType {
                case KwSequence | KwCycle | KwOnce | KwPick | KwShuffle | OpEquals(true) | OpNot(true):
                    tokenType = Identifier(word);
                case _:
            }
        }

        // After `when`, a word is the name of a strategy: `when pick` is not a pick alternative
        if (previous != null && previous.type == KwWhen && previous.pos.line == start.line) {
            tokenType = Identifier(word);
        }

        tokenType = mergeIsNot(tokenType);

        return makeToken(
            tokenType,
            start
        );
    }

    function readFunction(start:Position):Token {
        skipWhitespaceAndComments();

        // Evaluate min indentation
        final minIndent = start.column; // Column is 1-based, so column 0 will mean min indent 1

        // Read function name if present
        var name:Null<String> = null;
        if (isNameStartAt(pos)) {
            final nameStart = pos;
            advance(nameEnd(pos) - pos);
            name = input.uSubstr(nameStart, pos - nameStart);
        }

        skipWhitespaceAndComments();

        // Read parameters
        if (pos >= length || input.uCharCodeAt(pos) != "(".code) {
            // A character that has no place here, such as a non-breaking space
            // that looks like a regular one, is named where it is
            if (pos < length && codeAt(pos) >= 0x80 && !isNameStartAt(pos)) {
                error(Identifiers.unexpectedCharacterMessage(codeAt(pos)), true, new Position(line, column, pos, unitsAt(pos)));
            }
            error(I18n.text('Expected opening parenthesis after function name'), true);
        }

        // Extract the arguments
        var parenLevel = 0;
        var args:Array<String> = [];

        // Skip the opening (
        advance();
        parenLevel = 1;

        var currentArg = new TextUnitsBuf();
        while (pos < length && parenLevel > 0) {
            final c = input.uCharCodeAt(pos);

            // Handle nested parentheses
            if (c == "/".code) {
                final prevPos = pos;
                skipWhitespaceAndComments();
                if (pos == prevPos) {
                    advance();
                    error(I18n.text('Invalid character "/"'), false);
                }
            }
            else if (c == "(".code) {
                parenLevel++;
                currentArg.addChar(c);
                advance();

                skipWhitespaceAndComments();
            }
            else if (c == ")".code) {
                parenLevel--;
                if (parenLevel > 0) {
                    currentArg.addChar(c);
                } else {
                    // End of arguments, add the last argument if not empty
                    var argStr = currentArg.toString().trim();
                    if (argStr.length > 0) {
                        args.push(argStr);
                    }
                }
                advance();

                skipWhitespaceAndComments();
            }
            else if (c == ",".code && parenLevel == 1) {
                // Argument separator at top level
                var argStr = currentArg.toString().trim();
                if (argStr.length > 0) {
                    args.push(argStr);
                }
                currentArg = new TextUnitsBuf();
                advance();

                skipWhitespaceAndComments();
            }
            else {
                currentArg.addChar(c);
                advance();
            }
        }

        if (parenLevel > 0) {
            error(I18n.text('Unclosed parentheses in function declaration'), false);
        }

        skipWhitespaceAndComments();

        // Check if using braces or indentation
        final usesBraces = pos < length && input.uCharCodeAt(pos) == "{".code;

        var lastLineBreakPos = pos;
        var lastLineBreakLine = line;
        var lastLineBreakColumn = column;

        if (usesBraces) {
            // Brace-delimited function body
            advance(); // Skip opening brace
            var braceLevel = 1;

            while (pos < length && braceLevel > 0) {
                final c = input.uCharCodeAt(pos);

                // Handle string literals (skipQuotedString skips the opening quote itself)
                if (c == "\"".code) {
                    skipQuotedString();
                    continue;
                }

                // Handle normal brace counting
                if (c == "{".code) braceLevel++;
                else if (c == "}".code) braceLevel--;

                advance();
            }

            if (braceLevel > 0) {
                error(I18n.text('Unclosed braces in function body'), false);
            }

            // The body ends at the closing brace: what follows it is tokenized
            lastLineBreakPos = pos;
            lastLineBreakLine = line;
            lastLineBreakColumn = column;
        }
        else {
            // Indentation-delimited function body
            var functionIndentLevel = -1;
            var currentLine = true;

            // Skip to next line to start indent-based parsing
            while (pos < length) {
                final c = input.uCharCodeAt(pos);
                if (c == "\n".code || c == "\r".code) {
                    lastLineBreakPos = pos;
                    lastLineBreakLine = line;
                    lastLineBreakColumn = column;
                    advance();
                    currentLine = true;
                    break;
                }
                advance();
            }

            // Read until the indentation level decreases
            while (pos < length) {
                if (currentLine) {
                    // Count indentation level
                    var indent = 0;
                    final indentStart = pos;

                    while (pos < length) {
                        final c = input.uCharCodeAt(pos);
                        if (c == " ".code) indent++;
                        else if (c == "\t".code) indent++;
                        else break;
                        advance();
                    }

                    // If this is the first line, record the indent level
                    if (functionIndentLevel == -1 && pos < length && input.uCharCodeAt(pos) != "\n".code && input.uCharCodeAt(pos) != "\r".code) {
                        functionIndentLevel = indent;

                        // Check this is indented enough
                        if (functionIndentLevel < minIndent) {
                            pos = indentStart;
                            break;
                        }
                    }
                    // Check if we are done (dedent or empty line at lower indentation)
                    else if (functionIndentLevel != -1 && indent < functionIndentLevel &&
                            (pos >= length || (input.uCharCodeAt(pos) != "\n".code && input.uCharCodeAt(pos) != "\r".code))) {
                        // Rewind position to the start of this line
                        pos = indentStart;
                        break;
                    }

                    currentLine = false;
                }

                final c = input.uCharCodeAt(pos);

                // Handle string literals
                if (c == "\"".code) {
                    skipQuotedString();
                    continue;
                }

                // Check for newline to reset line processing
                if (c == "\n".code || c == "\r".code) {
                    lastLineBreakPos = pos;
                    lastLineBreakLine = line;
                    lastLineBreakColumn = column;
                    currentLine = true;
                }

                advance();
            }
        }

        // Keep last line break after function body so that it is tokenized
        pos = lastLineBreakPos;
        line = lastLineBreakLine;
        column = lastLineBreakColumn;

        // Extract the function code from the original input
        final bodyEnd = pos;
        var code = input.uSubstr(start.offset, bodyEnd - start.offset).rtrim();

        // A function without body is implemented by the host. A braced body can
        // fit on a single line.
        final external = !usesBraces && (code.uIndexOf("\n") == -1);
        if (!external) {
            code = code + "\n";
        }

        // Create token with the function code
        final token = makeToken(Function(name, args, code, external), start);
        token.pos.length = code.uLength();
        return token;
    }

    function skipQuotedString():Void {
        var escaped = false;

        advance(); // Skip opening quote

        while (pos < length) {
            final c = input.uCharCodeAt(pos);

            if (escaped) {
                // Handle escape sequence
                escaped = false;
                advance();
            }
            else if (c == "\\".code) {
                // Start of escape sequence
                escaped = true;
                advance();
            }
            else if (c == "\"".code) {
                // End of string
                advance(); // Skip closing quote
                break;
            }
            else if (c == "$".code && pos + 1 < length) {
                // Handle string interpolation
                advance(); // Skip $

                if (pos < length && input.uCharCodeAt(pos) == "{".code) {
                    // Complex interpolation ${...}
                    advance(); // Skip {

                    // Parse interpolation expression with proper nesting
                    var interpBraceLevel = 1;

                    while (pos < length && interpBraceLevel > 0) {
                        final ic = input.uCharCodeAt(pos);

                        if (ic == "\"".code) {
                            // Handle nested strings within interpolation
                            skipQuotedString(); // Recursively parse the nested string
                            continue;
                        }
                        else if (ic == "{".code) {
                            interpBraceLevel++;
                        }
                        else if (ic == "}".code) {
                            interpBraceLevel--;
                        }

                        if (interpBraceLevel > 0 || ic != "}".code) {
                            advance();
                        } else {
                            advance(); // Skip closing }
                            break;
                        }
                    }
                }
                else if (isNameStartAt(pos)) {
                    // Simple identifier interpolation $identifier
                    advance(nameEnd(pos) - pos);
                }
            }
            else {
                advance();
            }
        }
    }

    /**
     * Creates a new position at the current location.
     * @return Position object
     */
    inline function makePosition():Position {
        return new Position(startLine, startColumn, pos);
    }

    /**
     * Creates a new token with the given type and optional position.
     * @param type Token type
     * @param position Optional position (defaults to current position)
     * @return Created token
     */
    inline function makeToken(type:TokenType, ?position:Position):Token {
        if (position == null) position = makePosition();
        position.length = pos - position.offset;
        final token = new Token(type, position);
        previous = token;
        return token;
    }

    /**
     * Advances the lexer position by the given number of characters.
     * @param count Number of characters to advance (default 1)
     */
    inline function advance(count:Int = 1) {
        for (_ in 0...count) {
            if (pos >= length) break;
            if (input.uCharCodeAt(pos) == "\n".code) {
                line++;
                column = 1;
            }
            else {
                column++;
            }
            pos++;
        }
    }

    /**
     * Looks ahead in the input without advancing the position.
     * @param offset Number of characters to look ahead (default 1)
     * @return Character code at the offset position, or 0 if beyond input length
     */
    inline function peek(offset:Int = 1):Int {
        return pos + offset < length ? input.uCharCodeAt(pos + offset) : 0;
    }

    /**
     * Creates and throws a lexer error.
     * @param message Error message
     * @param at Where the error is, the current position by default
     * @throws LexerError with the given message and position
     */
    function error(text:loreline.i18n.I18nText, fatal:Bool, ?at:Position):LexerError {
        final err = LexerError.of(text, at != null ? at : makePosition());
        if (errors == null) {
            errors = [];
        }
        errors.push(err);
        if (fatal) {
            throw err;
        }
        return err;
    }

    /**
     * Gets the array of lexing errors encountered.
     * @return Array of LexerError objects
     */
    public function getErrors():Array<LexerError> {
        if (errors == null) errors = [];
        return errors;
    }

    /**
     * Skips whitespace characters (space and tab).
     */
    @:noDebug
    function skipWhitespace() {
        while (pos < length) {
            switch (input.uCharCodeAt(pos)) {
                case " ".code | "\t".code:
                    advance();
                case _:
                    return;
            }
        }
    }

    /**
     * Checks if a character is a digit (0-9).
     * @param c Character code to check
     * @* @return Whether the character is a digit
     */
    inline function isDigit(c:Int):Bool {
        return c >= "0".code && c <= "9".code;
    }

    /**
     * The whole character at the given position, a surrogate pair or UTF-8 bytes
     * read as one (see Identifiers), or -1 past the end.
     */
    inline function codeAt(pos:Int):Int {
        return Chars.codeAt(input, pos);
    }

    /**
     * How many units the character at the given position takes.
     */
    inline function unitsAt(pos:Int):Int {
        return Chars.unitsAt(input, pos);
    }

    /**
     * Whether a name (letters of any language, `_` or an emoji) starts at the given position.
     */
    inline function isNameStartAt(pos:Int):Bool {
        return Identifiers.isStart(Chars.codeAt(input, pos));
    }

    /**
     * Whether the character at the given position can be part of a name.
     */
    inline function isNamePartAt(pos:Int):Bool {
        return Identifiers.isPart(Chars.codeAt(input, pos));
    }

    /**
     * Where the name parts starting at the given position end (the position itself
     * if there is none).
     */
    inline function nameEnd(pos:Int):Int {
        return Identifiers.nameEnd(input, pos);
    }

    /**
     * Whether a translation key (`#key`) can start at the given position, right
     * after the `#`: a name start, a digit or a dash. A mark such as the emoji
     * selector of a keycap (`#️⃣`) can't, so the keycap stays text.
     */
    inline function isKeyStartAt(pos:Int):Bool {
        final c = codeAt(pos);
        return Identifiers.isStart(c) || isDigit(c) || c == "-".code;
    }

    /**
     * Whether a character outside ASCII has no case: a Chinese or Japanese letter, an emoji...
     */
    inline function isUncased(c:Int):Bool {
        return c >= 0x80 && !Identifiers.isLowerCase(c) && !Identifiers.isUpperCase(c);
    }

}