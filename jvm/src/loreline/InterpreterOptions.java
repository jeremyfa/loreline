package loreline;

import java.util.Map;

/**
 * Options for configuring a Loreline interpreter.
 */
public class InterpreterOptions {
    /** Optional map of custom functions to make available in the script. */
    public Map<String, LorelineFunction> functions;

    /** Whether to enable strict variable access (throw on undefined variables). */
    public boolean strictAccess;

    /** Optional translations map for localization. */
    public Object translations;

    /** A custom instantiator for the objects that hold fields. */
    public CreateFieldsHandler customCreateFields;

    /**
     * Whether to prepare the caches of the interpreter when it is created, before the
     * script starts, like {@link Interpreter#prepareCaches()}.
     */
    public boolean prepareCaches;

    /**
     * Whether the objects that hold fields may hold names the script doesn't declare
     * for them, like a state of a beat that answers for a name declared in the root
     * state only. Set it to true when the host provides such objects.
     * When false (the default), the script alone tells where a name can live, and the
     * interpreter takes shortcuts from it to run faster. When true, every scope is
     * asked for every name, which is slower on large when blocks and gives the same
     * result otherwise.
     */
    public boolean dynamicFields;

    public InterpreterOptions() {
    }

    /**
     * Handler for creating custom fields objects.
     */
    @FunctionalInterface
    public interface CreateFieldsHandler {
        Object create(Interpreter interpreter, String type);
    }
}
