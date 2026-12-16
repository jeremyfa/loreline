package loreline.cli;

import haxe.CallStack.StackItem;
import haxe.CallStack;
import haxe.Json;
import haxe.io.Path;
import loreline.AstUtils;
import loreline.Error;
import loreline.Ifid;
import loreline.Interpreter;
import loreline.Lens;
import loreline.test.TestCase;
import loreline.test.TestRunner;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;

using StringTools;
using loreline.TextUnits;
using loreline.cli.CliColors;

enum CliCommand {

    PLAY;

    JSON;

}

@:structInit
class CliOptions {

}

class Cli {

    public static function main() {
        new Cli();
    }

    public static function lorelineVersion():String {
        #if !cppia
        static final fullVersion = '${CliMacros.lorelineVersion()}-${CliMacros.gitCommitShortHash()}';
        return fullVersion;
        #else
        return null;
        #end
    }

    var errorInStdOut:Bool = false;

    var typeDelay:Float = 0.005;

    var sentenceDelay:Float = 0.2;

    var showDisabled:Bool = false;

    /** Whether `test` also runs the programmatic suites of the Loreline repository */
    var internalTests:Bool = false;

    var lastCharacter:String = null;

    var loadedSave:Bool = false;

    var hasFailedTest:Bool = false;

    var passCount:Int = 0;

    var failCount:Int = 0;

    function new() {

        #if loreline_debug_interpreter
        Interpreter.debug = (message, ?pos) -> {
            haxe.Log.trace(message.magenta(), pos);
            print('');
        };
        #end

        final args = [].concat(Sys.args());

        #if neko
        if (args.length > 0 && FileSystem.exists(args[args.length-1]) && FileSystem.isDirectory(args[args.length-1])) {
            Sys.setCwd(args.pop());
        }
        #end

        var i = 2;
        while (i < args.length) {
            if (args[i] == '--show-disabled') {
                showDisabled = true;
                args.splice(i, 1);
            }
            else if (args[i] == '--internal') {
                internalTests = true;
                args.splice(i, 1);
            }
            else {
                i++;
            }
        }

        if (args.length >= 1) {
            switch args[0] {

                case 'version':
                    print('v' + lorelineVersion());

                case 'play':
                    if (args.length >= 2)
                        play(args[1]);
                    else
                        fail('Missing file argument');

                case 'json':
                    if (args.length >= 2)
                        json(args[1]);
                    else
                        fail('Missing file argument');

                case 'ast':
                    if (args.length >= 2)
                        ast(args[1]);
                    else
                        fail('Missing file argument');

                case 'test':
                    if (args.length >= 2)
                        test(args[1]);
                    else
                        fail('Missing path argument');

                case 'test-cli':
                    if (args.length >= 2)
                        testCli(args[1]);
                    else
                        fail('Missing path argument');

                case 'test-lsp':
                    if (args.length >= 2)
                        testLsp(args[1]);
                    else
                        fail('Missing path argument');

                case 'format':
                    if (args.length >= 2)
                        format(args[1]);
                    else
                        fail('Missing file argument');

                case 'translate':
                    if (args.length >= 2)
                        translate(args[1], args);
                    else
                        fail('Missing file argument');

                case 'migrate-quotes':
                    if (args.length >= 2)
                        migrateQuotes(args[1]);
                    else
                        fail('Missing file argument');

                case 'lsp':
                    lsp(args.slice(1));

                case 'ifid':
                    ifid(args.slice(1));

                case 'benchmark':
                    if (args.length >= 2)
                        benchmark(args[1], args.length >= 3 ? (Std.parseInt(args[2]) ?? 1000) : 1000);
                    else
                        fail('Missing file argument');

                case 'benchmark-when':
                    benchmarkWhen(args.slice(1));

                case _:
                    help();
            }
        }
        else {
            help();
        }

    }

    /**
     * `loreline ifid`: prints a new IFID. With a story, writes it in the
     * metadata block of the story, or the IFID given after the file, which
     * keeps the IFID a story already has elsewhere.
     */
    function ifid(args:Array<String>) {

        final value = args.length >= 2 ? args[1] : Ifid.generate();
        if (!Ifid.isValid(value)) {
            fail('$value is not a valid IFID: it takes 8 to 63 digits, capital letters and hyphens');
        }

        if (args.length == 0) {
            print(value);
            return;
        }

        final file = args[0];
        if (!FileSystem.exists(file) || FileSystem.isDirectory(file)) {
            fail('Invalid file: $file');
        }
        File.saveContent(file, Ifid.write(File.getContent(file), value));
        print(value);

    }

    /**
     * The language server from the command line: without arguments, a server on
     * stdin/stdout (messages framed with Content-Length headers), otherwise one
     * request on a file, whose JSON result is printed.
     */
    function lsp(args:Array<String>) {

        if (args.length == 0) {
            lspStdio();
            return;
        }

        final command = args[0];
        if (args.length < 2) {
            fail('Missing file argument');
        }
        final file = args[1];
        if (!FileSystem.exists(file)) {
            fail('File not found: $file', file);
        }

        final uri = fileUri(FileSystem.absolutePath(file));
        final textDocument = { uri: uri };

        final position = () -> {
            if (args.length < 3) fail('Missing line:column argument');
            final parts = args[2].split(':');
            final line = Std.parseInt(parts[0]);
            final column = parts.length > 1 ? Std.parseInt(parts[1]) : 1;
            if (line == null || column == null || line < 1 || column < 1) {
                fail('Invalid position: ${args[2]}, expected line:column starting at 1');
            }
            // Written like in an editor, from 1; the protocol counts from 0
            return { line: line - 1, character: column - 1 };
        };

        var method:String = null;
        var params:Dynamic = null;
        switch command {
            case 'definition' | 'hover':
                method = 'textDocument/' + command;
                params = { textDocument: textDocument, position: position() };
            case 'completion':
                // Invoked, like Ctrl+Space in an editor
                method = 'textDocument/completion';
                params = { textDocument: textDocument, position: position(), context: { triggerKind: 1 } };
            case 'symbols':
                method = 'textDocument/documentSymbol';
                params = { textDocument: textDocument };
            case 'format':
                method = 'textDocument/formatting';
                params = { textDocument: textDocument, options: { tabSize: 2, insertSpaces: true } };
            case 'diagnostics':
                method = null;
            case 'request':
                if (args.length < 3) fail('Missing method argument');
                method = args[2];
                params = args.length >= 4 ? Json.parse(args[3]) : {};
                if (!Reflect.hasField(params, 'textDocument')) {
                    Reflect.setField(params, 'textDocument', textDocument);
                }
            case _:
                fail('Unknown lsp command: $command');
        }

        final server = new loreline.lsp.Server();
        var diagnostics:Dynamic = [];
        server.onLog = (message, ?pos) -> Sys.stderr().writeString(Std.string(message) + '\n');
        server.onNotification = notification -> {
            if (notification.method == 'textDocument/publishDiagnostics') {
                final notified:Dynamic = notification.params;
                if (notified.uri == uri) diagnostics = notified.diagnostics;
            }
        };

        final send = (message:Dynamic) -> server.handleMessageSync(message);
        send({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { capabilities: {} } });
        send({ jsonrpc: '2.0', method: 'initialized', params: {} });
        send({ jsonrpc: '2.0', method: 'textDocument/didOpen', params: {
            textDocument: { uri: uri, languageId: 'loreline', version: 1, text: File.getContent(file) }
        }});

        if (method == null) {
            print(Json.stringify(diagnostics, null, '  '));
            return;
        }

        final response = send({ jsonrpc: '2.0', id: 2, method: method, params: params });
        if (response == null) {
            fail('No response to $method');
        }
        if (response.error != null) {
            fail('$method failed: ' + response.error.message);
        }
        print(Json.stringify(response.result, null, '  '));

    }

    /**
     * Language server on stdin/stdout. Messages in both directions are JSON with
     * a Content-Length header (a count of bytes). Logs go to stderr so that they
     * don't break the stream.
     */
    function lspStdio() {

        final stdin = Sys.stdin();
        final stdout = Sys.stdout();

        final write = (message:Dynamic) -> {
            if (message == null) return;
            final body = haxe.io.Bytes.ofString(Json.stringify(message));
            stdout.writeString('Content-Length: ${body.length}\r\n\r\n');
            stdout.write(body);
            stdout.flush();
        };

        final server = new loreline.lsp.Server();
        server.onLog = (message, ?pos) -> Sys.stderr().writeString(Std.string(message) + '\n');
        server.onNotification = notification -> write(notification);

        while (true) {
            var length = -1;
            try {
                // Headers, until an empty line
                while (true) {
                    final line = stdin.readLine().trim();
                    if (line.length == 0) {
                        if (length >= 0) break;
                        continue;
                    }
                    final colon = line.indexOf(':');
                    if (colon > 0 && line.substr(0, colon).trim().toLowerCase() == 'content-length') {
                        length = Std.parseInt(line.substr(colon + 1).trim());
                    }
                }
                final body = stdin.read(length).toString();
                server.handleMessage(Json.parse(body), response -> write(response));
            }
            catch (e:haxe.io.Eof) {
                break;
            }
        }

    }

    /**
     * The file URI of an absolute path, with each segment percent-encoded
     * (`file:///C:/...` for a Windows drive).
     */
    static function fileUri(path:String):String {
        final normalized = Path.normalize(path);
        final segments = [for (segment in normalized.split('/')) segment.length == 2 && segment.charAt(1) == ':' ? segment : StringTools.urlEncode(segment)];
        final encoded = segments.join('/');
        return 'file://' + (encoded.startsWith('/') ? '' : '/') + encoded;
    }

    function help() {

        print("  _                _ _            ".green());
        print((" | | ___  _ __ ___| (_)_ __   ___   v" + lorelineVersion()).green());
        print(" | |/ _ \\| '__/ _ \\ | | '_ \\ / _ \\".green());
        print(" | | (_) | | |  __/ | | | | |  __/".green());
        print(" |_|\\___/|_|  \\___|_|_|_| |_|\\___|".green());
        print("");
        print(" " + "USAGE".bold());
        print(" loreline " + "[".gray() + "play" + "|".gray() + "json" + "|".gray() + "ast" + "|".gray() + "format" + "|".gray() + "translate" + "|".gray() + "benchmark" + "]".gray() + " " + "story.lor".underline());
        print("");
        print(" " + "test".bold() + " " + "story.lor".underline() + "|".gray() + "folder".underline() + "  run the test cases written in the stories");
        print(" " + "version".bold() + "  print the version of loreline");
        print(" " + "migrate-quotes".bold() + " " + "story.lor".underline() + "  write the text between double quotes of the story and its imports between backticks, to show it as before 0.13");
        print(" " + "benchmark".bold() + " " + "story.lor".underline() + " " + "[iterations]".gray() + "  compare source parsing vs fromJson (AST cache) speed");
        print(" " + "benchmark-when".bold() + " " + "[--variant all]".gray() + " " + "[--concepts N]".gray() + " " + "[--picks N]".gray() + " " + "[--prepare]".gray() + "  measure when blocks on a generated bark system");
        print(" " + "ifid".bold() + "  print a new IFID, the identifier of a story for the Treaty of Babel");
        print(" " + "ifid".bold() + " " + "story.lor".underline() + " " + "[ifid]".gray() + "  write a new IFID, or the one given, in the metadata block of the story");
        print(" " + "lsp".bold() + "  run the language server on stdin/stdout");
        print(" " + "lsp".bold() + " " + "[".gray() + "definition" + "|".gray() + "hover" + "|".gray() + "completion" + "]".gray() + " " + "story.lor".underline() + " " + "line:column".underline() + "  send one request, print its JSON result");
        print(" " + "lsp".bold() + " " + "[".gray() + "symbols" + "|".gray() + "format" + "|".gray() + "diagnostics" + "]".gray() + " " + "story.lor".underline());
        print(" " + "lsp request".bold() + " " + "story.lor".underline() + " " + "method".underline() + " " + "[params]".gray() + "  any request, params as JSON (textDocument is added)");
        print("");

    }

    function handleFile(path:String, cb:(content:String)->Void) {
        // Pass null for missing files (the contract Imports.resolve and
        // Loreline.loadLocale both expect). loadLocale silently skips
        // missing translation files; the parser surfaces missing imports
        // as a parse error.
        if (FileSystem.exists(path) && !FileSystem.isDirectory(path)) {
            cb(File.getContent(path));
        } else {
            cb(null);
        }
    }

    function json(file:String) {

        if (!FileSystem.exists(file) || FileSystem.isDirectory(file)) {
            fail('Invalid file: $file');
        }

        try {
            final content = File.getContent(file);
            final script = Loreline.parse(content, file, handleFile);
            print(Json.stringify(script.toJson(), null, '  '));
        }
        catch (e:Any) {
            #if debug
            if (e is Error) {
                printStackTrace(false, (e:Error).stack);
                error((e:Error).toString());
            }
            else {
                printStackTrace(false, CallStack.exceptionStack());
            }
            #end
            fail(e, file);
        }

    }

    function ast(file:String) {

        if (!FileSystem.exists(file) || FileSystem.isDirectory(file)) {
            fail('Invalid file: $file');
        }

        try {
            final content = File.getContent(file);
            final script = Loreline.parse(content, file, handleFile);
            print(new AstPrinter().print(script));
        }
        catch (e:Any) {
            #if debug
            if (e is Error) {
                printStackTrace(false, (e:Error).stack);
                error((e:Error).toString());
            }
            else {
                printStackTrace(false, CallStack.exceptionStack());
            }
            #end
            fail(e, file);
        }

    }

    /**
     * Plays a generated bark system and prints the cost of its `when` picks.
     */
    function benchmarkWhen(args:Array<String>) {

        if (!loreline.test.WhenBenchmark.runFromArgs(args, print)) {
            fail('Usage: ' + loreline.test.WhenBenchmark.USAGE);
        }

    }

    function benchmark(file:String, iterations:Int) {

        if (!FileSystem.exists(file) || FileSystem.isDirectory(file)) {
            fail('Invalid file: $file');
        }

        try {
            final content = File.getContent(file);

            // Warm up once and capture the JSON form of the parsed AST.
            final warmScript = Loreline.parse(content, file, handleFile);
            final jsonStr = Json.stringify(warmScript.toJson());

            // Settle caches before timing.
            for (_ in 0...3) {
                Loreline.parse(content, file, handleFile);
                Script.fromJson(Json.parse(jsonStr));
            }

            // Source parsing: the cold-load path (lexer + parser).
            var t = haxe.Timer.stamp();
            for (_ in 0...iterations) {
                Loreline.parse(content, file, handleFile);
            }
            final parseTime = haxe.Timer.stamp() - t;

            // JSON text decoding alone (string to Dynamic).
            t = haxe.Timer.stamp();
            for (_ in 0...iterations) {
                Json.parse(jsonStr);
            }
            final jsonParseTime = haxe.Timer.stamp() - t;

            // Full warm-load path (string to Dynamic to AST).
            t = haxe.Timer.stamp();
            for (_ in 0...iterations) {
                Script.fromJson(Json.parse(jsonStr));
            }
            final fromJsonTime = haxe.Timer.stamp() - t;

            // AST reconstruction alone (Dynamic to AST), pre-decoded object.
            final decoded = Json.parse(jsonStr);
            t = haxe.Timer.stamp();
            for (_ in 0...iterations) {
                Script.fromJson(decoded);
            }
            final reconstructTime = haxe.Timer.stamp() - t;

            function fmt(v:Float):String {
                return Std.string(Math.round(v * 10000) / 10000);
            }
            function perIter(total:Float):Float {
                return total / iterations * 1000.0;
            }

            print('Benchmark: $file');
            print('  source size:  ${content.length} bytes');
            print('  JSON size:    ${jsonStr.length} bytes');
            print('  iterations:   $iterations');
            print('');
            print('  parse (source)         total ${fmt(parseTime * 1000)} ms   per-iter ${fmt(perIter(parseTime))} ms');
            print('  fromJson (full)        total ${fmt(fromJsonTime * 1000)} ms   per-iter ${fmt(perIter(fromJsonTime))} ms');
            print('    Json.parse only      total ${fmt(jsonParseTime * 1000)} ms   per-iter ${fmt(perIter(jsonParseTime))} ms');
            print('    fromJson (decode-off) total ${fmt(reconstructTime * 1000)} ms   per-iter ${fmt(perIter(reconstructTime))} ms');
            print('');
            final ratio = fromJsonTime > 0 ? parseTime / fromJsonTime : 0.0;
            print('  speedup (parse / fromJson): ${fmt(ratio)}x');
        }
        catch (e:Any) {
            #if debug
            if (e is Error) {
                printStackTrace(false, (e:Error).stack);
                error((e:Error).toString());
            }
            else {
                printStackTrace(false, CallStack.exceptionStack());
            }
            #end
            fail(e, file);
        }

    }

    function test(path:String) {

        passCount = 0;
        failCount = 0;
        var fileCount = 0;
        var fileFailCount = 0;

        // Test fixtures exercise every supported translation format.
        Loreline.translationFormat("po", true);
        Loreline.translationFormat("xliff", true);
        Loreline.translationFormat("csv", true);

        if (FileSystem.exists(path) && FileSystem.isDirectory(path)) {
            var dir = path;
            for (file in FileSystem.readDirectory(dir)) {
                if (file.endsWith('.lor') && !~/\.\w{2}\.lor$/.match(file)) {
                    final filePath = Path.join([dir, file]);
                    fileCount++;
                    final failBefore = failCount;
                    testFile(filePath, false);
                    testFile(filePath, true);
                    if (failCount > failBefore) fileFailCount++;
                }
            }
        }
        else {
            fileCount++;
            final failBefore = failCount;
            testFile(path, false);
            testFile(path, true);
            if (failCount > failBefore) fileFailCount++;
        }

        // Programmatic interpreter tests: child interpreters (spawn, shared state,
        // multi-playhead save/restore) and the customCreateFields option. They
        // test Loreline itself, not the stories given, so only with --internal
        if (internalTests) runInternalTests();

        print('');
        print('  Save sweep: ${loreline.test.SaveSweep.checkedRuns} save/restore runs checked'.gray());

        print('');
        if (failCount > 0) {
            final total = passCount + failCount;
            print('  $failCount of $total tests failed ($fileFailCount of $fileCount files)'.red().bold());
        }
        else {
            print('  All $passCount tests passed ($fileCount files)'.green().bold());
        }
        print('');

        if (hasFailedTest) {
            Sys.exit(1);
        }
    }

    function runInternalTests() {

        final onPass = (name:String) -> {
            passCount++;
            print('PASS'.green().bold() + ' - ' + name.gray());
        };
        final onFail = (name:String, error:String) -> {
            failCount++;
            hasFailedTest = true;
            print('FAIL'.red().bold() + ' - ' + name.gray() + ' ' + error);
        };
        loreline.test.SpawnTests.run(onPass, onFail);
        loreline.test.CustomFieldsTests.run(onPass, onFail);
        loreline.test.InsertionScopeTests.run(onPass, onFail);
        loreline.test.RandomTests.run(onPass, onFail);
        loreline.test.PrinterTests.run(onPass, onFail);
        loreline.test.WhenSyntaxTests.run(onPass, onFail);
        loreline.test.NodeIdMapTests.run(onPass, onFail);
        loreline.test.SaveCompatTests.run(onPass, onFail);
        loreline.test.ValuesTests.run(onPass, onFail);
        loreline.test.PrepareCachesTests.run(onPass, onFail);
        loreline.test.BuiltinArgumentsTests.run(onPass, onFail);
        loreline.test.IdentifiersTests.run(onPass, onFail);
        loreline.test.CharsTests.run(onPass, onFail);
        loreline.test.ImportsTests.run(onPass, onFail);
        loreline.test.ExternalFunctionsTests.run(onPass, onFail);
        loreline.test.PublicBeatTests.run(onPass, onFail);
        loreline.test.MetadataTests.run(onPass, onFail);
        loreline.test.CharacterDeclTests.run(onPass, onFail);
        loreline.test.I18nTests.run(onPass, onFail);
        loreline.test.PluralRulesTests.run(onPass, onFail);
        loreline.test.PluralPipesTests.run(onPass, onFail);
        loreline.test.LspTests.run(onPass, onFail);

    }

    /**
     * Runs the language server tests written as `.lor` files (see LspFileTests):
     * the files at the top of `dir`, the files they import in its subfolders.
     */
    function testLsp(dir:String) {

        if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) {
            fail('Invalid test-lsp directory: $dir');
        }

        passCount = 0;
        failCount = 0;

        final fileTests = new loreline.test.LspFileTests(path -> {
            final full = Path.join([dir, path]);
            return FileSystem.exists(full) && !FileSystem.isDirectory(full) ? File.getContent(full) : null;
        });
        final paths = [for (name in FileSystem.readDirectory(dir)) if (name.endsWith('.lor') && !FileSystem.isDirectory(Path.join([dir, name]))) name];
        paths.sort(Reflect.compare);

        for (path in paths) {
            fileTests.runFile(path,
                name -> {
                    passCount++;
                    print('PASS'.green().bold() + ' - ' + name.gray());
                },
                (name, error) -> {
                    failCount++;
                    hasFailedTest = true;
                    print('FAIL'.red().bold() + ' - ' + name.gray());
                    for (line in error.split('\n')) print('  ' + line);
                }
            );
        }

        print('');
        if (failCount > 0) {
            print('  $failCount of ${passCount + failCount} language server test requests failed (${paths.length} files)'.red().bold());
        }
        else if (paths.length == 0) {
            print('  No language server test files found under $dir'.gray());
        }
        else {
            print('  All $passCount language server test requests passed (${paths.length} files)'.green().bold());
        }
        print('');

        if (hasFailedTest) {
            Sys.exit(1);
        }

    }

    /**
     * Folder-based CLI integration test runner.
     *
     * Discovers immediate subdirectories of `dir` that contain a `spec.yml`
     * file and runs each as one integration test:
     *   1. Wipes and recreates `.tmp/cli-test-runs/<name>/` as the workspace.
     *   2. Copies `<test>/input/**` into the workspace.
     *   3. Spawns `neko run.n <spec.args>` with the workspace as cwd
     *      (achieved by appending the workspace path as the last arg, which
     *      the CLI's bootstrap interprets as the cwd to switch to). If the spec
     *      has a `stdinFile`, that file of the test folder is sent as is on the
     *      standard input, which is then closed.
     *   4. Applies the spec's assertions:
     *      - exit code matches `spec.exitCode` (default 0)
     *      - stdout contains `spec.stdoutContains` (if set)
     *      - stderr contains `spec.stderrContains` (if set)
     *      - every file under `<test>/expected/` exists in the workspace and
     *        matches byte-for-byte
     *      - every path in `spec.expectMissing` does NOT exist in the workspace
     *   5. On pass, deletes the workspace. On failure, keeps it so the
     *      developer can inspect the actual outputs.
     */
    function testCli(dir:String) {

        passCount = 0;
        failCount = 0;

        if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) {
            fail('Invalid test-cli directory: $dir');
        }

        final cwd = Sys.getCwd();
        final runNPath = Path.join([cwd, "run.n"]);
        if (!FileSystem.exists(runNPath)) {
            fail('Cannot find run.n at $runNPath - build the CLI first (e.g. `node run`).');
        }

        final runsRoot = Path.join([cwd, ".tmp", "cli-test-runs"]);
        createDirectoryRecursive(runsRoot);

        // Discover test-case folders (alphabetical for deterministic order).
        final testFolders:Array<{name:String, path:String}> = [];
        for (entry in FileSystem.readDirectory(dir)) {
            final folder = Path.join([dir, entry]);
            if (FileSystem.isDirectory(folder)
                && FileSystem.exists(Path.join([folder, "spec.yml"]))) {
                testFolders.push({ name: entry, path: folder });
            }
        }
        testFolders.sort((a, b) -> Reflect.compare(a.name, b.name));

        var fileCount = 0;
        var fileFailCount = 0;
        for (tf in testFolders) {
            fileCount++;
            final failBefore = failCount;
            // Run each fixture twice: once with LF line endings (as-authored),
            // once with CRLF (transformed at copy time). This mirrors the unit
            // test runner's LF/CRLF dual pass and catches line-ending bugs in
            // the parser, the generators, or the read/write pipeline.
            runOneCliTest(tf.name, tf.path, runNPath, runsRoot, false);
            runOneCliTest(tf.name, tf.path, runNPath, runsRoot, true);
            if (failCount > failBefore) fileFailCount++;
        }

        print('');
        if (failCount > 0) {
            final total = passCount + failCount;
            print('  $failCount of $total CLI test cases failed'.red().bold());
        }
        else if (fileCount == 0) {
            print('  No CLI test cases found under $dir'.gray());
        }
        else {
            print('  All $passCount CLI test cases passed'.green().bold());
        }
        print('');

        if (hasFailedTest) {
            Sys.exit(1);
        }
    }

    function runOneCliTest(name:String, testPath:String, runNPath:String, runsRoot:String, crlf:Bool):Void {

        final modeLabel = crlf ? "CRLF" : "LF";
        final displayName = name + " ~ " + modeLabel;
        final workspaceName = crlf ? (name + "__CRLF") : name;
        final workspace = Path.join([runsRoot, workspaceName]);
        // Wipe any leftover workspace from a prior run.
        if (FileSystem.exists(workspace)) {
            deleteDirectoryRecursive(workspace);
        }
        createDirectoryRecursive(workspace);

        // Copy input/ contents into the workspace. In CRLF mode, transform
        // text content's line endings to CRLF as we copy.
        final inputDir = Path.join([testPath, "input"]);
        if (FileSystem.exists(inputDir) && FileSystem.isDirectory(inputDir)) {
            copyDirectoryRecursive(inputDir, workspace, crlf);
        }

        // Read spec.yml.
        final specPath = Path.join([testPath, "spec.yml"]);
        final specContent = File.getContent(specPath);
        var spec:Dynamic;
        try {
            spec = MiniYaml.parse(specContent);
        } catch (e:Any) {
            recordCliFailure(displayName, workspace, 'failed to parse spec.yml: ' + Std.string(e));
            return;
        }
        if (spec == null || spec.args == null || !(spec.args is Array)) {
            recordCliFailure(displayName, workspace, 'spec.yml must define an `args` array.');
            return;
        }

        final argsList:Array<Dynamic> = cast spec.args;
        final stringArgs = [for (a in argsList) Std.string(a)];
        final expectedExitCode:Int = spec.exitCode != null ? (cast spec.exitCode:Int) : 0;
        final stdinFile:String = spec.stdinFile != null ? Path.join([testPath, Std.string(spec.stdinFile)]) : null;
        final stdoutContains:String = spec.stdoutContains != null ? Std.string(spec.stdoutContains) : null;
        final stderrContains:String = spec.stderrContains != null ? Std.string(spec.stderrContains) : null;
        final expectMissingRaw:Array<Dynamic> = (spec.expectMissing != null && (spec.expectMissing is Array))
            ? cast spec.expectMissing
            : [];
        final expectMissing = [for (p in expectMissingRaw) Std.string(p)];

        // Spawn the CLI: `neko <abs-run.n> <spec.args...> <workspace>`.
        // Trailing workspace is the cwd-switch convention used by Cli.main.
        final processArgs = [runNPath].concat(stringArgs).concat([workspace]);
        var stdout = "";
        var stderr = "";
        var exitCode = -1;
        try {
            final proc = new Process("neko", processArgs);
            if (stdinFile != null) {
                proc.stdin.write(File.getBytes(stdinFile));
            }
            proc.stdin.close();
            stdout = proc.stdout.readAll().toString();
            stderr = proc.stderr.readAll().toString();
            exitCode = proc.exitCode();
            proc.close();
        } catch (e:Any) {
            recordCliFailure(displayName, workspace, 'failed to spawn `neko ${processArgs.join(" ")}`: ' + Std.string(e));
            return;
        }

        var failures:Array<String> = [];

        if (exitCode != expectedExitCode) {
            failures.push('exit code: expected $expectedExitCode, got $exitCode');
        }
        if (stdoutContains != null && stdout.indexOf(stdoutContains) == -1) {
            failures.push('stdout missing expected substring: "$stdoutContains"');
        }
        if (stderrContains != null && stderr.indexOf(stderrContains) == -1) {
            failures.push('stderr missing expected substring: "$stderrContains"');
        }

        // Compare every file under expected/ to the workspace counterpart.
        // In CRLF mode the expected content is transformed the same way the
        // input was, since the CLI is expected to preserve the surrounding
        // line-ending style.
        final expectedDir = Path.join([testPath, "expected"]);
        if (FileSystem.exists(expectedDir) && FileSystem.isDirectory(expectedDir)) {
            final relExpectedFiles = listFilesRecursive(expectedDir, "");
            for (rel in relExpectedFiles) {
                final expectedFile = Path.join([expectedDir, rel]);
                final actualFile = Path.join([workspace, rel]);
                if (!FileSystem.exists(actualFile)) {
                    failures.push('expected file missing in workspace: $rel');
                    continue;
                }
                var expected = File.getContent(expectedFile);
                if (crlf) {
                    expected = expected.split("\r\n").join("\n").split("\n").join("\r\n");
                }
                final actual = File.getContent(actualFile);
                if (expected != actual) {
                    failures.push('file content mismatch: $rel\n' + formatDiff(expected, actual));
                }
            }
        }

        // Verify expectMissing.
        for (rel in expectMissing) {
            final p = Path.join([workspace, rel]);
            if (FileSystem.exists(p)) {
                failures.push('file expected to be missing but exists: $rel');
            }
        }

        if (failures.length == 0) {
            passCount++;
            print(('PASS'.green() + ' - ' + displayName.gray()));
            // Clean up on success.
            deleteDirectoryRecursive(workspace);
        }
        else {
            recordCliFailure(displayName, workspace, failures.join('\n'), stdout, stderr);
        }
    }

    function recordCliFailure(name:String, workspace:String, message:String, ?stdout:String, ?stderr:String):Void {
        failCount++;
        hasFailedTest = true;
        print(('FAIL'.red() + ' - ' + name + (' (workspace: ' + workspace + ')').gray()));
        for (line in message.split('\n')) {
            print('  ' + line);
        }
        if (stdout != null && stdout.length > 0) {
            print(('  --- stdout ---').gray());
            for (line in stdout.split('\n')) print('  ' + line);
        }
        if (stderr != null && stderr.length > 0) {
            print(('  --- stderr ---').gray());
            for (line in stderr.split('\n')) print('  ' + line);
        }
    }

    /**
     * Line-based unified diff: shows up to 30 differing lines as `- expected`
     * / `+ actual`. Trailing newline differences are surfaced explicitly.
     */
    function formatDiff(expected:String, actual:String):String {
        final exp = expected.split('\n');
        final act = actual.split('\n');
        final buf = new StringBuf();
        var shown = 0;
        final maxShown = 30;
        final maxLines = exp.length > act.length ? exp.length : act.length;
        for (i in 0...maxLines) {
            final e = i < exp.length ? exp[i] : null;
            final a = i < act.length ? act[i] : null;
            if (e == a) continue;
            if (shown >= maxShown) {
                buf.add('  ... (' + (maxLines - i) + ' more differing lines)\n');
                break;
            }
            if (e != null) buf.add('  - ' + e + '\n');
            if (a != null) buf.add('  + ' + a + '\n');
            shown++;
        }
        return buf.toString();
    }

    // -- Recursive file-system helpers ---------------------------------

    function createDirectoryRecursive(path:String):Void {
        if (FileSystem.exists(path)) return;
        final parent = Path.directory(path);
        if (parent.length > 0 && parent != path && !FileSystem.exists(parent)) {
            createDirectoryRecursive(parent);
        }
        FileSystem.createDirectory(path);
    }

    function deleteDirectoryRecursive(path:String):Void {
        if (!FileSystem.exists(path)) return;
        if (FileSystem.isDirectory(path)) {
            for (entry in FileSystem.readDirectory(path)) {
                deleteDirectoryRecursive(Path.join([path, entry]));
            }
            FileSystem.deleteDirectory(path);
        } else {
            FileSystem.deleteFile(path);
        }
    }

    function copyDirectoryRecursive(src:String, dst:String, convertToCrlf:Bool = false):Void {
        if (!FileSystem.exists(dst)) FileSystem.createDirectory(dst);
        for (entry in FileSystem.readDirectory(src)) {
            final s = Path.join([src, entry]);
            final d = Path.join([dst, entry]);
            if (FileSystem.isDirectory(s)) {
                copyDirectoryRecursive(s, d, convertToCrlf);
            } else if (convertToCrlf) {
                final content = File.getContent(s);
                final converted = content.split("\r\n").join("\n").split("\n").join("\r\n");
                File.saveContent(d, converted);
            } else {
                File.copy(s, d);
            }
        }
    }

    /**
     * Returns every file (not directory) under `root`, as paths relative to
     * `root`. `prefix` is used internally to accumulate the path during
     * recursion; pass "" at the top level.
     */
    function listFilesRecursive(root:String, prefix:String):Array<String> {
        final result:Array<String> = [];
        final base = prefix.length == 0 ? root : Path.join([root, prefix]);
        for (entry in FileSystem.readDirectory(base)) {
            final relPath = prefix.length == 0 ? entry : prefix + "/" + entry;
            final fullPath = Path.join([base, entry]);
            if (FileSystem.isDirectory(fullPath)) {
                for (sub in listFilesRecursive(root, relPath)) result.push(sub);
            } else {
                result.push(relPath);
            }
        }
        return result;
    }

    // Canonical host-registered functions used by test/Functions-Custom.lor to
    // verify the custom-function contract: each receives (interpreter, args),
    // where args is an array and the interpreter can read/write runtime state.
    static function customTestFunctions():loreline.Interpreter.FunctionsMap {
        final fns:loreline.Interpreter.FunctionsMap = new Map<String, Any>();
        fns.set("custom_echo", (interp:Interpreter, args:Array<Any>) -> [for (a in args) Std.string(a)].join(","));
        fns.set("custom_arg_count", (interp:Interpreter, args:Array<Any>) -> args.length);
        fns.set("custom_set_state", (interp:Interpreter, args:Array<Any>) -> { interp.setStateField(args[0], args[1]); null; });
        fns.set("custom_get_state", (interp:Interpreter, args:Array<Any>) -> interp.getStateField(args[0]));
        return fns;
    }

    function testFile(file:String, crlf:Bool) {

        if (!FileSystem.exists(file) || FileSystem.isDirectory(file)) {
            fail('Invalid file: $file');
        }

        try {
            var content = File.getContent(file);
            if (crlf) {
                content = content.replace("\r\n", "\n").replace("\n", "\r\n");
            }
            else {
                content = content.replace("\r\n", "\n");
            }
            final script = Loreline.parse(content, file, handleFile);

            // Collect test items from <test> YAML blocks
            var testItems:Array<Dynamic> = [];
            var restoreInputs:Array<String> = [];
            script.eachComment((node, comment) -> {
                if (comment.multiline) {
                    final testStart = comment.content.uIndexOf('<test>');
                    if (testStart != -1) {
                        final testEnd = comment.content.uIndexOf('</test>', testStart + 6);
                        if (testEnd != -1) {
                            final testYml = MiniYaml.parse(comment.content.uSubstring(testStart + 6, testEnd).trim());
                            if (testYml != null && testYml is Array) {
                                for (item in (testYml:Array<Dynamic>)) {
                                    var restoreInput:String = null;
                                    if (item.restoreFile != null) {
                                        final restorePath = Path.join([Path.directory(file), item.restoreFile]);
                                        restoreInput = File.getContent(restorePath);
                                        if (crlf) {
                                            restoreInput = restoreInput.replace("\r\n", "\n").replace("\n", "\r\n");
                                        } else {
                                            restoreInput = restoreInput.replace("\r\n", "\n");
                                        }
                                    }
                                    testItems.push(item);
                                    restoreInputs.push(restoreInput);
                                }
                            }
                        }
                    }
                }
            });

            // Run each test case on the original script
            for (idx in 0...testItems.length) {
                final item = testItems[idx];
                final restoreInput = restoreInputs[idx];
                final saveAtChoice = InterpreterTestCase.saveIndices(item.saveAtChoice);
                final saveAtDialogue = InterpreterTestCase.saveIndices(item.saveAtDialogue);
                var options:InterpreterOptions = ({functions: customTestFunctions()} : InterpreterOptions);
                if (item.translation != null) {
                    final lang:String = item.translation;
                    final translations = Loreline.loadLocale(lang, script, file, handleFile);
                    if (translations != null) {
                        options = ({functions: customTestFunctions(), translations: translations} : InterpreterOptions);
                    }
                }
                final testCase = new InterpreterTestCase(
                    file, content, file,
                    item.beat, item.choices, options,
                    saveAtChoice, saveAtDialogue, restoreInput, item.expected
                );
                final testRunner = new TestRunner(handleFile);
                testRunner.runTestCase(testCase, result -> {
                    final testCase:InterpreterTestCase = cast result.testCase;
                    final modeLabel = crlf ? 'CRLF' : 'LF';
                    final choicesLabel = testCase.choices != null && testCase.choices.length > 0 ? ' ~ '.gray() + '[${testCase.choices.join(',')}]'.gray() : '';
                    if (result.passed) {
                        passCount++;
                        print('PASS'.green().bold() + ' - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + choicesLabel);
                    }
                    else {
                        failCount++;
                        hasFailedTest = true;
                        print('FAIL'.red().bold() + (result.error != null ? ' - ' + result.error : '') + ' - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + choicesLabel);

                        if (TestRunner.compareOutput(testCase.expectedOutput, result.actualOutput) != -1) {

                            print('');

                            // Normalize line endings (CRLF -> LF) and trim whitespace
                            final normalizedExpected = testCase.expectedOutput.replace("\r\n", "\n").trim().split("\n");
                            final normalizedActual = result.actualOutput.replace("\r\n", "\n").trim().split("\n");

                            final minLen = Std.int(Math.min(normalizedExpected.length, normalizedActual.length));
                            final maxLen = Std.int(Math.max(normalizedExpected.length, normalizedActual.length));

                            var foundDifference = false;
                            var i = 0;
                            while (i < minLen) {
                                if (normalizedExpected[i] == normalizedActual[i]) {
                                    print(normalizedActual[i].yellow());
                                }
                                else {
                                    print('> Unexpected output at line ${i+1}');
                                    print('>  got: ' + normalizedActual[i].red());
                                    print('> need: ' + normalizedExpected[i].yellow());
                                    foundDifference = true;
                                    break;
                                }
                                i++;
                            }

                            if (!foundDifference && i < maxLen) {
                                if (i < normalizedActual.length) {
                                    while (i < maxLen && normalizedActual[i].trim().length <= 0) {
                                        i++;
                                    }
                                    print('> Unexpected output at line ${i+1}');
                                    print('>  got: ' + normalizedActual[i].red());
                                    print('> need: ' + '(empty)'.yellow());
                                }
                                else {
                                    while (i < maxLen && normalizedExpected[i].trim().length <= 0) {
                                        i++;
                                    }
                                    print('> Unexpected output at line ${i+1}');
                                    print('>  got: ' + '(empty)'.red());
                                    print('> need: ' + normalizedExpected[i].yellow());
                                }
                            }

                            print('\n');
                        }

                    }
                });
            }

            // Save sweep: save and restore at every event of every test case (LF only)
            if (!crlf && testItems.length > 0) {
                loreline.test.SaveSweep.sweepFile(
                    file, content, script, testItems, restoreInputs,
                    item -> {
                        if (item.translation != null) {
                            final translations = Loreline.loadLocale(item.translation, script, file, handleFile);
                            if (translations != null) {
                                return ({functions: customTestFunctions(), translations: translations} : InterpreterOptions);
                            }
                        }
                        return ({functions: customTestFunctions()} : InterpreterOptions);
                    },
                    handleFile,
                    (label, error) -> {
                        if (error == null) {
                            passCount++;
                            print('PASS'.green().bold() + ' - ' + label.gray());
                        }
                        else {
                            failCount++;
                            hasFailedTest = true;
                            print('FAIL'.red().bold() + ' - ' + label.gray() + '\n' + error);
                        }
                    }
                );
            }

            // Combined round-trip test: structural idempotency + behavioral equivalence
            if (testItems.length > 0) {
                testRoundTrip(script, file, crlf, testItems, restoreInputs);
            }

            // JSON round-trip test: toJson -> fromJson -> toJson must be stable
            testJsonRoundTrip(script, file, crlf);

            // AST printer smoke test: print must not throw
            testAstPrint(script, file, crlf);
        }
        catch (e:Any) {
            failCount++;
            hasFailedTest = true;
            print('FAIL'.red().bold() + ' - $e - ' + file.gray());
        }

    }

    function testRoundTrip(script:Script, file:String, crlf:Bool, testItems:Array<Dynamic>, restoreInputs:Array<String>) {
        final modeLabel = crlf ? 'CRLF' : 'LF';
        try {
            final newline = crlf ? "\r\n" : "\n";
            final printer = new Printer("  ", newline);

            // Structural check: print -> parse -> print must be stable
            final print1 = printer.print(script);
            final script2 = Loreline.parse(print1, file, handleFile);
            final print2 = printer.print(script2);
            if (print1 != print2) {
                failCount++;
                hasFailedTest = true;
                print('FAIL'.red().bold() + ' - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'roundtrip'.gray());

                // Show first difference
                final lines1 = print1.replace("\r\n", "\n").split("\n");
                final lines2 = print2.replace("\r\n", "\n").split("\n");
                final minLen = Std.int(Math.min(lines1.length, lines2.length));
                for (i in 0...minLen) {
                    if (lines1[i] != lines2[i]) {
                        print('> Printer output not idempotent at line ${i + 1}');
                        print('>  print1: ' + lines1[i].red());
                        print('>  print2: ' + lines2[i].yellow());
                        break;
                    }
                }
                if (lines1.length != lines2.length) {
                    print('> Line count differs: print1=${lines1.length}, print2=${lines2.length}');
                }
                print('');
                return;
            }

            // Behavioral check: run each test case on the round-tripped content
            var allPassed = true;
            var firstError:String = null;
            var firstExpected:String = null;
            var firstActual:String = null;
            for (idx in 0...testItems.length) {
                final item = testItems[idx];
                final restoreInput = restoreInputs[idx];
                final saveAtChoice = InterpreterTestCase.saveIndices(item.saveAtChoice);
                final saveAtDialogue = InterpreterTestCase.saveIndices(item.saveAtDialogue);
                var rtOptions:InterpreterOptions = ({functions: customTestFunctions()} : InterpreterOptions);
                if (item.translation != null) {
                    final lang:String = item.translation;
                    final translations = Loreline.loadLocale(lang, script, file, handleFile);
                    if (translations != null) {
                        rtOptions = ({functions: customTestFunctions(), translations: translations} : InterpreterOptions);
                    }
                }
                final rtTestCase = new InterpreterTestCase(
                    file, print1, file,
                    item.beat, item.choices, rtOptions,
                    saveAtChoice, saveAtDialogue, restoreInput, item.expected
                );
                final rtTestRunner = new TestRunner(handleFile);
                rtTestRunner.runTestCase(rtTestCase, rtResult -> {
                    if (!rtResult.passed) {
                        allPassed = false;
                        if (firstError == null) {
                            firstError = rtResult.error != null ? Std.string(rtResult.error) : null;
                            firstExpected = (cast(rtResult.testCase, InterpreterTestCase)).expectedOutput;
                            firstActual = rtResult.actualOutput;
                        }
                    }
                });
            }

            if (allPassed) {
                passCount++;
                print('PASS'.green().bold() + ' - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'roundtrip'.gray());
            } else {
                failCount++;
                hasFailedTest = true;
                print('FAIL'.red().bold() + (firstError != null ? ' - ' + firstError : '') + ' - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'roundtrip'.gray());

                if (firstExpected != null && firstActual != null && TestRunner.compareOutput(firstExpected, firstActual) != -1) {
                    print('');
                    final normExpected = firstExpected.replace("\r\n", "\n").trim().split("\n");
                    final normActual = firstActual.replace("\r\n", "\n").trim().split("\n");
                    final ml = Std.int(Math.min(normExpected.length, normActual.length));
                    for (i in 0...ml) {
                        if (normExpected[i] != normActual[i]) {
                            print('> Unexpected output at line ${i+1}');
                            print('>  got: ' + normActual[i].red());
                            print('> need: ' + normExpected[i].yellow());
                            break;
                        }
                    }
                    print('\n');
                }
            }
        } catch (e:Any) {
            failCount++;
            hasFailedTest = true;
            print('FAIL'.red().bold() + ' - roundtrip error: $e - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'roundtrip'.gray());
        }
    }

    function testJsonRoundTrip(script:Script, file:String, crlf:Bool) {
        final modeLabel = crlf ? 'CRLF' : 'LF';
        try {
            // toJson -> stringify -> parse -> fromJson -> toJson -> stringify
            final json1 = Json.stringify(script.toJson());
            final script2 = Script.fromJson(Json.parse(json1));
            final json2 = Json.stringify(script2.toJson());

            if (json1 == json2) {
                passCount++;
                print('PASS'.green().bold() + ' - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'json-roundtrip'.gray());
            } else {
                failCount++;
                hasFailedTest = true;
                print('FAIL'.red().bold() + ' - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'json-roundtrip'.gray());

                // Show first difference
                final lines1 = json1.split("\n");
                final lines2 = json2.split("\n");
                final minLen = Std.int(Math.min(lines1.length, lines2.length));
                for (i in 0...minLen) {
                    if (lines1[i] != lines2[i]) {
                        print('> JSON not idempotent at line ${i + 1}');
                        print('>  json1: ' + lines1[i].red());
                        print('>  json2: ' + lines2[i].yellow());
                        break;
                    }
                }
                if (lines1.length != lines2.length) {
                    print('> Line count differs: json1=${lines1.length}, json2=${lines2.length}');
                }
                print('');
            }
        } catch (e:Any) {
            failCount++;
            hasFailedTest = true;
            print('FAIL'.red().bold() + ' - json-roundtrip error: $e - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'json-roundtrip'.gray());
        }
    }

    /**
     * Smoke-test that AstPrinter handles every node type encountered in real
     * `.lor` scripts (the default switch case throws on an unhandled type).
     * AstPrinter is pure Haxe with no target-specific behavior, so this check
     * only runs in the CLI suite, per-target runners (C++, JVM, Python, Lua,
     * C#) skip it. That accounts for the difference between the CLI test
     * count and each per-target runner's count.
     */
    function testAstPrint(script:Script, file:String, crlf:Bool) {
        final modeLabel = crlf ? 'CRLF' : 'LF';
        try {
            final output = new AstPrinter().print(script);
            if (output.length == 0) {
                failCount++;
                hasFailedTest = true;
                print('FAIL'.red().bold() + ' - empty output - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'ast-print'.gray());
            } else {
                passCount++;
                print('PASS'.green().bold() + ' - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'ast-print'.gray());
            }
        } catch (e:Any) {
            failCount++;
            hasFailedTest = true;
            print('FAIL'.red().bold() + ' - ast-print error: $e - ' + file.gray() + ' ~ '.gray() + modeLabel.gray() + ' ~ '.gray() + 'ast-print'.gray());
        }
    }

    function format(file:String) {

        if (!FileSystem.exists(file) || FileSystem.isDirectory(file)) {
            fail('Invalid file: $file');
        }

        try {
            final content = File.getContent(file);
            final script = Loreline.parse(content, file, handleFile);
            print(new Printer().print(script));
        }
        catch (e:Any) {
            #if debug
            if (e is Error) {
                printStackTrace(false, (e:Error).stack);
                error((e:Error).toString());
            }
            else {
                printStackTrace(false, CallStack.exceptionStack());
            }
            #end
            fail(e, file);
        }

    }

    /**
     * Rewrites a story and the files it imports so that they show the same
     * text as before 0.13: a text, dialogue or choice option written entirely
     * between double quotes gets backticks instead, as double quotes now show.
     */
    function migrateQuotes(file:String) {

        if (!FileSystem.exists(file) || FileSystem.isDirectory(file))
            fail('Invalid file: $file');

        try {
            final script = Loreline.parse(File.getContent(file), file, handleFile);
            // The positions of a file's texts only make sense in that file
            final files = [file].concat(new Lens(script).getImportedPaths(file));
            final changed:Array<String> = [];
            for (path in files) {
                final fileContent = File.getContent(path);
                final fileScript = Loreline.parse(fileContent, path, handleFile);
                final migrated = AstUtils.migrateQuotedText(fileContent, fileScript, false);
                if (migrated != fileContent) {
                    File.saveContent(path, migrated);
                    changed.push(path);
                }
            }
            if (changed.length > 0)
                print('Quotes migrated in: ' + changed.join(', '));
            else
                print('Nothing to migrate');
        }
        catch (e:Any) {
            fail(e, file);
        }

    }

    function translate(file:String, args:Array<String>) {

        final clearIds = argFlag(args, "clear");
        final lang = argValue(args, "lang", !clearIds);
        final generateIds = argFlag(args, "auto-ids");
        // `--auto-ids-seed N` forces `--auto-ids` to use a deterministic RNG,
        // so the generated `#id` markers are stable across runs. Intended for
        // integration tests; production users don't need to set this.
        final autoIdsSeed = argValue(args, "auto-ids-seed", false);
        var format = argValue(args, "format", false);
        if (format == null || format == "") format = "lor";
        if (format != "lor" && format != "po" && format != "xliff" && format != "csv" && format != "tsv") {
            fail('Unsupported translation format: $format (expected one of: lor, po, xliff, csv, tsv)');
        }

        // Enable alternate translation formats so that an existing file can be
        // read back as the merge baseline.
        Loreline.translationFormat("po", true);
        Loreline.translationFormat("xliff", true);
        Loreline.translationFormat("csv", true);

        if (!FileSystem.exists(file) || FileSystem.isDirectory(file))
            fail('Invalid file: $file');

        try {
            var content = File.getContent(file);
            var script = Loreline.parse(content, file, handleFile);

            // The root and every file it imports are rewritten one by one: the
            // positions of a file's texts only make sense in that file
            final files = [file].concat(new Lens(script).getImportedPaths(file));

            if (clearIds) {
                for (path in files) {
                    final fileContent = File.getContent(path);
                    final fileScript = Loreline.parse(fileContent, path, handleFile);
                    final cleared = AstUtils.removeLocalizationKeys(fileContent, fileScript, false);
                    if (cleared != fileContent) File.saveContent(path, cleared);
                }
                print('Localization keys removed from: ' + files.join(', '));
                return;
            }

            if (generateIds) {
                final rng = (autoIdsSeed != null && autoIdsSeed != "")
                    ? new loreline.Random(Std.parseFloat(autoIdsSeed))
                    : null;
                // The keys already used by any of the files, so that new ones are unique across them
                final reservedIds = new Map<String, Bool>();
                for (path in files) AstUtils.collectHashIds(File.getContent(path), reservedIds);
                for (path in files) {
                    final fileContent = File.getContent(path);
                    final fileScript = Loreline.parse(fileContent, path, handleFile);
                    final withKeys = AstUtils.insertLocalizationKeys(fileContent, fileScript, false, reservedIds, rng);
                    if (withKeys != fileContent) File.saveContent(path, withKeys);
                }
                content = File.getContent(file);
                script = Loreline.parse(content, file, handleFile);
            }

            final basePath = file.uSubstring(0, file.uLength() - 4);
            final translationPath = basePath + "." + lang + "." + format;

            var existingTranslations:Map<String, Node.NStringLiteral> = null;
            if (FileSystem.exists(translationPath)) {
                final transContent = File.getContent(translationPath);
                if (transContent.trim().length > 0) {
                    final lorBody = (format == "lor")
                        ? transContent
                        : convertExistingToLor(transContent, format, lang);
                    if (lorBody != null && lorBody.trim().length > 0) {
                        final transScript = Loreline.parse(lorBody, translationPath, handleFile);
                        if (transScript != null)
                            existingTranslations = AstUtils.extractTranslations(transScript);
                    }
                }
            }

            var output = Loreline.generateTranslationFile(script, existingTranslations, format, lang);
            // Match the line-ending style of the existing translation file (if any),
            // else of the source. The generators always emit `\n`; convert to `\r\n`
            // when the surrounding context is CRLF, so a CRLF project stays CRLF.
            final styleProbe = FileSystem.exists(translationPath)
                ? File.getContent(translationPath)
                : content;
            if (styleProbe.indexOf("\r\n") >= 0) {
                output = output.split("\r\n").join("\n").split("\n").join("\r\n");
            }
            File.saveContent(translationPath, output);

            print('Translation file ' + (existingTranslations != null ? 'updated' : 'created') + ': ' + translationPath);
        }
        catch (e:Any) {
            #if debug
            if (e is Error) {
                printStackTrace(false, (e:Error).stack);
                error((e:Error).toString());
            }
            else {
                printStackTrace(false, CallStack.exceptionStack());
            }
            #end
            fail(e, file);
        }

    }

    function convertExistingToLor(content:String, format:String, locale:String):String {
        return switch (format) {
            case "po":    loreline.translation.PoTranslation.toLoreline(content, locale);
            case "xliff": loreline.translation.XliffTranslation.toLoreline(content, locale);
            case "csv":   loreline.translation.CsvTranslation.toLoreline(content, locale);
            case "tsv":   loreline.translation.CsvTranslation.tsvToLoreline(content, locale);
            case _: null;
        }
    }

    function play(file:String) {

        print("");

        if (!FileSystem.exists(file) || FileSystem.isDirectory(file)) {
            fail('Invalid file: $file');
        }

        try {
            final content = File.getContent(file);

            final script = Loreline.parse(content, file, handleFile);

            errorInStdOut = true;

            Loreline.play(
                script,
                handleDialogue,
                handleChoice,
                _ -> {
                    // Finished script execution
                }
            );
        }
        catch (e:Any) {
            #if debug
            if (e is Error) {
                printStackTrace(false, (e:Error).stack);
                error((e:Error).toString());
            }
            else {
                printStackTrace(false, CallStack.exceptionStack());
            }
            #end
            fail(e, file);
        }

    }

    function handleDialogue(interpreter:Interpreter, character:String, text:String, tags:Array<TextTag>, callback:()->Void):Void {

        final multiline = text.contains("\n");
        if (character != null) {
            character = interpreter.getCharacterField(character, 'name') ?? character;

            var tagItems = [];
            for (tag in tags) {
                if (tag.offset == 0 && !tag.closing) {
                    tagItems.push(("<" + tag.value + ">").cyan());
                }
            }
            var tagItemsText = "";
            if (tagItems.length > 0) {
                tagItemsText = tagItems.join("");
                if (!multiline) {
                    tagItemsText += " ";
                }
            }
            if (multiline) {
                text = "\n  " + text.replace("\n", "\n  ").rtrim();
            }
            type(
                " " + (character + ":").cyan().bold() + " " + tagItemsText + text.green()
            );
        }
        else {
            if (multiline) {
                text = text.replace("\n", "\n ").rtrim();
            }
            type(
                " " + text.cyan().italic()
            );
        }

        lastCharacter = character;

        print('');
        if (sentenceDelay > 0) {
            Sys.sleep(sentenceDelay);
        }

        callback();

    }

    function handleChoice(interpreter:Interpreter, options:Array<ChoiceOption>, callback:(index:Int)->Void):Void {

        lastCharacter = null;

        var index = 1;
        for (opt in options) {
            if (opt.enabled) {
                type(" " + '$index.'.yellow() + " " + opt.text);
                index++;
            }
            else if (showDisabled) {
                type((" " + '$index.' + " " + opt.text).gray());
                index++;
            }
        }

        print('');

        do {
            Sys.stdout().writeString(" " + ">".yellow() + " ");
            final input = Std.parseInt(Sys.stdin().readLine());
            if (input != null) {
                var index = 1;
                var i = 0;
                for (opt in options) {
                    if (opt.enabled || showDisabled) {
                        if (input == index) {
                            print('');
                            callback(i);
                            return;
                        }
                        index++;
                    }
                    i++;
                }
            }
        }
        while (true);

    }

    function argValue(args:Array<String>, name:String, required:Bool = false):String {

        var index = args.indexOf('--$name');

        if (index == -1) {
            if (required) {
                fail('Argument --$name is required');
            }
            return null;
        }

        if (index + 1 >= args.length) {
            fail('A value is required after --$name argument.');
        }

        var value = args[index + 1];

        return value;

    }

    function argFlag(args:Array<String>, name:String):Bool {

        var index = args.indexOf('--$name');

        if (index == -1) {
            return false;
        }

        return true;

    }

    /**
        Splits text into an array of "characters", where each ANSI sequence is kept with its following character.
        @param text The input text that may contain ANSI escape sequences
        @return Array<String> Array where each element is either a single character or an ANSI sequence + character
    **/
    static function splitWithAnsi(text:String):Array<String> {
        final result:Array<String> = [];
        static final ANSI = ~/[\x1B\x9B](?:[@-Z\\-_]|\[[0-?]*[ -\/]*[@-~]|\].*?(?:\x07|\x1B\\))/g; // Comprehensive ANSI pattern

        var currentIndex:Int = 0;
        var lastMatchEnd:Int = 0;

        // Helper to add non-ANSI characters
        inline function addPlainChars(start:Int, end:Int) {
            #if neko
            var chars = neko.Utf8.sub(text, start, end - start);
            for (i in 0...chars.length) {
                result.push(neko.Utf8.sub(chars, i, 1));
            }
            #else
            // Whole characters: an emoji is two units on some targets
            for (char in Texts.chars(text.substring(start, end))) {
                result.push(char);
            }
            #end
        }

        // Process the string looking for ANSI sequences
        while (ANSI.matchSub(text, currentIndex)) {
            var matchPos = ANSI.matchedPos();

            // Add any plain characters before the ANSI sequence
            if (matchPos.pos > lastMatchEnd) {
                addPlainChars(lastMatchEnd, matchPos.pos);
            }

            // Get the ANSI sequence
            #if neko
            var ansiSeq = neko.Utf8.sub(text, matchPos.pos, matchPos.len);
            #else
            var ansiSeq = text.substr(matchPos.pos, matchPos.len);
            #end

            // Look ahead for any following ANSI sequences
            var nextPos = matchPos.pos + matchPos.len;
            var combinedAnsi = ansiSeq;
            while (ANSI.matchSub(text, nextPos)) {
                var nextMatch = ANSI.matchedPos();
                if (nextMatch.pos == nextPos) {
                    // Adjacent ANSI sequence found
                    #if neko
                    var nextSeq = neko.Utf8.sub(text, nextMatch.pos, nextMatch.len);
                    #else
                    var nextSeq = text.substr(nextMatch.pos, nextMatch.len);
                    #end
                    combinedAnsi += nextSeq;
                    nextPos = nextMatch.pos + nextMatch.len;
                }
                else {
                    break;
                }
            }

            // Get the character after the ANSI sequence(s)
            if (nextPos < text.length) {
                #if neko
                result.push(combinedAnsi + neko.Utf8.sub(text, nextPos, 1));
                lastMatchEnd = nextPos + 1;
                #else
                // The whole character, which may take two units
                final char = Texts.sub(text.substr(nextPos), 0, 1);
                result.push(combinedAnsi + char);
                lastMatchEnd = nextPos + char.length;
                #end
            }
            else {
                // Handle case where ANSI sequence is at the end
                result.push(combinedAnsi);
                lastMatchEnd = nextPos;
            }

            currentIndex = lastMatchEnd;
        }

        // Add any remaining characters after the last ANSI sequence
        if (lastMatchEnd < text.length) {
            addPlainChars(lastMatchEnd, text.length);
        }

        return result;

    }

    function type(str:String, delay:Float = -1):Void {
        if (delay == -1) {
            delay = this.typeDelay;
        }
        if (delay > 0) {
            for (part in splitWithAnsi(str)) {
                Sys.stdout().writeString(part);
                Sys.stdout().flush();
                Sys.sleep(delay);
            }
            Sys.stdout().writeString('\n');
            Sys.stdout().flush();
        }
        else {
            print(str);
            Sys.stdout().flush();
        }
    }

    function print(str:String):Void {
        Sys.stdout().writeString(str + '\n');
    }

    function error(err:Any, ?file:String):Void {
        inline function write(str:String) {
            if (errorInStdOut) {
                Sys.stdout().writeString(str);
            }
            else {
                Sys.stderr().writeString(str);
            }
        }
        if (err is Error) {
            final e:Error = cast err;
            write(e.message.red());
            write(' ');
            // An error inside an imported file names that file
            if (e.filePath != null) file = e.filePath;
            if (file != null && file.trim().length > 0) {
                write(
                    (file.trim() + ':' + e.pos.line + ':' + e.pos.column).gray()
                );
            }
            write('\n');
        }
        else {
            write(Std.string(err).red() + '\n');
        }
    }

    function fail(?message:String, ?file:String):Void {
        if (message != null) {
            error(message, file);
            error('');
        }
        Sys.exit(1);
    }

    function printStackTrace(returnOnly:Bool = false, ?stack:Array<StackItem>):String {

        var result = new loreline.TextUnits.TextUnitsBuf();

        inline function print(data:Dynamic) {
            if (!returnOnly) {
                #if cs
                trace(data);
                #elseif android
                trace('' + data);
                #elseif sys
                this.error('' + data);
                #else
                trace(data);
                #end
            }
            result.add(data);
            result.addChar('\n'.code);
        }

        if (stack == null)
            stack = CallStack.callStack();

        // Reverse stack
        var reverseStack = [].concat(stack);
        reverseStack.reverse();
        reverseStack.pop(); // Remove last element, no need to display it

        // Print stack trace and error
        for (item in reverseStack) {
            print(stackItemToString(item));
        }

        return result.toString();

    }

    function stackItemToString(item:StackItem):String {
        static final pattern = ~/loreline\.([a-zA-Z]+)(?:\.[a-zA-Z]+)*::/;

        var str:String = "";
        switch (item) {
            case CFunction:
                str = "a C function";
            case Module(m):
                str = "module " + m;
            case FilePos(itm, file, line, column):
                if (itm != null) {
                    str = stackItemToString(itm);
                    str += ' ';
                }
                str += file;
                if (pattern.match(file)) {
                    var name = pattern.matched(1);
                    name = switch name {
                        case 'ParseError': 'Parser';
                        case _: name;
                    }
                    str += ' src/loreline/' + name + '.hx';
                }
                #if (!cpp || HXCPP_STACK_LINE)
                str += ":";
                str += line;
                #end
            case Method(cname, meth):
                str += (cname);
                str += (".");
                str += (meth);
            #if (haxe_ver >= "3.1.0")
            case LocalFunction(n):
            #else
            case Lambda(n):
            #end
                str += ("local function #");
                str += (n);
        }

        return str;

    }

}